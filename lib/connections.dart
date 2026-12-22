import 'package:flutter/material.dart';
import 'package:simple_icons/simple_icons.dart';

import 'catalog.dart';
import 'components.dart';
import 'connect.dart';
import 'database.dart';
import 'design.dart';
import 'editor.dart';
import 'history.dart';
import 'profile.dart';
import 'queries.dart';

enum _Menu { edit, pin, disconnect, remove }

class ConnectionsPage extends StatefulWidget {
  const ConnectionsPage({super.key, this.open = Database.new});
  final OpenDatabase open;

  @override
  State<ConnectionsPage> createState() => _ConnectionsPageState();
}

class _ConnectionsPageState extends State<ConnectionsPage> {
  final store = ConnectionHistory();
  final search = TextEditingController();
  final sessions = <String, Connected>{};
  List<Profile> profiles = [];
  bool loading = true;
  String? problem;
  String? pending;
  String filter = '';

  @override
  void initState() {
    super.initState();
    reload();
  }

  @override
  void dispose() {
    search.dispose();
    sessions.clear();
    super.dispose();
  }

  Future<void> reload() async {
    try {
      profiles = await store.load();
      problem = null;
    } catch (_) {
      problem = '无法加载连接列表，请重试';
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  void notice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> edit({
    Profile? initial,
    bool sql = false,
    String? message,
  }) async {
    FocusScope.of(context).unfocus();
    final result = await Navigator.push<Connected>(
      context,
      MaterialPageRoute(
        builder: (_) => ConnectPage(
          open: widget.open,
          initial: initial,
          first: profiles.isEmpty,
          message: message,
        ),
      ),
    );
    if (!mounted || result == null) return;
    if (initial != null) sessions.remove(initial.identity);
    search.clear();
    filter = '';
    await reload();
    if (mounted) await enter(result, sql);
  }

  Future<void> connect(Profile p, {bool sql = false}) async {
    if (pending != null) return;
    FocusScope.of(context).unfocus();
    setState(() => pending = p.identity);
    Connected? connected;
    String? message;
    try {
      final current = sessions[p.identity];
      if (current != null) {
        connected = sql
            ? current
            : (db: current.db, tables: await current.db.tables());
      } else {
        final secret = await store.passwordFor(p, p);
        if (secret != null && mounted) {
          final db = widget.open(p, secret);
          connected = (db: db, tables: await db.tables());
        }
      }
      if (connected != null) {
        try {
          profiles = await store.touch(p);
        } catch (_) {
          notice('未能更新最近使用顺序');
        }
      }
    } on QueryIssue catch (e) {
      message = e.message;
    } catch (_) {
      message = '未能恢复连接，请核对连接配置';
    } finally {
      if (mounted) setState(() => pending = null);
    }
    if (!mounted) return;
    if (connected != null) {
      await enter(connected, sql);
    } else {
      setState(() => sessions.remove(p.identity));
      await edit(initial: p, sql: sql, message: message);
    }
  }

  Future<void> enter(Connected session, bool sql) async {
    var id = session.db.profile.identity;
    setState(() => sessions[id] = session);
    if (sql) {
      openEditor(context, session.db, tables: session.tables);
      return;
    }
    final disconnect = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => CatalogPage(
          db: session.db,
          initial: session.tables,
          onSelected: (db, tables) async {
            final from = profiles.where((p) => p.identity == id).firstOrNull;
            if (from == null) return;
            final target = from.atDatabase(db.profile.database);
            if (profiles.any((p) => p.identity == target.identity)) {
              profiles = await store.touch(target);
            } else {
              final secret = await store.passwordFor(from, target);
              profiles = await store.remember(
                target,
                secret: secret,
                replaces: from,
              );
            }
            if (!mounted) return;
            setState(() {
              sessions.remove(id);
              id = target.identity;
              sessions[id] = (db: db, tables: tables);
            });
          },
        ),
      ),
    );
    if (!mounted) return;
    if (disconnect == true) setState(() => sessions.remove(id));
  }

