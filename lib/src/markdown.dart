import 'dart:io';
import 'dart:math' as math;

import 'package:characters/characters.dart';

import 'bubbles/style.dart';
import 'bubbles/viewport.dart' show ViewportModel;
import 'grapheme_width.dart';
import 'markdown_highlight.dart';
import 'markdown_parser.dart';
import 'msg.dart';

export 'markdown_highlight.dart' show SyntaxStyles, highlightCode;

/// Style configuration for [renderMarkdown].
///
/// Only colours and text attributes of a [Style] are used: its padding,
/// margin, border, width, height and transform are ignored, because rendered
/// markdown has an exact width. Styles combine, so bold text in a heading
/// takes the colour of the heading unless [strong] has its own.
///
/// ```dart
/// final styles = MarkdownStyles.defaults.copyWith(
///   link: const Style(foreground256: 12, isUnderline: true),
/// );
/// print(renderMarkdown('See [the docs](https://dart.dev).', styles: styles));
/// ```
final class MarkdownStyles {
  /// Creates a set of styles. Each style defaults to a plain [Style], with no
  /// colour and no attributes, so [defaults] gives the usual look.
  const MarkdownStyles({
    this.text = const Style(),
    this.headings = const [Style()],
    this.strong = const Style(),
    this.emphasis = const Style(),
    this.strikethrough = const Style(),
    this.code = const Style(),
    this.codeBlock = const Style(),
    this.syntax = const SyntaxStyles(),
    this.link = const Style(),
    this.linkUrl = const Style(),
    this.image = const Style(),
    this.quote = const Style(),
    this.quoteBar = const Style(),
    this.listMarker = const Style(),
    this.taskDone = const Style(),
    this.taskOpen = const Style(),
    this.rule = const Style(),
    this.tableHeader = const Style(),
    this.tableBorder = const Style(),
  });

  /// Applied to all text, below the other styles.
  final Style text;

  /// One style per heading level, from level 1. Deeper levels use the last.
  /// An empty list leaves headings in the body style.
  final List<Style> headings;

  /// Applied to `**bold**` text.
  final Style strong;

  /// Applied to `*italic*` text.
  final Style emphasis;

  /// Applied to `~~deleted~~` text.
  final Style strikethrough;

  /// Applied to `` `inline code` ``.
  final Style code;

  /// Applied to fenced and indented code blocks.
  final Style codeBlock;

  /// Applied on top of [codeBlock] to fenced code in a language that
  /// [highlightCode] knows.
  final SyntaxStyles syntax;

  /// Applied to the text of links.
  final Style link;

  /// Applied to a URL in brackets after the text of its link.
  final Style linkUrl;

  /// Applied to the alt text of images.
  final Style image;

  /// Applied to quoted text.
  final Style quote;

  /// Applied to the bar on the left of a quote.
  final Style quoteBar;

  /// Applied to bullets and numbers.
  final Style listMarker;

  /// Applied to the `[x]` of a finished task.
  final Style taskDone;

  /// Applied to the `[ ]` of an open task.
  final Style taskOpen;

  /// Applied to horizontal rules.
  final Style rule;

  /// Applied to the header cells of tables.
  final Style tableHeader;

  /// Applied to the lines of tables.
  final Style tableBorder;

