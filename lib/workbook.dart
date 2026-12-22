import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:archive/archive_io.dart';

import 'queries.dart';

const _xml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>';
const _sheetNs = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
const _rels = 'http://schemas.openxmlformats.org/package/2006/relationships';
const _office =
    'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
const _type = 'application/vnd.openxmlformats-officedocument.spreadsheetml';

// Bound the amount compressed at once when exporting large, wide tables.
const _rowsPerSheet = 50000;
const _maxBytes = 16 * 1024 * 1024;
final _control = RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\uFFFE\uFFFF]');
final _escaped = RegExp(r'_x[0-9a-fA-F]{4}_');

String columnName(int n) {
  var name = '';
  while (n > 0) {
    n--;
    name = String.fromCharCode(65 + n % 26) + name;
    n = n ~/ 26;
  }
  return name;
}

String _content(String value) {
  if (value.length > 32767) {
    throw const QueryIssue('单元格超过 Excel 的 32767 字符限制，请改用 CSV 或 JSON');
  }
  final encoded = value
      .replaceAllMapped(_escaped, (m) => '_x005F_${m[0]!.substring(1)}')
      .replaceAllMapped(
        _control,
        (m) => '_x${m[0]!.codeUnitAt(0).toRadixString(16).padLeft(4, '0')}_',
      );
  return const HtmlEscape(
    HtmlEscapeMode.element,
  ).convert(encoded).replaceAll('\r', '&#13;');
}

String _row(List<String?> cells, int row, List<String> names) {
  final header = row == 1;
  final style = header
      ? 1
      : row.isEven
      ? 0
      : 2;
  final buffer = StringBuffer(
    '<row r="$row" ht="${header ? 26 : 20}" customHeight="1">',
  );
  for (int i = 0; i < cells.length; i++) {
    final ref = '${names[i]}$row';
    final v = cells[i];
    // Inline text keeps identifiers exact and never evaluates field values as formulas.
    if (v == null) {
      buffer.write('<c r="$ref" s="$style"/>');
    } else {
      buffer.write(
        '<c r="$ref" s="$style" t="inlineStr"><is><t xml:space="preserve">${_content(v)}</t></is></c>',
      );
    }
  }
  buffer.write('</row>');
  return buffer.toString();
}

const _styles = '''$_xml<styleSheet xmlns="$_sheetNs">
<fonts count="2">
<font><sz val="11"/><color rgb="FF152F2A"/><name val="Calibri"/></font>
<font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>
</fonts>
<fills count="4"><fill><patternFill patternType="none"/></fill>
<fill><patternFill patternType="gray125"/></fill>
<fill><patternFill patternType="solid"><fgColor rgb="FF0C5949"/><bgColor indexed="64"/></patternFill></fill>
<fill><patternFill patternType="solid"><fgColor rgb="FFECF5F0"/><bgColor indexed="64"/></patternFill></fill></fills>
<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>
<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
<cellXfs count="3">
<xf numFmtId="49" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>
<xf numFmtId="49" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1" applyAlignment="1"><alignment horizontal="left" vertical="center"/></xf>
<xf numFmtId="49" fontId="0" fillId="3" borderId="0" xfId="0" applyFill="1" applyNumberFormat="1"/>
</cellXfs>
<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>
</styleSheet>''';