  Future<void> menu(Profile p, _Menu action) async {
    try {
      switch (action) {
        case _Menu.edit:
          await edit(initial: p);
        case _Menu.pin:
          final list = await store.setDefault(p);
          if (mounted) setState(() => profiles = list);
        case _Menu.disconnect:
          setState(() => sessions.remove(p.identity));
        case _Menu.remove:
          final confirm = await showDialog<bool>(
            context: context,
            builder: (dialog) => AlertDialog(
              title: const Text('移除连接？'),
              content: Text(
                '将从本机移除“${p.title}”、已存密码以及该库的 SQL 收藏、历史与草稿。数据库中的数据不受影响。',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialog, false),
                  child: const Text('取消'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(dialog, true),
                  child: Text(
                    '移除',
                    style: TextStyle(color: context.colors.error),
                  ),
                ),
              ],
            ),
          );
          if (confirm != true || !mounted) return;
          final list = await store.remove(p);
          if (mounted) {
            setState(() {
              sessions.remove(p.identity);
              profiles = list;
              if (list.isEmpty) {
                search.clear();
                filter = '';
              }
            });
          }
      }
    } catch (_) {
      notice('未能更新连接记录，请检查本机存储');
    }
  }

  Widget options(Profile p, {bool featured = false}) {
    final live = sessions.containsKey(p.identity);
    return PopupMenuButton<_Menu>(
      enabled: pending == null,
      tooltip: '管理 ${p.title}',
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      color: context.panel,
      icon: Icon(
        Icons.more_vert_rounded,
        color: featured ? ivory : context.subtle,
      ),
      onSelected: (v) => menu(p, v),
      itemBuilder: (_) => [
        const PopupMenuItem(value: _Menu.edit, child: Text('编辑连接')),
        PopupMenuItem(
          value: _Menu.pin,
          child: Text(p.pinned ? '取消默认' : '设为默认连接'),
        ),
        if (live)
          const PopupMenuItem(value: _Menu.disconnect, child: Text('断开连接')),
        PopupMenuItem(
          value: _Menu.remove,
          child: Text('移除连接', style: TextStyle(color: context.colors.error)),
        ),
      ],
    );
  }

  Widget featured(Profile p) {
    final live = sessions.containsKey(p.identity);
    final waiting = pending == p.identity;
    final stateColor = live ? const Color(0xff9be7c0) : const Color(0xffd4e3dd);
    final actions = [
      for (final item in [
        (Icons.grid_on_rounded, '浏览表', false),
        (Icons.terminal_rounded, '编辑 SQL', true),
      ])
        Expanded(
          child: TextButton.icon(
            style: TextButton.styleFrom(
              foregroundColor: ivory,
              minimumSize: const Size(0, 52),
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
            ),
            onPressed: pending == null ? () => connect(p, sql: item.$3) : null,
            icon: Icon(item.$1, size: 20),
            label: Text(
              item.$2,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
          ),
        ),
    ];
    return ForestBanner(
      trailingLines: true,
      padding: const EdgeInsets.only(left: 16, bottom: 4),
      child: Column(
        children: [
          Row(
            children: [
              Icon(
                p.pinned ? Icons.push_pin_rounded : Icons.history_rounded,
                color: brass,
                size: 19,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  p.pinned ? '默认连接' : '最近使用',
                  style: const TextStyle(
                    color: brass,
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
              ),
              if (waiting)
                const SizedBox.square(
                  dimension: 14,
                  child: CircularProgressIndicator(
                    color: ivory,
                    strokeWidth: 2,
                  ),
                )
              else
                Icon(
                  live ? Icons.circle : Icons.circle_outlined,
                  color: stateColor,
                  size: 10,
                ),
              const SizedBox(width: 6),
              Text(
                waiting
                    ? '连接中'
                    : live
                    ? '已连接'
                    : '未连接',
                style: TextStyle(color: stateColor, fontSize: 13),
              ),
              options(p, featured: true),
            ],
          ),
          Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: pending == null ? () => connect(p) : null,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(0, 4, 14, 14),
                child: Row(
                  children: [
                    _EngineIcon(p.engine, large: true),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            p.title,
                            style: const TextStyle(
                              fontSize: 19,
                              color: ivory,
                              fontWeight: FontWeight.w700,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${p.engine.title}  ·  ${p.database}',
                            style: const TextStyle(
                              fontSize: 14,
                              color: Color(0xffe2eee9),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            p.address,
                            style: const TextStyle(
                              fontSize: 13,
                              color: Color(0xffb6d5cb),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const Divider(endIndent: 16, color: Color(0x52bdd6cc)),
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Row(
              children: [
                actions.first,
                Container(width: 1, height: 20, color: const Color(0x55c1d9ce)),
                actions.last,
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget profileRow(Profile p) {
    final active = sessions.containsKey(p.identity);
    final waiting = pending == p.identity;
    final button = OutlinedButton(
      onPressed: pending == null ? () => connect(p) : null,
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        minimumSize: const Size(52, 36),
        side: BorderSide(color: context.colors.primary.withValues(alpha: .65)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      child: Text(
        waiting
            ? '连接中'
            : active
            ? '打开'
            : '连接',
      ),
    );
    final stacked = context.largeText || MediaQuery.sizeOf(context).width < 355;
    return InkWell(
      onTap: pending == null ? () => connect(p) : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 0, 12),
        child: Row(
          children: [
            _EngineIcon(p.engine),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.title,
                    style: context.type.titleMedium,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${p.engine.title}  ·  ${p.database}',
                    style: context.type.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (stacked) button,
                ],
              ),
            ),
            if (!stacked) ...[const SizedBox(width: 6), button],
            options(p),
          ],
        ),
      ),
    );
  }

  Widget body() {
    final top =
        profiles.where((p) => p.pinned).firstOrNull ?? profiles.firstOrNull;
    final matches = profiles
        .where(
          (p) => [
            p.title,
            p.host,
            p.database,
            p.user,
            p.engine.title,
          ].any((s) => s.toLowerCase().contains(filter)),
        )
        .toList();
    final others = matches.where((p) => p != top).toList();
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 26),
      children: [
        Row(
          children: [
            const FrogMark(size: 44),
            const SizedBox(width: 10),
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text.rich(
                    TextSpan(
                      text: 'Pocket',
                      children: [
                        TextSpan(
                          text: 'DB',
                          style: TextStyle(color: context.gold),
                        ),
                      ],
                    ),
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -.8,
                    ),
                  ),
                ),
              ),
            ),
            const AppearanceMenu(),
          ],
        ),
        const SizedBox(height: 19),
        Wrap(
          spacing: 8,
          runSpacing: 12,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              '我的连接',
              style: context.type.headlineSmall?.copyWith(fontSize: 26),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size(48, 48),
                backgroundColor: const Color(0xff0e735a),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(13),
                ),
              ),
              onPressed: pending == null && !loading ? () => edit() : null,
              icon: const Icon(Icons.add_rounded, size: 22),
              label: const Text('新建连接'),
            ),
          ],
        ),
        const SizedBox(height: 18),
        if (loading)
          const Center(child: CircularProgressIndicator())
        else if (problem != null)
          Notice(problem!, retry: reload, icon: Icons.error_outline)
        else if (profiles.isEmpty)
          const _Welcome()
        else ...[
          TextField(
            controller: search,
            autocorrect: false,
            enableSuggestions: true,
            onChanged: (s) => setState(() => filter = s.trim().toLowerCase()),
            decoration: InputDecoration(
              hintText: '搜索连接',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: '清空搜索',
                      onPressed: () {
                        search.clear();
                        setState(() => filter = '');
                      },
                      icon: const Icon(Icons.close_rounded),
                    ),
            ),
          ),
          const SizedBox(height: 20),
          if (matches.isEmpty)
            const Notice('没有匹配的连接', icon: Icons.search_off_rounded),
          if (top != null && matches.contains(top)) featured(top),
          if (others.isNotEmpty) ...[
            const SizedBox(height: 18),
            Text(
              filter.isEmpty ? '其他连接' : '搜索结果',
              style: context.type.titleLarge?.copyWith(fontSize: 19),
            ),
            const SizedBox(height: 12),
            Panel(
              child: Column(
                children: [
                  for (final p in others) ...[
                    if (p != others.first)
                      const Divider(indent: 14, endIndent: 14),
                    profileRow(p),
                  ],
                ],
              ),
            ),
          ],
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: body(),
        ),
      ),
    ),
  );
}

