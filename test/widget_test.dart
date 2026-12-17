import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdb/catalog.dart';
import 'package:pocketdb/connect.dart';
import 'package:pocketdb/database.dart';
import 'package:pocketdb/main.dart';
import 'package:pocketdb/profile.dart';
import 'package:pocketdb/queries.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Sample implements Browser {
  @override
  final Profile profile;
  Sample(this.profile);

  @override
  Future<List<TableRef>> tables() async => const [
    TableRef('public', 'orders'),
    TableRef('public', 'customers'),
    TableRef('public', 'daily_summary', view: true),
  ];

  @override
  Future<List<FieldInfo>> describe(TableRef table) async => const [
    FieldInfo('id', 'int', false, true),
    FieldInfo('city', 'varchar(80)', true, false),
    FieldInfo('note', 'text', true, false),
  ];

  @override
  Future<Grid> browse(TableRef table, List<FieldInfo> fields, int page) async =>
      Grid(
        const ['id', 'city', 'note'],
        List.generate(
          page == 0 ? 51 : 2,
          (i) => [
            '${page * 50 + i + 1}',
            ['上海', '杭州', '青岛', '苏州'][i % 4],
            i.isEven ? null : '已发货',
          ],
        ),
      );

  @override
  Future<Grid> run(String query, int page) async => const Grid(
    ['answer'],
    [
      ['42'],
    ],
  );
}

const example = Profile(
  engine: Engine.postgres,
  host: 'db.example.org',
  port: 5432,
  database: 'shop',
  user: 'reader',
  tls: true,
);

Future<void> tap(WidgetTester tester, Finder finder) async {
  if (finder.hitTestable().evaluate().isEmpty) {
    await tester.ensureVisible(finder);
  }
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('requires a host, switches port and validates range', (
    tester,
  ) async {
    await tester.pumpWidget(const PocketDB());
    await tester.pumpAndSettle();
    await tap(tester, find.text('连接并查看表'));
    expect(find.text('请填写数据库名'), findsOneWidget);
    await tap(tester, find.text('MySQL'));
    await tap(tester, find.text('PostgreSQL').last);
    expect(find.text('5432'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, '端口'), '65536');
    await tap(tester, find.text('连接并查看表'));
    expect(find.text('1–65535'), findsOneWidget);
  });

  testWidgets(
    'connect, filter, inspect row, paginate, see fields and run SQL',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        PocketDB(home: ConnectPage(open: (p, _) => Sample(p))),
      );
      await tester.pumpAndSettle();
      for (final entry in {
        '主机地址': example.host,
        '用户名': example.user,
        '数据库名': example.database,
      }.entries) {
        await tester.enterText(
          find.widgetWithText(TextFormField, entry.key),
          entry.value,
        );
      }
      await tap(tester, find.text('记住连接信息，不保存密码'));
      await tap(tester, find.text('连接并查看表'));
      expect(find.text('customers'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'ORD');
      await tester.pumpAndSettle();
      expect(find.text('customers'), findsNothing);
      await tap(tester, find.text('orders'));
      expect(find.text('1–50 行'), findsOneWidget);
      await tap(tester, find.text('上海').first);
      expect(find.text('第 1 行'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tap(tester, find.byTooltip('下一页'));
      expect(find.text('51–52 行'), findsOneWidget);
      await tap(tester, find.text('字段'));
      expect(find.textContaining('主键'), findsOneWidget);
      await tap(tester, find.text('编辑 SQL'));
      expect(find.textContaining('SELECT * FROM'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'UPDATE t SET x = 1');
      await tap(tester, find.text('运行查询'));
      expect(find.text('只支持一条 SELECT 查询'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'SELECT 42 AS answer');
      await tap(tester, find.text('运行查询'));
      expect(find.text('42'), findsOneWidget);
      for (var i = 0; i < 3; i++) {
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
      await tap(tester, find.byTooltip('断开连接'));
      expect(find.text('最近连接'), findsOneWidget);
      await tap(tester, find.byTooltip('移除记录'));
      expect(find.text('最近连接'), findsNothing);
    },
  );

  testWidgets('landscape with larger text and dark mode', (tester) async {
    tester.view.physicalSize = const Size(740, 360);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final db = Sample(example);
    await tester.pumpWidget(
      PocketDB(
        home: CatalogPage(db: db, initial: await db.tables()),
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, find.text('orders'));
    expect(tester.takeException(), isNull);
  });
}
