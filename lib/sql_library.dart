import 'package:flutter/material.dart';

import 'components.dart';
import 'design.dart';
import 'sql_notebook.dart';

Future<bool> favoriteDialog(
  BuildContext context,
  SqlNotebook notebook,
  String sql, {
  SqlEntry? existing,
}) async {
  return await showDialog<bool>(
        context: context,
        builder: (_) => _FavoriteDialog(notebook, sql, existing),
      ) ??
      false;
}

class _FavoriteDialog extends StatefulWidget {
  const _FavoriteDialog(this.notebook, this.sql, this.existing);
  final SqlNotebook notebook;
  final String sql;
  final SqlEntry? existing;
  @override
  State<_FavoriteDialog> createState() => _FavoriteState();
}

class _FavoriteState extends State<_FavoriteDialog> {
  late final name = TextEditingController(text: widget.existing?.title);
  late final folder = TextEditingController(text: widget.existing?.group);
  late final sql = TextEditingController(text: widget.sql);
  bool saving = false;
  String? error;
  @override
  void dispose() {
    name.dispose();
    folder.dispose();
    sql.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (saving) return;
    if (name.text.trim().isEmpty || sql.text.trim().isEmpty) {
      setState(() => error = '请填写收藏名称和 SQL');
      return;
    }
    setState(() => saving = true);
    try {
      await widget.notebook.favorite(
        sql.text,
        name.text,
        group: folder.text,
        id: widget.existing?.id,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() {
          saving = false;
          error = '未能保存收藏，请检查本机安全存储';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    backgroundColor: context.panel,
    insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
    title: Text(widget.existing == null ? '收藏 SQL' : '编辑收藏'),
    content: SizedBox(
      width: 480,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 6),
          TextField(
            controller: name,
            autofocus: widget.existing == null,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: '收藏名称',
              hintText: '例如  本月订单',
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: folder,
            decoration: const InputDecoration(labelText: '分组（可选）'),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: sql,
            minLines: 3,
            maxLines: 7,
            autocorrect: false,
            enableIMEPersonalizedLearning: false,
            smartQuotesType: SmartQuotesType.disabled,
            smartDashesType: SmartDashesType.disabled,
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 14,
              height: 1.5,
            ),
            decoration: const InputDecoration(labelText: 'SQL 内容'),
          ),
          if (error != null) ErrorNote(error!),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: saving ? null : () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(onPressed: saving ? null : save, child: const Text('保存收藏')),
    ],
  );
}

class SqlLibraryPage extends StatefulWidget {
  const SqlLibraryPage({
    super.key,
    required this.notebook,
    required this.database,
    required this.initial,
    required this.activeDraft,
    required this.onDraftDeleted,
  });
  final SqlNotebook notebook;
  final String database;
  final Shelf initial;
  final String activeDraft;
  final VoidCallback onDraftDeleted;

  @override
  State<SqlLibraryPage> createState() => _LibraryState();
}

class _LibraryState extends State<SqlLibraryPage> {
  late Shelf shelf = widget.initial;
  late Future<List<SqlEntry>> entries = widget.notebook.list(shelf);
  final search = TextEditingController();
  String filter = '';
  String? group;
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  void refresh() {
    final next = widget.notebook.list(shelf);
    setState(() {
      entries = next;
    });
  }

  void select(Shelf next) {
    if (next == shelf) return;
    shelf = next;
    search.clear();
    filter = '';
    group = null;
    refresh();
  }

