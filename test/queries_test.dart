import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdb/profile.dart';
import 'package:pocketdb/queries.dart';

void main() {
  final mysql = SqlBuilder(Engine.mysql);
  final pg = SqlBuilder(Engine.postgres);

  test('saved profile only has explicitly allowed connection metadata', () {
    const profile = Profile(
      engine: Engine.postgres,
      host: 'db.example.org',
      port: 5432,
      database: 'sample',
      user: 'reader',
      tls: true,
    );
    expect(
      (jsonDecode(profile.encode()) as Map).keys,
      unorderedEquals(['engine', 'host', 'port', 'database', 'user', 'tls']),
    );
    expect(Profile.decode(profile.encode())!.encode(), profile.encode());
    expect(Profile.decode('oops'), isNull);
    expect(
      Profile.decode(profile.encode().replaceFirst('postgres', 'unknown')),
      isNull,
    );
  });

  test('quotes schema, table and composite keys per engine', () {
    const table = TableRef('sales', 'a"b`c');
    const fields = [
      FieldInfo('k1', 'int', false, true),
      FieldInfo('k2', 'int', false, true),
      FieldInfo('value', 'text', true, false),
    ];
    expect(
      pg.select(table, fields),
      'SELECT * FROM "sales"."a""b`c"\nORDER BY "k1", "k2"',
    );
    expect(
      mysql.select(table, fields),
      'SELECT * FROM `sales`.`a"b``c`\nORDER BY `k1`, `k2`',
    );
    expect(mysql.browse(table, [], 1), endsWith('LIMIT 51 OFFSET 50'));
    expect(() => mysql.browse(table, [], -1), throwsA(isA<QueryIssue>()));
  });

  test('one SELECT, user limit retained, one extra row for navigation', () {
    final query = pg.custom("  select 'drop' AS action LIMIT 120; ", 2);
    expect(query, contains("select 'drop' AS action LIMIT 120"));
    expect(query, endsWith('LIMIT 51 OFFSET 100'));
    expect(const Grid(['id'], []).hasMore, isFalse);
    final page = Grid(['id'], List.generate(51, (i) => [i.toString()]));
    expect(page.hasMore, isTrue);
    expect(page.count, 50);
  });

  for (final query in [
    '',
    'DELETE FROM t',
    'UPDATE t SET id=1',
    'SELECT 1; SELECT 2',
    'SELECT * INTO t FROM items',
    "SELECT 1 INTO OUTFILE 'a'",
    'SELECT 1 -- comment',
    'SELECT /* comment */ id FROM t',
    'SELECT * FROM t FOR UPDATE',
    'SELECT 1;;',
  ]) {
    test('reject unsupported input $query', () {
      expect(() => pg.custom(query, 0), throwsA(isA<QueryIssue>()));
      expect(() => mysql.custom(query, 0), throwsA(isA<QueryIssue>()));
    });
  }
}
