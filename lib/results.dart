import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'components.dart';
import 'design.dart';
import 'queries.dart';

Future<void> copyValue(BuildContext context, String value) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await Clipboard.setData(ClipboardData(text: value));
    if (messenger.mounted) {
      messenger.clearSnackBars();
      messenger.showSnackBar(
        const SnackBar(
          content: Text('已复制到剪贴板'),
          duration: Duration(seconds: 1),
        ),
      );
    }
  } on PlatformException {
    if (messenger.mounted) {
      messenger.showSnackBar(const SnackBar(content: Text('无法访问剪贴板')));
    }
  }
}

class Results extends StatefulWidget {
  const Results({
    super.key,
    required this.load,
    this.keys = const {},
    this.query,
  });
  final Future<Grid> Function(int page) load;
  final Set<String> keys;
  final String? query;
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
        return LayoutBuilder(
          builder: (context, bounds) {
            final compact = bounds.maxHeight < 230;
            return Column(
              children: [
                if (widget.query != null && !compact)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
                    child: Panel(
                      radius: 14,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
                        child: Row(
                          children: [
                            Icon(
                              Icons.check_circle_outline_rounded,
                              color: context.colors.primary,
                              size: 22,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '本页 ${grid.count} 行  ·  ${grid.columns.length} 列',
                                    style: context.type.titleMedium,
                                  ),
                                  Text(
                                    widget.query!.replaceAll(
                                      RegExp(r'\s+'),
                                      ' ',
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.type.bodySmall?.copyWith(
                                      fontFamily: 'monospace',
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: '复制 SQL',
                              icon: const Icon(Icons.copy_rounded, size: 19),
                              onPressed: () =>
                                  copyValue(context, widget.query!),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                Expanded(
                  child: grid.count == 0
                      ? const Notice(
                          '查询成功，没有匹配的数据',
                          icon: Icons.filter_alt_off_outlined,
                        )
                      : Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: compact ? 8 : 14,
                          ),
                          child: Panel(
                            radius: 14,
                            child: _GridBody(
                              grid: grid,
                              start: start,
                              keys: widget.keys,
                            ),
                          ),
                        ),
                ),
                if (bounds.maxHeight >= 92)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    child: Row(
                      children: [
                        IconButton(
                          onPressed: () => go(page),
                          tooltip: '刷新数据',
                          icon: const Icon(Icons.refresh_rounded),
                        ),
                        Expanded(
                          child: Text(
                            grid.count == 0
                                ? '0 行'
                                : '${start + 1}–${start + grid.count} 行',
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.type.bodyMedium,
                          ),
                        ),
                        IconButton(
                          onPressed: page == 0 ? null : () => go(page - 1),
                          tooltip: '上一页',
                          icon: const Icon(Icons.chevron_left_rounded),
                        ),
                        if (!context.largeText && bounds.maxWidth >= 360)
                          LabelTag('${page + 1}'),
                        IconButton(
                          onPressed: !grid.hasMore ? null : () => go(page + 1),
                          tooltip: '下一页',
                          icon: const Icon(Icons.chevron_right_rounded),
                        ),
                      ],
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }
}

class _GridBody extends StatelessWidget {
  const _GridBody({
    required this.grid,
    required this.start,
    required this.keys,
  });
  final Grid grid;
  final int start;
  final Set<String> keys;

  void details(BuildContext context, int row) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _Details(grid: grid, start: start, row: row, keys: keys),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final height = math.max(50.0, scaler.scale(15) * 1.65 + 15);
    final widths = List<double>.generate(grid.columns.length, (i) {
      final key = keys.contains(grid.columns[i]);
      final longest = grid.rows
          .take(16)
          .fold<int>(
            grid.columns[i].length + (key ? 2 : 0),
            (n, row) => math.max(n, row[i]?.length ?? 4),
          );
      return (longest * scaler.scale(13) + 28).clamp(key ? 88.0 : 94.0, 250.0);
    });
    return LayoutBuilder(
      builder: (context, bounds) {
        final total = widths.fold(0.0, (a, b) => a + b);
        final extra =
            math.max(0.0, bounds.maxWidth - total) / math.max(1, widths.length);
        Widget cells(List<String?> values, {bool header = false}) {
          return Row(
            children: [
              for (var i = 0; i < values.length; i++)
                Container(
                  width: widths[i] + extra,
                  height: height,
                  decoration: BoxDecoration(
                    border: i == values.length - 1
                        ? null
                        : Border(
                            right: BorderSide(
                              color: header
                                  ? const Color(0x21ffffff)
                                  : context.line,
                              width: 0.6,
                            ),
                          ),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 13),
                  alignment: Alignment.centerLeft,
                  child: values[i] == null
                      ? const LabelTag('NULL', neutral: true)
                      : Row(
                          children: [
                            if (header && keys.contains(values[i])) ...[
                              const Icon(
                                Icons.key_rounded,
                                color: brass,
                                size: 15,
                              ),
                              const SizedBox(width: 5),
                            ],
                            Expanded(
                              child: Text(
                                values[i]!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: header
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                  color: header
                                      ? ivory
                                      : context.colors.onSurface,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                ),
            ],
          );
        }

        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: math.max(total, bounds.maxWidth),
            child: Column(
              children: [
                if (bounds.maxHeight >= height * 1.5)
                  ColoredBox(
                    color: pine,
                    child: cells(grid.columns, header: true),
                  ),
                Expanded(
                  child: ListView.builder(
                    itemCount: grid.count,
                    itemExtent: height,
                    itemBuilder: (context, i) => Material(
                      color: i.isEven
                          ? context.panel
                          : context.colors.surfaceContainerLow,
                      child: InkWell(
                        onTap: () => details(context, i),
                        child: cells(grid.rows[i]),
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

class _Details extends StatefulWidget {
  const _Details({
    required this.grid,
    required this.start,
    required this.row,
    required this.keys,
  });
  final Grid grid;
  final int start, row;
  final Set<String> keys;

  @override
  State<_Details> createState() => _DetailsState();
}

class _DetailsState extends State<_Details> {
  late int row = widget.row;

  @override
  Widget build(BuildContext context) {
    final grid = widget.grid;
    return SafeArea(
      child: FractionallySizedBox(
        heightFactor: .82,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 10, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '第 ${widget.start + row + 1} 行',
                      style: context.type.titleLarge,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    tooltip: '上一行',
                    onPressed: row == 0 ? null : () => setState(() => row--),
                    icon: const Icon(Icons.arrow_upward_rounded),
                  ),
                  IconButton(
                    tooltip: '下一行',
                    onPressed: row + 1 == grid.count
                        ? null
                        : () => setState(() => row++),
                    icon: const Icon(Icons.arrow_downward_rounded),
                  ),
                  IconButton(
                    tooltip: '关闭详情',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView.separated(
                key: ValueKey(row),
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                itemCount: grid.columns.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, i) {
                  final v = grid.rows[row][i];
                  return Panel(
                    radius: 14,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 6, 14),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    if (widget.keys.contains(
                                      grid.columns[i],
                                    )) ...[
                                      Icon(
                                        Icons.key_rounded,
                                        size: 16,
                                        color: context.gold,
                                      ),
                                      const SizedBox(width: 6),
                                    ],
                                    Expanded(
                                      child: Text(
                                        grid.columns[i],
                                        style: context.type.bodySmall,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                if (v == null)
                                  const LabelTag('NULL', neutral: true)
                                else if (v.isEmpty)
                                  const LabelTag('空字符串', neutral: true)
                                else
                                  SelectableText(
                                    v,
                                    style: context.type.bodyLarge?.copyWith(
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (v != null && v.isNotEmpty)
                            IconButton(
                              tooltip: '复制 ${grid.columns[i]}',
                              onPressed: () => copyValue(context, v),
                              icon: Icon(
                                Icons.copy_outlined,
                                size: 18,
                                color: context.colors.primary,
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
