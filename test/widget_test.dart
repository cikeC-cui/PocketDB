import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdb/catalog.dart';
import 'package:pocketdb/connect.dart';
import 'package:pocketdb/database.dart';
import 'package:pocketdb/editor.dart';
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
      await tap(tester, find.byTooltip('下一行'));
      expect(find.text('第 2 行'), findsOneWidget);
      expect(find.byTooltip('复制 note'), findsOneWidget);
      await tap(tester, find.byTooltip('上一行'));
      expect(find.byTooltip('复制 note'), findsNothing);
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
      await tap(tester, find.text('最近连接'));
      await tap(tester, find.byTooltip('移除记录'));
      expect(find.text('最近连接'), findsNothing);
    },
  );

  test(
    'SQL shortcut respects the selection and leaves the cursor after it',
    () {
      final text = SqlController('SELECT 1 xx');
      addTearDown(text.dispose);
      text.selection = const TextSelection(baseOffset: 9, extentOffset: 11);
      text.insertClause('WHERE');
      expect(text.text, 'SELECT 1 WHERE ');
      expect(text.selection.baseOffset, text.text.length);
      text.insertClause('LIMIT');
      expect(text.text, 'SELECT 1 WHERE LIMIT ');
    },
  );

  testWidgets('dark appearance persists without clearing the connection form', (
    tester,
  ) async {
    await tester.pumpWidget(const PocketDB());
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, '用户名'), 'reader');
    await tap(tester, find.byTooltip('切换主题'));
    await tap(
      tester,
      find.widgetWithText(CheckedPopupMenuItem<ThemeMode>, '墨绿'),
    );
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('themeMode'), 'dark');
    expect(find.text('reader'), findsOneWidget);
    expect(
      Theme.of(tester.element(find.byType(ConnectPage))).brightness,
      Brightness.dark,
    );
  });

  testWidgets('search and object filters compose and can be cleared', (
    tester,
  ) async {
    final db = Sample(example);
    await tester.pumpWidget(
      PocketDB(
        home: CatalogPage(db: db, initial: await db.tables()),
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, find.text('视图  1'));
    expect(find.text('daily_summary'), findsOneWidget);
    expect(find.text('orders'), findsNothing);
    await tester.enterText(find.byType(TextField), 'ord');
    await tester.pumpAndSettle();
    expect(find.text('没有匹配的表或视图'), findsOneWidget);
    await tap(tester, find.text('全部  1'));
    expect(find.text('orders'), findsOneWidget);
    await tap(tester, find.byTooltip('清空搜索'));
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -180));
    await tester.pumpAndSettle();
    expect(find.text('customers'), findsOneWidget);
  });

  testWidgets('compact display with enlarged text remains scrollable', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(const PocketDB());
    await tester.pumpAndSettle();
    await tap(tester, find.text('PostgreSQL'));
    expect(find.text('5432'), findsOneWidget);
    await tap(tester, find.text('连接并查看表'));
    expect(find.text('请填写主机地址'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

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
