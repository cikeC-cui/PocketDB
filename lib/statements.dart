import 'queries.dart';

class _Token {
  const _Token(this.value, this.start, this.end, this.depth);
  final String value;
  final int start, end, depth;
  String get upper => value.toUpperCase();
}

// Keep literal contents opaque when finding separators, targets and WHERE.
final _part = RegExp(
  r"""'(?:''|[^'])*'|"(?:""|[^"])*"|`(?:``|[^`])*`|[a-zA-Z0-9_\u0080-\uffff]+|\s+|.""",
  dotAll: true,
);
List<_Token> _tokens(String sql) {
  if (sql.contains(RegExp(r'\\|\x00|\$[a-zA-Z_0-9]*\$'))) {
    throw const QueryIssue('暂不支持反斜杠、空字符或美元引号，请使用普通 SQL 引号');
  }
  final tokens = <_Token>[];
  var depth = 0;
  for (final match in _part.allMatches(sql)) {
    final part = match[0]!;
    if (part.trim().isEmpty) continue;
    if (part == "'" || part == '"' || part == '`') {
      throw const QueryIssue('引号没有闭合');
    }
    if (part == '#' ||
        sql.startsWith('--', match.start) ||
        sql.startsWith('/*', match.start)) {
      throw const QueryIssue('请移除 SQL 注释后再执行');
    }
    if (part == ')') depth--;
    if (depth < 0 || part == ';' && depth != 0) {
      throw const QueryIssue('请检查括号和分号');
    }
    tokens.add(_Token(part, match.start, match.end, depth));
    if (part == '(') depth++;
  }
  if (depth != 0) throw const QueryIssue('括号没有闭合');
  return tokens;
}

String currentStatement(String text, int start, int end) {
  if (start >= 0 && end > start) {
    final fragment = text.substring(start, end).trim();
    final selected = _tokens(fragment);
    if (selected.any((t) => t.value == ';' && t != selected.last)) {
      throw const QueryIssue('一次只能执行一条选中的语句');
    }
    return fragment;
  }
  final tokens = _tokens(text);
  final marks = tokens.where((t) => t.value == ';');
  if (start < 0 && marks.any((t) => t != tokens.last)) {
    throw const QueryIssue('请将光标放在要执行的语句内');
  }
  var from = 0;
  for (final mark in marks) {
    if (start <= mark.start) return text.substring(from, mark.start).trim();
    from = mark.end;
  }
  final tail = text.substring(from).trim();
  if (tail.isEmpty && marks.isNotEmpty) {
    final last = marks.last;
    return text
        .substring(
          marks.length == 1 ? 0 : marks.elementAt(marks.length - 2).end,
          last.start,
        )
        .trim();
  }
  return tail;
}

String formatSql(String sql) {
  final parts = _tokens(sql);
  const breaks = {
    'FROM',
    'WHERE',
    'ORDER',
    'GROUP',
    'LIMIT',
    'OFFSET',
    'HAVING',
    'VALUES',
    'SET',
    'AND',
    'OR',
    'RETURNING',
  };
  const words = {
    ...breaks,
    'SELECT',
    'INSERT',
    'DELETE',
    'INTO',
    'UPDATE',
    'AS',
    'BY',
    'ASC',
    'DESC',
    'NULL',
    'IS',
    'NOT',
    'IN',
    'LIKE',
    'ON',
    'JOIN',
  };
  final output = StringBuffer();
  var end = 0;
  for (final token in parts) {
    final gap = sql.substring(end, token.start);
    if (end > 0) {
      if (token.depth == 0 &&
          (breaks.contains(token.upper) || sql[end - 1] == ';')) {
        output.write('\n');
      } else if (gap.isNotEmpty) {
        output.write(' ');
      }
    }
    output.write(words.contains(token.upper) ? token.upper : token.value);
    end = token.end;
  }
  return output.toString();
}

enum Operation { insert, update, delete }

class WritePlan {
  const WritePlan._(
    this.op,
    this.table,
    this.sql,
    this.parameters, {
    this.condition = '',
    this.singleRow = false,
  });
  final Operation op;
  final TableRef table;
  final String sql, condition;
  final List<String?> parameters;
  final bool singleRow;

