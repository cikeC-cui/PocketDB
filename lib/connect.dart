import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'components.dart';
import 'database.dart';
import 'database_picker.dart';
import 'design.dart';
import 'history.dart';
import 'profile.dart';
import 'queries.dart';

typedef OpenDatabase = Browser Function(Profile profile, String password);
typedef Connected = ({Browser db, List<TableRef> tables});

enum _Action { choose, test, save }

class ConnectPage extends StatefulWidget {
  const ConnectPage({
    super.key,
    required this.open,
    this.initial,
    this.first = false,
    this.message,
  });
  final OpenDatabase open;
  final Profile? initial;
  final bool first;
  final String? message;
  @override
  State<ConnectPage> createState() => _ConnectPageState();
}

class _ConnectPageState extends State<ConnectPage> {
  final store = ConnectionHistory();
  final form = GlobalKey<FormState>();
  final alias = TextEditingController();
  final host = TextEditingController();
  final port = TextEditingController(text: '3306');
  final user = TextEditingController();
  final password = TextEditingController();
  final database = TextEditingController();
  Engine engine = Engine.mysql;
  bool tls = true, rememberPassword = false, obscure = true;
  late bool pinned = widget.initial?.pinned ?? widget.first;
  Profile? storedFor;
  _Action? action;
  bool restoring = false;
  bool get busy => restoring || action != null;
  String? error;

  @override
  void initState() {
    super.initState();
    error = widget.message;
    final p = widget.initial;
    if (p == null) return;
    engine = p.engine;
    alias.text = p.alias;
    host.text = p.host;
    port.text = p.port.toString();
    user.text = p.user;
    database.text = p.database;
    tls = p.tls;
    restore(p);
  }

  Future<void> restore(Profile p) async {
    restoring = true;
    try {
      rememberPassword = await store.hasPassword(p);
      if (rememberPassword) storedFor = p;
    } catch (_) {
      error = '安全存储不可用，请手动输入密码';
    } finally {
      if (mounted) setState(() => restoring = false);
    }
  }

  @override
  void dispose() {
    for (final c in [alias, host, port, user, password, database]) {
      c.dispose();
    }
    super.dispose();
  }

  void _unlink() {
    storedFor = null;
    rememberPassword = false;
    error = null;
  }

  void selectEngine(Engine next) {
    if (busy || next == engine) return;
    setState(() {
      if (port.text.isEmpty || port.text == engine.port.toString()) {
        port.text = next.port.toString();
      }
      engine = next;
      _unlink();
    });
  }

  Future<void> _remember(bool value) async {
    final linked = storedFor;
    if (!value && linked != null) {
      setState(() => restoring = true);
      try {
        await store.forgetPassword(linked);
        if (mounted) setState(_unlink);
      } catch (_) {
        if (mounted) setState(() => error = '清除已存密码失败，请重试');
      } finally {
        if (mounted) setState(() => restoring = false);
      }
    } else {
      setState(() => rememberPassword = value);
    }
  }

