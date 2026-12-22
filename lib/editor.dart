import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';

import 'components.dart';
import 'completion.dart';
import 'database.dart';
import 'design.dart';
import 'queries.dart';
import 'results.dart';
import 'statements.dart';
import 'sql_library.dart';
import 'sql_notebook.dart';
import 'write_controls.dart';

void openEditor(
  BuildContext context,
  Browser db, {
  required List<TableRef> tables,
  String sql = '',
  VoidCallback? onWrite,
  TableRef? table,
  List<FieldInfo>? fields,
}) {
  final completion = SqlCompletion(db, tables, table: table, fields: fields);
  Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => _Editor(
        db: db,
        sql: sql,
        onWrite: onWrite,
        completion: completion,
        table: table,
      ),
    ),
  );
}

class SqlController extends TextEditingController {
  SqlController(String sql) : super(text: sql);

  static final tokens = RegExp(
    r"""'(?:''|[^'])*'|"(?:""|[^"])*"|`(?:``|[^`])*`|\b(?:select|insert|update|delete|set|values|into|default|distinct|from|where|group\s+by|order\s+by|having|limit|offset|as|inner|left|right|outer|join|on|and|or|not|is|null|like|between|in|desc|asc|case|when|then|else|end|union|all|count|sum|avg|min|max)\b|\b\d+(?:\.\d+)?\b""",
    caseSensitive: false,
  );

  void insertClause(String clause) {
    final start = selection.isValid ? selection.start : text.length;
    final end = selection.isValid ? selection.end : text.length;
    final space = start > 0 && !RegExp(r'\s').hasMatch(text[start - 1]);
    final addition = '${space ? ' ' : ''}$clause ';
    value = TextEditingValue(
      text: text.replaceRange(start, end, addition),
      selection: TextSelection.collapsed(offset: start + addition.length),
    );
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    // Keep the platform composing underline while a Chinese IME is active.
    if ((withComposing && !value.composing.isCollapsed) ||
        text.length > 16000) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    final spans = <InlineSpan>[];
    var offset = 0;
    for (final m in tokens.allMatches(text)) {
      if (m.start > offset) {
        spans.add(TextSpan(text: text.substring(offset, m.start)));
      }
      final token = m[0]!;
      final color = switch (token[0]) {
        "'" => const Color(0xfff2ca91),
        '"' || '`' => const Color(0xffc1d7fc),
        _ =>
          int.tryParse(token[0]) == null
              ? const Color(0xff99dfbe)
              : const Color(0xffefb797),
      };
      spans.add(
        TextSpan(
          text: token,
          style: TextStyle(color: color),
        ),
      );
      offset = m.end;
    }
    if (offset < text.length) spans.add(TextSpan(text: text.substring(offset)));
    return TextSpan(style: style, children: spans);
  }
}

