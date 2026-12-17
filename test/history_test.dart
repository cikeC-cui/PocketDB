import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdb/history.dart';
import 'package:pocketdb/profile.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const p = Profile(
    engine: Engine.mysql,
    host: 'db.example.org',
    port: 3306,
    database: 'shop',
    user: 'reader',
    tls: true,
  );
  final store = ConnectionHistory();
  final synthetic = DateTime.now().microsecondsSinceEpoch.toRadixString(36);

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });

  test('pre-existing metadata loads and contains no password', () async {
    SharedPreferences.setMockInitialValues({
      'profiles': [p.encode()],
    });
    expect((await store.load()).single.encode(), p.encode());
    expect(await store.hasPassword(p), isFalse);
    await store.remember(p, secret: synthetic);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('profiles'), [p.encode()]);
    expect(prefs.getKeys(), {'profiles'});
    expect(await store.hasPassword(p), isTrue);
    await store.remember(p);
    expect(await store.hasPassword(p), isFalse);
  });

  test(
    'a changed server, transport or user cannot borrow the saved password',
    () async {
      await store.remember(p, secret: synthetic);
      for (final edit in {
        'db.example.org': 'new.example.org',
        '3306': '3307',
        'true': 'false',
        'reader': 'observer',
        'mysql': 'maria',
      }.entries) {
        final changed = Profile.decode(
          p.encode().replaceFirst(edit.key, edit.value),
        )!;
        expect(await store.passwordFor(p, changed), isNull);
      }
      expect(
        await store.passwordFor(p, p.atDatabase('other')) == synthetic,
        isTrue,
      );
    },
  );

  test(
    'old profiles and encrypted keys survive aliases and default changes',
    () async {
      await store.remember(p, secret: synthetic);
      final named = p.copy(alias: '销售库', pinned: true);
      await store.remember(named, secret: synthetic, replaces: p);
      expect(named.identity, p.encode());
      expect(await store.passwordFor(named, named) == synthetic, isTrue);
      await store.remember(p.atDatabase('reports').copy(pinned: true));
      final profiles = await store.load();
      expect(profiles.singleWhere((e) => e.pinned).database, 'reports');
      expect(profiles.last.title, '销售库');
      expect(await store.hasPassword(profiles.last), isTrue);
      await store.remove(profiles.last);
      expect(await store.hasPassword(named), isFalse);
    },
  );

  test('saved profiles are not evicted after ten recent connections', () async {
    await store.remember(p, secret: synthetic);
    for (var i = 0; i < 11; i++) {
      await store.remember(p.atDatabase('db$i'));
    }
    expect(await store.load(), hasLength(12));
    expect(await store.hasPassword(p), isTrue);
    expect((await store.touch(p)).first.identity, p.identity);
  });
}
