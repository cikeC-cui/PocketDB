import 'dart:async';
import 'package:flutter/material.dart';

import 'database.dart';
import 'queries.dart';

enum SuggestionType { keyword, table, field }

class SqlSuggestion {
  const SqlSuggestion(
    this.kind,
    this.name,
    this.replacement,
    this.start,
    this.end,
  );
  final SuggestionType kind;
  final String name, replacement;
  final int start, end;

  TextEditingValue apply(TextEditingValue input) => TextEditingValue(
    text: input.text.replaceRange(start, end, replacement),
    selection: TextSelection.collapsed(offset: start + replacement.length),
  );
}

class SqlCompletion {
  SqlCompletion(
    this.db,
    this.tables, {
    TableRef? table,
    List<FieldInfo>? fields,
  }) {
    if (table != null && fields != null) cache[table] = Future.value(fields);
  }
  final Browser db;
  final List<TableRef> tables;
  final cache = <TableRef, Future<List<FieldInfo>>>{};
  late final dialect = SqlBuilder(db.profile.engine);

  static const words = [
    'SELECT',
    'FROM',
    'WHERE',
    'ORDER BY',
    'GROUP BY',
    'LIMIT',
    'LEFT JOIN',
    'JOIN',
    'ON',
    'AND',
    'OR',
    'AS',
    'DISTINCT',
    'INSERT INTO',
    'UPDATE',
    'SET',
    'VALUES',
    'DELETE FROM',
    'DESC',
    'ASC',
    'BETWEEN',
    'LIKE',
    'IS NULL',
    'IS NOT NULL',
    'COUNT',
    'SUM',
    'AVG',
    'MAX',
    'MIN',
    'HAVING',
    'OFFSET',
  ];
  static const _id = r'(?:"(?:[^"]|"")*"|`(?:[^`]|``)*`|[\w\u0080-\uffff]+)';
  static final _references = RegExp(
    r'\b(?:from|join|update|into)\s+(?:(' +
        _id +
        r')\s*\.\s*)?(' +
        _id +
        r')(?:\s+(?:as\s+)?(?!(?:where|join|inner|left|right|full|cross|set|values|order|group|on|limit)\b)(' +
        _id +
        r'))?',
    caseSensitive: false,
  );
  static final _suffix = RegExp(r'(?:(' + _id + r')\.)?([\w\u0080-\uffff]*)$');
  static final _sources = RegExp(
    r'\b(?:from|join|into|update)\s*$',
    caseSensitive: false,
  );
  static final _quoted = RegExp(r"'(?:''|[^'])*'|--[^\n]*|/\*[\s\S]*?\*/");
  static final _reserved = RegExp(
    r'^(?:order|join|where|on|set|group|limit|as|having|values|left|right|inner|outer|full|cross|union|offset|returning)$',
    caseSensitive: false,
  );

  static String clean(String s) {
    if (s.length >= 2 && (s.startsWith('"') || s.startsWith('`'))) {
      return s.substring(1, s.length - 1).replaceAll(s[0] + s[0], s[0]);
    }
    return s;
  }

  Future<List<FieldInfo>> _fields(TableRef table) async {
    try {
      return await cache.putIfAbsent(table, () => db.describe(table));
    } catch (_) {
      cache.removeWhere((key, _) => key == table);
      return [];
    }
  }