class _Editor extends StatefulWidget {
  const _Editor({
    required this.db,
    required this.sql,
    this.onWrite,
    this.table,
    required this.completion,
  });
  final SqlCompletion completion;
  final TableRef? table;
  final Browser db;
  final String sql;
  final VoidCallback? onWrite;

  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> with WidgetsBindingObserver {
  late final text = SqlController(widget.sql);
  final focus = FocusNode();
  late final notebook = SqlNotebook(widget.db.profile);
  Timer? timer;
  int revision = 0;
  bool dirty = false;
  late String lastText = widget.sql;
  String draftState = '';
  final scroll = ScrollController();
  bool writable = false, busy = false, full = false;
  String? error, status, query;
  Grid? initial;
  double ratio = .49;
  int elapsed = 0, serial = 0;
  static const codeStyle = TextStyle(
    fontFamily: 'monospace',
    color: ivory,
    fontSize: 15,
    height: 1.65,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    text.addListener(edited);
    unawaited(restore());
  }

  Future<void> restore() async {
    try {
      final saved = await notebook.draft(widget.table);
      if (!mounted || revision != 0 || saved == null) return;
      lastText = saved.sql;
      text.value = TextEditingValue(
        text: lastText,
        selection: TextSelection.collapsed(offset: lastText.length),
      );
      setState(() => draftState = '已恢复草稿');
    } catch (_) {
      if (mounted) setState(() => draftState = '草稿读取失败');
    }
  }

  void edited() {
    if (text.text == lastText) return;
    lastText = text.text;
    revision++;
    dirty = true;
    timer?.cancel();
    if (draftState.isNotEmpty) setState(() => draftState = '');
    timer = Timer(
      const Duration(milliseconds: 600),
      () => unawaited(flushDraft()),
    );
  }

  Future<void> flushDraft() async {
    timer?.cancel();
    if (!dirty) return;
    dirty = false;
    final id = revision;
    final sql = lastText == widget.sql ? '' : lastText;
    try {
      await notebook.saveDraft(widget.table, sql);
      if (mounted && revision == id) {
        setState(() => draftState = sql.trim().isEmpty ? '' : '草稿已保存');
      }
    } catch (_) {
      if (mounted && revision == id) {
        setState(() {
          dirty = true;
          draftState = '草稿保存失败';
        });
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) unawaited(flushDraft());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    text.removeListener(edited);
    unawaited(flushDraft());
    focus.dispose();
    text.dispose();
    scroll.dispose();
    super.dispose();
  }

  void clearResult() {
    if (initial == null && error == null && status == null) return;
    setState(() {
      initial = null;
      query = null;
      status = null;
      error = null;
    });
  }

  String lineNumbers(BuildContext context, String source, double width) {
    final layout = TextPainter(
      text: TextSpan(
        text: source,
        style: DefaultTextStyle.of(context).style.merge(codeStyle),
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.localeOf(context),
    )..layout(maxWidth: math.max(1, width - 44));
    final lines = layout.computeLineMetrics();
    var number = 1;
    final result = <String>['1'];
    for (var i = 1; i < lines.length; i++) {
      result.add(lines[i - 1].hardBreak ? '${++number}' : '');
    }
    layout.dispose();
    return result.join('\n');
  }

  void setText(String value) {
    text.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
    clearResult();
  }

  void format() {
    try {
      setText(formatSql(text.text));
    } on QueryIssue catch (e) {
      setState(() => error = e.message);
    }
  }

  void template(String kind) {
    final src = widget.sql;
    final table = src.startsWith('SELECT * FROM ')
        ? src.split('\n').first.substring(14)
        : 'table_name';
    final sample = switch (kind) {
      'INSERT' => "INSERT INTO $table (column_name)\nVALUES ('');",
      'UPDATE' => "UPDATE $table\nSET column_name = ''\nWHERE ",
      'DELETE' => 'DELETE FROM $table\nWHERE ',
      _ => 'SELECT *\nFROM $table\nLIMIT 50;',
    };
    focus.requestFocus();
    if (text.text.trim().isEmpty || text.text == widget.sql) {
      setText(sample);
    } else {
      final before = text.text.trimRight();
      setText('$before${before.endsWith(';') ? '' : ';'}\n\n$sample');
    }
  }

  Future<void> favorite() async {
    final selection = text.selection;
    final sql = selection.isValid && !selection.isCollapsed
        ? selection.textInside(text.text)
        : text.text;
    focus.unfocus();
    if (sql.trim().isEmpty) {
      await library(Shelf.favorites);
      return;
    }
    final ok = await favoriteDialog(context, notebook, sql);
    if (mounted && ok) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('已保存收藏')));
    }
  }

  void resetDraft() {
    if (!mounted) return;
    timer?.cancel();
    revision++;
    dirty = false;
    lastText = widget.sql;
    setText(lastText);
    setState(() => draftState = '');
  }

