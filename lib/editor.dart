import 'package:flutter/material.dart';

import 'components.dart';
import 'database.dart';
import 'design.dart';
import 'queries.dart';
import 'results.dart';

void openEditor(
  BuildContext context,
  Browser db, [
  String sql = 'SELECT 1 AS result',
]) {
  Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => _Editor(db: db, sql: sql),
    ),
  );
}

class SqlController extends TextEditingController {
  SqlController(String sql) : super(text: sql);

  static final tokens = RegExp(
    r"""'(?:''|[^'])*'|"(?:""|[^"])*"|`(?:``|[^`])*`|\b(?:select|distinct|from|where|group\s+by|order\s+by|having|limit|offset|as|inner|left|right|outer|join|on|and|or|not|is|null|like|between|in|desc|asc|case|when|then|else|end|union|all|count|sum|avg|min|max)\b|\b\d+(?:\.\d+)?\b""",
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
  const _Editor({required this.db, required this.sql});
  final Browser db;
  final String sql;
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late final text = SqlController(widget.sql);
  final focus = FocusNode();
  String? error;
  @override
  void dispose() {
    text.dispose();
    focus.dispose();
    super.dispose();
  }

  void execute() {
    final sql = text.text;
    try {
      SqlBuilder(widget.db.profile.engine).custom(sql, 0);
    } on QueryIssue catch (e) {
      setState(() => error = e.message);
      return;
    }
    setState(() => error = null);
    focus.unfocus();
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          appBar: AppBar(
            title: ScreenTitle('查询结果', widget.db.profile.database),
            actions: [
              IconButton(
                tooltip: '返回编辑',
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.edit_outlined),
              ),
            ],
          ),
          body: SafeArea(
            child: Results(
              load: (page) => widget.db.run(sql, page),
              query: sql,
            ),
          ),
        ),
      ),
    );
  }

  Widget editor() {
    const none = InputBorder.none;
    return Material(
      color: const Color(0xff0b2825),
      clipBehavior: Clip.antiAlias,
      borderRadius: BorderRadius.circular(18),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 16, right: 4),
            child: Row(
              children: [
                const Icon(Icons.terminal_rounded, color: brass, size: 19),
                const SizedBox(width: 9),
                const Expanded(
                  child: Text(
                    'SQL',
                    style: TextStyle(
                      color: ivory,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1.2,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '复制 SQL',
                  icon: const Icon(Icons.copy_outlined, size: 19, color: ivory),
                  onPressed: () => copyValue(context, text.text),
                ),
              ],
            ),
          ),
          const Divider(color: Color(0x20ffffff)),
          TextSelectionTheme(
            data: const TextSelectionThemeData(
              selectionColor: Color(0x5056ba91),
              selectionHandleColor: brass,
            ),
            child: TextField(
              controller: text,
              focusNode: focus,
              minLines: (MediaQuery.sizeOf(context).height / 75).floor().clamp(
                5,
                14,
              ),
              maxLines: 16,
              cursorColor: brass,
              keyboardType: TextInputType.multiline,
              autocorrect: false,
              enableSuggestions: false,
              enableIMEPersonalizedLearning: false,
              smartQuotesType: SmartQuotesType.disabled,
              smartDashesType: SmartDashesType.disabled,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 16,
                height: 1.65,
                color: ivory,
              ),
              decoration: const InputDecoration(
                filled: false,
                border: none,
                enabledBorder: none,
                focusedBorder: none,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 16,
                ),
                hintText: 'SELECT …',
                hintStyle: TextStyle(color: Color(0xffa7c7bb)),
              ),
              onChanged: (_) {
                if (error != null) setState(() => error = null);
              },
            ),
          ),
          const Divider(color: Color(0x20ffffff)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                const Icon(Icons.lock_outline_rounded, size: 15, color: brass),
                const SizedBox(width: 6),
                const Text('只读', style: TextStyle(color: brass, fontSize: 13)),
                Expanded(
                  child: ValueListenableBuilder(
                    valueListenable: text,
                    builder: (context, v, _) => Text(
                      textAlign: TextAlign.end,
                      '${v.text.split('\n').length} 行',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xffbbcdc7),
                        fontSize: 13,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.db.profile;
    return Scaffold(
      appBar: AppBar(
        title: ScreenTitle('SQL 查询', '${p.engine.title}  /  ${p.database}'),
        actions: [
          TextButton.icon(
            onPressed: execute,
            icon: const Icon(Icons.play_arrow_rounded),
            label: const Text('运行'),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 840),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  editor(),
                  const SizedBox(height: 12),
                  if (error != null) ...[
                    ErrorNote(error!),
                    const SizedBox(height: 12),
                  ],
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final clause in const [
                          'WHERE',
                          'ORDER BY',
                          'LIMIT',
                          'AND',
                          'GROUP BY',
                          'DESC',
                        ])
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ActionChip(
                              label: Text(
                                clause,
                                style: TextStyle(
                                  color: context.colors.primary,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              backgroundColor: context.panel,
                              onPressed: () {
                                focus.requestFocus();
                                text.insertClause(clause);
                                if (error != null) setState(() => error = null);
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  PrimaryAction(
                    '运行查询',
                    Icons.play_arrow_rounded,
                    onTap: execute,
                  ),
                  const SizedBox(height: 18),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        color: context.subtle,
                        size: 17,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '每次运行一条 SELECT，每页 50 行。建议用 ORDER BY 指定唯一排序，避免翻页时重复或遗漏数据。',
                          style: context.type.bodySmall?.copyWith(height: 1.65),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
