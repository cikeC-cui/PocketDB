import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdb/catalog.dart';
import 'package:pocketdb/history.dart';
import 'package:pocketdb/main.dart';
import 'package:pocketdb/queries.dart';
import 'package:pocketdb/sql_notebook.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'widget_test.dart' show tap, Sample, example;

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });
  const order = TableRef('public', 'orders');
  const report = TableRef('report', 'orders');
  final book = SqlNotebook(example);
  test(
    'SQL storage is independent per database, including draft scopes and favorites',
    () async {
      await book.favorite('SELECT 1', '下单', group: '销售');
      await book.record('SELECT 2', '查询成功');
      await Future.wait([
        book.saveDraft(order, 'SELECT 3'),
        book.saveDraft(report, 'SELECT 4'),
        book.saveDraft(null, 'SELECT 5'),
        book.saveDraft(null, 'SELECT 6'),
      ]);
      final restored = SqlNotebook(example.copy(alias: '新名字'));
      expect((await restored.draft(null))!.sql, 'SELECT 6');
      expect((await restored.draft(order))!.sql, 'SELECT 3');
      expect((await restored.draft(report))!.sql, 'SELECT 4');
      await restored.saveDraft(null, ' ');
      expect(await restored.draft(null), isNull);
      final favorite = (await restored.list(Shelf.favorites)).single;
      expect(favorite.matches('销售'), isTrue);
      await restored.favorite('SELECT 11', '重命名', id: favorite.id);
      expect((await book.list(Shelf.favorites)).single.title, '重命名');
      final other = SqlNotebook(example.atDatabase('warehouse'));
      for (final shelf in Shelf.values) {
        expect(await other.list(shelf), isEmpty);
      }
      expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
      await other.favorite('SELECT 7', '保留');
      await ConnectionHistory().remove(example);
      for (final shelf in Shelf.values) {
        expect(await book.list(shelf), isEmpty);
      }
      expect((await other.list(Shelf.favorites)).length, 1);
    },
  );

  test(
    'history is newest first, bounded and independently clearable',
    () async {
      await book.favorite('SELECT 1', '保留');
      for (var n = 0; n < 102; n++) {
        await book.record('SELECT $n', '查询成功');
      }
      final entries = await book.list(Shelf.history);
      expect(entries.length, 100);
      expect(entries.first.sql, 'SELECT 101');
      expect(entries.last.sql, 'SELECT 2');
      await book.remove(Shelf.history, entries.first.id);
      expect((await book.list(Shelf.history)).length, 99);
      await book.clear(Shelf.history);
      expect(await book.list(Shelf.history), isEmpty);
      expect((await book.list(Shelf.favorites)).length, 1);
    },
  );

  Future<Sample> start(WidgetTester tester) async {
    final db = Sample(example);
    await tester.pumpWidget(
      PocketDB(
        home: CatalogPage(db: db, initial: await db.tables()),
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, find.text('编辑 SQL'));
    return db;
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  testWidgets('draft survives quick exit and reopening never executes it', (
    tester,
  ) async {
    final db = await start(tester);
    const sql = 'DELETE FROM orders WHERE id=12';
    await tester.enterText(find.byType(TextField), sql);
    await back(tester);
    await tap(tester, find.text('编辑 SQL'));
    expect(find.text(sql), findsOneWidget);
    expect(find.text('只读'), findsOneWidget);
    expect(db.writes, isEmpty);
    await tester.enterText(find.byType(TextField), '');
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(await book.draft(null), isNull);
  });

  testWidgets(
    'save, search, reload and remove favorites; execution history survives closing the editor',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await start(tester);
      const sql = 'SELECT 42 AS answer';
      await tester.enterText(find.byType(TextField), sql);
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pumpAndSettle();
      expect(find.text('草稿已保存'), findsOneWidget);
      await tap(tester, find.byTooltip('收藏 SQL'));
      await tester.enterText(find.widgetWithText(TextField, '收藏名称'), '每周订单');
      await tester.enterText(find.widgetWithText(TextField, '分组（可选）'), '运营');
      await tap(tester, find.text('保存收藏'));
      expect((await book.list(Shelf.favorites)).single.group, '运营');
      await tap(tester, find.text('执行当前语句'));
      expect(find.text('42'), findsOneWidget);
      await back(tester);
      await tap(tester, find.text('编辑 SQL'));
      await tap(tester, find.byTooltip('执行历史'));
      expect(find.text(sql), findsOneWidget);
      await tap(tester, find.text('清空历史'));
      await tap(tester, find.text('确认删除'));
      expect(await book.list(Shelf.history), isEmpty);
      await tap(tester, find.text('收藏'));
      await tester.enterText(find.byType(TextField), '订单');
      await tester.pumpAndSettle();
      await tap(tester, find.text('每周订单'));
      expect(find.text(sql), findsOneWidget);
      expect(find.text('查询结果'), findsNothing);
      await tap(tester, find.text('资料库'));
      await tap(tester, find.byTooltip('删除收藏'));
      await tap(tester, find.text('确认删除'));
      expect(await book.list(Shelf.favorites), isEmpty);
    },
  );

  testWidgets(
    'save only selected SQL and append to a different draft without executing',
    (tester) async {
      final db = await start(tester);
      final input = find.byType(TextField);
      const selected = 'SELECT 99;';
      await tester.enterText(
        input,
        '$selected\nDELETE FROM orders WHERE id=1;',
      );
      final c = tester.widget<TextField>(input).controller!;
      c.selection = const TextSelection(baseOffset: 0, extentOffset: 10);
      await tester.pumpAndSettle();
      await tap(tester, find.byTooltip('收藏 SQL'));
      await tester.enterText(find.widgetWithText(TextField, '收藏名称'), '选中内容');
      await tap(tester, find.text('保存收藏'));
      expect((await book.list(Shelf.favorites)).single.sql, selected);
      await tester.enterText(input, 'SELECT 1');
      await tap(tester, find.text('资料库'));
      await tap(tester, find.text('选中内容'));
      await tap(tester, find.text('追加'));
      expect(c.text, 'SELECT 1;\n\nSELECT 99;');
      expect(db.writes, isEmpty);
      await tester.pump(const Duration(seconds: 1));
      expect((await book.draft(null))!.sql, c.text);
    },
  );
  testWidgets(
    'deleting an active draft clears the editor and does not restore it again',
    (tester) async {
      await book.saveDraft(null, 'SELECT 1;');
      await start(tester);
      expect(find.text('已恢复草稿'), findsOneWidget);
      await tap(tester, find.text('资料库'));
      await tap(tester, find.text('草稿'));
      await tap(tester, find.byTooltip('删除草稿'));
      await tap(tester, find.text('确认删除'));
      await back(tester);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
      await back(tester);
      expect(await book.draft(null), isNull);
    },
  );
  testWidgets('library and Excel export fit compact screens with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await book.favorite('SELECT 42', '用于验证超长标题的示例查询', group: '常用');
    await start(tester);
    await tap(tester, find.text('资料库'));
    await tap(tester, find.text('用于验证超长标题的示例查询'));
    await tap(tester, find.text('执行当前语句'));
    await tap(tester, find.byTooltip('导出数据'));
    expect(find.text('Excel'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
