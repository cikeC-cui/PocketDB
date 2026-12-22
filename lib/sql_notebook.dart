import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'profile.dart';
import 'queries.dart';

enum Shelf {
  favorites('收藏'),
  history('历史'),
  drafts('草稿');

  const Shelf(this.label);
  final String label;
}

class SqlEntry {
  const SqlEntry({
    required this.id,
    required this.sql,
    required this.title,
    required this.time,
    this.group = '',
  });

  final String id, sql, title, group;
  final DateTime time;

  Map<String, Object> toJson() => {
    'id': id,
    'title': title,
    'sql': sql,
    'group': group,
    'at': time.microsecondsSinceEpoch,
  };

  factory SqlEntry.fromJson(Map<String, dynamic> item) => SqlEntry(
    id: item['id'] as String,
    sql: item['sql'] as String,
    title: item['title'] as String,
    group: item['group'] as String,
    time: DateTime.fromMicrosecondsSinceEpoch(item['at'] as int),
  );

  bool matches(String text) {
    final search = text.trim().toLowerCase();
    return [title, group, sql].any((s) => s.toLowerCase().contains(search));
  }
}

class SqlNotebook {
  SqlNotebook(Profile profile)
    : scope = sha256.convert(utf8.encode(profile.identity)).toString();

  final String scope;
  static const _secure = FlutterSecureStorage();
  static const historyLimit = 100;
  static final _random = Random.secure();
  String _newId() =>
      base64Url.encode(List.generate(16, (_) => _random.nextInt(256)));
  static final _pending = <String, Future<void>>{};
  String _key(Shelf shelf) => 'sql.v1.$scope.${shelf.name}';

  // Serialize changes within this database, including saves still running after a pop.
  Future<T> _queue<T>(Future<T> Function() task) {
    final prior = _pending[scope];
    final result = prior == null
        ? Future<T>.sync(task)
        : prior.then((_) => task());
    late final Future<void> done;
    void release() {
      _pending.removeWhere(
        (key, future) => key == scope && identical(future, done),
      );
    }

    done = result.then<void>(
      (_) => release(),
      onError: (Object _, StackTrace _) => release(),
    );
    _pending[scope] = done;
    return result;
  }

  Future<List<SqlEntry>> _read(Shelf shelf) async {
    final data = await _secure.read(key: _key(shelf));
    if (data == null) return [];
    return [
      for (final entry in jsonDecode(data) as List)
        SqlEntry.fromJson(entry as Map<String, dynamic>),
    ];
  }

  Future<List<SqlEntry>> list(Shelf shelf) => _queue(() => _read(shelf));

  Future<void> _replace(Shelf shelf, String id, SqlEntry? entry) =>
      _queue(() async {
        final records = await _read(shelf);
        records.removeWhere((e) => e.id == id);
        if (entry != null) records.insert(0, entry);
        if (shelf == Shelf.history && records.length > historyLimit) {
          records.length = historyLimit;
        }
        if (records.isEmpty) {
          await _secure.delete(key: _key(shelf));
        } else {
          await _secure.write(key: _key(shelf), value: jsonEncode(records));
        }
      });

  Future<void> favorite(
    String sql,
    String title, {
    String group = '',
    String? id,
  }) {
    if (title.trim().isEmpty || sql.trim().isEmpty) {
      throw const QueryIssue('请输入名称和 SQL');
    }
    final now = DateTime.now();
    final key = id ?? _newId();
    return _replace(
      Shelf.favorites,
      key,
      SqlEntry(
        id: key,
        sql: sql,
        title: title.trim(),
        group: group.trim(),
        time: now,
      ),
    );
  }

  Future<void> record(String sql, String outcome) {
    final now = DateTime.now();
    final id = _newId();
    return _replace(
      Shelf.history,
      id,
      SqlEntry(id: id, sql: sql, title: outcome, time: now),
    );
  }

  static String draftId(TableRef? table) =>
      table == null ? 'editor' : jsonEncode([table.schema, table.name]);
  Future<SqlEntry?> draft(TableRef? table) async {
    final entries = await list(Shelf.drafts);
    return entries.where((entry) => entry.id == draftId(table)).firstOrNull;
  }

  Future<void> saveDraft(TableRef? table, String sql) {
    final id = draftId(table);
    final title = table == null ? '通用编辑器' : '${table.schema}.${table.name}';
    return _replace(
      Shelf.drafts,
      id,
      sql.trim().isEmpty
          ? null
          : SqlEntry(id: id, sql: sql, title: title, time: DateTime.now()),
    );
  }

  Future<void> remove(Shelf shelf, String id) => _replace(shelf, id, null);
  Future<void> clear(Shelf shelf) =>
      _queue(() => _secure.delete(key: _key(shelf)));
  Future<void> deleteAll() => _queue(() async {
    for (final shelf in Shelf.values) {
      await _secure.delete(key: _key(shelf));
    }
  });
}
