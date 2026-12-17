import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mysql_dart/exception.dart';
import 'package:mysql_dart/mysql_dart.dart';
import 'package:postgres/postgres.dart' as pg;

import 'profile.dart';
import 'queries.dart';

abstract interface class Browser {
  Profile get profile;
  Future<DatabaseList> databases();
  Browser atDatabase(String name);
  Future<List<TableRef>> tables();
  Future<List<FieldInfo>> describe(TableRef table);
  Future<Grid> browse(TableRef table, List<FieldInfo> fields, int page);
  Future<Grid> run(String query, int page);
}

String? _cell(Object? value) {
  if (value == null) return null;
  if (value is Uint8List) return '二进制 · ${value.length} 字节';
  if (value is DateTime) return value.toIso8601String();
  if (value is Map || value is List) {
    return jsonEncode(value, toEncodable: (object) => object.toString());
  }
  return value.toString();
}

const _connectTimeout = Duration(seconds: 8);
const _queryTimeout = Duration(seconds: 20);

class Database implements Browser {
  Database(this.profile, this._password) : _sql = SqlBuilder(profile.engine);

  @override
  final Profile profile;
  final String _password;
  final SqlBuilder _sql;

  @override
  Database atDatabase(String name) =>
      Database(profile.atDatabase(name), _password);

  @override
  Future<DatabaseList> databases() async {
    final grid = await _read(
      profile.isPostgres
          ? '''
SELECT datname, CASE WHEN datname = current_database() THEN 1 ELSE 0 END
FROM pg_catalog.pg_database
WHERE datallowconn AND NOT datistemplate AND has_database_privilege(oid, 'CONNECT')
ORDER BY datname'''
          : '''
SELECT schema_name, CASE WHEN schema_name = DATABASE() THEN 1 ELSE 0 END
FROM information_schema.schemata
ORDER BY schema_name''',
    );
    final names = <String>[];
    String? current;
    for (final row in grid.rows) {
      final name = row.first!;
      names.add(name);
      if (row[1] == '1') current = name;
    }
    return DatabaseList(names, current);
  }

  @override
  Future<List<TableRef>> tables() async {
    final result = await _read(_sql.catalog);
    return [
      for (final row in result.rows)
        TableRef(row[0]!, row[1]!, view: row[2] == 'VIEW'),
    ];
  }

  @override
  Future<List<FieldInfo>> describe(TableRef table) async {
    final result = await _read(_sql.fields, [table.schema, table.name]);
    return [
      for (final row in result.rows)
        FieldInfo(row[0]!, row[1]!, row[2] == 'YES', row[3] == 'PRI'),
    ];
  }

  @override
  Future<Grid> browse(TableRef table, List<FieldInfo> fields, int page) =>
      _read(_sql.browse(table, fields, page));

  @override
  Future<Grid> run(String query, int page) async =>
      _read(_sql.custom(query, page));

  // Each operation owns its socket, so disconnects and cancelled routes
  // cannot leave a later query inside an old transaction.
  Future<Grid> _read(String sql, [List<String>? params]) async {
    try {
      return await (profile.isPostgres
          ? _postgres(sql, params)
          : _mysql(sql, params));
    } on TimeoutException {
      throw const QueryIssue('连接或查询超时，请检查网络或缩小查询范围');
    } on TlsException {
      throw const QueryIssue('TLS 握手失败，请检查证书、主机名和信任链');
    } on SocketException {
      throw const QueryIssue('无法访问服务器，请检查主机、端口以及内网或 VPN 连接');
    } on pg.ServerException catch (e) {
      throw QueryIssue(_failure(e.code, e.message));
    } on pg.PgException {
      throw const QueryIssue('PostgreSQL 连接失败，请检查 TLS、账号和服务器配置');
    } on MySQLServerException catch (e) {
      throw QueryIssue(_failure(e.errorCode.toString(), e.message));
    } on MySQLException catch (e) {
      if (e.message.contains('caching_sha2_password')) {
        throw const QueryIssue('此账号需要安全认证，请启用 TLS 并使用可信证书');
      }
      throw const QueryIssue('MySQL 连接或查询失败，请检查 TLS、账号或查询耗时');
    }
  }

  String _failure(String? code, String message) {
    if (const {'1045', '28P01', '28000'}.contains(code)) {
      return '身份验证失败，请检查用户名、密码和访问授权';
    }
    final safe = _password.isEmpty
        ? message
        : message.replaceAll(_password, '•••');
    return '${code ?? 'SQL'} · $safe';
  }

  Future<Grid> _postgres(String sql, List<String>? params) async {
    Future<pg.Connection> connect(String name) => pg.Connection.open(
      pg.Endpoint(
        host: profile.host,
        port: profile.port,
        database: name,
        username: profile.user,
        password: _password,
      ),
      settings: pg.ConnectionSettings(
        sslMode: profile.tls ? pg.SslMode.verifyFull : pg.SslMode.disable,
        connectTimeout: _connectTimeout,
        queryTimeout: _queryTimeout,
      ),
    );
    Future<pg.Connection> initialDatabase() async {
      try {
        return await connect(profile.user);
      } on pg.ServerException catch (e) {
        // Retry only a missing/inaccessible initial database, never bad credentials.
        if (profile.user == 'postgres' ||
            !const {'3D000', '42501'}.contains(e.code)) {
          rethrow;
        }
        return connect('postgres');
      }
    }

    final db = await (profile.database.isEmpty
        ? initialDatabase()
        : connect(profile.database));
    try {
      await db.execute('BEGIN READ ONLY');
      await db.execute("SET LOCAL statement_timeout = '20s'");
      final result = await db.execute(pg.Sql(sql), parameters: params);
      return Grid(
        [for (final column in result.schema.columns) column.columnName ?? '字段'],
        [for (final row in result) row.map(_cell).toList()],
      );
    } finally {
      // Closing the connection rolls the transaction back, including on error.
      await db.close(force: true);
    }
  }

  Future<Grid> _mysql(String sql, List<String>? params) async {
    final db = await MySQLConnection.createConnection(
      host: profile.host,
      port: profile.port,
      databaseName: profile.database.isEmpty ? null : profile.database,
      userName: profile.user,
      password: _password,
      secure: profile.tls,
      socketTimeout: _connectTimeout,
    );
    await db.connect(timeoutMs: _connectTimeout.inMilliseconds);
    try {
      await db.execute(
        'START TRANSACTION READ ONLY',
        null,
        false,
        _queryTimeout,
      );
      final result = await db.execute(sql, params, false, _queryTimeout);
      return Grid(
        [for (final column in result.cols) column.name],
        [
          for (final row in result.rows)
            List.generate(row.numOfColumns, (i) => _cell(row.colAt(i))),
        ],
      );
    } finally {
      await db.close();
    }
  }
}
