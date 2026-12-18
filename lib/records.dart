import 'package:flutter/material.dart';

import 'components.dart';
import 'database.dart';
import 'design.dart';
import 'queries.dart';
import 'statements.dart';

class RecordTools {
  const RecordTools(this.db, this.table, this.fields, this.refresh);
  final Browser db;
  final TableRef table;
  final List<FieldInfo> fields;
  final VoidCallback refresh;

  String get location =>
      '${db.profile.database} / ${table.schema} / ${table.name}';
  bool canLocate(Map<String, String?> row) {
    final keys = fields.where((f) => f.primary);
    return keys.isNotEmpty &&
        keys.every((f) => !f.binary && row[f.name] != null);
  }

  Future<void> form(BuildContext context, [Map<String, String?>? row]) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => _RecordPage(tools: this, row: row),
      ),
    );
    if (saved == true && context.mounted) {
      if (row != null) Navigator.pop(context);
      refresh();
    }
  }

  Future<void> delete(BuildContext context, Map<String, String?> row) async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        icon: Icon(
          Icons.delete_outline_rounded,
          color: context.colors.error,
          size: 32,
        ),
        title: const Text('确认删除这条记录？'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(location, style: context.type.bodySmall),
            const SizedBox(height: 16),
            for (final field in [
              ...fields.where((f) => f.primary),
              ...fields.where((f) => !f.primary).take(3),
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  '${field.name}    ${row[field.name] ?? 'NULL'}',
                  maxLines: field.primary ? null : 2,
                  overflow: field.primary ? null : TextOverflow.ellipsis,
                ),
              ),
            const SizedBox(height: 10),
            const Text('将删除 1 条记录，提交后无法撤销。'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: context.colors.error,
              foregroundColor: context.colors.onError,
            ),
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('确认删除'),
          ),
        ],
      ),
    );
    if (!context.mounted || approved != true) return;
    final plan = WritePlan.form(
      SqlBuilder(db.profile.engine),
      table,
      fields,
      Operation.delete,
      {},
      original: row,
    );
    final receipt = await db.write(
      plan,
      decide: (count) async => count == 1 && context.mounted,
    );
    if (receipt.committed && context.mounted) {
      Navigator.pop(context);
      refresh();
    }
  }
}

class RecordActions extends StatefulWidget {
  const RecordActions({super.key, required this.tools, required this.row});
  final RecordTools tools;
  final Map<String, String?> row;
  @override
  State<RecordActions> createState() => _RecordActionsState();
}

class _RecordActionsState extends State<RecordActions> {
  bool pending = false;
  String? error;

