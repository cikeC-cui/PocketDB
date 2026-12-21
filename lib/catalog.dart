import 'package:flutter/material.dart';

import 'components.dart';
import 'database.dart';
import 'database_picker.dart';
import 'design.dart';
import 'editor.dart';
import 'queries.dart';
import 'results.dart';
import 'records.dart';
import 'write_controls.dart';
import 'table_controls.dart';
import 'table_query.dart';

class CatalogPage extends StatefulWidget {
  const CatalogPage({
    super.key,
    required this.db,
    required this.initial,
    this.onSelected,
  });
  final Browser db;
  final Future<void> Function(Browser db, List<TableRef> tables)? onSelected;
  final List<TableRef> initial;

  @override
  State<CatalogPage> createState() => _CatalogPageState();
}

enum _Kind { all, table, view }

class _CatalogPageState extends State<CatalogPage> {
  late Browser db = widget.db;
  bool switching = false;
  late Future<List<TableRef>> catalog = Future.value(widget.initial);
  final search = TextEditingController();
  String filter = '';
  _Kind kind = _Kind.all;

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  void refresh() => setState(() => catalog = db.tables());

  Future<void> switchDatabase() async {
    if (switching) return;
    FocusScope.of(context).unfocus();
    final name = await chooseDatabase(context, db);
    if (!mounted || name == null || name == db.profile.database) return;
    setState(() => switching = true);
    try {
      final next = db.atDatabase(name);
      final tables = await next.tables();
      if (!mounted) return;
      setState(() {
        db = next;
        search.clear();
        filter = '';
        kind = _Kind.all;
        catalog = Future.value(tables);
      });
      await widget.onSelected?.call(next, tables);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(explain(e))));
      }
    } finally {
      if (mounted) setState(() => switching = false);
    }
  }

  Widget banner(BuildContext context, List<TableRef> tables) {
    final p = db.profile;
    final compact = MediaQuery.sizeOf(context).height < 460;
    return ForestBanner(
      padding: EdgeInsets.fromLTRB(16, compact ? 6 : 16, 8, compact ? 6 : 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconButton(
                tooltip: '返回我的连接',
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.arrow_back_rounded, color: ivory),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.database,
                      style: context.type.titleLarge?.copyWith(color: ivory),
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                    ),
                    if (!compact)
                      Text(
                        p.engine.title,
                        style: const TextStyle(
                          color: Color(0xffc5ded3),
                          fontSize: 13,
                        ),
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '切换数据库',
                onPressed: switching ? null : switchDatabase,
                icon: const Icon(Icons.swap_horiz_rounded, color: brass),
              ),
              if (compact)
                IconButton(
                  tooltip: '编辑 SQL',
                  icon: const Icon(Icons.terminal_rounded, color: brass),
                  onPressed: () => openEditor(context, db, tables: tables),
                ),
              IconButton(
                tooltip: '刷新表列表',
                onPressed: refresh,
                icon: const Icon(Icons.refresh_rounded, color: ivory),
              ),
              IconButton(
                tooltip: '断开连接',
                onPressed: () => Navigator.pop(context, true),
                icon: const Icon(Icons.logout_rounded, color: ivory),
              ),
            ],
          ),
          if (!compact) const SizedBox(height: 14),
          if (!compact)
            Row(
              children: [
                const SizedBox(width: 2),
                Icon(
                  p.tls ? Icons.lock_outline_rounded : Icons.lock_open_rounded,
                  color: brass,
                  size: 15,
                ),
                const SizedBox(width: 6),
                Text(
                  p.tls ? 'TLS' : '未加密',
                  style: const TextStyle(
                    color: brass,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    p.address,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: ivory,
                      fontSize: 13,
                      letterSpacing: .2,
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget tabs(List<TableRef> tables) {
    final n = tables.where((t) => t.view).length;
    final labels = {
      _Kind.all: '全部  ${tables.length}',
      _Kind.table: '表  ${tables.length - n}',
      _Kind.view: '视图  $n',
    };
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final k in _Kind.values)
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: ChoiceChip(
                label: Text(labels[k]!),
                selected: k == kind,
                showCheckmark: false,
                selectedColor: context.dark
                    ? context.colors.primaryContainer
                    : pine,
                backgroundColor: context.panel,
                side: BorderSide(
                  color: kind == k ? Colors.transparent : context.line,
                ),
                labelStyle: TextStyle(
                  color: kind == k ? ivory : context.subtle,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
                shape: const StadiumBorder(),
                onSelected: (_) => setState(() => kind = k),
              ),
            ),
        ],
      ),
    );
  }

  Widget list(List<TableRef> tables) {
    final compact = MediaQuery.sizeOf(context).height < 460;
    final matching = tables
        .where((t) => '${t.schema}.${t.name}'.toLowerCase().contains(filter))
        .toList();
    final visible = matching
        .where((t) => kind == _Kind.all || t.view == (kind == _Kind.view))
        .toList();
    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              banner(context, tables),
              SizedBox(height: compact ? 4 : 18),
              if (!compact)
                Row(
                  children: [
                    Expanded(
                      child: Text('数据目录', style: context.type.titleLarge),
                    ),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xff0c7058),
                        foregroundColor: ivory,
                        minimumSize: const Size(0, 42),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                      ),
                      onPressed: () => openEditor(context, db, tables: tables),
                      icon: const Icon(Icons.terminal_rounded, size: 20),
                      label: const Text('编辑 SQL'),
                    ),
                  ],
                ),
              const SizedBox(height: 6),
              TextField(
                controller: search,
                autocorrect: false,
                decoration: InputDecoration(
                  hintText: '搜索表名或模式',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: filter.isEmpty
                      ? null
                      : IconButton(
                          tooltip: '清空搜索',
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () {
                            search.clear();
                            setState(() => filter = '');
                          },
                        ),
                ),
                onChanged: (s) =>
                    setState(() => filter = s.trim().toLowerCase()),
              ),
              const SizedBox(height: 8),
              tabs(matching),
              const SizedBox(height: 10),
            ],
          ),
        ),
        if (visible.isEmpty)
          SliverToBoxAdapter(
            child: Notice(
              tables.isEmpty ? '当前账号下没有可见的表或视图' : '没有匹配的表或视图',
              icon: Icons.search_off_rounded,
            ),
          ),
        SliverList.builder(
          itemCount: visible.length,
          itemBuilder: (context, i) {
            final t = visible[i];
            return Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: Panel(
                radius: 16,
                child: ListTile(
                  contentPadding: const EdgeInsets.fromLTRB(14, 4, 12, 4),
                  leading: Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: t.view
                          ? context.goldTint
                          : context.colors.primaryContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      t.view ? Icons.layers_outlined : Icons.grid_on_rounded,
                      color: t.view ? context.gold : context.colors.primary,
                      size: 21,
                    ),
                  ),
                  title: Text(t.name, style: context.type.titleMedium),
                  subtitle: Text(
                    '${t.schema}  ·  ${t.view ? '视图' : '表'}',
                    style: context.type.bodySmall,
                  ),
                  trailing: Icon(
                    Icons.chevron_right_rounded,
                    color: context.subtle,
                    size: 20,
                  ),
                  onTap: () {
                    FocusScope.of(context).unfocus();
                    Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            _TablePage(db: db, table: t, tables: tables),
                      ),
                    );
                  },
                ),
              ),
            );
          },
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 10)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 800),
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 0),
          child: switching
              ? const Center(
                  child: CircularProgressIndicator(semanticsLabel: '正在切换数据库'),
                )
              : DataView(future: catalog, retry: refresh, builder: list),
        ),
      ),
    ),
  );
}

