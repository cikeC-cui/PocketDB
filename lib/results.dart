import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'components.dart';
import 'design.dart';
import 'queries.dart';
import 'records.dart';
import 'file_export.dart';
import 'table_controls.dart';
import 'table_query.dart';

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

class TableControls {
  const TableControls({
    required this.query,
    required this.layout,
    required this.name,
    required this.sortable,
    required this.update,
    required this.editColumns,
    required this.count,
  });
  final TableQuery query;
  final ColumnLayout layout;
  final String name;
  final Set<String> sortable;
  final ValueChanged<TableQuery> update;
  final VoidCallback editColumns;
  final Future<int> Function() count;
}

class Results extends StatefulWidget {
  const Results({
    super.key,
    required this.load,
    this.keys = const {},
    this.initial,
    this.table,
    this.tools,
    this.revision = 0,
  });
  final Future<Grid> Function(int page) load;
  final Set<String> keys;
  final Grid? initial;
  final TableControls? table;
  final RecordTools? tools;
  final int revision;
  @override
  State<Results> createState() => _ResultsState();
}

class _ResultsState extends State<Results> with AutomaticKeepAliveClientMixin {
  int page = 0;
  int? total;
  int? pendingPage;
  late Future<Grid> result = widget.initial == null
      ? widget.load(0)
      : Future.value(widget.initial);

  @override
  void didUpdateWidget(Results oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.table?.query != widget.table?.query) {
      page = pendingPage ?? 0;
      if (pendingPage == null) total = null;
      pendingPage = null;
      result = widget.load(page);
    } else if (oldWidget.revision != widget.revision) {
      total = null;
      result = widget.load(page);
    }
  }

  @override
  bool get wantKeepAlive => true;

  void go(int to) => setState(() {
    if (page == to) total = null;
    page = to;
    result = widget.load(page);
  });

  Future<void> paging(Grid grid) async {
    final target = await showModalBottomSheet<PageTarget>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => PagingSheet(
        page: page,
        size: grid.limit,
        total: total,
        count: widget.table?.count,
      ),
    );
    if (!mounted || target == null) return;
    setState(() => total = target.total);
    final table = widget.table;
    if (table != null && target.size != grid.limit) {
      pendingPage = target.page;
      table.update(table.query.withSize(target.size));
    } else if (target.page != page) {
      go(target.page);
    }
  }

  Future<void> export(Grid grid) async {
    final layout = widget.table?.layout ?? const ColumnLayout();
    final n = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => ExportSheet(
        grid: grid,
        indices: layout.indices(grid.columns),
        load: widget.load,
        name: widget.table?.name ?? 'query',
      ),
    );
    if (mounted && n != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('已导出 $n 行')));
    }
  }

  Widget footer(Grid grid) {
    final start = page * grid.limit;
    final caption = grid.count == 0
        ? '第 ${page + 1} 页 · 0 行'
        : '${start + 1}–${start + grid.count} 行';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: Row(
        children: [
          IconButton(
            onPressed: () => go(page),
            tooltip: '刷新数据',
            icon: const Icon(Icons.refresh_rounded),
          ),
          IconButton(
            onPressed: grid.count == 0 ? null : () => export(grid),
            tooltip: '导出数据',
            icon: const Icon(Icons.download_outlined),
          ),
          Expanded(
            child: Tooltip(
              message: '分页与统计',
              child: InkWell(
                onTap: () => paging(grid),
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  alignment: Alignment.center,
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(caption, style: context.type.bodyMedium),
                            const Icon(Icons.expand_more_rounded, size: 18),
                          ],
                        ),
                      ),
                      if (total != null)
                        Text(
                          '共 $total 行',
                          style: context.type.bodySmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            onPressed: page == 0 ? null : () => go(page - 1),
            tooltip: '上一页',
            icon: const Icon(Icons.chevron_left_rounded),
          ),
          if (!context.largeText && MediaQuery.sizeOf(context).width >= 370)
            LabelTag('${page + 1}'),
          IconButton(
            onPressed: grid.hasMore ? () => go(page + 1) : null,
            tooltip: '下一页',
            icon: const Icon(Icons.chevron_right_rounded),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return DataView(
      future: result,
      retry: () => go(page),
      builder: (grid) {
        return LayoutBuilder(
          builder: (context, bounds) {
            return Column(
              children: [
                Expanded(
                  child: grid.count == 0
                      ? Notice(
                          page > 0 ? '此页没有数据，请返回上一页或跳页' : '查询成功，没有匹配的数据',
                          icon: Icons.filter_alt_off_outlined,
                        )
                      : Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: bounds.maxHeight < 230 ? 8 : 14,
                          ),
                          child: Panel(
                            radius: 14,
                            child: _GridBody(
                              grid: grid,
                              start: page * grid.limit,
                              keys: widget.keys,
                              tools: widget.tools,
                              table: widget.table,
                            ),
                          ),
                        ),
                ),
                if (bounds.maxHeight >= 92) footer(grid),
              ],
            );
          },
        );
      },
    );
  }
}

class _GridBody extends StatefulWidget {
  const _GridBody({
    required this.grid,
    required this.start,
    required this.keys,
    required this.tools,
    required this.table,
  });
  final Grid grid;
  final int start;
  final Set<String> keys;
  final RecordTools? tools;
  final TableControls? table;
  @override
  State<_GridBody> createState() => _GridBodyState();
}

