import 'dart:async';
import 'package:flutter/material.dart';

import 'design.dart';
import 'profile.dart';
import 'statements.dart';

class WriteModeButton extends StatelessWidget {
  const WriteModeButton({
    super.key,
    required this.enabled,
    required this.onChanged,
  });
  final bool enabled;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => PopupMenuButton<bool>(
    tooltip: '切换读写模式',
    enabled: onChanged != null,
    onSelected: onChanged,
    itemBuilder: (_) => [
      for (final mode in [false, true])
        CheckedPopupMenuItem(
          value: mode,
          checked: enabled == mode,
          child: Text(mode ? '可写' : '只读'),
        ),
    ],
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 9),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: enabled ? context.gold : context.line),
          color: enabled ? context.goldTint : context.panel,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              enabled ? Icons.lock_open_rounded : Icons.lock_outline,
              size: 17,
              color: context.gold,
            ),
            const SizedBox(width: 6),
            Text(
              enabled ? '可写' : '只读',
              style: context.type.labelLarge?.copyWith(
                color: enabled ? context.gold : context.colors.primary,
              ),
            ),
            const Icon(Icons.expand_more, size: 17),
          ],
        ),
      ),
    ),
  );
}

Future<bool> authorizeSql(
  BuildContext context,
  Profile p,
  WritePlan plan,
) async {
  final target = plan.table;
  final delete = plan.op == Operation.delete;
  return await showModalBottomSheet<bool>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        builder: (sheet) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      color: delete ? context.colors.error : context.gold,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '确认执行${delete ? '删除' : '写入'}？',
                        style: context.type.titleLarge,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  '${p.user}@${p.address}  /  ${p.database}',
                  style: context.type.bodySmall,
                ),
                const SizedBox(height: 14),
                Panel(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '${plan.op.name.toUpperCase()}   ${target.schema.isEmpty ? '' : '${target.schema}.'}${target.name}',
                          style: context.type.titleMedium,
                        ),
                        if (plan.condition.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text('条件  ${plan.condition}'),
                        ],
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 12),
                          child: Divider(),
                        ),
                        SelectableText(
                          plan.sql,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            height: 1.55,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                const Text('执行后请核对影响行数，再选择提交或回滚。'),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(sheet, false),
                        child: const Text('取消'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        style: delete
                            ? FilledButton.styleFrom(
                                backgroundColor: context.colors.error,
                                foregroundColor: context.colors.onError,
                              )
                            : null,
                        onPressed: () => Navigator.pop(sheet, true),
                        child: const Text('确认执行'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ) ??
      false;
}

class CommitDialog extends StatefulWidget {
  const CommitDialog(this.count, {super.key});
  final int count;
  @override
  State<CommitDialog> createState() => _CommitDialogState();
}

class _CommitDialogState extends State<CommitDialog>
    with WidgetsBindingObserver {
  int time = 45;
  late final Timer timer;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (timer.tick >= 45) {
        timer.cancel();
        if (ModalRoute.isCurrentOf(context) == true) {
          Navigator.pop(context, false);
        }
      } else {
        setState(() => time = 45 - timer.tick);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused &&
        mounted &&
        ModalRoute.isCurrentOf(context) == true) {
      Navigator.pop(context, false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('影响 ${widget.count} 行，尚未提交'),
    content: Text('请核对行数。返回或 $time 秒内未确认将回滚本次操作。'),
    actions: [
      OutlinedButton(
        onPressed: () => Navigator.pop(context, false),
        child: const Text('回滚'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, true),
        child: const Text('提交'),
      ),
    ],
  );
}