  Future<void> remove() async {
    if (pending) return;
    setState(() {
      pending = true;
      error = null;
    });
    try {
      await widget.tools.delete(context, widget.row);
    } catch (e) {
      if (mounted) setState(() => error = explain(e));
    } finally {
      if (mounted) setState(() => pending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tools = widget.tools;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (error != null) ErrorNote(error!),
          if (!tools.canLocate(widget.row))
            const Text('没有完整可用的主键，仅可新增记录')
          else
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 52),
                      foregroundColor: context.colors.error,
                      side: BorderSide(color: context.colors.error),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: pending ? null : remove,
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('删除'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: FilledButton.icon(
                    onPressed: pending
                        ? null
                        : () => tools.form(context, widget.row),
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('编辑'),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

enum _Source { input, useDefault, setNull }

class _RecordPage extends StatefulWidget {
  const _RecordPage({required this.tools, this.row});
  final RecordTools tools;
  final Map<String, String?>? row;
  @override
  State<_RecordPage> createState() => _RecordPageState();
}

class _RecordPageState extends State<_RecordPage> {
  final controls = <String, TextEditingController>{};
  final modes = <String, _Source>{};
  bool busy = false;
  bool get editing => widget.row != null;
  String? error;
  bool locked(FieldInfo field) =>
      field.generated || field.binary || (editing && field.primary);

  @override
  void initState() {
    super.initState();
    for (final field in widget.tools.fields) {
      final value = widget.row?[field.name];
      controls[field.name] = TextEditingController(text: value ?? '');
      modes[field.name] = !editing && field.hasDefault
          ? _Source.useDefault
          : value == null && field.nullable
          ? _Source.setNull
          : _Source.input;
    }
  }

  @override
  void dispose() {
    for (final c in controls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, String?> get changes {
    final result = <String, String?>{};
    for (final f in widget.tools.fields) {
      if (locked(f) || modes[f.name] == _Source.useDefault) continue;
      final value = modes[f.name] == _Source.setNull
          ? null
          : controls[f.name]!.text;
      if (!editing || value != widget.row![f.name]) result[f.name] = value;
    }
    return result;
  }

  Future<void> save() async {
    if (busy) return;
    FocusScope.of(context).unfocus();
    final tools = widget.tools;
    final values = changes;
    for (final f in tools.fields) {
      if (values.containsKey(f.name) &&
          values[f.name] == '' &&
          !f.nullable &&
          !f.hasDefault &&
          !editing) {
        setState(() => error = '请填写必填字段 ${f.name}');
        return;
      }
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final plan = WritePlan.form(
        SqlBuilder(tools.db.profile.engine),
        tools.table,
        tools.fields,
        editing ? Operation.update : Operation.insert,
        values,
        original: widget.row,
      );
      final result = await tools.db.write(
        plan,
        decide: (count) async => count == 1 && mounted,
      );
      if (mounted && result.committed) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = explain(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget entry(FieldInfo f) {
    final key = f.name;
    final disabled = locked(f);
    final selected = modes[key]!;
    final changed =
        editing &&
        !disabled &&
        (selected == _Source.setNull ? null : controls[key]!.text) !=
            widget.row![key];
    final required = !editing && !disabled && !f.nullable && !f.hasDefault;
    final multiline = f.type.toLowerCase().contains('text');
    return Panel(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                if (f.primary)
                  Icon(Icons.key_rounded, size: 18, color: context.gold),
                Text(
                  '$key${required ? ' *' : ''}',
                  style: context.type.titleMedium,
                ),
                if (changed) const LabelTag('已修改'),
                Text(f.type, style: context.type.bodySmall),
              ],
            ),
            const SizedBox(height: 10),
            if (disabled)
              Row(
                children: [
                  Icon(Icons.lock_outline, size: 17, color: context.subtle),
                  const SizedBox(width: 10),
                  Expanded(
                    child: SelectableText(
                      !editing
                          ? (f.generated ? '自动生成' : '不支持二进制输入')
                          : (widget.row![key] ?? 'NULL'),
                    ),
                  ),
                ],
              )
            else ...[
              TextField(
                key: ValueKey('field-$key'),
                controller: controls[key],
                enabled: !busy,
                autocorrect: false,
                enableSuggestions: true,
                enableIMEPersonalizedLearning: false,
                minLines: multiline ? 2 : 1,
                maxLines: multiline ? 6 : 1,
                onChanged: (_) => setState(() {
                  modes[key] = _Source.input;
                  error = null;
                }),
                decoration: InputDecoration(
                  hintText: switch (selected) {
                    _Source.setNull => 'NULL',
                    _Source.useDefault => '使用数据库默认值',
                    _Source.input => '输入 $key',
                  },
                ),
              ),
              if (f.nullable || (!editing && f.hasDefault))
                Wrap(
                  spacing: 10,
                  children: [
                    if (f.nullable)
                      FilterChip(
                        label: const Text('设为 NULL'),
                        selected: selected == _Source.setNull,
                        onSelected: busy
                            ? null
                            : (v) => setState(() {
                                if (v) controls[key]!.clear();
                                modes[key] = v
                                    ? _Source.setNull
                                    : _Source.input;
                              }),
                      ),
                    if (!editing && f.hasDefault)
                      FilterChip(
                        label: const Text('默认值'),
                        selected: selected == _Source.useDefault,
                        onSelected: busy
                            ? null
                            : (v) => setState(() {
                                if (v) controls[key]!.clear();
                                modes[key] = v
                                    ? _Source.useDefault
                                    : _Source.input;
                              }),
                      ),
                  ],
                ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tools = widget.tools;
    final diff = changes;
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: AppBar(title: Text(editing ? '编辑记录' : '新增记录')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
            children: [
              Text(tools.location, style: context.type.bodySmall),
              for (final field in tools.fields) ...[
                const SizedBox(height: 14),
                entry(field),
              ],
              if (editing && diff.isNotEmpty) ...[
                const SizedBox(height: 18),
                Text('变更预览', style: context.type.titleMedium),
                for (final e in diff.entries)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      '${e.key}    ${widget.row![e.key] ?? 'NULL'}  →  ${e.value ?? 'NULL'}',
                    ),
                  ),
              ],
            ],
          ),
        ),
        bottomNavigationBar: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (error != null)
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 92),
                    child: SingleChildScrollView(child: ErrorNote(error!)),
                  ),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: busy ? null : () => Navigator.pop(context),
                        child: const Text('取消'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: FilledButton.icon(
                        onPressed: busy || editing && diff.isEmpty
                            ? null
                            : save,
                        icon: Icon(
                          editing ? Icons.check_rounded : Icons.add_rounded,
                        ),
                        label: Text(
                          busy
                              ? '保存中…'
                              : editing
                              ? '保存修改'
                              : '确认新增',
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
