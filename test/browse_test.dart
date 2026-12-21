import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdb/catalog.dart';
import 'package:pocketdb/completion.dart';
import 'package:pocketdb/file_export.dart';
import 'package:pocketdb/main.dart';
import 'package:pocketdb/profile.dart';
import 'package:pocketdb/queries.dart';
import 'package:pocketdb/table_controls.dart';
import 'package:pocketdb/table_query.dart';

import 'widget_test.dart' show Sample, example, tap;

const table = TableRef('public', 'orders');
const fields = [
  FieldInfo('id', 'int', false, true),
  FieldInfo('city', 'varchar(80)', true, false),
  FieldInfo('note', 'text', true, false),
];

class ExplorerSample extends Sample {
  ExplorerSample() : super(example);
  int descriptions = 0;
  int page = 0;
  TableQuery last = const TableQuery();
  @override
  Future<List<FieldInfo>> describe(TableRef t) async {
    descriptions++;
    return fields;
  }

  @override
  Future<Grid> browse(
    TableRef table,
    List<FieldInfo> columns,
    int page, {
    TableQuery options = const TableQuery(),
  }) async {
    last = options;
    this.page = page;
    return Grid(
      ['id', 'city', 'note'],
      List.generate(options.size + 1, (i) => ['${i + 1}', '上海', '备忘']),
      limit: options.size,
    );
  }
}