  Future<void> library(Shelf section) async {
    focus.unfocus();
    await flushDraft();
    if (!mounted) return;
    final chosen = await Navigator.push<SqlEntry>(
      context,
      MaterialPageRoute(
        builder: (_) => SqlLibraryPage(
          notebook: notebook,
          database: widget.db.profile.database,
          initial: section,
          activeDraft: SqlNotebook.draftId(widget.table),
          onDraftDeleted: resetDraft,
        ),
      ),
    );
    if (!mounted || chosen == null || chosen.sql == text.text) return;
    if (text.text.trim().isNotEmpty && text.text != widget.sql) {
      final replace = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('载入 SQL'),
          content: const Text('替换将覆盖当前草稿，也可以保留原文并追加到末尾。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('追加'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('替换'),
            ),
          ],
        ),
      );
      if (replace == null || !mounted) return;
      if (!replace) {
        final current = text.text.trimRight();
        setText('$current${current.endsWith(';') ? '' : ';'}\n\n${chosen.sql}');
        return;
      }
    }
    setText(chosen.sql);
  }

  Future<void> remember(String sql, String outcome) async {
    try {
      await notebook.record(sql, outcome);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('SQL 已执行，历史记录未能保存')));
      }
    }
  }

  Future<void> execute() async {
    if (busy) return;
    final sel = text.selection;
    final source = text.text;
    String? running;
    focus.unfocus();
    setState(() {
      busy = true;
      error = null;
      status = null;
      initial = null;
      query = null;
      full = false;
    });
    try {
      final sql = currentStatement(source, sel.start, sel.end);
      if (sql.isEmpty) throw const QueryIssue('请先输入 SQL，或将光标移到语句内');
      if (RegExp(r'^select\b', caseSensitive: false).hasMatch(sql)) {
        SqlBuilder(widget.db.profile.engine).custom(sql, 0);
        final watch = Stopwatch()..start();
        running = sql;
        final grid = await widget.db.run(sql, 0);
        running = null;
        watch.stop();
        if (!mounted) return;
        unawaited(remember(sql, '查询成功'));
        setState(() {
          query = sql;
          initial = grid;
          elapsed = watch.elapsedMilliseconds;
          serial++;
        });
      } else {
        if (!writable) throw const QueryIssue('当前为只读模式。请先从右上角切换为可写。');
        final plan = WritePlan.statement(sql, pg: widget.db.profile.isPostgres);
        if (!await authorizeSql(context, widget.db.profile, plan) || !mounted) {
          return;
        }
        running = sql;
        final receipt = await widget.db.write(
          plan,
          decide: (count) async {
            if (!mounted || ModalRoute.isCurrentOf(context) != true) {
              return false;
            }
            return await showDialog<bool>(
                  context: context,
                  barrierDismissible: false,
                  builder: (_) => CommitDialog(count),
                ) ??
                false;
          },
        );
        if (!mounted) return;
        running = null;
        unawaited(
          remember(
            sql,
            receipt.committed
                ? '已提交 · ${receipt.affected} 行'
                : '已回滚 · ${receipt.affected} 行',
          ),
        );
        if (!mounted) return;
        if (receipt.committed) widget.onWrite?.call();
        setState(
          () => status =
              '${receipt.committed ? '已提交' : '已回滚'} · 影响 ${receipt.affected} 行',
        );
      }
    } catch (e) {
      if (running != null) unawaited(remember(running, '执行异常'));
      if (mounted) setState(() => error = explain(e));
    } finally {
      if (mounted) {
        setState(() => busy = false);
        if (scroll.hasClients) scroll.jumpTo(0);
      }
    }
  }

  Widget codePanel(double height) {
    const none = InputBorder.none;
    return Container(
      height: height,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: const Color(0xff0b2521),
        border: Border.all(color: const Color(0xff30534a)),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 14),
            child: Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: busy ? null : () => library(Shelf.favorites),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Row(
                            children: [
                              Icon(
                                Icons.folder_open_rounded,
                                size: 18,
                                color: brass,
                              ),
                              SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  '资料库',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: ivory,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 14,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (draftState.isNotEmpty)
                            Text(
                              draftState,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xffb7d5c7),
                                fontSize: 12,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '收藏 SQL',
                  onPressed: busy ? null : favorite,
                  icon: const Icon(Icons.star_outline_rounded, color: brass),
                ),
                IconButton(
                  tooltip: '执行历史',
                  onPressed: busy ? null : () => library(Shelf.history),
                  icon: const Icon(Icons.history, color: ivory, size: 20),
                ),
                IconButton(
                  tooltip: '复制 SQL',
                  onPressed: () => copyValue(context, text.text),
                  icon: const Icon(Icons.copy_outlined, color: ivory, size: 19),
                ),
                IconButton(
                  tooltip: full ? '退出全屏' : '全屏编辑',
                  onPressed: () => setState(() => full = !full),
                  icon: Icon(
                    full
                        ? Icons.fullscreen_exit_rounded
                        : Icons.fullscreen_rounded,
                    color: ivory,
                  ),
                ),
              ],
            ),
          ),
          if (!busy)
            CompletionBar(
              text: text,
              focus: focus,
              engine: widget.completion,
              onInsert: clearResult,
            ),
          const Divider(color: Color(0xff29433e)),
          Expanded(
            child: TextSelectionTheme(
              data: const TextSelectionThemeData(
                selectionColor: Color(0x6257c897),
                selectionHandleColor: brass,
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(0, 12, 12, 14),
                child: LayoutBuilder(
                  builder: (context, bounds) => Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 42,
                        child: ValueListenableBuilder(
                          valueListenable: text,
                          builder: (_, value, child) => Text(
                            lineNumbers(context, value.text, bounds.maxWidth),
                            textAlign: TextAlign.center,
                            style: codeStyle.copyWith(
                              color: const Color(0xff94afa8),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: TextField(
                          controller: text,
                          focusNode: focus,
                          readOnly: busy,
                          minLines: 7,
                          maxLines: null,
                          cursorColor: brass,
                          keyboardType: TextInputType.multiline,
                          autocorrect: false,
                          enableSuggestions: true,
                          enableIMEPersonalizedLearning: false,
                          smartDashesType: SmartDashesType.disabled,
                          smartQuotesType: SmartQuotesType.disabled,
                          style: codeStyle,
                          decoration: const InputDecoration(
                            isCollapsed: true,
                            filled: false,
                            border: none,
                            enabledBorder: none,
                            focusedBorder: none,
                            contentPadding: EdgeInsets.zero,
                            hintText: '在此输入 SQL…',
                            hintStyle: TextStyle(color: Color(0xff9ebbb2)),
                          ),
                          onChanged: (_) => clearResult(),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget actions() => Row(
    children: [
      Expanded(
        flex: 2,
        child: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 48),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          icon: const Icon(Icons.auto_fix_high_outlined, size: 18),
          label: const Text('格式化'),
          onPressed: busy ? null : format,
        ),
      ),
      const SizedBox(width: 10),
      Expanded(
        flex: 3,
        child: FilledButton.icon(
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 48),
            padding: const EdgeInsets.symmetric(horizontal: 6),
            foregroundColor: ivory,
            backgroundColor: const Color(0xff0c7058),
          ),
          icon: const Icon(Icons.play_arrow_rounded),
          onPressed: busy ? null : execute,
          label: ValueListenableBuilder(
            valueListenable: text,
            builder: (_, v, child) => Text(
              busy
                  ? '执行中…'
                  : v.selection.isCollapsed
                  ? '执行当前语句'
                  : '执行选中语句',
              style: const TextStyle(fontSize: 15),
            ),
          ),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final p = widget.db.profile;
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: AppBar(
          title: ScreenTitle('编辑 SQL', '${p.engine.title}  /  ${p.database}'),
          actions: [
            WriteModeButton(
              enabled: writable,
              onChanged: busy
                  ? null
                  : (v) => setState(() {
                      writable = v;
                      error = null;
                    }),
            ),
          ],
        ),
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, size) {
              final small = size.maxHeight < 470;
              final h = full
                  ? math.max(200.0, size.maxHeight - 82)
                  : math.max(
                      175.0,
                      (size.maxHeight - 116) * (initial == null ? .73 : ratio),
                    );
              final resultsHeight = math.max(210.0, size.maxHeight - h - 181);
              return SingleChildScrollView(
                controller: scroll,
                padding: const EdgeInsets.only(top: 6, bottom: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          codePanel(h),
                          if (!full)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Row(
                                  children: [
                                    for (final word in const [
                                      'SELECT',
                                      'INSERT',
                                      'UPDATE',
                                      'DELETE',
                                      'WHERE',
                                      'ORDER BY',
                                      'LIMIT',
                                    ])
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          right: 7,
                                        ),
                                        child: ActionChip(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 3,
                                            vertical: 4,
                                          ),
                                          backgroundColor: context.panel,
                                          label: Text(
                                            word,
                                            style: TextStyle(
                                              color: context.colors.onSurface,
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          onPressed: busy
                                              ? null
                                              : () {
                                                  if ([
                                                    'WHERE',
                                                    'ORDER BY',
                                                    'LIMIT',
                                                  ].contains(word)) {
                                                    focus.requestFocus();
                                                    text.insertClause(word);
                                                    clearResult();
                                                  } else {
                                                    template(word);
                                                  }
                                                },
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          if (full) const SizedBox(height: 10),
                          actions(),
                          if (error != null) ...[
                            const SizedBox(height: 14),
                            ErrorNote(error!),
                          ],
                          if (status != null) ...[
                            const SizedBox(height: 14),
                            Panel(
                              child: ListTile(
                                leading: Icon(
                                  Icons.check_circle_outline,
                                  color: context.colors.primary,
                                ),
                                title: Text(status!),
                              ),
                            ),
                          ],
                          if (busy && ModalRoute.isCurrentOf(context) == true)
                            const LinearProgressIndicator(),
                        ],
                      ),
                    ),
                    if (!full && initial != null) ...[
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onVerticalDragUpdate: small
                            ? null
                            : (e) => setState(
                                () => ratio =
                                    (ratio + e.delta.dy / size.maxHeight).clamp(
                                      .26,
                                      .72,
                                    ),
                              ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Column(
                            children: [
                              Container(
                                margin: const EdgeInsets.symmetric(vertical: 9),
                                height: 4,
                                width: 38,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(5),
                                  color: context.line,
                                ),
                              ),
                              Row(
                                children: [
                                  Icon(
                                    Icons.check_circle_rounded,
                                    size: 17,
                                    color: context.colors.primary,
                                  ),
                                  const SizedBox(width: 7),
                                  Expanded(
                                    child: Text(
                                      '查询结果',
                                      style: context.type.titleMedium,
                                    ),
                                  ),
                                  Text(
                                    '${initial!.count}${initial!.hasMore ? '+' : ''} 行 · $elapsed ms',
                                    style: context.type.bodySmall,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 9),
                            ],
                          ),
                        ),
                      ),
                      SizedBox(
                        height: resultsHeight,
                        child: Results(
                          key: ValueKey(serial),
                          initial: initial,
                          load: (page) => widget.db.run(query!, page),
                        ),
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
