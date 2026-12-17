import 'profile.dart';

const pageSize = 50;

class DatabaseList {
  const DatabaseList(this.names, this.current);
  final List<String> names;
  final String? current;
}

class TableRef {
  const TableRef(this.schema, this.name, {this.view = false});
  final String schema;
  final String name;
  final bool view;
}

class FieldInfo {
  const FieldInfo(this.name, this.type, this.nullable, this.primary);
  final String name;
  final String type;
  final bool nullable;
  final bool primary;
}

class Grid {
  const Grid(this.columns, this.rows);
  final List<String> columns;
  final List<List<String?>> rows;
  bool get hasMore => rows.length > pageSize;
  int get count => hasMore ? pageSize : rows.length;
}

class QueryIssue implements Exception {
  const QueryIssue(this.message);
  final String message;
  @override
  String toString() => message;
}

class SqlBuilder {
  SqlBuilder(Engine engine) : pg = engine == Engine.postgres;
  final bool pg;

  String quote(String name) {
    final mark = pg ? '"' : '`';
    return mark + name.replaceAll(mark, mark + mark) + mark;
  }

  String get catalog =>
      '''
SELECT table_schema, table_name, table_type
FROM information_schema.tables
WHERE ${pg ? "table_schema NOT IN ('information_schema', 'pg_catalog') AND table_schema NOT LIKE 'pg_toast%'" : 'table_schema = DATABASE()'}
ORDER BY table_schema, table_name''';

  String get fields => pg
      ? r'''
SELECT a.attname, pg_catalog.format_type(a.atttypid, a.atttypmod),
       CASE WHEN a.attnotnull THEN 'NO' ELSE 'YES' END,
       CASE WHEN EXISTS (
         SELECT 1 FROM pg_catalog.pg_constraint k
         WHERE k.conrelid = c.oid AND k.contype = 'p' AND a.attnum = ANY(k.conkey)
       ) THEN 'PRI' ELSE '' END
FROM pg_catalog.pg_attribute a
JOIN pg_catalog.pg_class c ON a.attrelid = c.oid
JOIN pg_catalog.pg_namespace s ON s.oid = c.relnamespace
WHERE s.nspname = $1 AND c.relname = $2 AND a.attnum > 0 AND NOT a.attisdropped
ORDER BY a.attnum'''
      : '''
SELECT column_name, column_type, is_nullable, column_key
FROM information_schema.columns
WHERE table_schema = ? AND table_name = ?
ORDER BY ordinal_position''';

  String select(TableRef table, List<FieldInfo> fields) {
    final keys = fields.where((f) => f.primary).map((f) => quote(f.name));
    final order = keys.isEmpty ? '' : '\nORDER BY ${keys.join(', ')}';
    return 'SELECT * FROM ${quote(table.schema)}.${quote(table.name)}$order';
  }

  String _limit(int page) {
    if (page < 0) throw const QueryIssue('页码无效');
    return 'LIMIT ${pageSize + 1} OFFSET ${page * pageSize}';
  }

  String browse(TableRef table, List<FieldInfo> fields, int page) =>
      '${select(table, fields)}\n${_limit(page)}';

  // Keep this grammar deliberately narrow. The database role is the
  // permission boundary, even when a SELECT calls a stored function.
  String custom(String input, int page) {
    var sql = input.trim();
    if (sql.endsWith(';')) sql = sql.substring(0, sql.length - 1).trimRight();
    if (!RegExp(r'^select\b', caseSensitive: false).hasMatch(sql)) {
      throw const QueryIssue('只支持一条 SELECT 查询');
    }
    if (sql.contains(RegExp(r';|--|/\*|#|\\|\x00'))) {
      throw const QueryIssue('请去掉多余的分号、注释、井号或反斜杠');
    }
    final tokens = sql.replaceAll(
      RegExp(r"""'(?:''|[^'])*'|"(?:""|[^"])*"|`(?:``|[^`])*`"""),
      "''",
    );
    if (RegExp(
      r'\b(into|outfile|dumpfile|insert|delete|update|alter|drop|truncate|create|call|grant|revoke|load_file|for\s+share|lock)\b',
      caseSensitive: false,
    ).hasMatch(tokens)) {
      throw const QueryIssue('不允许写入、导出文件或锁定记录');
    }
    return 'SELECT * FROM (\n$sql\n) AS pocket_result\n${_limit(page)}';
  }
}
