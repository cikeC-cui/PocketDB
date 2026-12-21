import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'components.dart';
import 'design.dart';
import 'queries.dart';
import 'table_query.dart';

Future<T?> tableSheet<T>(BuildContext context, Widget sheet) =>
    showModalBottomSheet<T>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
          child: sheet is ColumnsSheet && !c.largeText
              ? SizedBox(
                  height: (206.0 + sheet.fields.length * 58.0).clamp(
                    0.0,
                    MediaQuery.sizeOf(c).height * .85,
                  ),
                  child: sheet,
                )
              : FractionallySizedBox(heightFactor: .88, child: sheet),
        ),
      ),
    );

class FilterSheet extends StatefulWidget {
  const FilterSheet(this.query, this.fields, {super.key});
  final TableQuery query;
  final List<FieldInfo> fields;
  @override
  State<FilterSheet> createState() => _FilterSheetState();
}

class _RuleInput {
  _RuleInput(FilterRule rule)
    : field = rule.field,
      op = rule.op,
      value = TextEditingController(text: rule.value),
      end = TextEditingController(text: rule.end);
  String field;
  Operator op;
  final TextEditingController value, end;
  FilterRule get rule => FilterRule(field, op, value.text, end.text);
  void dispose() {
    value.dispose();
    end.dispose();
  }
}

