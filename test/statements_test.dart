import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdb/profile.dart';
import 'package:pocketdb/queries.dart';
import 'package:pocketdb/statements.dart';

void main() {
  final issue = throwsA(isA<QueryIssue>());
  final pg = SqlBuilder(Engine.postgres);
  const t = TableRef('public', 'trans"action');
  const fields = [
    FieldInfo('tenant', 'integer', false, true),
    FieldInfo('id', 'integer', false, true, generated: true),
    FieldInfo('name', 'text', false, false),
    FieldInfo('note', 'text', true, false, hasDefault: true),
  ];
  const row = {'id': '98', 'tenant': '2', 'name': '原名'};

  test(
    'selection, cursor and escaped semicolon respect statement boundaries',
    () {
      const src = "SELECT 'a;''b';\nUPDATE orders SET note='完成' WHERE id=1;";
      expect(currentStatement(src, 0, 0), "SELECT 'a;''b'");
      expect(
        currentStatement(src, src.length, src.length),
        startsWith('UPDATE'),
      );
      expect(currentStatement(src, 0, src.indexOf('\n')), endsWith(';'));
      expect(() => currentStatement(src, 0, src.length), issue);
      expect(() => currentStatement(src, -1, -1), issue);
      expect(
        formatSql("select 'order by  a' from t where id=1;"),
        "SELECT 'order by  a'\nFROM t\nWHERE id=1;",
      );
    },
  );
  test(
    'write preview reports the actual quoted target and the outer condition',
    () {
      final command = WritePlan.statement(
        'UPDATE "Foo"."My Table" SET a=1 WHERE b=9;',
        pg: true,
      );
      expect(command.table.schema, 'Foo');
      expect(command.table.name, 'My Table');
      expect(command.condition, 'b=9');
      expect(
        WritePlan.statement(
          "INSERT INTO `db`.`t` (x) VALUES ('a;b')",
          pg: false,
        ).table.name,
        't',
      );
    },
  );

  for (final sql in [
    "UPDATE t SET name='WHERE'",
    'UPDATE t SET value=(SELECT id FROM y WHERE id=1)',
    'DELETE FROM t',
    'UPDATE t SET id=9 WHERE',
    'DELETE FROM t WHERE id=1; DELETE FROM t WHERE id=2',
    'DELETE FROM t /* WHERE id=1 */',
    'UPDATE t SET id=2 -- WHERE',
    'DROP TABLE t',
    'TRUNCATE t',
    'COMMIT',
    'ALTER TABLE t ADD f int',
    'INSERT INTO t VALUES (1) RETURNING id',
    "DELETE FROM t WHERE id='broken",
  ]) {
    test('rejects $sql', () {
      expect(() => WritePlan.statement(sql, pg: true), issue);
      expect(() => WritePlan.statement(sql, pg: false), issue);
    });
  }
  test('forms quote identifiers and bind every value and full composite key', () {
    const value = "上海 O'Neil";
    final update = WritePlan.form(pg, t, fields, Operation.update, {
      'name': value,
    }, original: row);
    expect(
      update.sql,
      r'UPDATE "public"."trans""action" SET "name" = $1 WHERE "tenant" = $2 AND "id" = $3',
    );
    expect(update.parameters, [value, '2', '98']);
    final delete = WritePlan.form(
      SqlBuilder(Engine.mysql),
      t,
      fields,
      Operation.delete,
      {},
      original: row,
    );
    expect(delete.sql, endsWith('WHERE `tenant` = ? AND `id` = ?'));
    expect(delete.singleRow, isTrue);
  });
  test('default omission is different from empty or NULL', () {
    final data = {'tenant': '2', 'name': '测试'};
    final plan = WritePlan.form(pg, t, fields, Operation.insert, data);
    expect(plan.sql, isNot(contains('note')));
    expect(plan.sql, isNot(contains('"id"')));
    for (final note in [null, '']) {
      expect(
        WritePlan.form(pg, t, fields, Operation.insert, {
          ...data,
          'note': note,
        }).parameters.last,
        note,
      );
    }
  });
  test(
    'no form writes to views, generated fields, keys, incomplete or missing identities',
    () {
      expect(
        () => WritePlan.form(pg, t, fields, Operation.update, {
          'tenant': '3',
        }, original: row),
        issue,
      );
      expect(
        () => WritePlan.form(pg, t, fields, Operation.insert, {'id': '1'}),
        issue,
      );
      expect(
        () => WritePlan.form(
          pg,
          t,
          fields,
          Operation.delete,
          {},
          original: {'id': '4'},
        ),
        issue,
      );
      expect(
        () => WritePlan.form(
          pg,
          t,
          fields.skip(2).toList(),
          Operation.delete,
          {},
          original: row,
        ),
        issue,
      );
      expect(
        () => WritePlan.form(pg, t, fields, Operation.update, {
          'name': null,
        }, original: row),
        issue,
      );
      expect(
        () => WritePlan.form(
          pg,
          const TableRef('a', 'v', view: true),
          fields,
          Operation.delete,
          {},
          original: row,
        ),
        issue,
      );
    },
  );
}