  Future<void> remove([SqlEntry? entry]) async {
    final all = entry == null;
    final label = all ? '清空历史' : '删除${shelf.label}';
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('$label？'),
        content: Text(
          all
              ? '将清空此连接当前数据库的全部 SQL 执行历史。'
              : shelf == Shelf.drafts && entry.id == widget.activeDraft
              ? '删除当前草稿将同时重置编辑区，无法撤销。'
              : '将从本机移除「${entry.title}」，无法撤销。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('确认删除'),
          ),
        ],
      ),
    );
    if (!mounted || confirm != true) return;
    try {
      if (entry == null) {
        await widget.notebook.clear(Shelf.history);
      } else {
        await widget.notebook.remove(shelf, entry.id);
        if (shelf == Shelf.drafts && entry.id == widget.activeDraft) {
          widget.onDraftDeleted();
        }
      }
      if (mounted) {
        group = null;
        refresh();
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('无法更新本机安全存储')));
      }
    }
  }

  Future<void> edit(SqlEntry entry) async {
    final favorite = shelf == Shelf.favorites;
    final saved = await favoriteDialog(
      context,
      widget.notebook,
      entry.sql,
      existing: favorite ? entry : null,
    );
    if (!mounted || !saved) return;
    if (favorite) {
      group = null;
      refresh();
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('已保存收藏')));
  }

  String stamp(DateTime d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)}  ${two(d.hour)}:${two(d.minute)}';
  }

  Widget tile(SqlEntry entry) {
    final favorite = shelf == Shelf.favorites;
    final icon = switch (shelf) {
      Shelf.favorites => Icons.star_rounded,
      Shelf.history => Icons.history_rounded,
      Shelf.drafts => Icons.edit_note_rounded,
    };
    return Panel(
      child: InkWell(
        onTap: () => Navigator.pop(context, entry),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 10, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    icon,
                    color: favorite ? context.gold : context.colors.primary,
                    size: 19,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      entry.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.type.titleMedium,
                    ),
                  ),
                  IconButton(
                    onPressed: () => edit(entry),
                    tooltip: favorite ? '编辑收藏' : '加入收藏',
                    icon: Icon(
                      favorite
                          ? Icons.edit_outlined
                          : Icons.star_border_rounded,
                      size: 21,
                    ),
                  ),
                  IconButton(
                    onPressed: () => remove(entry),
                    tooltip: '删除${shelf.label}',
                    icon: const Icon(Icons.delete_outline_rounded, size: 21),
                  ),
                ],
              ),
              Text(
                entry.sql,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 14,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 10,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (entry.group.isNotEmpty) LabelTag(entry.group),
                  if (shelf == Shelf.drafts && entry.id == widget.activeDraft)
                    const LabelTag('当前草稿'),
                  Text(stamp(entry.time), style: context.type.bodySmall),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget list(List<SqlEntry> all) {
    final groups = all.map((e) => e.group).where((g) => g.isNotEmpty).toSet();
    final visible = all
        .where((e) => (group == null || group == e.group) && e.matches(filter))
        .toList();
    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: search,
                onChanged: (s) => setState(() => filter = s),
                autocorrect: false,
                decoration: InputDecoration(
                  hintText: '搜索名称、分组或 SQL',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: filter.isEmpty
                      ? null
                      : IconButton(
                          onPressed: () {
                            search.clear();
                            setState(() => filter = '');
                          },
                          tooltip: '清空搜索',
                          icon: const Icon(Icons.clear),
                        ),
                ),
              ),
              if (shelf == Shelf.favorites && groups.isNotEmpty)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final item in <String?>[null, ...groups])
                        Padding(
                          padding: const EdgeInsets.only(top: 8, right: 8),
                          child: ChoiceChip(
                            label: Text(item ?? '全部'),
                            showCheckmark: false,
                            selected: group == item,
                            onSelected: (_) => setState(() => group = item),
                          ),
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: 12),
              Text(
                '${visible.length} 条 · 点击放入编辑区，不会自动执行',
                style: context.type.bodySmall,
              ),
              const SizedBox(height: 10),
            ],
          ),
        ),
        if (visible.isEmpty)
          SliverToBoxAdapter(
            child: Notice(all.isEmpty ? '还没有${shelf.label}记录' : '没有匹配的 SQL'),
          ),
        SliverList.builder(
          itemCount: visible.length,
          itemBuilder: (_, i) => Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: tile(visible[i]),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: ScreenTitle('SQL 资料库', widget.database),
      actions: [
        if (shelf == Shelf.history)
          TextButton(onPressed: () => remove(), child: const Text('清空历史')),
      ],
    ),
    body: SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 760),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SegmentedButton<Shelf>(
                segments: [
                  for (final s in Shelf.values)
                    ButtonSegment(value: s, label: Text(s.label)),
                ],
                showSelectedIcon: false,
                selected: {shelf},
                onSelectionChanged: (set) => select(set.first),
              ),
              const SizedBox(height: 14),
              Expanded(
                child: DataView(future: entries, retry: refresh, builder: list),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
