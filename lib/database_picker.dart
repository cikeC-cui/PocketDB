import 'package:flutter/material.dart';

import 'components.dart';
import 'database.dart';
import 'design.dart';
import 'queries.dart';

Future<String?> chooseDatabase(BuildContext context, Browser db) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _Picker(db),
  );
}

class _Picker extends StatefulWidget {
  const _Picker(this.db);
  final Browser db;
  @override
  State<_Picker> createState() => _PickerState();
}

class _PickerState extends State<_Picker> {
  late Future<DatabaseList> options = widget.db.databases();
  String search = '';
  @override
  Widget build(BuildContext context) {
    final p = widget.db.profile;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: FractionallySizedBox(
          heightFactor: .83,
          child: DataView(
            future: options,
            retry: () => setState(() => options = widget.db.databases()),
            builder: (list) {
              final visible = list.names
                  .where((s) => s.toLowerCase().contains(search))
                  .toList();
              return CustomScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '选择数据库',
                                  style: context.type.titleLarge,
                                ),
                              ),
                              IconButton(
                                onPressed: () => Navigator.pop(context),
                                tooltip: '关闭选库',
                                icon: const Icon(Icons.close_rounded),
                              ),
                            ],
                          ),
                          Text(
                            '${p.engine.title} · ${p.address}',
                            style: context.type.bodySmall,
                          ),
                          const SizedBox(height: 10),
                          LabelTag(
                            '${p.database.isEmpty ? '初始库' : '当前库'} · ${list.current ?? '未指定'}',
                            icon: Icons.storage_rounded,
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            autocorrect: false,
                            decoration: InputDecoration(
                              hintText: '搜索数据库（${list.names.length}）',
                              prefixIcon: const Icon(Icons.search_rounded),
                            ),
                            onChanged: (s) =>
                                setState(() => search = s.trim().toLowerCase()),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (visible.isEmpty)
                    SliverToBoxAdapter(
                      child: Notice(
                        list.names.isEmpty ? '当前账号没有可见的数据库' : '没有匹配的数据库',
                      ),
                    ),
                  SliverList.builder(
                    itemCount: visible.length,
                    itemBuilder: (context, i) {
                      final name = visible[i];
                      final selected = name == list.current;
                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 22,
                        ),
                        onTap: () => Navigator.pop(context, name),
                        selected: selected,
                        leading: const Icon(Icons.storage_outlined),
                        title: Text(name),
                        trailing: selected
                            ? const Icon(Icons.check_circle_rounded)
                            : const Icon(Icons.chevron_right_rounded),
                      );
                    },
                  ),
                  const SliverToBoxAdapter(child: SizedBox(height: 16)),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