  /// Defaults for light and dark terminal backgrounds.
  ///
  /// Body text keeps the terminal's own colour. Text colours have a contrast
  /// of at least 4.5:1 on white and on black. Rules, quote bars and table
  /// borders are fainter.
  /// The attributes (bold, underline) still show the structure when `NO_COLOR`
  /// is set.
  static const MarkdownStyles defaults = MarkdownStyles(
    headings: [
      Style(adaptiveForeground: _violet, isBold: true, isUnderline: true),
      Style(adaptiveForeground: _violet, isBold: true),
      Style(adaptiveForeground: _blue, isBold: true),
      Style(adaptiveForeground: _teal, isBold: true),
    ],
    strong: Style(isBold: true),
    emphasis: Style(isItalic: true),
    strikethrough: Style(isStrikethrough: true),
    code: Style(adaptiveForeground: _orange),
    codeBlock: Style(adaptiveForeground: _soft),
    syntax: SyntaxStyles.defaults,
    link: Style(adaptiveForeground: _blue, isUnderline: true),
    linkUrl: Style(adaptiveForeground: _muted),
    image: Style(adaptiveForeground: _muted, isItalic: true),
    quote: Style(adaptiveForeground: _soft),
    quoteBar: Style(adaptiveForeground: _line),
    listMarker: Style(adaptiveForeground: _teal),
    taskDone: Style(adaptiveForeground: _teal),
    taskOpen: Style(adaptiveForeground: _muted),
    rule: Style(adaptiveForeground: _line),
    tableHeader: Style(isBold: true),
    tableBorder: Style(adaptiveForeground: _line),
  );

  static const _violet = AdaptiveColor(
    light: RgbColor(112, 60, 220),
    dark: RgbColor(203, 166, 247),
  );
  static const _blue = AdaptiveColor(
    light: RgbColor(20, 90, 200),
    dark: RgbColor(137, 180, 250),
  );
  static const _teal = AdaptiveColor(
    light: RgbColor(0, 110, 100),
    dark: RgbColor(148, 226, 213),
  );
  static const _orange = AdaptiveColor(
    light: RgbColor(176, 64, 0),
    dark: RgbColor(250, 179, 135),
  );
  static const _soft = AdaptiveColor(
    light: RgbColor(76, 79, 105),
    dark: RgbColor(186, 194, 222),
  );
  static const _muted = AdaptiveColor(
    light: RgbColor(92, 95, 119),
    dark: RgbColor(147, 153, 178),
  );
  static const _line = AdaptiveColor(
    light: RgbColor(140, 143, 161),
    dark: RgbColor(108, 112, 134),
  );

  /// A copy of this with the given styles replaced. A style that is left out
  /// or null keeps the current one. No field can be set back to null, because
  /// every field is non-null.
  MarkdownStyles copyWith({
    Style? text,
    List<Style>? headings,
    Style? strong,
    Style? emphasis,
    Style? strikethrough,
    Style? code,
    Style? codeBlock,
    SyntaxStyles? syntax,
    Style? link,
    Style? linkUrl,
    Style? image,
    Style? quote,
    Style? quoteBar,
    Style? listMarker,
    Style? taskDone,
    Style? taskOpen,
    Style? rule,
    Style? tableHeader,
    Style? tableBorder,
  }) =>
      MarkdownStyles(
        text: text ?? this.text,
        headings: headings ?? this.headings,
        strong: strong ?? this.strong,
        emphasis: emphasis ?? this.emphasis,
        strikethrough: strikethrough ?? this.strikethrough,
        code: code ?? this.code,
        codeBlock: codeBlock ?? this.codeBlock,
        syntax: syntax ?? this.syntax,
        link: link ?? this.link,
        linkUrl: linkUrl ?? this.linkUrl,
        image: image ?? this.image,
        quote: quote ?? this.quote,
        quoteBar: quoteBar ?? this.quoteBar,
        listMarker: listMarker ?? this.listMarker,
        taskDone: taskDone ?? this.taskDone,
        taskOpen: taskOpen ?? this.taskOpen,
        rule: rule ?? this.rule,
        tableHeader: tableHeader ?? this.tableHeader,
        tableBorder: tableBorder ?? this.tableBorder,
      );
}

