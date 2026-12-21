import 'queries.dart';

const pageSizes = [20, 50, 100, 500];

enum Operator {
  equal('等于', '='),
  notEqual('不等于', '<>'),
  contains('包含', 'LIKE'),
  prefix('开头是', 'LIKE'),
  greater('大于', '>'),
  atLeast('大于等于', '>='),
  less('小于', '<'),
  atMost('小于等于', '<='),
  range('范围内', 'BETWEEN'),
  anyOf('属于列表', 'IN'),
  isNull('为 NULL', 'IS NULL'),
  notNull('非 NULL', 'IS NOT NULL'),
  dates('日期区间', '');

  const Operator(this.label, this.sql);
  final String label;
  final String sql;
  bool get unary => this == isNull || this == notNull;
}

class FilterRule {
  const FilterRule(this.field, this.op, [this.value = '', this.end = '']);
  final String field;
  final Operator op;
  final String value, end;

  List<String> get items => value
      .split(RegExp('[,，\\n]'))
      .map((v) => v.trim())
      .where((v) => v.isNotEmpty)
      .toList();
  String get description => [
    field,
    op.label,
    if (!op.unary) value.isEmpty ? '空字符串' : value,
    if (op == Operator.range || op == Operator.dates) '至 $end',
  ].join(' ');

  void validate() {
    if (op == Operator.anyOf && (items.isEmpty || items.length > 100)) {
      throw const QueryIssue('列表请填写 1 到 100 个值');
    }
    if (op == Operator.range && (value.isEmpty || end.isEmpty)) {
      throw const QueryIssue('请填写范围的起点和终点');
    }
    if (op == Operator.dates) {
      final first = DateTime.tryParse(value);
      final last = DateTime.tryParse(end);
      if (first == null ||
          last == null ||
          first.isAfter(last) ||
          dateText(first) != value ||
          dateText(last) != end) {
        throw const QueryIssue('请选择有效的起止日期');
      }
    }
    if (!op.unary &&
        op != Operator.equal &&
        op != Operator.notEqual &&
        value.isEmpty) {
      throw const QueryIssue('请填写筛选值');
    }
  }
}

String dateText(DateTime d) => d.toIso8601String().split('T').first;

typedef BoundQuery = ({String sql, List<String> values});

class TableQuery {
  const TableQuery({
    this.rules = const [],
    this.matchAny = false,
    this.sort,
    this.descending = false,
    this.size = pageSize,
  });
  final List<FilterRule> rules;
  final bool matchAny;
  final String? sort;
  final bool descending;
  final int size;

  TableQuery withSize(int value) => TableQuery(
    rules: rules,
    matchAny: matchAny,
    sort: sort,
    descending: descending,
    size: value,
  );
  TableQuery filtered(List<FilterRule> filters, bool any) => TableQuery(
    rules: List.unmodifiable(filters),
    matchAny: any,
    sort: sort,
    descending: descending,
    size: size,
  );
  TableQuery toggle(String name) => TableQuery(
    rules: rules,
    matchAny: matchAny,
    sort: sort == name && descending ? null : name,
    descending: sort == name && !descending,
    size: size,
  );

  BoundQuery build(
    SqlBuilder dialect,
    TableRef table,
    List<FieldInfo> fields,
    int page, {
    bool count = false,
  }) {
    if (!pageSizes.contains(size) || page < 0 || page > 2147483646) {
      throw const QueryIssue('分页参数无效');
    }
    final values = <String>[];
    String bind(String value) {
      values.add(value);
      return dialect.pg ? '\$${values.length}' : '?';
    }

    String column(String name) {
      if (!fields.any((f) => f.name == name && !f.binary)) {
        throw QueryIssue('不支持的筛选或排序字段：$name');
      }
      return dialect.quote(name);
    }

    String filter(FilterRule r) {
      r.validate();
      final field = column(r.field);
      final op = r.op;
      if (op.unary) return '$field ${op.sql}';
      if (op == Operator.anyOf) {
        return '$field IN (${r.items.map(bind).join(', ')})';
      }
      if (op == Operator.range) {
        return '$field BETWEEN ${bind(r.value)} AND ${bind(r.end)}';
      }
      if (op == Operator.dates) {
        final last = DateTime.parse(r.end);
        final until = dateText(DateTime(last.year, last.month, last.day + 1));
        return '($field >= ${bind(r.value)} AND $field < ${bind(until)})';
      }
      if (op == Operator.contains || op == Operator.prefix) {
        final escaped = r.value
            .replaceAll('!', '!!')
            .replaceAll('%', '!%')
            .replaceAll('_', '!_');
        final pattern = op == Operator.prefix ? '$escaped%' : '%$escaped%';
        final expr = dialect.pg ? 'CAST($field AS text)' : field;
        return "$expr LIKE ${bind(pattern)} ESCAPE '!'";
      }
      return '$field ${op.sql} ${bind(r.value)}';
    }

    final target =
        '${dialect.quote(table.schema)}.${dialect.quote(table.name)}';
    final where = rules.map(filter).join(matchAny ? ' OR ' : ' AND ');
    final cols = count ? 'COUNT(*)' : '*';
    final lines = [
      'SELECT $cols FROM $target',
      if (where.isNotEmpty) 'WHERE $where',
    ];
    if (!count) {
      final keys = [
        if (sort != null) '${column(sort!)} ${descending ? 'DESC' : 'ASC'}',
        for (final f in fields)
          if (f.primary && f.name != sort) dialect.quote(f.name),
      ];
      if (keys.isNotEmpty) lines.add('ORDER BY ${keys.join(', ')}');
      lines.add('LIMIT ${size + 1} OFFSET ${page * size}');
    }
    return (sql: lines.join('\n'), values: values);
  }
}