class _Welcome extends StatelessWidget {
  const _Welcome();
  @override
  Widget build(BuildContext context) => const ForestBanner(
    padding: EdgeInsets.fromLTRB(22, 32, 22, 36),
    child: Column(
      children: [
        Icon(Icons.dns_outlined, size: 40, color: brass),
        SizedBox(height: 18),
        Text(
          '还没有保存的连接',
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w700,
            color: ivory,
          ),
        ),
        SizedBox(height: 10),
        Text(
          '点「新建连接」添加数据库。保存后，\n就能在这里浏览表或运行 SQL 查询。',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14,
            height: 1.65,
            color: Color(0xffc9e1d7),
          ),
        ),
      ],
    ),
  );
}

class _EngineIcon extends StatelessWidget {
  const _EngineIcon(this.engine, {this.large = false});
  final Engine engine;
  final bool large;
  @override
  Widget build(BuildContext context) {
    final onDark = large || context.dark;
    final (icon, color) = switch (engine) {
      Engine.postgres => (
        SimpleIcons.postgresql,
        onDark ? const Color(0xffa1cef0) : const Color(0xff2f6189),
      ),
      Engine.mysql => (
        SimpleIcons.mysql,
        onDark ? const Color(0xff94dfc5) : pine,
      ),
      Engine.maria => (SimpleIcons.mariadb, context.gold),
    };
    return Container(
      width: large ? 60 : 44,
      height: large ? 60 : 44,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(large ? 15 : 12),
        color: large
            ? const Color(0x20ffffff)
            : context.colors.surfaceContainerLow,
        border: Border.all(
          color: large ? const Color(0x35ffffff) : context.line,
        ),
      ),
      child: Icon(
        icon,
        color: large && engine == Engine.maria ? brass : color,
        size: large ? 38 : 25,
      ),
    );
  }
}
