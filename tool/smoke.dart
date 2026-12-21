import 'dart:io';

import 'package:pocketdb/database.dart';
import 'package:pocketdb/profile.dart';
import 'package:pocketdb/queries.dart';
import 'package:pocketdb/table_query.dart';

void check(bool condition, String step) {
  if (!condition) throw StateError('Failed: $step');
}

Future<void> main() async {
  final env = Platform.environment;
  final engine = Engine.values.byName(env['DB_ENGINE']!);
  final profile = Profile(
    engine: engine,
    host: env['DB_HOST']!,
    port: int.parse(env['DB_PORT'] ?? engine.port.toString()),
    database: env['DB_NAME']!,
    user: env['DB_USER']!,
    tls: env['DB_TLS'] != 'off',
  );
  final db = Database(profile, env['DB_PASSWORD'] ?? '');
  final available = await db.atDatabase('').databases();
  check(
    available.names.contains(profile.database),
    'list databases without a name',
  );
  check(
    profile.isPostgres ? available.current != null : available.current == null,
    'detect the initial database',
  );
  final selectedDb = await db.atDatabase(profile.database).databases();
  check(selectedDb.current == profile.database, 'selected database');
  final tables = await db.tables();
  final table = tables.singleWhere(
    (t) =>
        t.name == 'pocket_sample' &&
        t.schema ==
            (env['DB_SCHEMA'] ??
                (profile.isPostgres ? 'public' : profile.database)),
  );
  final fields = await db.describe(table);
  check(
    fields.length == 3 && fields.first.primary && !fields.first.nullable,
    'primary key',
  );
  final first = await db.browse(table, fields, 0);
  check(
    first.count == 50 && first.hasMore && first.rows[0][0] == '1',
    'first page',
  );
  final last = await db.browse(table, fields, 1);
  check(
    last.count == 2 && !last.hasMore && last.rows[1][0] == '52',
    'last page',
  );
  const query = TableQuery(
    size: 20,
    sort: 'id',
    descending: true,
    rules: [
      FilterRule('id', Operator.range, '2', '44'),
      FilterRule('city', Operator.contains, '海'),
      FilterRule('note', Operator.isNull),
    ],
  );
  final middle = await db.browse(table, fields, 1, options: query);
  check(
    middle.count == 20 && middle.hasMore && middle.rows.first.first == '24',
    'filtered page',
  );
  check(await db.countRows(table, fields, query) == 43, 'filtered count');
  final either = query.filtered(const [
    FilterRule('id', Operator.anyOf, '2,3'),
    FilterRule('id', Operator.atLeast, '51'),
  ], true);
  check(await db.countRows(table, fields, either) == 4, 'OR and IN');
  final sql = SqlBuilder(engine).select(table, fields);
  final selected = await db.run('$sql;', 1);
  check(
    selected.rows.last[1] == '上海' && selected.rows.last[2] == null,
    'custom SELECT, Unicode and NULL',
  );
  final empty = await db.run('SELECT 1 AS id WHERE 1 = 0', 0);
  check(empty.columns.single == 'id' && empty.count == 0, 'empty results');
  stdout.writeln('${engine.title}: all checks passed');
}