class _FilterSheetState extends State<FilterSheet> {
  late final fields = widget.fields.where((f) => !f.binary).toList();
  late final rules = widget.query.rules.map(_RuleInput.new).toList();
  late bool any = widget.query.matchAny;
  String? error;
  final scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    if (rules.isEmpty && fields.isNotEmpty) {
      rules.add(_RuleInput(FilterRule(fields.first.name, Operator.equal)));
    }
  }

  @override
  void dispose() {
    for (final r in rules) {
      r.dispose();
    }
    scroll.dispose();
    super.dispose();
  }

  void apply() {
    try {
      final current = rules.map((r) => r.rule).toList();
      for (final item in current) {
        item.validate();
      }
      Navigator.pop(context, widget.query.filtered(current, any));
    } on QueryIssue catch (e) {
      setState(() => error = e.message);
    }
  }

  void add() {
    final field = fields.firstWhere(
      (f) => !rules.any((r) => r.field == f.name),
      orElse: () => fields.first,
    );
    setState(
      () => rules.add(_RuleInput(FilterRule(field.name, Operator.equal))),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (scroll.hasClients) scroll.jumpTo(scroll.position.maxScrollExtent);
    });
  }

  void dates(_RuleInput r, int first, int last) {
    final now = DateTime.now();
    final day = DateTime(now.year, now.month, now.day);
    setState(() {
      r.value.text = dateText(DateTime(day.year, day.month, day.day - first));
      r.end.text = dateText(DateTime(day.year, day.month, day.day - last));
    });
  }

  Widget dateButton(TextEditingController c, String title) => OutlinedButton(
    onPressed: () async {
      final selected = await showDatePicker(
        context: context,
        initialDate: DateTime.tryParse(c.text) ?? DateTime.now(),
        firstDate: DateTime(1000),
        lastDate: DateTime(9999, 12, 31),
      );
      if (mounted && selected != null) {
        setState(() => c.text = dateText(selected));
      }
    },
    child: Text(c.text.isEmpty ? title : c.text),
  );

  Widget entry(_RuleInput r, int i) {
    final field = DropdownButtonFormField<String>(
      initialValue: r.field,
      isExpanded: true,
      decoration: const InputDecoration(labelText: '字段'),
      items: [
        for (final f in fields)
          DropdownMenuItem(
            value: f.name,
            child: Text(f.name, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (v) => setState(() => r.field = v!),
    );
    final operator = DropdownButtonFormField<Operator>(
      initialValue: r.op,
      isExpanded: true,
      decoration: const InputDecoration(labelText: '条件'),
      items: [
        for (final op in Operator.values)
          DropdownMenuItem(
            value: op,
            child: Text(op.label, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (v) => setState(() {
        if (r.op == Operator.dates || v == Operator.dates) {
          r.value.clear();
          r.end.clear();
        }
        r.op = v!;
        error = null;
      }),
    );
    return Padding(
      key: ObjectKey(r),
      padding: const EdgeInsets.only(bottom: 12),
      child: Panel(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 2, 14, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('条件 ${i + 1}', style: context.type.titleSmall),
                  ),
                  IconButton(
                    tooltip: '移除条件',
                    onPressed: () {
                      setState(() {
                        rules.remove(r);
                        error = null;
                      });
                      r.dispose();
                    },
                    icon: const Icon(Icons.close_rounded, size: 19),
                  ),
                ],
              ),
              if (context.largeText) ...[
                field,
                const SizedBox(height: 12),
                operator,
              ] else
                Row(
                  children: [
                    Expanded(child: field),
                    const SizedBox(width: 10),
                    Expanded(child: operator),
                  ],
                ),
              if (!r.op.unary) const SizedBox(height: 14),
              if (r.op == Operator.dates) ...[
                Wrap(
                  spacing: 5,
                  children: [
                    TextButton(
                      onPressed: () => dates(r, 0, 0),
                      child: const Text('今天'),
                    ),
                    TextButton(
                      onPressed: () => dates(r, 1, 1),
                      child: const Text('昨天'),
                    ),
                    TextButton(
                      onPressed: () => dates(r, 6, 0),
                      child: const Text('最近 7 天'),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    dateButton(r.value, '开始日期'),
                    dateButton(r.end, '结束日期'),
                  ],
                ),
              ] else if (!r.op.unary) ...[
                TextField(
                  controller: r.value,
                  autocorrect: false,
                  enableIMEPersonalizedLearning: false,
                  decoration: InputDecoration(
                    labelText: r.op == Operator.range ? '起始值' : '筛选值',
                    hintText: r.op == Operator.anyOf ? '用逗号隔开多个值' : null,
                  ),
                ),
                if (r.op == Operator.range) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: r.end,
                    autocorrect: false,
                    enableIMEPersonalizedLearning: false,
                    decoration: const InputDecoration(labelText: '结束值'),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListView(
    controller: scroll,
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 22),
    children: [
      Row(
        children: [
          Expanded(child: Text('筛选数据', style: context.type.titleLarge)),
          TextButton(
            onPressed: () =>
                Navigator.pop(context, widget.query.filtered([], false)),
            child: const Text('清空筛选'),
          ),
        ],
      ),
      const SizedBox(height: 10),
      if (fields.isEmpty)
        const Notice('当前表没有可筛选的字段')
      else ...[
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('全部满足')),
            ButtonSegment(value: true, label: Text('任一满足')),
          ],
          selected: {any},
          onSelectionChanged: (v) => setState(() => any = v.first),
        ),
        const SizedBox(height: 16),
        for (int i = 0; i < rules.length; i++) entry(rules[i], i),
        OutlinedButton.icon(
          onPressed: add,
          icon: const Icon(Icons.add),
          label: const Text('添加条件'),
        ),
      ],
      if (error != null) ErrorNote(error!),
      const SizedBox(height: 14),
      PrimaryAction('应用筛选', Icons.filter_alt_outlined, onTap: apply),
    ],
  );
}

class ColumnLayout {
  const ColumnLayout({
    this.hidden = const {},
    this.pinned,
    this.widths = const {},
  });
  final Set<String> hidden;
  final String? pinned;
  final Map<String, double> widths;

  List<int> indices(List<String> names) {
    final visible = [
      for (var i = 0; i < names.length; i++)
        if (!hidden.contains(names[i])) i,
    ];
    final pin = names.indexWhere((n) => n == pinned);
    if (visible.remove(pin)) visible.insert(0, pin);
    return visible.isEmpty ? List.generate(names.length, (i) => i) : visible;
  }
}

class ColumnsSheet extends StatefulWidget {
  const ColumnsSheet(this.layout, this.fields, {super.key});
  final ColumnLayout layout;
  final List<FieldInfo> fields;
  @override
  State<ColumnsSheet> createState() => _ColumnsState();
}

class _ColumnsState extends State<ColumnsSheet> {
  late final hidden = widget.layout.hidden.toSet();
  late final widths = Map.of(widget.layout.widths);
  late String? pin = widget.layout.pinned;
  static final sizes = <double, String>{0: '自动', 100: '窄', 180: '中', 280: '宽'};

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
    child: Column(
      children: [
        Row(
          children: [
            Expanded(child: Text('管理列', style: context.type.titleLarge)),
            TextButton(
              onPressed: () => setState(() {
                hidden.clear();
                widths.clear();
                pin = null;
              }),
              child: const Text('全部重置'),
            ),
          ],
        ),
        Text('勾选显示列，图钉固定一列，长按表头也可设置。', style: context.type.bodySmall),
        const SizedBox(height: 12),
        Expanded(
          child: ListView.separated(
            itemCount: widget.fields.length,
            separatorBuilder: (_, _) => const Divider(),
            itemBuilder: (context, i) {
              final name = widget.fields[i].name;
              final off = hidden.contains(name);
              return Row(
                children: [
                  Checkbox(
                    value: !off,
                    onChanged: (v) => setState(() {
                      if (v!) {
                        hidden.remove(name);
                      } else {
                        hidden.add(name);
                        if (pin == name) pin = null;
                      }
                    }),
                  ),
                  Expanded(child: Text(name, style: context.type.bodyMedium)),
                  DropdownButton<double>(
                    value: widths[name] ?? 0,
                    underline: const SizedBox.shrink(),
                    items: [
                      for (final e in sizes.entries)
                        DropdownMenuItem(value: e.key, child: Text(e.value)),
                    ],
                    onChanged: off
                        ? null
                        : (v) => setState(() => widths[name] = v!),
                  ),
                  IconButton(
                    tooltip: pin == name ? '取消固定' : '固定 $name',
                    onPressed: off
                        ? null
                        : () => setState(() => pin = pin == name ? null : name),
                    icon: Icon(
                      pin == name ? Icons.push_pin : Icons.push_pin_outlined,
                      color: pin == name ? context.gold : null,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        PrimaryAction(
          '应用列设置',
          Icons.view_column_outlined,
          onTap: hidden.length >= widget.fields.length
              ? null
              : () => Navigator.pop(
                  context,
                  ColumnLayout(hidden: hidden, pinned: pin, widths: widths),
                ),
        ),
      ],
    ),
  );
}

class PagingSheet extends StatefulWidget {
  const PagingSheet({
    super.key,
    required this.page,
    required this.size,
    this.count,
    this.total,
  });
  final int page, size;
  final Future<int> Function()? count;
  final int? total;
  @override
  State<PagingSheet> createState() => _PagingState();
}

typedef PageTarget = ({int page, int size, int? total});

class _PagingState extends State<PagingSheet> {
  late final jump = TextEditingController(text: '${widget.page + 1}');
  late int size = widget.size;
  late int? total = widget.total;
  bool counting = false;
  String? error;
  int? get pages =>
      total == null ? null : ((total! + size - 1) ~/ size).clamp(1, 2147483647);
  @override
  void dispose() {
    jump.dispose();
    super.dispose();
  }

  Future<void> count() async {
    setState(() {
      counting = true;
      error = null;
    });
    try {
      final n = await widget.count!();
      if (mounted) setState(() => total = n);
    } catch (e) {
      if (mounted) setState(() => error = explain(e));
    } finally {
      if (mounted) setState(() => counting = false);
    }
  }

  void apply() {
    final page = int.tryParse(jump.text) ?? 0;
    if (page < 1 || page > 2147483647 || (pages != null && page > pages!)) {
      setState(() => error = '请输入有效页码');
      return;
    }
    Navigator.pop<PageTarget>(context, (
      page: page - 1,
      size: size,
      total: total,
    ));
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        18,
        0,
        18,
        MediaQuery.viewInsetsOf(context).bottom + 18,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('分页与统计', style: context.type.titleLarge),
          const SizedBox(height: 12),
          if (widget.count != null) ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    total == null ? '按需统计当前条件下的行数' : '共 $total 行 · $pages 页',
                    style: context.type.bodyMedium,
                  ),
                ),
                TextButton(
                  onPressed: counting ? null : count,
                  child: Text(counting ? '统计中…' : '统计总数'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                for (final n in pageSizes)
                  ChoiceChip(
                    label: Text('$n 行'),
                    showCheckmark: false,
                    selected: n == size,
                    onSelected: (_) => setState(() {
                      if (size != n) jump.text = '1';
                      size = n;
                      error = null;
                    }),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 16),
          TextField(
            controller: jump,
            decoration: const InputDecoration(labelText: '跳转到第几页'),
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(10),
            ],
          ),
          if (error != null) ErrorNote(error!),
          const SizedBox(height: 16),
          PrimaryAction(
            '跳转',
            Icons.arrow_forward,
            onTap: counting ? null : apply,
          ),
        ],
      ),
    ),
  );
}