class _GridBodyState extends State<_GridBody> {
  final horizontal = ScrollController();
  @override
  void dispose() {
    horizontal.dispose();
    super.dispose();
  }

  void details(int row) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _Details(
        grid: widget.grid,
        start: widget.start,
        row: row,
        keys: widget.keys,
        tools: widget.tools,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final grid = widget.grid;
    final table = widget.table;
    final layout = table?.layout ?? const ColumnLayout();
    final indices = layout.indices(grid.columns);
    final frozen =
        indices.isNotEmpty && layout.pinned == grid.columns[indices.first];
    final scaler = MediaQuery.textScalerOf(context);
    final height = math.max(50.0, scaler.scale(15) * 1.65 + 15);
    final widths = <int, double>{};
    for (final i in indices) {
      final field = grid.columns[i];
      final width = layout.widths[field] ?? 0;
      final longest = grid.rows
          .take(16)
          .fold<int>(
            field.length + (widget.keys.contains(field) ? 2 : 0),
            (n, row) => math.max(n, row[i]?.length ?? 4),
          );
      widths[i] = width > 0
          ? width
          : (longest * scaler.scale(13) + 48).clamp(104.0, 260.0);
    }
    return LayoutBuilder(
      builder: (context, bounds) {
        if (frozen && indices.length > 1) {
          final index = indices.first;
          widths[index] = math.min(
            widths[index]!,
            math.max(100, bounds.maxWidth * .52),
          );
        }
        final total = widths.values.fold(0.0, (a, b) => a + b);
        final extra =
            math.max(0.0, bounds.maxWidth - total) /
            math.max(1, indices.length);
        Widget cell(int i, String? value, bool header, Color background) {
          final title = grid.columns[i];
          final selected = table?.query.sort == title;
          final sortable =
              header && table != null && table.sortable.contains(title);
          final pinned = layout.pinned == title;
          final color = header ? ivory : context.colors.onSurface;
          final content = Container(
            width: widths[i]! + extra,
            height: height,
            decoration: BoxDecoration(
              color: pinned ? background : null,
              border: Border(
                right: BorderSide(
                  color: pinned
                      ? context.colors.primary.withValues(alpha: .65)
                      : header
                      ? const Color(0x21ffffff)
                      : context.line,
                  width: pinned ? 1.5 : .6,
                ),
              ),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            alignment: Alignment.centerLeft,
            child: value == null
                ? const LabelTag('NULL', neutral: true)
                : Row(
                    children: [
                      if (header && widget.keys.contains(title)) ...[
                        const Icon(Icons.key_rounded, color: brass, size: 14),
                        const SizedBox(width: 4),
                      ],
                      Expanded(
                        child: Text(
                          value,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: header
                                ? FontWeight.w600
                                : FontWeight.normal,
                            color: color,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      if (header && pinned)
                        const Icon(
                          Icons.push_pin_rounded,
                          size: 12,
                          color: brass,
                        ),
                      if (sortable)
                        Icon(
                          !selected
                              ? Icons.unfold_more_rounded
                              : table.query.descending
                              ? Icons.south_rounded
                              : Icons.north_rounded,
                          size: 15,
                          color: selected ? brass : const Color(0xffa6ccc1),
                        ),
                    ],
                  ),
          );
          if (!header || table == null) return content;
          return InkWell(
            onLongPress: table.editColumns,
            onTap: sortable
                ? () => table.update(table.query.toggle(title))
                : null,
            child: Semantics(
              label: sortable ? '按 $title 排序' : title,
              child: content,
            ),
          );
        }

        Widget cells(List<String?> values, Color bg, {bool header = false}) {
          final row = Row(
            children: [
              if (frozen) SizedBox(width: widths[indices.first]! + extra),
              for (final i in indices.skip(frozen ? 1 : 0))
                cell(i, values[i], header, bg),
            ],
          );
          if (!frozen) return row;
          final first = indices.first;
          // Counter-scroll the fixed cell and keep one vertical list for the entire row.
          return Stack(
            children: [
              row,
              AnimatedBuilder(
                animation: horizontal,
                child: cell(first, values[first], header, bg),
                builder: (_, child) => Transform.translate(
                  offset: Offset(
                    horizontal.hasClients ? horizontal.offset : 0,
                    0,
                  ),
                  child: child,
                ),
              ),
            ],
          );
        }

        return SingleChildScrollView(
          controller: horizontal,
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: math.max(total, bounds.maxWidth),
            child: Column(
              children: [
                if (bounds.maxHeight >= height * 1.5)
                  Material(
                    color: pine,
                    child: cells(grid.columns, pine, header: true),
                  ),
                Expanded(
                  child: ListView.builder(
                    itemCount: grid.count,
                    itemExtent: height,
                    itemBuilder: (context, i) {
                      final bg = i.isEven
                          ? context.panel
                          : context.colors.surfaceContainerLow;
                      return Material(
                        color: bg,
                        child: InkWell(
                          onTap: () => details(i),
                          child: cells(grid.rows[i], bg),
                        ),
                      );
                    },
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
    required this.tools,
  });
  final Grid grid;
  final int start, row;
  final Set<String> keys;
  final RecordTools? tools;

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
            if (widget.tools != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    widget.tools!.location,
                    style: context.type.bodySmall,
                  ),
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
            if (widget.tools != null)
              RecordActions(
                key: ValueKey(row),
                tools: widget.tools!,
                row: Map.fromIterables(grid.columns, grid.rows[row]),
              ),
          ],
        ),
      ),
    );
  }
}