/// Renders [markdown] as styled terminal text, wrapped to [width] cells.
///
/// The result has no line wider than [width] (default 80) and no line break
/// at the end. Every line opens and closes its own styles, so it can go
/// straight into a [ViewportModel] of the same width, or any other layout:
///
/// ```dart
/// final page = ViewportModel(
///   content: renderMarkdown(source, width: 72),
///   width: 72,
///   height: 20,
/// );
/// ```
///
/// Call it again when the width changes. A [width] of 0 or less gives ''.
///
/// **What it reads.** Headings, paragraphs, bold, italic, strikethrough
/// (`~~`), inline code, nested lists, task lists, tables with alignment,
/// nested quotes, fenced and indented code blocks, horizontal rules, inline
/// and reference links, bare and `<...>` URLs, images (as their alt text),
/// hard line breaks, backslash escapes, and the common HTML entities.
///
/// **What it does not read.** Footnotes, math, definition lists, front
/// matter, and link definitions that span lines are not supported and are
/// parsed as ordinary markdown (for example, `---` in front matter becomes a
/// rule or heading). Known HTML tags are dropped and their content is kept, so
/// `<br>` starts a new line but `<b>` has no effect; HTML comments are dropped;
/// anything else in angle brackets stays, so `List<int>` and `Box<A>` are
/// readable. Images without alt text and links without text are not shown.
/// Quotes and lists nest up to 16 levels; deeper markers are shown as text. It
/// follows CommonMark for everyday documents, not in every edge case.
///
/// **Links.** With [hyperlinks] on (and [plain] off), the text of an `http`,
/// `https` or `mailto` link is clickable (OSC 8), and its URL is only shown
/// when the text looks like another URL. With it off, the URL follows the text
/// in brackets unless the destination is empty, starts with `#`, or already
/// matches the text. The default is [detectHyperlinks]. Links with any other
/// scheme, relative URLs, and URLs over 2000 characters are never clickable,
/// and follow the same bracket rule even when [hyperlinks] is on.
///
/// **Narrow widths.** Long words and code lines break at [width], and a
/// character wider than [width] is shown as `?`.
///
/// A table that is too wide gets narrower columns, and its cells wrap. Each
/// column keeps at least 6 cells, or the width of its widest line (at least 1)
/// when that is less: a column of numbers stays as it is. When there is no
/// room for that and for the 3 cells of each border between two columns
/// (capped at 500 cells total), the table becomes a list: every non-empty cell
/// on its own line as `Header: value` (or just `value` when the header is
/// empty, with headers cut to 40 cells), with an empty line between rows. So
/// two columns of long text need a [width] of 15, and three need 24. When such
/// a table has no rows, its header cells are listed, one per line.
///
/// A quote's bar goes when less than 4 cells
/// would remain for its text, and a list's text moves below its marker when
/// fewer than 4 cells would remain beside it.
///
/// **Plain output.** With [plain] on, the result has no escape codes at all:
/// headings keep their `#` marks (level 1 too), inline code its backticks,
/// deleted text its `~~`, and link URLs appear in brackets. Under `NO_COLOR`,
/// styled output keeps the backticks too.
///
/// It never throws on malformed markdown. Escape sequences, control characters
/// and bidirectional overrides in [markdown] cannot drive the terminal: raw
/// ones are removed, and numeric entities for them become U+FFFD (or a space
/// for tab and line breaks).
String renderMarkdown(
  String markdown, {
  int width = 80,
  MarkdownStyles styles = MarkdownStyles.defaults,
  bool? hyperlinks,
  bool plain = false,
}) {
  if (width <= 0) return '';
  final document = parseMarkdown(markdown);
  final renderer = _Renderer(
    styles,
    document.references,
    plain: plain,
    hyperlinks: !plain && (hyperlinks ?? detectHyperlinks()),
  );
  final lines =
      renderer.blocks(document.blocks, width, textOnlyStyle(styles.text));
  while (lines.isNotEmpty && lines.last.isEmpty) {
    lines.removeLast();
  }
  return lines.join('\n');
}

