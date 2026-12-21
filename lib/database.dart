import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mysql_dart/exception.dart';
import 'package:mysql_dart/mysql_dart.dart';
import 'package:postgres/postgres.dart' as pg;

import 'profile.dart';
import 'queries.dart';
import 'statements.dart';
import 'table_query.dart';

typedef CommitChoice = Future<bool> Function(int affected);
typedef WriteOutcome = ({int affected, bool committed});

abstract interface class Browser {
  Profile get profile;
  Future<WriteOutcome> write(WritePlan plan, {required CommitChoice decide});
  Future<DatabaseList> databases();
  Browser atDatabase(String name);
  Future<List<TableRef>> tables();
  Future<List<FieldInfo>> describe(TableRef table);
  Future<Grid> browse(
    TableRef table,
    List<FieldInfo> fields,
    int page, {
    TableQuery options = const TableQuery(),
  });
  Future<int> countRows(
    TableRef table,
    List<FieldInfo> fields,
    TableQuery options,
  );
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
        FieldInfo(
          row[0]!,
          row[1]!,
          row[2] == 'YES',
          row[3] == 'PRI',
          generated: row[4] == 'Y',
          hasDefault: row[5] == 'Y',
        ),
    ];
  }

  @override
  Future<Grid> browse(
    TableRef table,
    List<FieldInfo> fields,
    int page, {
    TableQuery options = const TableQuery(),
  }) async {
    final plan = options.build(_sql, table, fields, page);
    final grid = await _read(
      plan.sql,
      plan.values.isEmpty ? null : plan.values,
    );
    return Grid(grid.columns, grid.rows, limit: options.size);
  }

  @override
  Future<int> countRows(
    TableRef table,
    List<FieldInfo> fields,
    TableQuery options,
  ) async {
    final plan = options.build(_sql, table, fields, 0, count: true);
    final grid = await _read(
      plan.sql,
      plan.values.isEmpty ? null : plan.values,
    );
    final count = int.tryParse(grid.rows.first.first ?? '');
    if (count == null) throw const QueryIssue('未能读取总行数');
    return count;
  }

  @override
  Future<Grid> run(String query, int page) async =>
      _read(_sql.custom(query, page));

  // Each operation owns its socket, so disconnects and cancelled routes
  // cannot leave a later query inside an old transaction.
  Future<Grid> _read(String sql, [List<String>? params]) => _guard(
    () => profile.isPostgres ? _postgres(sql, params) : _mysql(sql, params),
  );

  Future<T> _guard<T>(Future<T> Function() work) async {
    try {
      return await work();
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

  Future<pg.Connection> _openPg() async {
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

    return profile.database.isEmpty
        ? initialDatabase()
        : connect(profile.database);
  }

  Future<Grid> _postgres(String sql, List<String>? params) async {
    final db = await _openPg();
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

  Future<MySQLConnection> _openMysql() async {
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
    return db;
  }

  Future<Grid> _mysql(String sql, List<String>? params) async {
    final db = await _openMysql();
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

  @override
  Future<WriteOutcome> write(
    WritePlan plan, {
    required CommitChoice decide,
  }) => _guard(() async {
    if (profile.isPostgres) {
      final db = await _openPg();
      try {
        await db.execute('BEGIN READ WRITE');
        return await _transaction(
          plan,
          decide,
          () async {
            await db.execute("SET LOCAL statement_timeout = '20s'");
            final result = await db.execute(
              pg.Sql(plan.sql),
              parameters: plan.parameters,
            );
            return result.affectedRows;
          },
          (command) async {
            await db.execute(command);
          },
        );
      } finally {
        await db.close(force: true);
      }
    }
    final db = await _openMysql();
    Future<void> control(String command) async {
      await db.execute(command, null, false, _queryTimeout);
    }

    try {
      await control('START TRANSACTION READ WRITE');
      return await _transaction(plan, decide, () async {
        final engines = await db.execute(
          'SELECT engine FROM information_schema.tables WHERE table_schema = ? AND table_name = ?',
          [
            plan.table.schema.isEmpty ? profile.database : plan.table.schema,
            plan.table.name,
          ],
          false,
          _queryTimeout,
        );
        if (engines.rows.length != 1 ||
            engines.rows.single.colAt(0).toString().toLowerCase() != 'innodb') {
          throw const QueryIssue('为支持事务回滚，仅允许写入 InnoDB 基表');
        }
        // A native prepared statement also enforces one command for handwritten DML.
        final stmt = await db.prepare(plan.sql).timeout(_queryTimeout);
        final result = await stmt
            .execute(plan.parameters)
            .timeout(_queryTimeout);
        return result.affectedRows.toInt();
      }, control);
    } finally {
      await db.close().timeout(_connectTimeout);
    }
  });

  Future<WriteOutcome> _transaction(
    WritePlan plan,
    CommitChoice decide,
    Future<int> Function() execute,
    Future<void> Function(String) control,
  ) async {
    bool committing = false;
    try {
      final count = await execute();
      if (plan.singleRow && count != 1) {
        throw QueryIssue('影响 $count 行，预期为 1 行。请刷新数据后重试。');
      }
      final commit = await decide(
        count,
      ).timeout(const Duration(seconds: 55), onTimeout: () => false);
      committing = commit;
      await control(commit ? 'COMMIT' : 'ROLLBACK');
      return (affected: count, committed: commit);
    } catch (_) {
      if (committing) throw const QueryIssue('提交结果未确认，请先刷新核对数据，不要重复提交');
      try {
        await control('ROLLBACK');
      } catch (_) {
        throw const QueryIssue('连接异常，未能确认回滚，请重新查询核对');
      }
      rethrow;
    }
  }
}