  Future<void> submit(_Action task) async {
    if (busy) return;
    final invalid = form.currentState!.validateGranularly();
    if (invalid.isNotEmpty) {
      await Scrollable.ensureVisible(invalid.first.context, alignment: .3);
      return;
    }
    FocusScope.of(context).unfocus();
    final profile = Profile(
      engine: engine,
      host: host.text.trim(),
      port: int.parse(port.text),
      user: user.text.trim(),
      database: database.text.trim(),
      tls: tls,
      alias: alias.text.trim(),
      pinned: pinned,
    );
    setState(() {
      action = task;
      obscure = true;
      error = null;
    });
    try {
      var secret = password.text;
      final linked = storedFor;
      if (linked != null && secret.isEmpty) {
        final saved = await store.passwordFor(linked, profile);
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
      var db = widget.open(profile, secret);
      if (task == _Action.test) {
        if (profile.database.isEmpty) {
          await db.databases();
        } else {
          await db.tables();
        }
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('连接测试成功')));
        }
        return;
      }
      if (task == _Action.choose || profile.database.isEmpty) {
        final name = await chooseDatabase(context, db);
        if (!mounted || name == null) return;
        database.text = name;
        if (task == _Action.choose) return;
        db = db.atDatabase(name);
      }
      final profiles = await store.load();
      if (!mounted) return;
      if (db.profile.identity != widget.initial?.identity &&
          profiles.any((p) => p.identity == db.profile.identity)) {
        setState(() => error = '此账号和数据库已有连接，请从首页编辑已有连接。');
        return;
      }
      final tables = await db.tables();
      if (!mounted) return;
      try {
        await store.remember(
          db.profile,
          secret: rememberPassword ? secret : null,
          replaces: widget.initial,
        );
      } catch (_) {
        if (mounted) setState(() => error = '连接成功，但未能保存，请检查设备安全存储。');
        return;
      }
      if (mounted) Navigator.pop<Connected>(context, (db: db, tables: tables));
    } catch (e) {
      if (mounted) setState(() => error = explain(e));
    } finally {
      if (mounted) setState(() => action = null);
    }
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
          if (controller != alias &&
              controller != database &&
              !secret &&
              storedFor != null) {
            setState(_unlink);
          }
          if (error != null) setState(() => error = null);
        },
        enabled: !busy,
        keyboardType: number
            ? TextInputType.number
            : secret
            ? TextInputType.visiblePassword
            : TextInputType.text,
        textInputAction: controller == database
            ? TextInputAction.done
            : TextInputAction.next,
        enableSuggestions: controller == alias,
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
          contentPadding: EdgeInsets.symmetric(vertical: large ? 10 : 13),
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
                  onPressed: busy ? null : () => submit(_Action.choose),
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
          if (secret || controller == database || controller == alias) {
            return null;
          }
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
        onFieldSubmitted: controller == database
            ? (_) => submit(_Action.save)
            : null,
      ),
    );
  }

  Widget option(
    String label,
    IconData icon,
    bool value,
    ValueChanged<bool> update,
  ) {
    return SwitchListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14),
      secondary: Icon(
        icon,
        size: 21,
        color: context.dark ? const Color(0xffb9dacb) : context.colors.primary,
      ),
      title: Text(label, style: context.type.bodyLarge),
      value: value,
      onChanged: busy ? null : update,
    );
  }

  @override
  Widget build(BuildContext context) {
    const line = Divider(indent: 46, endIndent: 16);
    const gap = SizedBox(height: 18);
    final testing = action == _Action.test;
    final saving =
        action == _Action.save && ModalRoute.isCurrentOf(context) == true;
    final testButton = OutlinedButton(
      onPressed: busy ? null : () => submit(_Action.test),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 54),
        foregroundColor: context.colors.onSurface,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        side: BorderSide(color: context.subtle),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      child: Text(
        testing ? '测试中…' : '测试连接',
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    );
    final saveButton = FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: const Color(0xff0c7058),
        foregroundColor: Colors.white,
        minimumSize: const Size(48, 54),
      ),
      onPressed: busy ? null : () => submit(_Action.save),
      child: Text(saving ? '连接中…' : '保存并连接'),
    );
    return Scaffold(
      appBar: AppBar(title: Text(widget.initial == null ? '新建连接' : '编辑连接')),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: Form(
              key: form,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(17, 8, 17, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _EngineBar(
                      selected: engine,
                      choose: selectEngine,
                      enabled: !busy,
                    ),
                    gap,
                    Panel(
                      child: Column(
                        children: [
                          _input(
                            alias,
                            '连接名称',
                            Icons.storage_rounded,
                            hint: '默认使用库名',
                          ),
                          line,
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
                          line,
                          _input(
                            database,
                            '数据库名',
                            Icons.table_rows_outlined,
                            hint: '留空可选库',
                          ),
                        ],
                      ),
                    ),
                    gap,
                    Panel(
                      child: Column(
                        children: [
                          option(
                            'TLS 加密',
                            tls
                                ? Icons.verified_user_outlined
                                : Icons.gpp_maybe_outlined,
                            tls,
                            (v) => setState(() {
                              tls = v;
                              _unlink();
                            }),
                          ),
                          line,
                          option(
                            '记住密码',
                            Icons.lock_outline_rounded,
                            rememberPassword,
                            _remember,
                          ),
                          line,
                          option(
                            '设为默认连接',
                            Icons.star_border_rounded,
                            pinned,
                            (v) => setState(() => pinned = v),
                          ),
                        ],
                      ),
                    ),
                    if (!tls) ...[gap, const ErrorNote('连接未加密，仅限可信内网或 VPN')],
                    if (rememberPassword)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
                        child: Text(
                          '密码在本机加密保存，能解锁手机的人也能使用此连接。',
                          style: context.type.bodySmall,
                        ),
                      ),
                    if (error != null) ...[gap, ErrorNote(error!)],
                    const SizedBox(height: 24),
                    if (context.largeText) ...[
                      testButton,
                      gap,
                      saveButton,
                    ] else
                      Row(
                        children: [
                          Expanded(flex: 2, child: testButton),
                          const SizedBox(width: 12),
                          Expanded(flex: 3, child: saveButton),
                        ],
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
          color: active ? const Color(0xff0f735b) : Colors.transparent,
          shadowColor: const Color(0x35113b28),
          elevation: 0,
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
                  color: active ? Colors.white : context.subtle,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: context.panel,
        border: Border.all(color: context.line),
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
