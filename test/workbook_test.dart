import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdb/file_export.dart';
import 'package:pocketdb/queries.dart';
import 'package:pocketdb/workbook.dart';

void main() {
  test(
    'workbook includes only visible columns across pages, with filters and no formulas',
    () async {
      final dir = await Directory.systemTemp.createTemp('pocketdb-test-');
      final out = File('${dir.path}/result.xlsx');
      addTearDown(() async {
        if (await out.exists()) await out.delete();
        await dir.delete();
      });
      const a = Grid(
        ['id', 'hidden', 'city'],
        [
          ['0000345678901234567', 'private', '北京&上海'],
          ['ignored', 'private', 'ignored'],
        ],
        limit: 1,
      );
      const b = Grid(
        ['id', 'hidden', 'city'],
        [
          ['=1+1', 'private', null],
        ],
        limit: 1,
      );
      final rows = exportRows(
        visible: a,
        indices: const [0, 2],
        fetch: (i) async => [a, b][i],
      );
      await writeWorkbook(out, ['id', 'city'], rows, rowsPerSheet: 1);
      final files = ZipDecoder().decodeBytes(
        await out.readAsBytes(),
        verify: true,
      );
      String part(String path) => utf8.decode(files.findFile(path)!.content);
      expect(part('xl/workbook.xml'), contains('数据 2'));
      final first = part('xl/worksheets/sheet1.xml');
      expect(first, contains('0000345678901234567'));
      expect(first, contains('北京&amp;上海'));
      expect(first, isNot(contains('private')));
      expect(first, isNot(contains('ignored')));
      expect(first, contains('autoFilter ref="A1:B2"'));
      expect(first, contains('state="frozen"'));
      final second = part('xl/worksheets/sheet2.xml');
      expect(second, contains('=1+1'));
      expect(second, isNot(contains('<f>')));
      expect(second, contains('r="B2" s="0"/>'));
      expect(columnName(27), 'AA');
      expect(columnName(16384), 'XFD');
      expect(dir.listSync().length, 1);
    },
  );

  test('invalid and cancelled exports leave no staging sheets', () async {
    final dir = await Directory.systemTemp.createTemp('pocketdb-test-');
    final out = File('${dir.path}/result.xlsx');
    addTearDown(() async {
      if (await out.exists()) await out.delete();
      await dir.delete();
    });
    await expectLater(
      writeWorkbook(out, ['a'], Stream.value(['a' * 32768])),
      throwsA(isA<QueryIssue>()),
    );
    await writeWorkbook(
      out,
      ['a'],
      Stream.value(['test']),
      cancelled: () => true,
    );
    expect(dir.listSync(), isEmpty);
  });
}