  Future<List<SqlSuggestion>> suggest(String input, int cursor) async {
    if (cursor < 0 || cursor > input.length || input.length > 16000) return [];
    final before = input.substring(0, cursor);
    final prior = before.replaceAll(_quoted, ' ');
    if (prior.contains("'") || RegExp(r'--[^\n]*$').hasMatch(before)) return [];
    final suffix = _suffix.firstMatch(before);
    if (suffix == null) return [];
    final prefix = suffix[2]!.toLowerCase();
    final qualifier = clean(suffix[1] ?? '').toLowerCase();
    final source = _sources.hasMatch(before.substring(0, suffix.start));
    if (prefix.isEmpty && qualifier.isEmpty && !source) return [];
    final start = cursor - suffix[2]!.length;
    final after = RegExp(
      r'^[\w\u0080-\uffff]*',
    ).firstMatch(input.substring(cursor))!;
    final end = cursor + after.end;
    final suggestions = <SqlSuggestion>[];
    void add(SuggestionType kind, String name, String replacement) {
      if (suggestions.length >= 12 ||
          suggestions.any((s) => s.replacement == replacement)) {
        return;
      }
      suggestions.add(SqlSuggestion(kind, name, replacement, start, end));
    }

    if (source) {
      for (final table in tables) {
        if (qualifier.isNotEmpty && table.schema.toLowerCase() != qualifier) {
          continue;
        }
        if (!table.name.toLowerCase().startsWith(prefix)) continue;
        final name = dialect.quote(table.name);
        add(
          SuggestionType.table,
          '${table.schema}.${table.name}',
          qualifier.isEmpty ? '${dialect.quote(table.schema)}.$name' : name,
        );
        if (suggestions.length == 12) break;
      }
      return suggestions;
    }

    final stripped = input.replaceAllMapped(_quoted, (m) => ' ' * m[0]!.length);
    final begin = stripped.substring(0, cursor).lastIndexOf(';') + 1;
    final stop = stripped.indexOf(';', cursor);
    final current = stripped.substring(begin, stop < 0 ? null : stop);
    final matches = <TableRef>{};
    for (final m in _references.allMatches(current)) {
      final schema = clean(m[1] ?? '').toLowerCase();
      final name = clean(m[2]!).toLowerCase();
      final alias = clean(m[3] ?? '').toLowerCase();
      if (qualifier.isNotEmpty &&
          qualifier != name &&
          (alias != qualifier || _reserved.hasMatch(alias))) {
        continue;
      }
      final refs = tables.where(
        (t) =>
            t.name.toLowerCase() == name &&
            (schema.isEmpty || t.schema.toLowerCase() == schema),
      );
      if (refs.length == 1) matches.add(refs.first);
    }
    if (qualifier.isEmpty) {
      for (final keyword in words) {
        if (keyword.toLowerCase().startsWith(prefix) &&
            keyword != before.substring(start)) {
          add(SuggestionType.keyword, keyword, keyword);
        }
      }
    }
    if (matches.length == 1) {
      for (final field in await _fields(matches.single)) {
        if (field.name.toLowerCase().startsWith(prefix)) {
          add(SuggestionType.field, field.name, dialect.quote(field.name));
        }
      }
    }
    return suggestions;
  }
}

class CompletionBar extends StatefulWidget {
  const CompletionBar({
    super.key,
    required this.text,
    required this.focus,
    required this.engine,
    required this.onInsert,
  });
  final TextEditingController text;
  final FocusNode focus;
  final SqlCompletion engine;
  final VoidCallback onInsert;
  @override
  State<CompletionBar> createState() => _CompletionBarState();
}

class _CompletionBarState extends State<CompletionBar> {
  Timer? wait;
  List<SqlSuggestion> choices = [];
  int revision = 0;
  @override
  void initState() {
    super.initState();
    widget.text.addListener(changed);
    widget.focus.addListener(changed);
  }

  void changed() {
    wait?.cancel();
    final id = ++revision;
    final value = widget.text.value;
    if (choices.isNotEmpty) setState(() => choices = []);
    if (!widget.focus.hasFocus ||
        !value.composing.isCollapsed ||
        !value.selection.isCollapsed) {
      return;
    }
    wait = Timer(const Duration(milliseconds: 180), () async {
      final result = await widget.engine.suggest(
        value.text,
        value.selection.extentOffset,
      );
      if (mounted && id == revision) setState(() => choices = result);
    });
  }

  @override
  void dispose() {
    wait?.cancel();
    widget.text.removeListener(changed);
    widget.focus.removeListener(changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (choices.isEmpty) return const SizedBox.shrink();
    return TextFieldTapRegion(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final suggestion in choices)
              TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xff9de3c1),
                ),
                icon: Icon(switch (suggestion.kind) {
                  SuggestionType.keyword => Icons.code,
                  SuggestionType.table => Icons.grid_on_rounded,
                  SuggestionType.field => Icons.view_column_outlined,
                }, size: 16),
                label: Text(suggestion.name),
                onPressed: () {
                  widget.text.value = suggestion.apply(widget.text.value);
                  widget.focus.requestFocus();
                  widget.onInsert();
                },
              ),
          ],
        ),
      ),
    );
  }
}