Future<void> _pack(String path, List<String> sheets) => Isolate.run(() async {
  final zip = ZipFileEncoder()..create(path);
  void add(String name, String content) =>
      zip.addArchiveFile(ArchiveFile.string(name, content));
  try {
    final types = StringBuffer(
      '''$_xml<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
<Default Extension="xml" ContentType="application/xml"/>
<Override PartName="/xl/workbook.xml" ContentType="$_type.sheet.main+xml"/>
<Override PartName="/xl/styles.xml" ContentType="$_type.styles+xml"/>''',
    );
    final workbook = StringBuffer(
      '$_xml<workbook xmlns="$_sheetNs" xmlns:r="$_office"><sheets>',
    );
    final links = StringBuffer(
      '$_xml<Relationships xmlns="$_rels"><Relationship Id="styles" Type="$_office/styles" Target="styles.xml"/>',
    );
    for (var i = 1; i <= sheets.length; i++) {
      final file = 'worksheets/sheet$i.xml';
      types.write(
        '<Override PartName="/xl/$file" ContentType="$_type.worksheet+xml"/>',
      );
      workbook.write('<sheet name="数据 $i" sheetId="$i" r:id="rId$i"/>');
      links.write(
        '<Relationship Id="rId$i" Type="$_office/worksheet" Target="$file"/>',
      );
      await zip.addFile(File(sheets[i - 1]), 'xl/$file');
    }
    add('[Content_Types].xml', '$types</Types>');
    add(
      '_rels/.rels',
      '$_xml<Relationships xmlns="$_rels"><Relationship Id="rId1" Type="$_office/officeDocument" Target="xl/workbook.xml"/></Relationships>',
    );
    add('xl/workbook.xml', '$workbook</sheets></workbook>');
    add('xl/_rels/workbook.xml.rels', '$links</Relationships>');
    add('xl/styles.xml', _styles);
  } finally {
    await zip.close();
  }
});

Future<void> writeWorkbook(
  File target,
  List<String> headers,
  Stream<List<String?>> rows, {
  bool Function()? cancelled,
  int rowsPerSheet = _rowsPerSheet,
}) async {
  if (headers.isEmpty || headers.length > 16384) {
    throw const QueryIssue('Excel 需要 1 到 16384 个可见列');
  }
  if (rowsPerSheet < 1 || rowsPerSheet > 1048575) {
    throw const QueryIssue('Excel 工作表行数无效');
  }
  final names = List.generate(headers.length, (i) => columnName(i + 1));
  final columns = StringBuffer();
  for (var i = 0; i < headers.length; i++) {
    final label = headers[i].runes.fold<int>(
      0,
      (n, c) => n + (c > 127 ? 2 : 1),
    );
    final width = math.max(18, math.min(42, label + 6));
    columns.write(
      '<col min="${i + 1}" max="${i + 1}" width="$width" customWidth="1"/>',
    );
  }
  final head =
      '''$_xml<worksheet xmlns="$_sheetNs"><sheetViews><sheetView workbookViewId="0">
<pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/>
</sheetView></sheetViews><cols>$columns</cols><sheetData>${_row(headers, 1, names)}''';
  final dir = await target.parent.createTemp('pocketdb-sheet-');
  final sheets = <String>[];
  IOSink? sink;
  var count = 0, bytes = 0;
  void start() {
    final path = '${dir.path}/${sheets.length + 1}.xml';
    sheets.add(path);
    sink = File(path).openWrite()..write(head);
    bytes = 0;
    count = 0;
  }

  Future<void> end() async {
    final output = sink!;
    sink = null;
    output.write(
      '</sheetData><autoFilter ref="A1:${names.last}${count + 1}"/></worksheet>',
    );
    await output.close();
  }

  try {
    start();
    await for (final row in rows) {
      if (cancelled?.call() == true) return;
      if (row.length != headers.length) throw const QueryIssue('导出列数不一致');
      if (count >= rowsPerSheet || bytes >= _maxBytes) await end();
      if (sink == null) start();
      final data = utf8.encode(_row(row, count + 2, names));
      sink!.add(data);
      bytes += data.length;
      count++;
      if (count % 100 == 0) await sink!.flush();
    }
    await end();
    if (cancelled?.call() != true) await _pack(target.path, sheets);
  } finally {
    try {
      await sink?.close();
    } finally {
      for (final path in sheets) {
        final part = File(path);
        if (await part.exists()) await part.delete();
      }
      await dir.delete();
    }
  }
}
