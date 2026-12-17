import 'dart:math' as math;
import 'package:flutter/material.dart';

import 'components.dart';
import 'database.dart';
import 'queries.dart';

void openEditor(
  BuildContext context,
  Browser db, [
  String sql = 'SELECT 1 AS result',
]) {
  Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => _Editor(db: db, sql: sql),
    ),
  );
}

class _Editor extends StatefulWidget {
  const _Editor({required this.db, required this.sql});
  final Browser db;
  final String sql;

  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late final text = TextEditingController(text: widget.sql);
  String? error;

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  void execute() {
    final sql = text.text;
    try {
      SqlBuilder(widget.db.profile.engine).custom(sql, 0);
    } on QueryIssue catch (e) {
      setState(() => error = e.message);
      return;
    }
    setState(() => error = null);
    FocusScope.of(context).unfocus();
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          appBar: AppBar(title: const Text('查询结果')),
          body: SafeArea(
            child: Results(load: (page) => widget.db.run(sql, page)),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('SQL 查询'),
      actions: [
        TextButton.icon(
          onPressed: execute,
          icon: const Icon(Icons.play_arrow),
          label: const Text('运行'),
        ),
        const SizedBox(width: 8),
      ],
    ),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            '${widget.db.profile.engine.title}  /  ${widget.db.profile.database}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: text,
            minLines: 7,
            maxLines: 18,
            keyboardType: TextInputType.multiline,
            autocorrect: false,
            enableSuggestions: false,
            enableIMEPersonalizedLearning: false,
            smartQuotesType: SmartQuotesType.disabled,
            smartDashesType: SmartDashesType.disabled,
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 16,
              height: 1.6,
            ),
            decoration: InputDecoration(
              hintText: 'SELECT …',
              errorText: error,
              errorMaxLines: 4,
            ),
            onChanged: (_) {
              if (error != null) setState(() => error = null);
            },
          ),
          const SizedBox(height: 16),
          const Text('仅支持单条 SELECT，每页 50 行。建议用 ORDER BY 指定唯一排序，避免翻页时重复或遗漏数据。'),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: execute,
            icon: const Icon(Icons.play_arrow_rounded),
            label: const Text('运行查询'),
          ),
        ],
      ),
    ),
  );
}

class Results extends StatefulWidget {
  const Results({super.key, required this.load});
  final Future<Grid> Function(int page) load;

  @override
  State<Results> createState() => _ResultsState();
}

class _ResultsState extends State<Results> with AutomaticKeepAliveClientMixin {
  int page = 0;
  late Future<Grid> result = widget.load(page);

  @override
  bool get wantKeepAlive => true;

  void go(int to) => setState(() {
    page = to;
    result = widget.load(to);
  });

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return DataView(
      future: result,
      retry: () => go(page),
      builder: (grid) {
        final start = page * pageSize;
        return Column(
          children: [
            Expanded(
              child: grid.count == 0
                  ? const Notice('查询成功，没有匹配的数据')
                  : _GridBody(grid: grid, start: start),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => go(page),
                    tooltip: '刷新数据',
                    icon: const Icon(Icons.refresh),
                  ),
                  Expanded(
                    child: Text(
                      grid.count == 0
                          ? '0 行'
                          : '${start + 1}–${start + grid.count} 行',
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    onPressed: page == 0 ? null : () => go(page - 1),
                    tooltip: '上一页',
                    icon: const Icon(Icons.chevron_left),
                  ),
                  IconButton(
                    onPressed: !grid.hasMore ? null : () => go(page + 1),
                    tooltip: '下一页',
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _GridBody extends StatelessWidget {
  const _GridBody({required this.grid, required this.start});
  final Grid grid;
  final int start;

  void details(BuildContext context, int row) {
    final values = grid.rows[row];
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => SafeArea(
        child: FractionallySizedBox(
          heightFactor: .82,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: grid.columns.length + 1,
            separatorBuilder: (_, _) => const Divider(),
            itemBuilder: (context, index) {
              final theme = Theme.of(context);
              if (index == 0) {
                return Text(
                  '第 ${start + row + 1} 行',
                  style: theme.textTheme.titleLarge,
                );
              }
              final value = values[index - 1];
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      grid.columns[index - 1],
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: theme.colorScheme.primary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    SelectableText(
                      value ?? 'NULL',
                      style: TextStyle(
                        fontSize: 16,
                        fontStyle: value == null ? FontStyle.italic : null,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final scaler = MediaQuery.textScalerOf(context);
    final height = math.max(50.0, scaler.scale(15) * 1.6 + 16);
    final widths = List<double>.generate(grid.columns.length, (i) {
      final longest = grid.rows
          .take(12)
          .fold<int>(
            grid.columns[i].length,
            (n, row) => math.max(n, row[i]?.length ?? 4),
          );
      return (longest * scaler.scale(14) + 36).clamp(90.0, 260.0);
    });

    Widget rowCells(List<String?> values, {bool header = false}) => Row(
      children: [
        for (var i = 0; i < values.length; i++)
          SizedBox(
            width: widths[i],
            height: height,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  values[i] ?? 'NULL',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: header ? FontWeight.bold : FontWeight.normal,
                    color: header
                        ? colors.onPrimaryContainer
                        : values[i] == null
                        ? colors.onSurfaceVariant
                        : colors.onSurface,
                    fontStyle: values[i] == null ? FontStyle.italic : null,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
    return LayoutBuilder(
      builder: (context, bounds) {
        final total = widths.fold(0.0, (a, b) => a + b);
        if (total < bounds.maxWidth && widths.isNotEmpty) {
          final extra = (bounds.maxWidth - total) / widths.length;
          for (var i = 0; i < widths.length; i++) {
            widths[i] += extra;
          }
        }
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: math.max(total, bounds.maxWidth),
            child: Column(
              children: [
                if (bounds.maxHeight > height * 2)
                  ColoredBox(
                    color: colors.primaryContainer,
                    child: rowCells(grid.columns, header: true),
                  ),
                Expanded(
                  child: ListView.builder(
                    itemCount: grid.count,
                    itemExtent: height,
                    itemBuilder: (context, i) => Material(
                      color: i.isEven
                          ? colors.surfaceContainerLowest
                          : colors.surfaceContainerLow,
                      child: InkWell(
                        onTap: () => details(context, i),
                        child: rowCells(grid.rows[i]),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