/// Whether the terminal is known to support hyperlinks (OSC 8).
///
/// There is no reliable query for it, so this goes by [environment] (default
/// [Platform.environment]). `FORCE_HYPERLINK` decides when it is set after
/// trimming (empty or whitespace-only values are ignored): `0` and `false`
/// mean no. Otherwise `TERM=dumb` returns `false`, while iTerm2, WezTerm,
/// VS Code, Ghostty, kitty, Alacritty, foot, Windows Terminal, and VTE
/// terminals from 0.50 give true, and everything else, such as Apple Terminal
/// or an unknown one, false.
bool detectHyperlinks({Map<String, String>? environment}) {
  final env = environment ?? Platform.environment;
  if (env['FORCE_HYPERLINK']?.trim() case final forced?
      when forced.isNotEmpty) {
    return forced != '0' && forced.toLowerCase() != 'false';
  }
  final term = (env['TERM'] ?? '').toLowerCase();
  if (term == 'dumb') return false;
  return const {'iTerm.app', 'WezTerm', 'vscode', 'ghostty'}
          .contains(env['TERM_PROGRAM']) ||
      const ['kitty', 'ghostty', 'alacritty', 'foot', 'wezterm']
          .any(term.contains) ||
      (env['WT_SESSION'] ?? '').isNotEmpty ||
      (int.tryParse(env['VTE_VERSION'] ?? '') ?? 0) >= 5000;
}

/// Quote bars and list indents must leave this many cells for text.
const _minContent = 4;

/// A table column narrower than this, and than its content, is unreadable.
const _minColumn = 6;

/// Text with one style, and the URL it opens.
final class _Run {
  _Run(String text, this.style, [this.url]) : text = StringBuffer(text);
  final StringBuffer text;
  final Style style;
  final String? url;
}

/// One line of output, and its width in cells.
typedef _Line = ({String text, int width});

final class _Renderer {
  _Renderer(
    this.styles,
    this.references, {
    required this.plain,
    required this.hyperlinks,
  }) : codeMarks = plain || Style.defaultProfile == ColorProfile.noColor;

  final MarkdownStyles styles;
  final Map<String, String> references;
  final bool plain;
  final bool hyperlinks;

  /// Whether inline code needs backticks, for lack of a colour.
  final bool codeMarks;

  final _cache = <(Style, Style), Style>{};

  /// [style] on top of [base].
  Style _over(Style style, Style base) =>
      _cache[(style, base)] ??= textOnlyStyle(style, base);

  String _paint(String text, Style style, [String? url]) {
    if (plain || text.isEmpty) return text;
    return (url == null ? style : style.withHyperlink(url)).render(text);
  }

  // ── Blocks ─────────────────────────────────────────────────────────────────

  List<String> blocks(
    List<MdBlock> blocks,
    int width,
    Style base, {
    bool loose = true,
    int listDepth = 0,
  }) {
    final out = <String>[];
    for (final block in blocks) {
      final lines = switch (block) {
        MdParagraph(:final text) => _text(_inlines(text, base), width),
        MdHeading() => _heading(block, width, base),
        MdCode() => _code(block, width, base),
        MdQuote() => _quote(block, width, base),
        MdList() => _list(block, width, base, listDepth),
        MdRule() => [
            // The limit is for callers that pass a huge width for "no wrap".
            _paint('─' * math.min(width, 500), _over(styles.rule, base)),
          ],
        MdTable() => _table(block, width, base),
      };
      if (lines.isEmpty) continue;
      if (loose && out.isNotEmpty) out.add('');
      out.addAll(lines);
    }
    return out;
  }

  List<String> _text(List<_Run> runs, int width) =>
      [for (final line in _wrap(runs, width)) line.text];

