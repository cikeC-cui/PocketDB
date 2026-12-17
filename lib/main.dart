import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'connections.dart';
import 'design.dart';

void main() => runApp(const PocketDB());

class PocketDB extends StatefulWidget {
  const PocketDB({super.key, this.home = const ConnectionsPage()});
  final Widget home;

  @override
  State<PocketDB> createState() => _PocketDBState();
}

class _PocketDBState extends State<PocketDB> {
  ThemeMode mode = ThemeMode.dark;
  static const key = 'themeMode';
  bool chosen = false;

  @override
  void initState() {
    super.initState();
    restoreTheme();
  }

  Future<void> restoreTheme() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final value = prefs.getString(key);
      if (mounted && !chosen && value != null) {
        setState(
          () => mode = ThemeMode.values.asNameMap()[value] ?? ThemeMode.system,
        );
      }
    } on Exception {
      // Keep the initial theme if local preferences are unavailable.
    }
  }

  Future<void> changeTheme(ThemeMode next) async {
    chosen = true;
    setState(() => mode = next);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (await prefs.setString(key, next.name)) return;
    } on Exception {
      // The new appearance remains active until the next launch.
    }
    if (mounted) {
      messenger.currentState?.showSnackBar(
        const SnackBar(content: Text('无法保存主题，本次使用仍然生效')),
      );
    }
  }

  final messenger = GlobalKey<ScaffoldMessengerState>();

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'PocketDB',
    debugShowCheckedModeBanner: false,
    locale: const Locale('zh', 'CN'),
    supportedLocales: const [Locale('zh', 'CN')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: pocketTheme(Brightness.light),
    darkTheme: pocketTheme(Brightness.dark),
    themeMode: mode,
    scaffoldMessengerKey: messenger,
    home: widget.home,
    builder: (context, child) =>
        Appearance(mode: mode, choose: changeTheme, child: child!),
  );
}
