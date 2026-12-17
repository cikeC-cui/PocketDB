import 'package:flutter/material.dart';

import 'components.dart';
import 'database.dart';
import 'queries.dart';
import 'results.dart';

class CatalogPage extends StatefulWidget {
  const CatalogPage({super.key, required this.db, required this.initial});
  final Browser db;
  final List<TableRef> initial;

  @override
  State<CatalogPage> createState() => _CatalogPageState();
}

class _CatalogPageState extends State<CatalogPage> {
  late Future<List<TableRef>> catalog = Future.value(widget.initial);
  final search = TextEditingController();
  String filter = '';

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  void refresh() => setState(() => catalog = widget.db.tables());

  @override
  Widget build(BuildContext context) {
    final p = widget.db.profile;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: '断开连接',
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.logout_rounded),
        ),
        title: Text(p.database, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: '刷新表列表',
            onPressed: refresh,
            icon: const Icon(Icons.refresh),
          ),
          TextButton.icon(
            onPressed: () => openEditor(context, widget.db),
            icon: const Icon(Icons.terminal),
            label: const Text('SQL'),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: SafeArea(
        child: DataView(
          future: catalog,
          retry: refresh,
          builder: (tables) {
            final visible = tables
                .where(
                  (t) => '${t.schema}.${t.name}'.toLowerCase().contains(filter),
                )
                .toList();
            return CustomScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(18, 6, 18, 8),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              p.tls ? Icons.lock_outline : Icons.lock_open,
                              size: 16,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '${p.engine.title}  ·  ${p.address}',
                                style: theme.textTheme.bodyMedium,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        TextField(
                          controller: search,
                          autocorrect: false,
                          decoration: InputDecoration(
                            hintText: '搜索表名或模式',
                            prefixIcon: const Icon(Icons.search),
                            suffixIcon: filter.isEmpty
                                ? null
                                : IconButton(
                                    tooltip: '清空搜索',
                                    icon: const Icon(Icons.clear),
                                    onPressed: () {
                                      search.clear();
                                      setState(() => filter = '');
                                    },
                                  ),
                          ),
                          onChanged: (value) => setState(
                            () => filter = value.trim().toLowerCase(),
                          ),
                        ),
                        const SizedBox(height: 20),
                        Text(
                          '表与视图  ·  ${visible.length}',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (visible.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Notice(
                      filter.isEmpty ? '此账号下没有可见的表或视图' : '没有匹配的表或视图',
                    ),
                  ),
                SliverList.builder(
                  itemCount: visible.length,
                  itemBuilder: (context, index) {
                    final t = visible[index];
                    return ListTile(
                      leading: CircleAvatar(
                        backgroundColor: theme.colorScheme.primaryContainer,
                        foregroundColor: theme.colorScheme.onPrimaryContainer,
                        child: Icon(
                          t.view
                              ? Icons.view_agenda_outlined
                              : Icons.table_chart_outlined,
                          size: 20,
                        ),
                      ),
                      title: Text(
                        t.name,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text('${t.schema}  ·  ${t.view ? '视图' : '表'}'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () {
                        FocusScope.of(context).unfocus();
                        Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => _TablePage(db: widget.db, table: t),
                          ),
                        );
                      },
                    );
                  },
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _TablePage extends StatefulWidget {
  const _TablePage({required this.db, required this.table});
  final Browser db;
  final TableRef table;

  @override
  State<_TablePage> createState() => _TablePageState();
}

class _TablePageState extends State<_TablePage> {
  late Future<List<FieldInfo>> fields = widget.db.describe(widget.table);

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    child: Scaffold(
      appBar: AppBar(
        title: Text(widget.table.name, overflow: TextOverflow.ellipsis),
        bottom: const TabBar(
          tabs: [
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
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${widget.table.schema}  ·  ${columns.length} 个字段',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () => openEditor(context, widget.db, sql),
                        icon: const Icon(Icons.terminal),
                        label: const Text('编辑 SQL'),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      Results(
                        load: (page) =>
                            widget.db.browse(widget.table, columns, page),
                      ),
                      ListView.separated(
                        itemCount: columns.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final column = columns[index];
                          return ListTile(
                            leading: Icon(
                              column.primary
                                  ? Icons.key
                                  : Icons.view_column_outlined,
                              color: column.primary
                                  ? Theme.of(context).colorScheme.primary
                                  : null,
                            ),
                            title: SelectableText(column.name),
                            subtitle: Text(
                              '${column.type}  ·  ${column.nullable ? '可空' : '非空'}${column.primary ? '  ·  主键' : ''}',
                            ),
                          );
                        },
                      ),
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