  List<String> _heading(MdHeading heading, int width, Style base) {
    final all = styles.headings;
    final style = all.isEmpty
        ? base
        : _over(all[math.min(heading.level, all.length) - 1], base);
    final runs = _inlines(heading.text, style);
    if (runs.isEmpty) return const [];
    return _text([
      if (plain || heading.level > 1) _Run('${'#' * heading.level} ', style),
      ...runs,
    ], width);
  }

  List<String> _code(MdCode code, int width, Style base) {
    final style = _over(styles.codeBlock, base);
    final indent = width - 2 < _minContent ? '' : '  ';
    final text = code.lines.join('\n');
    // One list of runs for each line.
    final lines = [<_Run>[]];
    void add(int start, int end, Style style) {
      if (start >= end) return;
      final parts = text.substring(start, end).split('\n');
      for (var i = 0; i < parts.length; i++) {
        if (i > 0) lines.add([]);
        if (parts[i].isNotEmpty) {
          lines.last.add(_Run(parts[i].replaceAll('\t', '    '), style));
        }
      }
    }

    var at = 0;
    if (!plain) {
      for (final token in tokenizeCode(text, code.language)) {
        add(at, token.start, style);
        add(token.start, token.end,
            _over(syntaxStyle(styles.syntax, token.kind), style));
        at = token.end;
      }
    }
    add(at, text.length, style);
    return [
      if (code.lines.isNotEmpty)
        for (final line in lines)
          if (line.isEmpty)
            ''
          else
            for (final part in _wrap(line, width - indent.length, words: false))
              part.width == 0 ? '' : '$indent${part.text}',
    ];
  }

  List<String> _quote(MdQuote quote, int width, Style base) {
    final style = _over(styles.quote, base);
    if (width - 2 < _minContent) return blocks(quote.children, width, style);
    final bar = _paint('│', _over(styles.quoteBar, base));
    return [
      for (final line in blocks(quote.children, width - 2, style))
        line.isEmpty ? bar : '$bar $line',
    ];
  }

  List<String> _list(MdList list, int width, Style base, int depth) {
    final style = _over(styles.listMarker, base);
    final start = list.start;
    final digits =
        start == null ? 0 : '${start + list.items.length - 1}'.length;
    final out = <String>[];
    for (var i = 0; i < list.items.length; i++) {
      final item = list.items[i];
      final marker = [
        if (start != null)
          _Run('${'${start + i}'.padLeft(digits)}.', style)
        else if (item.checked == null)
          _Run(depth.isEven ? '•' : '◦', style),
        if (start != null && item.checked != null) _Run(' ', base),
        if (item.checked case final done?)
          _Run(
            done ? '[x]' : '[ ]',
            _over(done ? styles.taskDone : styles.taskOpen, base),
          ),
      ];
      final size = marker.fold(0, (sum, run) => sum + run.text.length) + 1;
      final narrow = width - size < _minContent;
      final body = blocks(
        item.children,
        narrow ? width : width - size,
        base,
        loose: list.loose,
        listDepth: depth + 1,
      );
      if (list.loose && out.isNotEmpty) out.add('');
      if (narrow) {
        // No room beside the marker: the text goes below it.
        out
          ..addAll(_text(marker, width))
          ..addAll(body);
        continue;
      }
      final lead = [
        for (final run in marker) _paint('${run.text}', run.style),
      ].join();
      out.add(
          body.isEmpty || body.first.isEmpty ? lead : '$lead ${body.first}');
      for (final line in body.skip(1)) {
        out.add(line.isEmpty ? '' : '${' ' * size}$line');
      }
    }
    return out;
  }

  // ── Tables ─────────────────────────────────────────────────────────────────

  List<String> _table(MdTable table, int width, Style base) {
    final columns = table.header.length;
    final gridWidth = math.min(width, 500);
    // Too many columns for even one cell each: do not lay them out.
    if (columns * 4 - 3 > gridWidth) return _tableAsList(table, width, base);

    final headerStyle = _over(styles.tableHeader, base);
    final header = [
      for (final cell in table.header) _inlines(cell, headerStyle),
    ];
    final rows = [
      for (final row in table.rows)
        [for (final cell in row) _inlines(cell, base)],
    ];
    final natural = List.filled(columns, 1);
    for (final row in [header, ...rows]) {
      for (var c = 0; c < row.length; c++) {
        natural[c] = math.max(natural[c], _naturalWidth(row[c]));
      }
    }
    final widths = _columnWidths(natural, gridWidth - 3 * (columns - 1));
    if (widths == null) return _tableAsList(table, width, base);

    final border = _over(styles.tableBorder, base);
    final bar = _paint('│', border);
    List<String> row(List<List<_Run>> cells) {
      final wrapped = [
        for (var c = 0; c < columns; c++)
          c < cells.length ? _wrap(cells[c], widths[c]) : const <_Line>[],
      ];
      final height = wrapped.fold(1, (most, l) => math.max(most, l.length));
      return [
        for (var y = 0; y < height; y++)
          _tableLine(table, wrapped, widths, y, bar),
      ];
    }

    return [
      if (header.any((cell) => _naturalWidth(cell) > 0)) ...[
        ...row(header),
        _paint([for (final w in widths) '─' * w].join('─┼─'), border),
      ],
      for (final cells in rows) ...row(cells),
    ];
  }

  String _tableLine(MdTable table, List<List<_Line>> cells, List<int> widths,
      int y, String bar) {
    final out = StringBuffer();
    for (var c = 0; c < cells.length; c++) {
      final last = c == cells.length - 1;
      final line = y < cells[c].length ? cells[c][y] : (text: '', width: 0);
      final room = widths[c] - line.width;
      final left = switch (table.aligns[c]) {
        Align.left => 0,
        Align.center => room ~/ 2,
        Align.right => room,
      };
      if (last && line.width == 0) break;
      out
        ..write(' ' * left)
        ..write(line.text);
      if (!last) {
        out
          ..write(' ' * (room - left + 1))
          ..write(bar);
        if (c + 2 < cells.length ||
            y < cells[c + 1].length && cells[c + 1][y].width > 0) {
          out.write(' ');
        }
      }
    }
    return out.toString();
  }

  /// Shares [room] cells between columns, or null when that leaves a column
  /// too narrow. Small columns keep their [natural] width.
  static List<int>? _columnWidths(List<int> natural, int room) {
    final widths = [...natural];
    if (natural.fold(0, (sum, w) => sum + w) <= room) return widths;
    final wide = [for (var c = 0; c < natural.length; c++) c]
      ..sort((a, b) => natural[a] - natural[b]);
    var left = room;
    for (var i = 0; i < wide.length; i++) {
      final column = wide[i];
      final share = left ~/ (wide.length - i);
      if (share < math.min(natural[column], _minColumn)) return null;
      widths[column] = math.min(natural[column], share);
      left -= widths[column];
    }
    return widths;
  }

  /// One `Header: value` line per cell, with an empty line between rows.
  List<String> _tableAsList(MdTable table, int width, Style base) {
    final style = _over(styles.tableHeader, base);
    if (table.rows.isEmpty) {
      return [
        for (final cell in table.header) ..._text(_inlines(cell, style), width),
      ];
    }
    // Labels repeat in every row, so a long one must not multiply.
    final labels = [
      for (final cell in table.header) _tableLabel(_inlines(cell, style)),
    ];
    final out = <String>[];
    for (final row in table.rows) {
      final lines = <String>[];
      for (var c = 0; c < row.length; c++) {
        final cell = _inlines(row[c], base);
        if (cell.isEmpty) continue;
        lines.addAll(_text([
          if (labels[c].isNotEmpty) _Run('${labels[c]}: ', style),
          ...cell,
        ], width));
      }
      if (lines.isEmpty) continue;
      if (out.isNotEmpty) out.add('');
      out.addAll(lines);
    }
    return out;
  }

  static final _whitespace = RegExp(r'\s+');

  static String _tableLabel(List<_Run> runs) {
    final raw =
        runs.map((run) => run.text).join().replaceAll(_whitespace, ' ').trim();
    if (raw.isEmpty) return '';
    final out = StringBuffer();
    var cells = 0;
    for (final char in raw.characters) {
      final w = graphemeWidth(char);
      if (cells == 0 && (w == 0 || char == ' ')) continue;
      if (cells + w > 40 || out.length + char.length > 120) break;
      out.write(char);
      cells += w;
    }
    return cells == 0 ? '' : out.toString().trimRight();
  }

  static int _naturalWidth(List<_Run> runs) => runs
      .map((run) => run.text)
      .join()
      .split('\n')
      .fold(0, (most, line) => math.max(most, textWidth(line.trim())));

  // ── Inlines ────────────────────────────────────────────────────────────────

  static final _spaces = RegExp('[ \t]+');
  static final _urlText =
      RegExp(r'^\s*(?:https?://|www\.|mailto:)', caseSensitive: false);
  static final _explicitScheme =
      RegExp(r'^(https?://|mailto:)', caseSensitive: false);

  List<_Run> _inlines(String text, Style base) {
    final spans = parseInlines(text, references);
    final runs = <_Run>[];
    var spaced = true;
    void add(String text, Style style, String? url) {
      if (text.isEmpty) return;
      final last = runs.isEmpty ? null : runs.last;
      if (last != null && identical(last.style, style) && last.url == url) {
        last.text.write(text);
      } else {
        runs.add(_Run(text, style, url));
      }
      spaced = text.endsWith(' ') || text.endsWith('\n');
    }

    final linkText = StringBuffer();
    var struck = false;
    MdLink? lastLink;
    String? lastUrl;
    for (var i = 0; i < spans.length; i++) {
      final span = spans[i];
      final link = span.link;
      if (!identical(link, lastLink)) {
        lastLink = link;
        lastUrl =
            link == null || !hyperlinks ? null : _safeUrl(link.destination);
      }
      final url = lastUrl;
      final style = _spanStyle(span, base);

      final strike = span.flags & MdFlag.strike != 0;
      if (plain && strike != struck) add('~~', style, null);
      struck = strike;

      var value = span.text;
      if (span.flags & MdFlag.code != 0) {
        value = value.replaceAll('\t', ' ');
        if (codeMarks) value = '`$value`';
      } else if (value != '\n') {
        value = value.replaceAll(_spaces, ' ');
        if (spaced && value.startsWith(' ')) value = value.substring(1);
      }
      add(value, style, url);

      if (link == null) continue;
      linkText.write(span.text);
      if (i + 1 < spans.length && identical(spans[i + 1].link, link)) continue;
      final target = link.destination.trim().replaceAll('\t', ' ');
      if (_showsUrl(linkText.toString(), target, clickable: url != null)) {
        add(' ', base, null);
        add('($target)', _over(styles.linkUrl, base), url);
      }
      linkText.clear();
    }
    if (plain && struck) add('~~', base, null);
    return runs;
  }

  Style _spanStyle(MdSpan span, Style base) {
    var style = base;
    final flags = span.flags;
    if (span.link != null) style = _over(styles.link, style);
    if (flags & MdFlag.image != 0) style = _over(styles.image, style);
    if (flags & MdFlag.code != 0) style = _over(styles.code, style);
    if (flags & MdFlag.emphasis != 0) style = _over(styles.emphasis, style);
    if (flags & MdFlag.strong != 0) style = _over(styles.strong, style);
    if (flags & MdFlag.strike != 0) {
      style = _over(styles.strikethrough, style);
    }
    return style;
  }

  bool _showsUrl(String text, String target, {required bool clickable}) {
    if (target.isEmpty || target.startsWith('#')) return false;
    final textScheme = _explicitScheme.firstMatch(text.trim())?[1];
    final targetScheme = _explicitScheme.firstMatch(target)?[1];
    if (textScheme != null &&
        targetScheme != null &&
        textScheme.toLowerCase() != targetScheme.toLowerCase()) {
      return true;
    }
    if (clickable && !_urlText.hasMatch(text)) return false;
    return _bareTarget(text) != _bareTarget(target);
  }

  static String _bareTarget(String url) => url
      .trim()
      .replaceFirst(_explicitScheme, '')
      .replaceFirst(RegExp(r'/$'), '');

  static final _scheme =
      RegExp(r'^(?:https?://|mailto:)[^/\s]', caseSensitive: false);

  /// [url] for an OSC 8 sequence, or null when it must not be clickable.
  static String? _safeUrl(String url) {
    final target = url.trim();
    if (target.length > 2000 || !_scheme.hasMatch(target)) return null;
    // OSC 8 allows printable ASCII only. Terminals ignore very long URLs.
    final encoded = target.replaceAllMapped(
        RegExp(r'[^\x21-\x7e]+'), (m) => Uri.encodeComponent(m[0]!));
    return encoded.length > 2000 ? null : encoded;
  }

  // ── Wrapping ───────────────────────────────────────────────────────────────

  /// Lays out [runs] in lines of at most [width] cells. With [words] it breaks
  /// at spaces where it can, and drops spaces at both ends of a line.
  ///
  /// Widths are measured on the text of all runs together, because a grapheme
  /// can cross from one run into the next.
  List<_Line> _wrap(List<_Run> runs, int width, {bool words = true}) {
    if (runs.isEmpty) return const [];
    final text = runs.length == 1
        ? runs.first.text.toString()
        : runs.map((run) => run.text).join();
    final ends = <int>[];
    for (final run in runs) {
      ends.add((ends.isEmpty ? 0 : ends.last) + run.text.length);
    }

    final lines = <_Line>[];
    var run = 0;
    void emit(int start, int end) {
      if (words) {
        while (end > start && text.codeUnitAt(end - 1) == 0x20) {
          end--;
        }
      }
      final out = StringBuffer();
      for (var at = start; at < end;) {
        while (ends[run] <= at) {
          run++;
        }
        final stop = math.min(end, ends[run]);
        out.write(
            _paint(text.substring(at, stop), runs[run].style, runs[run].url));
        at = stop;
      }
      lines.add((
        text: out.toString(),
        width: textWidth(text.substring(start, end)),
      ));
    }

    var start = 0; // of the current line
    var cells = 0;
    var breakAt = -1; // where the current line can end
    var breakCells = 0;
    var edge = 0; // the next run end to check
    void next(int from) {
      start = from;
      cells = 0;
      breakAt = -1;
    }

    var offset = 0;
    for (final char in _graphemes(text)) {
      final at = offset;
      offset += char.length;
      while (edge < ends.length && ends[edge] <= offset) {
        // Never put an escape code inside a grapheme.
        if (ends[edge] > at) ends[edge] = offset;
        edge++;
      }
      if (char == '\n') {
        if (lines.isNotEmpty || at > start) emit(start, at);
        next(offset);
        continue;
      }
      final space = words && char == ' ';
      final size = char.length == 1 &&
              char.codeUnitAt(0) >= 0x20 &&
              char.codeUnitAt(0) < 0x7f
          ? 1
          : graphemeWidth(char);
      // A mark at the start of a line would join the prefix before it.
      if (at == start && (space || size == 0)) {
        start = offset;
        continue;
      }
      if (size > width) {
        if (at > start) emit(start, at);
        while (ends[run] <= at) {
          run++;
        }
        lines
            .add((text: _paint('?', runs[run].style, runs[run].url), width: 1));
        next(offset);
        continue;
      }
      if (space && cells + 1 > width) {
        emit(start, at);
        next(offset);
        continue;
      }
      while (cells + size > width) {
        if (breakAt > start) {
          emit(start, breakAt);
          final rest = cells - breakCells;
          next(breakAt);
          cells = rest;
        } else {
          emit(start, at);
          next(at);
        }
      }
      cells += size;
      // Text without spaces, such as Chinese, breaks after any character.
      if (words && (space || size == 2)) {
        breakAt = offset;
        breakCells = cells;
      }
    }
    if (offset > start || lines.isEmpty) emit(start, offset);
    // A hard break needs text after it.
    while (words && lines.isNotEmpty && lines.last.width == 0) {
      lines.removeLast();
    }
    return lines;
  }

  static Iterable<String> _graphemes(String text) {
    for (var i = 0; i < text.length; i++) {
      if (text.codeUnitAt(i) >= 0x80) return text.characters;
    }
    return Iterable.generate(text.length, (i) => text[i]);
  }
}
