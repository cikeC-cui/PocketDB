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

  test('removal and eviction erase the associated secure entries', () async {
    await store.remember(p, secret: synthetic);
    for (var i = 0; i < ConnectionHistory.limit; i++) {
      await store.remember(p.atDatabase('sample$i'), secret: synthetic);
    }
    final current = await store.load();
    expect(current, hasLength(ConnectionHistory.limit));
    expect(await store.hasPassword(p), isFalse);
    await store.remove(current.first);
    expect(await store.hasPassword(current.first), isFalse);
    expect(await store.hasPassword(current.last), isTrue);
  });
}