void main() {
  final pg = SqlBuilder(Engine.postgres);
  final mysql = SqlBuilder(Engine.mysql);
  test(
    'filters bind all values, escape LIKE and keep stable sort across pages',
    () {
      const query = TableQuery(
        size: 20,
        rules: [
          FilterRule('city', Operator.contains, "杭州' %_!"),
          FilterRule('note', Operator.isNull),
          FilterRule('id', Operator.range, '8', '11'),
        ],
        sort: 'city',
        descending: true,
      );
      final plan = query.build(pg, table, fields, 2);
      expect(plan.sql, contains(r'BETWEEN $2 AND $3'));
      expect(plan.sql, contains('ORDER BY "city" DESC, "id"'));
      expect(plan.sql, endsWith('LIMIT 21 OFFSET 40'));
      expect(plan.sql, isNot(contains('杭州')));
      expect(plan.values, ["%杭州' !%!_!!%", '8', '11']);
      final count = query.build(mysql, table, fields, 0, count: true);
      expect(count.values, plan.values);
      expect(count.sql, startsWith('SELECT COUNT(*) FROM `public`.`orders`'));
      expect(count.sql, isNot(contains('ORDER BY')));
      expect(count.sql, isNot(contains('LIMIT')));
      expect(count.sql, contains('AND `note` IS NULL'));
    },
  );

  test('date ranges include the entire end date and allow mixed OR lists', () {
    const query = TableQuery(
      rules: [
        FilterRule('city', Operator.dates, '2024-02-27', '2024-02-29'),
        FilterRule('id', Operator.anyOf, '1,2， 3'),
      ],
      matchAny: true,
    );
    final plan = query.build(mysql, table, fields, 0);
    expect(
      plan.sql,
      contains('(`city` >= ? AND `city` < ?) OR `id` IN (?, ?, ?)'),
    );
    expect(plan.values, ['2024-02-27', '2024-03-01', '1', '2', '3']);
  });

  test('invalid columns, dates, limits and pages never reach SQL', () {
    for (final q in const [
      TableQuery(sort: 'invalid'),
      TableQuery(size: 1),
      TableQuery(rules: [FilterRule('no name', Operator.notNull)]),
      TableQuery(
        rules: [FilterRule('id', Operator.dates, '2024-02-30', '2024-03-02')],
      ),
      TableQuery(rules: [FilterRule('id', Operator.anyOf, '')]),
    ]) {
      expect(() => q.build(pg, table, fields, 0), throwsA(isA<QueryIssue>()));
    }
    expect(
      () => const TableQuery().build(mysql, table, fields, -1),
      throwsA(isA<QueryIssue>()),
    );
  });

  test(
    'CSV quotes Unicode, embedded delimiters and spreadsheet formulas',
    () async {
      const grid = Grid(
        ['a', 'b', 'c'],
        [
          ['测试,"1"\n2', '=2+2', '-4'],
        ],
      );
      final data = await exportData(
        format: ExportFormat.csv,
        visible: grid,
        indices: [1, 0, 2],
      ).join();
      expect(
        data,
        "\ufeff\"b\",\"a\",\"c\"\r\n\"'=2+2\",\"测试,\"\"1\"\"\n2\",\"-4\"\r\n",
      );
    },
  );
  test(
    'full JSON export excludes lookahead and hidden fields, preserving NULL and duplicate names',
    () async {
      const first = Grid(
        ['a', 'secret', 'a'],
        [
          ['1', 'hidden', null],
          ['2', 'hidden', 'b'],
        ],
        limit: 1,
      );
      const second = Grid(
        ['a', 'secret', 'a'],
        [
          ['2', 'hidden', 'b'],
        ],
        limit: 1,
      );
      final data = await exportData(
        format: ExportFormat.json,
        visible: first,
        indices: [0, 2],
        fetch: (i) async => [first, second][i],
      ).join();
      expect(jsonDecode(data), [
        {'a': '1', 'a_2': null},
        {'a': '2', 'a_2': 'b'},
      ]);
      expect(
        const ColumnLayout(
          hidden: {'id'},
          pinned: 'note',
        ).indices(['id', 'city', 'note']),
        [2, 1],
      );
    },
  );
  test(
    'SQL suggestions quote schema, resolve aliases, replace the current word and cache fields',
    () async {
      final db = ExplorerSample();
      final engine = SqlCompletion(db, await db.tables());
      const from = 'SELECT * FROM ord';
      final list = await engine.suggest(from, from.length);
      expect(list.single.replacement, '"public"."orders"');
      const source = 'SELECT t.ci FROM public.orders AS t';
      final cursor = source.indexOf(' FROM');
      final options = await engine.suggest(source, cursor);
      final edited = options.single.apply(const TextEditingValue(text: source));
      expect(edited.text, 'SELECT t."city" FROM public.orders AS t');
      expect((await engine.suggest('SELECT t. FROM orders t', 9)).length, 3);
      expect(db.descriptions, 1);
      expect(await engine.suggest("SELECT 'ord", 11), isEmpty);
      expect(await engine.suggest('SELECT t. FROM orders t', -1), isEmpty);
    },
  );

  Future<ExplorerSample> visit(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = ExplorerSample();
    await tester.pumpWidget(
      PocketDB(
        home: CatalogPage(db: db, initial: await db.tables()),
      ),
    );
    await tester.pumpAndSettle();
    return db;
  }

  testWidgets('sort, filter, count, jump, manage columns and export', (
    tester,
  ) async {
    final db = await visit(tester);
    await tap(tester, find.text('orders'));
    await tap(tester, find.text('city'));
    expect(db.last.sort, 'city');
    await tap(tester, find.text('city'));
    expect(db.last.descending, isTrue);
    await tap(tester, find.text('筛选'));
    await tester.enterText(find.widgetWithText(TextField, '筛选值'), '2');
    await tap(tester, find.text('应用筛选'));
    expect(db.last.rules.single.value, '2');
    expect(db.last.descending, isTrue);
    await tap(tester, find.byTooltip('分页与统计'));
    await tap(tester, find.text('20 行'));
    await tap(tester, find.text('统计总数'));
    expect(find.text('共 52 行 · 3 页'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, '跳转到第几页'), '2');
    await tap(tester, find.text('跳转'));
    expect(db.page, 1);
    expect(db.last.size, 20);
    expect(find.text('21–40 行'), findsOneWidget);
    await tap(tester, find.byTooltip('管理列'));
    await tap(tester, find.byType(Checkbox).first);
    await tap(tester, find.byTooltip('固定 city'));
    await tap(tester, find.text('应用列设置'));
    expect(find.text('id'), findsNothing);
    await tap(tester, find.byTooltip('导出数据'));
    expect(find.text('仅导出 2 个可见列'), findsOneWidget);
    await tap(tester, find.text('JSON'));
    await tap(tester, find.text('全部结果'));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'typing an alias offers fields without sending editor text to the database',
    (tester) async {
      await visit(tester);
      await tap(tester, find.text('编辑 SQL'));
      final input = find.byType(TextField);
      await tester.enterText(input, 'SELECT t. FROM orders t');
      final c = tester.widget<TextField>(input).controller!;
      c.selection = const TextSelection.collapsed(offset: 9);
      await tester.pump(const Duration(milliseconds: 240));
      await tester.pumpAndSettle();
      await tap(tester, find.text('city'));
      expect(c.text, 'SELECT t."city" FROM orders t');
    },
  );

  test(
    'cancel export between pages and reject changes to the result columns',
    () async {
      const page = Grid(
        ['id'],
        [
          ['12'],
          ['15'],
        ],
        limit: 1,
      );
      var calls = 0;
      var cancel = false;
      await exportData(
        format: ExportFormat.csv,
        visible: page,
        indices: [0],
        fetch: (i) async {
          calls++;
          return page;
        },
        progress: (_) => cancel = true,
        cancelled: () => cancel,
      ).drain<void>();
      expect(calls, 1);
      await expectLater(
        exportData(
          format: ExportFormat.json,
          visible: page,
          indices: [0],
          fetch: (_) async => const Grid(['other'], []),
        ).join(),
        throwsA(isA<QueryIssue>()),
      );
    },
  );
  test('JOIN aliases, quoted schemas and literal contents', () async {
    final db = ExplorerSample();
    final engine = SqlCompletion(db, await db.tables());
    const sql =
        'SELECT c.ci FROM "public"."orders" JOIN customers c ON c.id=orders.id';
    expect(
      (await engine.suggest(sql, sql.indexOf(' FROM'))).single.name,
      'city',
    );
    expect(
      (await engine.suggest('SELECT * FROM public.or', 23)).single.replacement,
      '"orders"',
    );
    expect(await engine.suggest("SELECT 'o. FROM orders o", 10), isEmpty);
  });
  testWidgets('hidden keys stay available for safe row editing', (
    tester,
  ) async {
    final db = await visit(tester);
    await tap(tester, find.text('orders'));
    await tap(tester, find.byTooltip('管理列'));
    await tap(tester, find.byType(Checkbox).first);
    await tap(tester, find.text('应用列设置'));
    await tap(tester, find.byTooltip('切换读写模式'));
    await tap(tester, find.widgetWithText(CheckedPopupMenuItem<bool>, '可写'));
    await tap(tester, find.text('上海').first);
    await tap(tester, find.text('编辑'));
    await tester.enterText(find.byKey(const ValueKey('field-city')), '苏州');
    await tester.pumpAndSettle();
    await tap(tester, find.text('保存修改'));
    expect(db.writes.single.parameters, ['苏州', '1']);
  });
}