class _TablePage extends StatefulWidget {
  const _TablePage({
    required this.db,
    required this.table,
    required this.tables,
  });
  final List<TableRef> tables;
  final Browser db;
  final TableRef table;
  @override
  State<_TablePage> createState() => _TablePageState();
}

class _TablePageState extends State<_TablePage> {
  bool writable = false;
  TableQuery query = const TableQuery();
  ColumnLayout layout = const ColumnLayout();

  Future<void> filters(List<FieldInfo> columns) async {
    final next = await tableSheet<TableQuery>(
      context,
      FilterSheet(query, columns),
    );
    if (mounted && next != null) setState(() => query = next);
  }

  Future<void> manage(List<FieldInfo> columns) async {
    final next = await tableSheet<ColumnLayout>(
      context,
      ColumnsSheet(layout, columns),
    );
    if (mounted && next != null) setState(() => layout = next);
  }

  int revision = 0;
  void refresh() {
    if (!mounted) return;
    setState(() => revision++);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('已提交，正在刷新数据')));
  }

  late Future<List<FieldInfo>> fields = widget.db.describe(widget.table);

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    child: Scaffold(
      appBar: AppBar(
        title: ScreenTitle(
          widget.table.name,
          '${widget.db.profile.database}  /  ${widget.table.schema}',
        ),
        actions: [
          if (widget.table.view)
            const Padding(
              padding: EdgeInsets.only(right: 16),
              child: LabelTag('只读视图'),
            )
          else
            WriteModeButton(
              enabled: writable,
              onChanged: (v) => setState(() => writable = v),
            ),
        ],
        bottom: TabBar(
          dividerColor: context.line,
          indicatorSize: TabBarIndicatorSize.label,
          labelStyle: context.type.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
          unselectedLabelStyle: context.type.bodyLarge,
          tabs: const [
            Tab(text: '数据'),
            Tab(text: '字段'),
          ],
        ),
      ),
      body: SafeArea(
        child: DataView(
          future: fields,
          retry: () =>
              setState(() => fields = widget.db.describe(widget.table)),
          builder: (columns) {
            final sql = SqlBuilder(
              widget.db.profile.engine,
            ).select(widget.table, columns);
            final tools = writable && !widget.table.view
                ? RecordTools(widget.db, widget.table, columns, refresh)
                : null;
            final options = query;
            final controls = TableControls(
              name: widget.table.name,
              query: options,
              layout: layout,
              sortable: {
                for (final f in columns)
                  if (!f.binary) f.name,
              },
              update: (next) => setState(() => query = next),
              editColumns: () => manage(columns),
              count: () => widget.db.countRows(widget.table, columns, options),
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      TextButton.icon(
                        onPressed: () => filters(columns),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 48),
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                        ),
                        icon: const Icon(Icons.filter_alt_outlined, size: 19),
                        label: const Text('筛选'),
                      ),
                      Tooltip(
                        message: '管理列',
                        child: TextButton.icon(
                          onPressed: () => manage(columns),
                          icon: const Icon(
                            Icons.view_column_outlined,
                            size: 19,
                          ),
                          style: TextButton.styleFrom(
                            minimumSize: const Size(0, 48),
                            padding: const EdgeInsets.symmetric(horizontal: 5),
                          ),
                          label: const Text('列'),
                        ),
                      ),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 48),
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                        ),
                        onPressed: () => openEditor(
                          context,
                          widget.db,
                          tables: widget.tables,
                          sql: sql,
                          onWrite: refresh,
                          table: widget.table,
                          fields: columns,
                        ),
                        icon: const Icon(Icons.terminal_rounded, size: 19),
                        label: const Text('编辑 SQL'),
                      ),
                      if (tools != null)
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 38),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                          ),
                          onPressed: () => tools.form(context),
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('新增'),
                        ),
                    ],
                  ),
                ),
                if (options.rules.isNotEmpty ||
                    options.sort != null ||
                    layout.hidden.isNotEmpty ||
                    layout.pinned != null)
                  SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        if (options.rules.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: InputChip(
                              label: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 195,
                                ),
                                child: Text(
                                  options.rules
                                      .map((r) => r.description)
                                      .join(options.matchAny ? ' 或 ' : ' 且 '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              onPressed: () => filters(columns),
                              onDeleted: () => setState(
                                () => query = query.filtered([], false),
                              ),
                              deleteButtonTooltipMessage: '清空筛选',
                            ),
                          ),
                        if (options.sort != null)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: InputChip(
                              label: Text(
                                '${options.sort} ${options.descending ? '降序' : '升序'}',
                              ),
                              deleteButtonTooltipMessage: '清除排序',
                              onDeleted: () => setState(
                                () => query = TableQuery(
                                  rules: query.rules,
                                  matchAny: query.matchAny,
                                  size: query.size,
                                ),
                              ),
                            ),
                          ),
                        if (layout.hidden.isNotEmpty || layout.pinned != null)
                          ActionChip(
                            label: Text(
                              '显示 ${columns.length - layout.hidden.length}/${columns.length} 列',
                            ),
                            onPressed: () => manage(columns),
                          ),
                      ],
                    ),
                  ),
                Expanded(
                  child: TabBarView(
                    physics: const NeverScrollableScrollPhysics(),
                    children: [
                      Results(
                        tools: tools,
                        table: controls,
                        revision: revision,
                        load: (page) => widget.db.browse(
                          widget.table,
                          columns,
                          page,
                          options: options,
                        ),
                        keys: columns
                            .where((c) => c.primary)
                            .map((c) => c.name)
                            .toSet(),
                      ),
                      _Fields(columns),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}

class _Fields extends StatelessWidget {
  const _Fields(this.columns);
  final List<FieldInfo> columns;
  @override
  Widget build(BuildContext context) {
    if (columns.isEmpty) return const Notice('没有可见的字段');
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      itemCount: columns.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final c = columns[index];
        return Panel(
          radius: 16,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: c.primary
                        ? context.goldTint
                        : context.colors.primaryContainer,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(
                    c.primary ? Icons.key_rounded : Icons.view_column_outlined,
                    color: c.primary ? context.gold : context.colors.primary,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SelectableText(c.name, style: context.type.titleMedium),
                      const SizedBox(height: 5),
                      SelectableText(
                        c.type,
                        style: TextStyle(
                          fontSize: 14,
                          color: context.subtle,
                          fontFamily: 'monospace',
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          if (c.primary) const LabelTag('主键', warm: true),
                          LabelTag(
                            c.nullable ? '可空' : '非空',
                            neutral: c.nullable,
                          ),
                        ],
                      ),
                    ],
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
