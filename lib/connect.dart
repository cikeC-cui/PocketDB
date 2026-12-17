import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'catalog.dart';
import 'components.dart';
import 'database.dart';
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
  bool tls = true, obscure = true, saving = false, busy = false;
  String? error;
  List<Profile> history = [];
  static const key = 'profiles';

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final entries = prefs.getStringList(key) ?? [];
      if (mounted) {
        setState(
          () => history = entries
              .map(Profile.decode)
              .whereType<Profile>()
              .toList(),
        );
      }
    } on Exception {
      if (mounted) setState(() => error = '无法加载本机记录，可以手动连接');
    }
  }

  Future<void> _persist(List<Profile> list) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final ok = await prefs.setStringList(
        key,
        list.map((p) => p.encode()).toList(),
      );
      if (ok) {
        if (mounted) setState(() => history = list);
        return;
      }
    } on Exception {
      // A storage failure should not prevent a successful network connection.
    }
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('无法更新本机连接记录')));
    }
  }

  void _fill(Profile p) {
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
      error = null;
      saving = true;
    });
  }

  @override
  void dispose() {
    for (final c in [host, port, database, user, password]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _connect() async {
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
      final db = widget.open(p, password.text);
      final tables = await db.tables();
      if (!mounted) return;
      password.clear();
      if (saving) {
        await _persist(
          [
            p,
            ...history.where((h) => h.encode() != p.encode()),
          ].take(10).toList(),
        );
      }
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => CatalogPage(db: db, initial: tables),
        ),
      );
    } catch (e) {
      if (mounted) setState(() => error = explain(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _input(
    TextEditingController controller,
    String label,
    IconData? icon, {
    bool secret = false,
    bool number = false,
    String? hint,
  }) {
    return TextFormField(
      controller: controller,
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
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: icon == null ? null : Icon(icon, size: 21),
        suffixIcon: !secret
            ? null
            : IconButton(
                tooltip: obscure ? '显示密码' : '隐藏密码',
                onPressed: () => setState(() => obscure = !obscure),
                icon: Icon(
                  obscure
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
              ),
      ),
      validator: (s) {
        if (secret) return null;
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
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    const gap = SizedBox(height: 16);
    final server = _input(host, '主机地址', Icons.dns_outlined, hint: 'IP 或域名');
    final number = _input(port, '端口', null, number: true);
    return Scaffold(
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: Form(
              key: form,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const _Brand(),
                    const SizedBox(height: 24),
                    if (history.isNotEmpty) ...[
                      const Text(
                        '最近连接',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 6),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final p in history)
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: InputChip(
                                  avatar: Icon(
                                    p.tls
                                        ? Icons.lock_outline
                                        : Icons.lock_open_outlined,
                                    size: 16,
                                  ),
                                  label: Text(
                                    '${p.database} · ${p.user}@${p.address}',
                                  ),
                                  onPressed: busy ? null : () => _fill(p),
                                  deleteButtonTooltipMessage: '移除记录',
                                  onDeleted: busy
                                      ? null
                                      : () => _persist(
                                          history.where((e) => e != p).toList(),
                                        ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      gap,
                    ],
                    Text(
                      '连接数据库',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    gap,
                    DropdownButtonFormField<Engine>(
                      key: ValueKey(engine),
                      initialValue: engine,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: '数据库类型',
                        prefixIcon: Icon(Icons.layers_outlined),
                      ),
                      items: [
                        for (final e in Engine.values)
                          DropdownMenuItem(value: e, child: Text(e.title)),
                      ],
                      onChanged: busy
                          ? null
                          : (e) => setState(() {
                              if (e == null) return;
                              if (port.text.isEmpty ||
                                  port.text == engine.port.toString()) {
                                port.text = e.port.toString();
                              }
                              engine = e;
                              error = null;
                            }),
                    ),
                    gap,
                    LayoutBuilder(
                      builder: (context, bounds) =>
                          bounds.maxWidth < 320 ||
                              MediaQuery.textScalerOf(context).scale(16) > 19
                          ? Column(children: [server, gap, number])
                          : Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(child: server),
                                const SizedBox(width: 12),
                                SizedBox(width: 106, child: number),
                              ],
                            ),
                    ),
                    gap,
                    _input(database, '数据库名', Icons.storage_rounded),
                    gap,
                    _input(user, '用户名', Icons.person_outline),
                    gap,
                    _input(password, '密码', Icons.key_outlined, secret: true),
                    const SizedBox(height: 8),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('TLS 加密'),
                      subtitle: Text(
                        tls ? '验证服务器证书与主机名' : '连接未加密，仅限可信内网或 VPN',
                        style: TextStyle(
                          color: tls ? colors.onSurfaceVariant : colors.error,
                        ),
                      ),
                      value: tls,
                      onChanged: busy ? null : (v) => setState(() => tls = v),
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: const Text(
                        '记住连接信息，不保存密码',
                        style: TextStyle(fontSize: 14),
                      ),
                      value: saving,
                      onChanged: busy
                          ? null
                          : (v) => setState(() => saving = v!),
                    ),
                    if (error != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            error!,
                            style: TextStyle(color: colors.error),
                          ),
                        ),
                      ),
                    const SizedBox(height: 8),
                    FilledButton.icon(
                      onPressed: busy ? null : _connect,
                      icon: busy
                          ? const SizedBox.square(
                              dimension: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.arrow_forward_rounded),
                      label: Text(busy ? '连接中…' : '连接并查看表'),
                    ),
                    gap,
                    Text(
                      '请使用只读账号。手机需能直接访问数据库。',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall,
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
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(22),
      gradient: const LinearGradient(
        colors: [Color(0xff102f37), Color(0xff07594e)],
      ),
    ),
    child: const Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'PocketDB',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 27,
                  letterSpacing: -0.8,
                ),
              ),
              SizedBox(height: 6),
              Text(
                '表浏览  /  SQL 查询',
                style: TextStyle(color: Color(0xffc4ece1), fontSize: 14),
              ),
            ],
          ),
        ),
        Icon(Icons.storage_rounded, size: 48, color: Color(0xff76edc9)),
      ],
    ),
  );
}
