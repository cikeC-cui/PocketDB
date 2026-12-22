import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'components.dart';
import 'design.dart';
import 'queries.dart';

import 'workbook.dart';

enum ExportFormat {
  csv('text/csv'),
  json('application/json'),
  xlsx('application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');

  const ExportFormat(this.mime);
  final String mime;
}

List<String> exportKeys(List<String> names) {
  final used = <String>{};
  return names.map((field) {
    var key = field;
    var n = 2;
    while (!used.add(key)) {
      key = '${field}_${n++}';
    }
    return key;
  }).toList();
}

String _csv(String? raw) {
  if (raw == null) return '';
  // Spreadsheets may interpret prefixed text as a formula even in quoted cells.
  final dangerous = RegExp(r'^(?:[\t\r\n]|\s*[=+@＝＋＠－-])').hasMatch(raw);
  final text = dangerous && !RegExp(r'^-?\d+(?:\.\d+)?$').hasMatch(raw)
      ? "'$raw"
      : raw;
  return '"${text.replaceAll('"', '""')}"';
}

Stream<List<String?>> exportRows({
  required Grid visible,
  required List<int> indices,
  Future<Grid> Function(int page)? fetch,
  bool Function()? cancelled,
  ValueChanged<int>? progress,
}) async* {
  var count = 0;
  for (var page = 0; ; page++) {
    if (cancelled?.call() == true) return;
    final grid = fetch == null ? visible : await fetch(page);
    if (grid.columns.length != visible.columns.length ||
        grid.columns.asMap().entries.any(
          (e) => visible.columns[e.key] != e.value,
        )) {
      throw const QueryIssue('结果列已更改，请刷新后重新导出');
    }
    for (final row in grid.rows.take(grid.count)) {
      if (cancelled?.call() == true) return;
      yield [for (final i in indices) row[i]];
      count++;
    }
    progress?.call(count);
    if (fetch == null || !grid.hasMore) break;
  }
}

Stream<String> exportData({
  required ExportFormat format,
  required Grid visible,
  required List<int> indices,
  Future<Grid> Function(int page)? fetch,
  bool Function()? cancelled,
  ValueChanged<int>? progress,
}) async* {
  if (format == ExportFormat.xlsx) {
    throw ArgumentError('Use writeWorkbook for binary exports');
  }
  final names = exportKeys([for (final i in indices) visible.columns[i]]);
  final csv = format == ExportFormat.csv;
  yield csv ? '\ufeff${names.map(_csv).join(',')}\r\n' : '[\n';
  var first = true;
  final buffer = StringBuffer();
  await for (final values in exportRows(
    visible: visible,
    indices: indices,
    fetch: fetch,
    cancelled: cancelled,
    progress: progress,
  )) {
    if (csv) {
      buffer.write('${values.map(_csv).join(',')}\r\n');
    } else {
      if (!first) buffer.write(',\n');
      buffer.write(jsonEncode(Map.fromIterables(names, values)));
      first = false;
    }
    if (buffer.length >= 65536) {
      yield buffer.toString();
      buffer.clear();
    }
  }
  if (buffer.isNotEmpty) yield buffer.toString();
  if (!csv) yield '\n]\n';
}

class ExportSheet extends StatefulWidget {
  const ExportSheet({
    super.key,
    required this.grid,
    required this.indices,
    required this.load,
    required this.name,
  });
  final Grid grid;
  final List<int> indices;
  final Future<Grid> Function(int page) load;
  final String name;
  @override
  State<ExportSheet> createState() => _ExportState();
}

class _ExportState extends State<ExportSheet> {
  static const bridge = MethodChannel('io.github.cikecui.pocketdb/export');
  ExportFormat format = ExportFormat.xlsx;
  bool all = false, running = false, cancelled = false;
  int count = 0;
  String? error;
  @override
  void dispose() {
    cancelled = true;
    super.dispose();
  }

  Future<void> save() async {
    if (running) return;
    setState(() {
      running = true;
      error = null;
      count = 0;
    });
    File? file;
    try {
      final path = await bridge.invokeMethod<String>('newFile');
      if (path == null) throw const QueryIssue('无法创建临时文件');
      file = File(path);
      void update(int n) {
        if (mounted) setState(() => count = n);
      }

      final fetch = all ? widget.load : null;
      if (format == ExportFormat.xlsx) {
        await writeWorkbook(
          file,
          exportKeys([for (final i in widget.indices) widget.grid.columns[i]]),
          exportRows(
            visible: widget.grid,
            indices: widget.indices,
            fetch: fetch,
            cancelled: () => cancelled,
            progress: update,
          ),
          cancelled: () => cancelled,
        );
      } else {
        final sink = file.openWrite();
        try {
          await sink.addStream(
            exportData(
              format: format,
              visible: widget.grid,
              indices: widget.indices,
              fetch: fetch,
              cancelled: () => cancelled,
              progress: update,
            ).transform(utf8.encoder),
          );
        } finally {
          await sink.close();
        }
      }
      if (cancelled || !mounted) return;
      final prefix = widget.name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final ok = await bridge.invokeMethod<bool>('save', {
        'path': file.path,
        'name':
            '${prefix}_${DateTime.now().millisecondsSinceEpoch}.${format.name}',
        'type': format.mime,
      });
      if (mounted && ok == true) Navigator.pop(context, count);
    } on QueryIssue catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) setState(() => error = '导出失败，请检查连接、保存位置和可用空间');
    } finally {
      if (file != null) {
        try {
          await file.delete();
        } on FileSystemException {
          if (mounted) setState(() => error = '未能清理临时文件，请清理应用缓存');
        }
      }
      if (mounted) setState(() => running = false);
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('导出数据', style: context.type.titleLarge),
          const SizedBox(height: 12),
          Text(
            '仅导出 ${widget.indices.length} 个可见列',
            style: context.type.bodySmall,
          ),
          const SizedBox(height: 14),
          SegmentedButton<ExportFormat>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: ExportFormat.xlsx, label: Text('Excel')),
              ButtonSegment(value: ExportFormat.csv, label: Text('CSV')),
              ButtonSegment(value: ExportFormat.json, label: Text('JSON')),
            ],
            selected: {format},
            onSelectionChanged: running
                ? null
                : (v) => setState(() => format = v.first),
          ),
          const SizedBox(height: 14),
          SegmentedButton<bool>(
            segments: [
              ButtonSegment(
                value: false,
                label: Text('当前页 · ${widget.grid.count} 行'),
              ),
              const ButtonSegment(value: true, label: Text('全部结果')),
            ],
            selected: {all},
            onSelectionChanged: running
                ? null
                : (v) => setState(() => all = v.first),
          ),
          const SizedBox(height: 16),
          Text(
            all ? '从第一页逐页重新查询。请确保排序唯一且数据稳定，大表可能耗时较长。' : '保存当前页已显示的结果，无需重新查询。',
            style: context.type.bodySmall,
          ),
          const SizedBox(height: 8),
          if (format == ExportFormat.xlsx)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                'Excel (.xlsx) · 冻结表头，按文本保留长编号和前导零。',
                style: context.type.bodySmall,
              ),
            ),
          Text(
            '导出文件未加密，请选择可信保存位置。',
            style: TextStyle(color: context.gold, fontSize: 13),
          ),
          if (error != null) ErrorNote(error!),
          const SizedBox(height: 18),
          PrimaryAction(
            running ? '已处理 $count 行…' : '选择保存位置',
            Icons.download_outlined,
            loading: running,
            onTap: running ? null : save,
          ),
          if (running)
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消导出'),
            ),
        ],
      ),
    ),
  );
}
