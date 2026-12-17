import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'catalog.dart';
import 'components.dart';
import 'database.dart';
import 'design.dart';
import 'database_picker.dart';
import 'history.dart';
import 'profile.dart';

class ConnectPage extends StatefulWidget {
  const ConnectPage({super.key, this.open = Database.new});
  final Browser Function(Profile profile, String password) open;

  @override
  State<ConnectPage> createState() => _ConnectPageState();
}

class _ConnectPageState extends State<ConnectPage> {
  final form = GlobalKey<FormState>();
  final host = TextEditingController();
  final port = TextEditingController(text: '3306');
  final database = TextEditingController();
  final user = TextEditingController();
  final password = TextEditingController();
  Engine engine = Engine.mysql;
  bool tls = true, obscure = true, saving = true, busy = true;
  bool rememberPassword = false;
  Profile? storedFor;
  final store = ConnectionHistory();
  String? error;
  List<Profile> history = [];

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    try {
      history = await store.load();
      if (mounted && history.isNotEmpty) await _fill(history.first);
    } catch (_) {
      error = '无法加载最近连接，可以手动填写';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _fill(Profile p) async {
    setState(() => busy = true);
    var hasSecret = false;
    String? warning;
    try {
      hasSecret = await store.hasPassword(p);
    } catch (_) {
      warning = '无法访问安全存储，请手动输入密码';
    }
    if (!mounted) return;
    form.currentState?.reset();
    setState(() {
      engine = p.engine;
      host.text = p.host;
      port.text = p.port.toString();
      database.text = p.database;
      user.text = p.user;
      password.clear();
      tls = p.tls;
      obscure = true;
      error = warning;
      saving = true;
      storedFor = hasSecret ? p : null;
      rememberPassword = hasSecret;
      busy = false;
    });
  }

  void _unlink() {
    storedFor = null;
    rememberPassword = false;
  }

  Future<void> _memory(bool saveConnection, bool saveSecret) async {
    final linked = storedFor;
    if (linked != null && !saveSecret) {
      setState(() => busy = true);
      try {
        await store.forgetPassword(linked);
      } catch (_) {
        if (mounted) {
          setState(() {
            error = '未能清除已存密码，请重试';
            busy = false;
          });
        }
        return;
      }
    }
    if (!mounted) return;
    setState(() {
      if (!saveSecret) _unlink();
      saving = saveConnection;
      rememberPassword = saveSecret;
      busy = false;
    });
  }

  Future<void> _record(Profile p, String secret) async {
    if (!mounted) return;
    database.text = p.database;
    if (!saving) return;
    final keep = rememberPassword && secret.isNotEmpty;
    try {
      history = await store.remember(p, secret: keep ? secret : null);
      if (mounted) {
        setState(() {
          storedFor = keep ? p : null;
          rememberPassword = keep;
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(_unlink);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('连接成功，但保存失败。请检查本机安全存储。')));
    }
  }

  @override
  void dispose() {
    for (final c in [host, port, database, user, password]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _connect({bool pickOnly = false}) async {
    if (busy) return;
    final invalid = form.currentState!.validateGranularly();
    if (invalid.isNotEmpty) {
      await Scrollable.ensureVisible(invalid.first.context, alignment: 0.3);
      return;
    }
    FocusScope.of(context).unfocus();
    final p = Profile(
      engine: engine,
      host: host.text.trim(),
      port: int.parse(port.text),
      database: database.text.trim(),
      user: user.text.trim(),
      tls: tls,
    );
    setState(() {
      busy = true;
      error = null;
      obscure = true;
    });
    try {
      var secret = password.text;
      final linked = storedFor;
      if (linked != null && secret.isEmpty) {
        String? saved;
        try {
          saved = await store.passwordFor(linked, p);
        } catch (_) {
          saved = null;
        }
        if (!mounted) return;
        if (saved == null) {
          setState(() {
            _unlink();
            error = '已存密码不可用，请重新输入';
          });
          return;
        }
        secret = saved;
      }
      var db = widget.open(p, secret);
      if (pickOnly || p.database.isEmpty) {
        final name = await chooseDatabase(context, db);
        if (!mounted || name == null) return;
        database.text = name;
        if (pickOnly) return;
        db = db.atDatabase(name);
      }
      final tables = await db.tables();
      if (!mounted) return;
      password.clear();
      await _record(db.profile, secret);
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => CatalogPage(
            db: db,
            initial: tables,
            onSelected: (profile) => _record(profile, secret),
          ),
        ),
      );
    } catch (e) {
      if (mounted) setState(() => error = explain(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void choose(Engine next) {
    if (busy || next == engine) return;
    setState(() {
      if (port.text.isEmpty || port.text == engine.port.toString()) {
        port.text = next.port.toString();
      }
      _unlink();
      engine = next;
      error = null;
    });
  }

  Future<void> recent() async {
    FocusScope.of(context).unfocus();
    final picked = await showModalBottomSheet<Profile>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheet) => StatefulBuilder(
        builder: (context, update) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * .72,
            ),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              children: [
                Text('最近连接', style: context.type.titleLarge),
                const SizedBox(height: 16),
                for (final p in history)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Panel(
                      child: ListTile(
                        contentPadding: const EdgeInsets.fromLTRB(16, 6, 4, 6),
                        title: Text(
                          p.database,
                          style: context.type.titleMedium,
                        ),
                        subtitle: Text(
                          '${p.engine.title} · ${p.user}@${p.address}',
                          style: context.type.bodySmall,
                        ),
                        leading: Icon(
                          p.tls ? Icons.lock_outline : Icons.lock_open_outlined,
                          color: context.colors.primary,
                        ),
                        onTap: () => Navigator.pop(sheet, p),
                        trailing: IconButton(
                          tooltip: '移除记录',
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () async {
                            try {
                              final list = await store.remove(p);
                              if (!mounted) return;
                              setState(() {
                                history = list;
                                if (storedFor?.encode() == p.encode()) {
                                  _unlink();
                                }
                              });
                            } catch (_) {
                              if (mounted) {
                                setState(() => error = '未能移除连接和密码，请重试');
                              }
                              if (sheet.mounted) Navigator.pop(sheet);
                              return;
                            }
                            if (!sheet.mounted) return;
                            if (history.isEmpty) {
                              Navigator.pop(sheet);
                            } else {
                              update(() {});
                            }
                          },
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    if (picked != null && mounted) await _fill(picked);
  }

  Widget _memoryCheck(String label, bool value, ValueChanged<bool> change) {
    return InkWell(
      onTap: busy ? null : () => change(!value),
      borderRadius: BorderRadius.circular(10),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Checkbox(
            value: value,
            onChanged: busy ? null : (v) => change(v!),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(5),
            ),
          ),
          Flexible(child: Text(label, style: context.type.bodyMedium)),
          const SizedBox(width: 10),
        ],
      ),
    );
  }

  Widget _input(
    TextEditingController controller,
    String label,
    IconData icon, {
    bool secret = false,
    bool number = false,
    required String hint,
  }) {
    final large = context.largeText;
    const none = InputBorder.none;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
      child: TextFormField(
        controller: controller,
        onChanged: (s) {
          if (storedFor != null && controller != database && !secret) {
            setState(_unlink);
          }
        },
        enabled: !busy,
        keyboardType: number
            ? TextInputType.number
            : secret
            ? TextInputType.visiblePassword
            : TextInputType.text,
        textInputAction: secret ? TextInputAction.done : TextInputAction.next,
        enableSuggestions: false,
        autocorrect: false,
        obscureText: secret && obscure,
        enableIMEPersonalizedLearning: !secret,
        inputFormatters: number
            ? [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(5),
              ]
            : null,
        style: context.type.bodyLarge?.copyWith(
          fontSize: 15,
          fontWeight: FontWeight.w500,
        ),
        decoration: InputDecoration(
          filled: false,
          labelText: large ? label : null,
          hintText: hint,
          hintStyle: TextStyle(color: context.subtle, fontSize: 14),
          border: none,
          enabledBorder: none,
          focusedBorder: none,
          disabledBorder: none,
          errorBorder: none,
          focusedErrorBorder: none,
          contentPadding: EdgeInsets.symmetric(vertical: large ? 10 : 15),
          prefixIconConstraints: BoxConstraints(minWidth: large ? 36 : 112),
          prefixIcon: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: context.colors.primary, size: 20),
              if (!large) ...[
                const SizedBox(width: 10),
                Text(
                  label,
                  style: context.type.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: context.colors.onSurface,
                  ),
                ),
              ],
            ],
          ),
          suffixIcon: controller == database
              ? IconButton(
                  tooltip: '选择数据库',
                  icon: const Icon(Icons.expand_more_rounded),
                  onPressed: busy ? null : () => _connect(pickOnly: true),
                )
              : !secret
              ? null
              : IconButton(
                  tooltip: obscure ? '显示密码' : '隐藏密码',
                  onPressed: busy
                      ? null
                      : () => setState(() => obscure = !obscure),
                  icon: Icon(
                    obscure
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    size: 20,
                  ),
                ),
        ),
        validator: (s) {
          if (secret || controller == database) return null;
          final value = s?.trim() ?? '';
          if (value.isEmpty) return '请填写$label';
          if (number && (int.parse(value) < 1 || int.parse(value) > 65535)) {
            return '1–65535';
          }
          if (controller == host && value.contains(RegExp(r'[\s/@]'))) {
            return '请填写主机名或 IP';
          }
          return null;
        },
        onFieldSubmitted: secret ? (_) => _connect() : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final connecting = busy && ModalRoute.isCurrentOf(context) == true;
    const line = Divider(indent: 46, endIndent: 16);
    const gap = SizedBox(height: 16);
    return Scaffold(
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: Form(
              key: form,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const _Brand(),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: Text('连接数据库', style: context.type.titleLarge),
                        ),
                        if (history.isNotEmpty && context.largeText)
                          IconButton(
                            tooltip: '最近连接',
                            onPressed: busy ? null : recent,
                            icon: const Icon(Icons.history_rounded),
                          )
                        else if (history.isNotEmpty)
                          TextButton.icon(
                            onPressed: busy ? null : recent,
                            icon: const Icon(Icons.history_rounded, size: 19),
                            label: const Text('最近连接'),
                          ),
                        const AppearanceMenu(),
                      ],
                    ),
                    const SizedBox(height: 6),
                    _EngineBar(
                      selected: engine,
                      choose: choose,
                      enabled: !busy,
                    ),
                    gap,
                    Panel(
                      child: Column(
                        children: [
                          _input(
                            host,
                            '主机地址',
                            Icons.dns_outlined,
                            hint: 'IP 地址或域名',
                          ),
                          line,
                          _input(
                            port,
                            '端口',
                            Icons.tag_rounded,
                            hint: '端口号',
                            number: true,
                          ),
                          line,
                          _input(
                            database,
                            '数据库名',
                            Icons.storage_rounded,
                            hint: '留空可选库',
                          ),
                          line,
                          _input(
                            user,
                            '用户名',
                            Icons.person_outline_rounded,
                            hint: '数据库账号',
                          ),
                          line,
                          _input(
                            password,
                            '密码',
                            Icons.key_rounded,
                            hint: storedFor == null ? '请输入密码' : '已加密保存',
                            secret: true,
                          ),
                        ],
                      ),
                    ),
                    gap,
                    Panel(
                      child: SwitchListTile.adaptive(
                        contentPadding: const EdgeInsets.only(
                          left: 16,
                          right: 10,
                          top: 2,
                          bottom: 2,
                        ),
                        secondary: Icon(
                          tls
                              ? Icons.verified_user_outlined
                              : Icons.gpp_maybe_outlined,
                          color: tls
                              ? context.colors.primary
                              : context.colors.error,
                          size: 21,
                        ),
                        title: Text(
                          'TLS 加密',
                          style: context.type.titleMedium?.copyWith(
                            fontSize: 15,
                          ),
                        ),
                        subtitle: Text(
                          tls ? '验证服务器证书与主机名' : '连接未加密，仅限可信内网或 VPN',
                          style: context.type.bodySmall?.copyWith(
                            color: tls ? context.subtle : context.colors.error,
                          ),
                        ),
                        value: tls,
                        onChanged: busy
                            ? null
                            : (v) => setState(() {
                                tls = v;
                                _unlink();
                              }),
                      ),
                    ),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      children: [
                        _memoryCheck(
                          '记住连接',
                          saving,
                          (v) => _memory(v, v && rememberPassword),
                        ),
                        _memoryCheck(
                          '记住密码',
                          rememberPassword,
                          (v) => _memory(v || saving, v),
                        ),
                      ],
                    ),
                    if (rememberPassword)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(
                          '密码在本机加密保存。能解锁手机的人也能使用此连接。',
                          style: context.type.bodySmall,
                        ),
                      ),
                    if (error != null) ...[ErrorNote(error!), gap],
                    PrimaryAction(
                      connecting ? '连接中…' : '连接并查看表',
                      Icons.arrow_forward_rounded,
                      loading: connecting,
                      onTap: busy ? null : _connect,
                    ),
                    gap,
                    Text(
                      '请在内网或 VPN 下使用只读账号',
                      textAlign: TextAlign.center,
                      style: context.type.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Brand extends StatelessWidget {
  const _Brand();
  @override
  Widget build(BuildContext context) => ForestBanner(
    padding: const EdgeInsets.fromLTRB(22, 15, 18, 15),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const FittedBox(
                fit: BoxFit.scaleDown,
                child: Text.rich(
                  TextSpan(
                    text: 'Pocket',
                    children: [
                      TextSpan(
                        text: 'DB',
                        style: TextStyle(color: brass),
                      ),
                    ],
                  ),
                  style: TextStyle(
                    color: ivory,
                    fontSize: 32,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -1.2,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                '移动数据库客户端',
                style: TextStyle(
                  color: Color(0xffc9dfd4),
                  letterSpacing: 2,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        const FrogMark(size: 84),
      ],
    ),
  );
}

class _EngineBar extends StatelessWidget {
  const _EngineBar({
    required this.selected,
    required this.choose,
    required this.enabled,
  });
  final Engine selected;
  final ValueChanged<Engine> choose;
  final bool enabled;
  @override
  Widget build(BuildContext context) {
    Widget button(Engine e) {
      final active = e == selected;
      return Semantics(
        selected: active,
        button: true,
        child: Material(
          color: active ? context.panel : Colors.transparent,
          shadowColor: const Color(0x35113b28),
          elevation: active ? 3 : 0,
          borderRadius: BorderRadius.circular(11),
          child: InkWell(
            borderRadius: BorderRadius.circular(11),
            onTap: enabled ? () => choose(e) : null,
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              child: Text(
                e.title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  color: active ? context.colors.primary : context.subtle,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: context.colors.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      padding: const EdgeInsets.all(4),
      child: LayoutBuilder(
        builder: (context, bounds) {
          if (context.largeText || bounds.maxWidth < 295) {
            return Column(children: [for (final e in Engine.values) button(e)]);
          }
          return Row(
            children: [
              for (final e in Engine.values)
                Expanded(
                  flex: e == Engine.postgres ? 12 : 10,
                  child: button(e),
                ),
            ],
          );
        },
      ),
    );
  }
}
