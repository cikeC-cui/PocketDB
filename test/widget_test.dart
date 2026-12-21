import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:pocketdb/catalog.dart';
import 'package:pocketdb/connections.dart';
import 'package:pocketdb/database.dart';
import 'package:pocketdb/editor.dart';
import 'package:pocketdb/history.dart';
import 'package:pocketdb/main.dart';
import 'package:pocketdb/profile.dart';
import 'package:pocketdb/queries.dart';
import 'package:pocketdb/statements.dart';
import 'package:pocketdb/table_query.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Sample implements Browser {
  @override
  final Profile profile;
  Sample(this.profile);

  final writes = <WritePlan>[];
  final commits = <bool>[];

  @override
  Future<WriteOutcome> write(
    WritePlan plan, {
    required CommitChoice decide,
  }) async {
    writes.add(plan);
    final accepted = await decide(1);
    commits.add(accepted);
    return (affected: 1, committed: accepted);
  }

  @override
  Sample atDatabase(String name) => Sample(profile.atDatabase(name));

  @override
  Future<DatabaseList> databases() async => DatabaseList(const [
    'shop',
    'warehouse',
    'analytics',
  ], profile.database.isEmpty ? null : profile.database);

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
  Future<int> countRows(
    TableRef table,
    List<FieldInfo> fields,
    TableQuery options,
  ) async => 52;
  @override
  Future<Grid> browse(
    TableRef table,
    List<FieldInfo> fields,
    int page, {
    TableQuery options = const TableQuery(),
  }) async => Grid(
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
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  Future<void> newProfile(WidgetTester tester) async {
    await tester.pumpAndSettle();
    await tap(tester, find.text('新建连接'));
  }

  Future<void> typeChinese(WidgetTester tester, Finder field) async {
    await tester.ensureVisible(field);
    await tester.showKeyboard(field);
    await tester.pump();
    // Android IMEs may disable Chinese when the client requests no suggestions.
    expect(tester.testTextInput.setClientArgs!['enableSuggestions'], isTrue);
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'dingdan',
        selection: TextSelection.collapsed(offset: 7),
        composing: TextRange(start: 0, end: 7),
      ),
    );
    await tester.pump();
    final input = tester.widget<EditableText>(
      find.descendant(of: field, matching: find.byType(EditableText)),
    );
    expect(input.controller.value.composing, const TextRange(start: 0, end: 7));
    tester.testTextInput.enterText('订单');
    await tester.pump();
    expect(input.controller.text, '订单');
    expect(input.controller.value.composing, TextRange.empty);
  }

  testWidgets(
    'Chinese IME works for new and edited aliases but stays private for passwords',
    (tester) async {
      await tester.pumpWidget(
        PocketDB(home: ConnectionsPage(open: (p, _) => Sample(p))),
      );
      await newProfile(tester);
      final alias = find.widgetWithText(TextFormField, '连接名称');
      await typeChinese(tester, alias);
      await tester.showKeyboard(find.widgetWithText(TextFormField, '密码'));
      await tester.pump();
      final args = tester.testTextInput.setClientArgs!;
      expect(args['enableSuggestions'], isFalse);
      expect(args['obscureText'], isTrue);
      expect(args['enableIMEPersonalizedLearning'], isFalse);
      for (final e in {
        '主机地址': example.host,
        '用户名': example.user,
        '数据库名': 'orders',
      }.entries) {
        await tester.enterText(
          find.widgetWithText(TextFormField, e.key),
          e.value,
        );
      }
      await tap(tester, find.text('保存并连接'));
      await tap(tester, find.byTooltip('返回我的连接'));
      expect((await ConnectionHistory().load()).single.alias, '订单');
      await tap(tester, find.byTooltip('管理 订单'));
      await tap(tester, find.text('编辑连接'));
      await typeChinese(tester, alias);
    },
  );

  testWidgets('Chinese IME can search saved connection names', (tester) async {
    final store = ConnectionHistory();
    await store.remember(example.copy(alias: '订单生产库'));
    await store.remember(example.atDatabase('stock').copy(alias: '库存管理库'));
    await tester.pumpWidget(const PocketDB());
    await tester.pumpAndSettle();
    await typeChinese(tester, find.byType(TextField));
    expect(find.text('订单生产库'), findsOneWidget);
    expect(find.text('库存管理库'), findsNothing);
  });

  testWidgets('requires a host, switches port and validates range', (
    tester,
  ) async {
    await tester.pumpWidget(const PocketDB());
    await newProfile(tester);
    await tap(tester, find.text('保存并连接'));
    expect(find.text('请填写主机地址'), findsOneWidget);
    expect(find.text('请填写数据库名'), findsNothing);
    await tap(tester, find.text('MySQL'));
    await tap(tester, find.text('PostgreSQL').last);
    expect(find.text('5432'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, '端口'), '65536');
    await tap(tester, find.text('保存并连接'));
    expect(find.text('1–65535'), findsOneWidget);
  });

  testWidgets(
    'connect, filter, inspect row, paginate, see fields and run SQL',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        PocketDB(home: ConnectionsPage(open: (p, _) => Sample(p))),
      );
      await newProfile(tester);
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

      await tap(tester, find.text('保存并连接'));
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
      await tap(tester, find.text('执行当前语句'));
      expect(find.textContaining('当前为只读模式'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'SELECT 42 AS answer');
      await tap(tester, find.text('执行当前语句'));
      expect(find.text('42'), findsOneWidget);
      for (var i = 0; i < 2; i++) {
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
      await tap(tester, find.byTooltip('断开连接'));
      expect(find.text('未连接'), findsOneWidget);
      await tap(tester, find.byTooltip('管理 shop'));
      await tap(tester, find.text('移除连接'));
      await tap(tester, find.text('移除'));
      expect(find.text('还没有保存的连接'), findsOneWidget);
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

  testWidgets('default dark theme can be changed on the new home page', (
    tester,
  ) async {
    await tester.pumpWidget(const PocketDB());
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.byType(ConnectionsPage))).brightness,
      Brightness.dark,
    );
    await tap(tester, find.byTooltip('切换主题'));
    await tap(
      tester,
      find.widgetWithText(CheckedPopupMenuItem<ThemeMode>, '暖白'),
    );
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('themeMode'), 'light');
    expect(
      Theme.of(tester.element(find.byType(ConnectionsPage))).brightness,
      Brightness.light,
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
    await newProfile(tester);
    await tap(tester, find.text('PostgreSQL'));
    expect(find.text('5432'), findsOneWidget);
    await tap(tester, find.text('保存并连接'));
    expect(find.text('请填写主机地址'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'restore the last profile and reuse a secret without revealing it',
    (tester) async {
      final protectedValue = UniqueKey().toString();
      bool matched = false;
      Widget app() => PocketDB(
        home: ConnectionsPage(
          open: (profile, secret) {
            matched = secret == protectedValue;
            return Sample(profile);
          },
        ),
      );
      await tester.pumpWidget(app());
      await newProfile(tester);
      for (final e in {
        '主机地址': example.host,
        '用户名': example.user,
        '数据库名': example.database,
        '密码': protectedValue,
      }.entries) {
        await tester.enterText(
          find.widgetWithText(TextFormField, e.key),
          e.value,
        );
      }
      await tap(tester, find.text('记住密码'));
      await tap(tester, find.text('保存并连接'));
      expect(find.text('orders'), findsOneWidget);
      expect(matched, isTrue);
      matched = false;
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      expect(find.text('默认连接'), findsOneWidget);
      expect(find.text('未连接'), findsOneWidget);
      expect(matched, isFalse);
      await tap(tester, find.text('浏览表'));
      expect(matched, isTrue);
      await tap(tester, find.byTooltip('返回我的连接'));
      expect(find.text('已连接'), findsOneWidget);
      await tap(tester, find.byTooltip('管理 shop'));
      await tap(tester, find.text('编辑连接'));
      expect(find.text('已加密保存'), findsOneWidget);
      final input = tester.widget<TextFormField>(
        find.widgetWithText(TextFormField, '密码'),
      );
      expect(input.controller!.text.isEmpty, isTrue);
      await tap(tester, find.text('记住密码'));
      expect(find.text('已加密保存'), findsNothing);
      final history = ConnectionHistory();
      expect(await history.hasPassword((await history.load()).first), isFalse);
    },
  );

  testWidgets(
    'changing the connection cannot silently send a remembered password',
    (tester) async {
      final store = ConnectionHistory();
      await store.remember(example, secret: UniqueKey().toString());
      bool? empty;
      await tester.pumpWidget(
        PocketDB(
          home: ConnectionsPage(
            open: (p, s) {
              empty = s.isEmpty;
              return Sample(p);
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tap(tester, find.byTooltip('管理 shop'));
      await tap(tester, find.text('编辑连接'));
      expect(find.text('已加密保存'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextFormField, '主机地址'),
        'another.example.org',
      );
      await tester.pumpAndSettle();
      expect(find.text('已加密保存'), findsNothing);
      await tap(tester, find.text('保存并连接'));
      expect(empty, isTrue);
      expect(await store.hasPassword(example), isFalse);
    },
  );

  testWidgets(
    'blank database opens picker and switching remembers the choice',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        PocketDB(home: ConnectionsPage(open: (p, _) => Sample(p))),
      );
      await newProfile(tester);
      await tester.enterText(
        find.widgetWithText(TextFormField, '主机地址'),
        example.host,
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, '用户名'),
        example.user,
      );
      await tap(tester, find.text('保存并连接'));
      expect(find.text('初始库 · 未指定'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, 'WARE');
      await tester.pumpAndSettle();
      expect(find.text('analytics'), findsNothing);
      await tap(tester, find.text('warehouse'));
      await tap(tester, find.byTooltip('切换数据库'));
      expect(find.text('当前库 · warehouse'), findsOneWidget);
      await tap(tester, find.text('analytics'));
      expect(find.text('analytics'), findsOneWidget);
      await tap(tester, find.byTooltip('断开连接'));
      expect(find.text('analytics'), findsOneWidget);
      expect((await ConnectionHistory().load()).first.database, 'analytics');
    },
  );

  testWidgets(
    'test is read only and saving opens the catalog; back keeps the session',
    (tester) async {
      final store = ConnectionHistory();
      await tester.pumpWidget(
        PocketDB(home: ConnectionsPage(open: (p, _) => Sample(p))),
      );
      await newProfile(tester);
      for (final e in {
        '连接名称': '订单生产库',
        '主机地址': example.host,
        '用户名': 'reader',
        '数据库名': 'orders',
      }.entries) {
        await tester.enterText(
          find.widgetWithText(TextFormField, e.key),
          e.value,
        );
      }
      await tap(tester, find.text('测试连接'));
      expect(find.text('连接测试成功'), findsOneWidget);
      expect(await store.load(), isEmpty);
      await tester.pump(const Duration(seconds: 5));
      await tap(tester, find.text('保存并连接'));
      expect(find.text('数据目录'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('订单生产库'), findsOneWidget);
      expect(find.text('已连接'), findsOneWidget);
      await tap(tester, find.text('编辑 SQL'));
      expect(find.text('执行当前语句'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tap(tester, find.byTooltip('管理 订单生产库'));
      await tap(tester, find.text('断开连接'));
      expect(find.text('未连接'), findsOneWidget);
    },
  );

  testWidgets(
    'search, set default, cancel deletion, and connect to another profile',
    (tester) async {
      final store = ConnectionHistory();
      final value = UniqueKey().toString();
      await store.remember(
        example.copy(alias: '订单', pinned: true),
        secret: value,
      );
      await store.remember(
        example.atDatabase('finance').copy(alias: '报表'),
        secret: value,
      );
      await tester.pumpWidget(
        PocketDB(home: ConnectionsPage(open: (p, _) => Sample(p))),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'FINANCE');
      await tester.pumpAndSettle();
      expect(find.text('订单'), findsNothing);
      expect(find.text('报表'), findsOneWidget);
      await tap(tester, find.byTooltip('清空搜索'));
      await tap(tester, find.byTooltip('管理 报表'));
      await tap(tester, find.text('设为默认连接'));
      expect((await store.load()).singleWhere((p) => p.pinned).title, '报表');
      await tap(tester, find.byTooltip('管理 订单'));
      await tap(tester, find.text('移除连接'));
      await tap(tester, find.text('取消'));
      expect((await store.load()).length, 2);
      await tap(tester, find.text('连接'));
      expect(find.text('shop'), findsOneWidget);
      await tap(tester, find.byTooltip('返回我的连接'));
      expect(find.text('打开'), findsOneWidget);
      expect((await store.load()).singleWhere((p) => p.pinned).title, '报表');
    },
  );

  testWidgets('long connection names remain usable on a compact display', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final store = ConnectionHistory();
    await store.remember(
      example.copy(alias: '一个名称非常长的数据库连接_2026', pinned: true),
    );
    await store.remember(example.atDatabase('reports').copy(alias: '每月库存管理报表'));
    await tester.pumpWidget(const PocketDB());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.drag(find.byType(ListView), const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.text('每月库存管理报表'), findsOneWidget);
    await tap(tester, find.byTooltip('管理 每月库存管理报表'));
    expect(find.text('编辑连接'), findsOneWidget);
  });

  testWidgets('a rejected login cannot create or replace a profile', (
    tester,
  ) async {
    await tester.pumpWidget(
      PocketDB(
        home: ConnectionsPage(open: (p, _) => throw const QueryIssue('连接失败')),
      ),
    );
    await newProfile(tester);
    for (final e in {
      '主机地址': example.host,
      '用户名': example.user,
      '密码': UniqueKey().toString(),
      '数据库名': example.database,
    }.entries) {
      await tester.enterText(
        find.widgetWithText(TextFormField, e.key),
        e.value,
      );
    }
    await tap(tester, find.text('记住密码'));
    await tap(tester, find.text('保存并连接'));
    expect(find.text('连接失败'), findsOneWidget);
    expect(await ConnectionHistory().load(), isEmpty);
    expect(await const FlutterSecureStorage().readAll(), isEmpty);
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

  Future<Sample> visit(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = Sample(example);
    await tester.pumpWidget(
      PocketDB(
        home: CatalogPage(db: db, initial: await db.tables()),
      ),
    );
    await tester.pumpAndSettle();
    return db;
  }

  Future<void> writable(WidgetTester tester) async {
    await tap(tester, find.byTooltip('切换读写模式'));
    await tap(tester, find.widgetWithText(CheckedPopupMenuItem<bool>, '可写'));
  }

  testWidgets('editor gates user writes and waits for commit or rollback', (
    tester,
  ) async {
    final db = await visit(tester);
    await tap(tester, find.text('编辑 SQL'));
    await tester.enterText(
      find.byType(TextField),
      "UPDATE orders SET note='已完成' WHERE id = 1;",
    );
    await tap(tester, find.text('执行当前语句'));
    expect(db.writes, isEmpty);
    await writable(tester);
    await tap(tester, find.text('执行当前语句'));
    await tap(tester, find.text('取消'));
    expect(db.writes, isEmpty);
    for (final action in ['回滚', '提交']) {
      await tap(tester, find.text('执行当前语句'));
      await tap(tester, find.text('确认执行'));
      expect(find.textContaining('尚未提交'), findsOneWidget);
      await tap(tester, find.text(action));
      expect(find.textContaining('已$action'), findsOneWidget);
    }
    expect(db.commits, [false, true]);
  });

  testWidgets(
    'insert, edit and confirmed delete use the selected primary key',
    (tester) async {
      final db = await visit(tester);
      await tap(tester, find.text('orders'));
      expect(find.text('新增'), findsNothing);
      await writable(tester);
      await tap(tester, find.text('新增'));
      await tester.enterText(find.byKey(const ValueKey('field-id')), '88');
      await tester.enterText(find.byKey(const ValueKey('field-city')), '武汉');
      await tap(tester, find.text('确认新增'));
      expect(db.writes.single.op, Operation.insert);
      expect(db.writes.single.parameters, ['88', '武汉', null]);
      await tap(tester, find.text('上海').first);
      await tap(tester, find.text('编辑'));
      expect(find.byKey(const ValueKey('field-id')), findsNothing);
      await tester.enterText(find.byKey(const ValueKey('field-city')), '重庆');
      await tester.pumpAndSettle();
      expect(find.textContaining('上海  →  重庆'), findsOneWidget);
      await tap(tester, find.text('保存修改'));
      expect(db.writes.last.parameters, ['重庆', '1']);
      await tap(tester, find.text('上海').first);
      await tap(tester, find.text('删除'));
      await tap(tester, find.text('取消'));
      expect(db.writes, hasLength(2));
      await tap(tester, find.text('删除'));
      await tap(tester, find.text('确认删除'));
      expect(db.writes.last.op, Operation.delete);
      expect(db.writes.last.parameters, ['1']);
      expect(db.commits, [true, true, true]);
    },
  );

  testWidgets(
    'write confirmation expires with rollback and reopens as read only',
    (tester) async {
      final db = await visit(tester);
      await tap(tester, find.text('编辑 SQL'));
      await writable(tester);
      await tester.enterText(
        find.byType(TextField),
        'DELETE FROM orders WHERE id = 1;',
      );
      await tap(tester, find.text('执行当前语句'));
      await tap(tester, find.text('确认执行'));
      expect(db.commits, isEmpty);
      await tester.pump(const Duration(seconds: 46));
      await tester.pumpAndSettle();
      expect(db.commits, [false]);
      expect(find.textContaining('已回滚'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tap(tester, find.text('编辑 SQL'));
      expect(find.text('只读'), findsOneWidget);
    },
  );

  testWidgets(
    'only the selected statement runs, history is local and editing clears stale results',
    (tester) async {
      final db = await visit(tester);
      await tap(tester, find.text('编辑 SQL'));
      final input = find.byType(TextField);
      const select = 'SELECT 42 AS answer;';
      await tester.enterText(
        input,
        '$select\nDELETE FROM orders WHERE id = 1;',
      );
      tester.widget<TextField>(input).controller!.selection =
          const TextSelection(baseOffset: 0, extentOffset: 20);
      await tester.pumpAndSettle();
      await tap(tester, find.text('执行选中语句'));
      expect(find.text('42'), findsOneWidget);
      expect(db.writes, isEmpty);
      await tester.enterText(input, 'SELECT 2');
      await tester.pumpAndSettle();
      expect(find.text('42'), findsNothing);
      await tap(tester, find.byTooltip('执行历史'));
      expect(find.text(select), findsOneWidget);
    },
  );

  testWidgets('compact display supports the table and editor write controls', (
    tester,
  ) async {
    await visit(tester);
    tester.view.physicalSize = const Size(320, 640);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpAndSettle();
    await tap(tester, find.text('orders'));
    await writable(tester);
    expect(find.text('新增'), findsOneWidget);
    await tap(tester, find.text('编辑 SQL'));
    await tap(tester, find.text('执行当前语句'));
    expect(find.text('42'), findsOneWidget);
  });
}
