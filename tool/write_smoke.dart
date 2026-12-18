import 'dart:io';

import 'package:pocketdb/database.dart';
import 'package:pocketdb/profile.dart';
import 'package:pocketdb/queries.dart';
import 'package:pocketdb/statements.dart';

import 'smoke.dart' show check;

Future<void> main() async {
  final env = Platform.environment;
  if (env['DB_HOST'] != '127.0.0.1' ||
      env['POCKETDB_WRITE_TEST'] != 'pocket_sample') {
    throw StateError('Use a disposable loopback fixture only.');
  }
  final engine = Engine.values.byName(env['DB_ENGINE']!);
  final p = Profile(
    engine: engine,
    host: '127.0.0.1',
    port: int.parse(env['DB_PORT']!),
    database: env['DB_NAME']!,
    user: env['DB_USER']!,
    tls: env['DB_TLS'] != 'off',
  );
  final db = Database(p, env['DB_PASSWORD'] ?? '');
  final sql = SqlBuilder(engine);
  final table = TableRef(p.isPostgres ? 'public' : p.database, 'pocket_sample');
  final target = '${sql.quote(table.schema)}.${sql.quote(table.name)}';
  final fields = await db.describe(table);
  final id = (10000000 + DateTime.now().microsecondsSinceEpoch % 90000000)
      .toString();
  final condition = "id = $id AND city = '杭州'";
  Future<Grid> read() => db.run('SELECT note FROM $target WHERE id=$id', 0);
  Future<WriteOutcome> apply(WritePlan plan, bool commit) => db.write(
    plan,
    decide: (n) async {
      check(n == 1, 'one affected row');
      return commit;
    },
  );
  WritePlan raw(String text) => WritePlan.statement(text, pg: p.isPostgres);
  WritePlan form(Operation op, Map<String, String?> values) =>
      WritePlan.form(sql, table, fields, op, values, original: {'id': id});
  check((await read()).count == 0, 'unique temporary id');
  final clean = raw('DELETE FROM $target WHERE $condition');
  var inserted = false;
  try {
    await apply(raw("INSERT INTO $target (id,city) VALUES ($id,'杭州')"), false);
    check((await read()).count == 0, 'rollback insert');
    await apply(
      form(Operation.insert, {'id': id, 'city': '杭州', 'note': null}),
      true,
    );
    inserted = true;
    check((await read()).rows.single.single == null, 'bound null');
    await apply(form(Operation.update, {'note': "汉字 O'Neil"}), true);
    check((await read()).rows.single.single == "汉字 O'Neil", 'bound text');
    await apply(raw("UPDATE $target SET note='撤销' WHERE $condition"), false);
    check((await read()).rows.single.single == "汉字 O'Neil", 'rollback update');
    await apply(raw("UPDATE $target SET note='已完成' WHERE $condition"), true);
    check((await read()).rows.single.single == '已完成', 'commit update');
    await apply(clean, false);
    check((await read()).count == 1, 'rollback delete');
    await apply(form(Operation.delete, {}), true);
    inserted = false;
    check((await read()).count == 0, 'delete');
    try {
      await db.write(form(Operation.delete, {}), decide: (_) async => true);
      throw StateError('Missing record should fail');
    } on QueryIssue catch (e) {
      check(e.message.contains('影响 0 行'), 'missing row rejected');
    }
    stdout.writeln('${engine.title}: all write and rollback checks passed');
  } finally {
    if (inserted) await db.write(clean, decide: (count) async => count == 1);
  }
}
