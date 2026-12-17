import 'package:flutter/material.dart';

import 'design.dart';
import 'queries.dart';

String explain(Object error) =>
    error is QueryIssue ? error.message : '未能读取数据，请检查连接和字段类型后重试';

class ErrorNote extends StatelessWidget {
  const ErrorNote(this.message, {super.key});
  final String message;
  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        color: context.colors.errorContainer,
      ),
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Icon(Icons.error_outline, color: context.colors.onErrorContainer),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: context.colors.onErrorContainer),
            ),
          ),
        ],
      ),
    ),
  );
}

class Notice extends StatelessWidget {
  const Notice(
    this.message, {
    super.key,
    this.retry,
    this.icon = Icons.inbox_outlined,
  });
  final String message;
  final VoidCallback? retry;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: context.colors.primaryContainer,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 30, color: context.colors.primary),
          ),
          const SizedBox(height: 16),
          Text(
            message,
            textAlign: TextAlign.center,
            style: context.type.bodyLarge,
          ),
          if (retry != null) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: retry,
              icon: const Icon(Icons.refresh),
              label: const Text('重试'),
            ),
          ],
        ],
      ),
    ),
  );
}

class ScreenTitle extends StatelessWidget {
  const ScreenTitle(this.title, this.subtitle, {super.key});
  final String title, subtitle;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: context.type.titleMedium?.copyWith(
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
      ),
      if (!context.largeText)
        Text(
          subtitle,
          style: context.type.bodySmall,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
    ],
  );
}

class DataView<T> extends StatelessWidget {
  const DataView({
    super.key,
    required this.future,
    required this.retry,
    required this.builder,
  });
  final Future<T> future;
  final VoidCallback retry;
  final Widget Function(T data) builder;

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
    future: future,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(
          child: SizedBox.square(
            dimension: 28,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              semanticsLabel: '正在加载数据',
            ),
          ),
        );
      }
      if (snapshot.hasError) {
        return Notice(
          explain(snapshot.error!),
          retry: retry,
          icon: Icons.cloud_off_outlined,
        );
      }
      return builder(snapshot.requireData);
    },
  );
}
