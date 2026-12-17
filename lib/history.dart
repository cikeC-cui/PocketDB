import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'profile.dart';

class ConnectionHistory {
  static const _key = 'profiles';
  static const _secure = FlutterSecureStorage();
  static const limit = 10;

  // Use the full canonical profile, including TLS and database, as the key.
  String _id(Profile profile) =>
      'db.${base64Url.encode(utf8.encode(profile.encode()))}';

  Future<List<Profile>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final entries = prefs.getStringList(_key) ?? [];
    return entries
        .map(Profile.decode)
        .whereType<Profile>()
        .take(limit)
        .toList();
  }

  Future<bool> hasPassword(Profile p) => _secure.containsKey(key: _id(p));

  Future<String?> passwordFor(Profile saved, Profile target) async {
    if (!saved.sameServer(target)) return null;
    return _secure.read(key: _id(saved));
  }

  Future<void> forgetPassword(Profile p) => _secure.delete(key: _id(p));

  Future<void> _write(List<Profile> profiles) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setStringList(
      _key,
      profiles.map((p) => p.encode()).toList(),
    )) {
      throw StateError('Cannot update connection history');
    }
  }

  Future<List<Profile>> remember(Profile p, {String? secret}) async {
    final old = await load();
    final others = old.where((h) => h.encode() != p.encode()).toList();
    final next = [p, ...others.take(limit - 1)];
    for (final stale in others.skip(limit - 1)) {
      await forgetPassword(stale);
    }
    if (secret == null || secret.isEmpty) {
      if (old.length != others.length) await forgetPassword(p);
    }
    await _write(next);
    if (secret != null && secret.isNotEmpty) {
      await _secure.write(key: _id(p), value: secret);
    }
    return next;
  }

  Future<List<Profile>> remove(Profile p) async {
    final old = await load();
    final next = old.where((h) => h.encode() != p.encode()).toList();
    await forgetPassword(p);
    await _write(next);
    return next;
  }
}
