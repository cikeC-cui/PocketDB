import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'profile.dart';
import 'sql_notebook.dart';

class ConnectionHistory {
  static const _key = 'profiles';
  static const _secure = FlutterSecureStorage();

  // Use the full canonical profile, including TLS and database, as the key.
  String _id(Profile profile) =>
      'db.${base64Url.encode(utf8.encode(profile.identity))}';

  Future<List<Profile>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final entries = prefs.getStringList(_key) ?? [];
    return entries.map(Profile.decode).whereType<Profile>().toList();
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

  Future<List<Profile>> remember(
    Profile p, {
    String? secret,
    Profile? replaces,
  }) async {
    final old = await load();
    final others = old.where(
      (e) => e.identity != p.identity && e.identity != replaces?.identity,
    );
    final next = [
      p,
      for (final other in others)
        if (p.pinned && other.pinned) other.copy(pinned: false) else other,
    ];
    if (secret != null && secret.isNotEmpty) {
      await _secure.write(key: _id(p), value: secret);
    } else if (old.any((e) => e.identity == p.identity)) {
      await forgetPassword(p);
    }
    try {
      await _write(next);
    } catch (_) {
      if (!old.any((e) => e.identity == p.identity)) await forgetPassword(p);
      rethrow;
    }
    if (replaces != null && replaces.identity != p.identity) {
      await forgetPassword(replaces);
    }
    return next;
  }

  Future<List<Profile>> setDefault(Profile p) async {
    final profiles = await load();
    final next = [
      for (final item in profiles)
        item.copy(pinned: !p.pinned && item.identity == p.identity),
    ];
    await _write(next);
    return next;
  }

  Future<List<Profile>> touch(Profile p) async {
    final all = await load();
    final index = all.indexWhere((e) => e.identity == p.identity);
    if (index > 0) {
      final used = all.removeAt(index);
      all.insert(0, used);
      await _write(all);
    }
    return all;
  }

  Future<List<Profile>> remove(Profile p) async {
    final old = await load();
    final next = old.where((h) => h.identity != p.identity).toList();
    await forgetPassword(p);
    await SqlNotebook(p).deleteAll();
    await _write(next);
    return next;
  }
}