  factory WritePlan.statement(String input, {required bool pg}) {
    var sql = input.trim();
    if (sql.endsWith(';')) sql = sql.substring(0, sql.length - 1).trimRight();
    final all = _tokens(sql);
    final top = all.where((t) => t.depth == 0).toList();
    const invalid = QueryIssue('只支持单表 INSERT INTO、UPDATE 或 DELETE FROM 语句');
    if (top.length < 3 || all.any((t) => t.value == ';')) throw invalid;
    final op = switch (top[0].upper) {
      'INSERT' => Operation.insert,
      'UPDATE' => Operation.update,
      'DELETE' => Operation.delete,
      _ => throw invalid,
    };
    var i = 1;
    if (op == Operation.insert && top[i++].upper != 'INTO') throw invalid;
    if (op == Operation.delete && top[i++].upper != 'FROM') throw invalid;
    String identifier() {
      if (i >= top.length) throw invalid;
      final name = top[i++].value;
      final mark = pg ? '"' : '`';
      if (name.length > 2 && name.startsWith(mark) && name.endsWith(mark)) {
        return name.substring(1, name.length - 1).replaceAll(mark + mark, mark);
      }
      if (!RegExp(
        r'^[a-zA-Z_\u0080-\uffff][a-zA-Z_0-9\u0080-\uffff]*$',
      ).hasMatch(name)) {
        throw invalid;
      }
      return pg ? name.toLowerCase() : name;
    }

    var table = identifier();
    var schema = '';
    if (i < top.length && top[i].value == '.') {
      schema = table;
      i++;
      table = identifier();
    }
    if (i >= top.length) throw invalid;
    if (op == Operation.update && top[i].upper != 'SET') throw invalid;
    if (op == Operation.insert &&
        !{'(', 'VALUES', 'DEFAULT', 'SET', 'SELECT'}.contains(top[i].upper)) {
      throw invalid;
    }
    if (op == Operation.delete && top[i].upper != 'WHERE') {
      throw const QueryIssue('删除需要明确的 WHERE 条件');
    }
    if (top
        .skip(i)
        .any(
          (t) => const {
            'RETURNING',
            'USING',
            'JOIN',
            'UNION',
            'OUTFILE',
            'DUMPFILE',
          }.contains(t.upper),
        )) {
      throw invalid;
    }
    final where = top.skip(i).where((t) => t.upper == 'WHERE').firstOrNull;
    if (op != Operation.insert && (where == null || where == top.last)) {
      throw const QueryIssue('修改和删除必须包含 WHERE 条件');
    }
    return WritePlan._(
      op,
      TableRef(schema, table),
      sql,
      const [],
      condition: where == null ? '' : sql.substring(where.end).trim(),
    );
  }

  factory WritePlan.form(
    SqlBuilder dialect,
    TableRef table,
    List<FieldInfo> fields,
    Operation op,
    Map<String, String?> values, {
    Map<String, String?>? original,
  }) {
    if (table.view) throw const QueryIssue('视图仅供浏览');
    final params = <String?>[];
    String bind(String? v) {
      params.add(v);
      return dialect.pg ? '\$${params.length}' : '?';
    }

    final quote = dialect.quote;
    final target = '${quote(table.schema)}.${quote(table.name)}';
    final keys = fields.where((f) => f.primary);
    final inputs = fields.where((f) => values.containsKey(f.name)).toList();
    if (values.length != inputs.length) throw const QueryIssue('字段不存在，请刷新后重试');
    for (final field in inputs) {
      if (field.generated ||
          field.binary ||
          (op != Operation.insert && field.primary)) {
        throw QueryIssue('字段 ${field.name} 不可修改');
      }
      if (!field.nullable && values[field.name] == null) {
        throw QueryIssue('${field.name} 不可为 NULL');
      }
    }
    String sql;
    if (op == Operation.insert) {
      for (final field in fields) {
        if (!field.nullable &&
            !field.generated &&
            !field.hasDefault &&
            !values.containsKey(field.name)) {
          throw QueryIssue('请填写 ${field.name}');
        }
      }
      final names = inputs.map((f) => quote(f.name)).join(', ');
      final placeholders = inputs.map((f) => bind(values[f.name])).join(', ');
      sql = inputs.isEmpty && dialect.pg
          ? 'INSERT INTO $target DEFAULT VALUES'
          : 'INSERT INTO $target ($names) VALUES ($placeholders)';
    } else {
      if (keys.isEmpty ||
          original == null ||
          keys.any((f) => f.binary || original[f.name] == null)) {
        throw const QueryIssue('缺少完整可用的主键，无法定位单条记录');
      }
      if (op == Operation.update) {
        if (inputs.isEmpty) throw const QueryIssue('没有修改任何字段');
        final sets = inputs
            .map((f) => '${quote(f.name)} = ${bind(values[f.name])}')
            .join(', ');
        sql = 'UPDATE $target SET $sets';
      } else {
        sql = 'DELETE FROM $target';
      }
      final where = keys
          .map((f) => '${quote(f.name)} = ${bind(original[f.name])}')
          .join(' AND ');
      sql += ' WHERE $where';
    }
    return WritePlan._(
      op,
      table,
      sql,
      List.unmodifiable(params),
      singleRow: true,
    );
  }
}
