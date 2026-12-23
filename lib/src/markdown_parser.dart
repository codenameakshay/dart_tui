/// Markdown parsing for `renderMarkdown`. Internal: the barrels do not export
/// it.
///
/// Both halves run in linear time. Blocks nest at most [_maxDepth] levels, and
/// every forward scan of the inline parser has a fixed limit or remembers that
/// it failed.
library;

import 'bubbles/style.dart' show Align;

// ── Blocks ───────────────────────────────────────────────────────────────────

/// A block of a parsed document: a paragraph, heading, code block, quote,
/// list, rule or table.
sealed class MdBlock {
  const MdBlock();
}

/// A paragraph of text.
final class MdParagraph extends MdBlock {
  /// Creates a paragraph with the inline markdown [text].
  const MdParagraph(this.text);

  /// The inline markdown of the paragraph.
  final String text;
}

/// A heading, with its level as its number of `#` marks.
final class MdHeading extends MdBlock {
  /// Creates a heading of [level] with the inline markdown [text].
  const MdHeading(this.level, this.text);

  /// The heading level, 1 to 6.
  final int level;

  /// The inline markdown of the heading, without its `#` marks or underline.
  final String text;
}

/// A fenced or indented code block.
final class MdCode extends MdBlock {
  /// Creates a code block of [lines], in [language] (empty when none).
  const MdCode(this.lines, this.language);

  /// The lines of code, without their fences.
  final List<String> lines;

  /// The first word of the info string, or ''.
  final String language;
}

/// A block quote.
final class MdQuote extends MdBlock {
  /// Creates a quote of [children].
  const MdQuote(this.children);

  /// The blocks inside the quote, without the `>` markers.
  final List<MdBlock> children;
}

/// A bulleted or numbered list.
final class MdList extends MdBlock {
  /// Creates a list of [items], with the first number [start] and the spacing
  /// [loose].
  const MdList(this.items, {required this.start, required this.loose});

  /// The items, in order.
  final List<MdItem> items;

  /// The first number of an ordered list, or null for bullets.
  final int? start;

  /// Whether blank lines separate the items.
  final bool loose;
}

/// An item of a list.
final class MdItem {
  /// Creates an item with its [children] and its [checked] state.
  const MdItem(this.children, this.checked);

  /// The blocks of the item.
  final List<MdBlock> children;

  /// The state of a task list item, or null for a normal item.
  final bool? checked;
}

/// A horizontal rule.
final class MdRule extends MdBlock {
  /// Creates a horizontal rule.
  const MdRule();
}

/// A table.
final class MdTable extends MdBlock {
  /// Creates a table with the column [aligns], a [header] row and [rows].
  const MdTable(this.aligns, this.header, this.rows);

  /// The alignment of each column.
  final List<Align> aligns;

  /// The header cells, as inline markdown.
  final List<String> header;

  /// The data rows. A row can be shorter than [header], never longer.
  final List<List<String>> rows;
}

/// A parsed document: its blocks and its link reference definitions.
final class MdDocument {
  /// Creates a document from [blocks] and [references].
  const MdDocument(this.blocks, this.references);

  /// The top-level blocks, in order.
  final List<MdBlock> blocks;

  /// Destinations by normalized label (see [normalizeLabel]).
  final Map<String, String> references;
}

/// Escape sequences: CSI, OSC and other strings, and two-character ones.
///
/// `stripAnsi` searches the whole text for the end of each unfinished
/// sequence, which is quadratic on hostile input. No part of this pattern
/// crosses another escape or a line break.
final _escapes = RegExp('\x1b(?:'
    r'\[[0-?]*[ -/]*[@-~]'
    '|[\\]PX^_][^\x07\x1b\n]*(?:\x07|\x1b\\\\)'
    r'|[ -/]*[0-~]'
    ')?');

/// Control characters, bidirectional overrides and byte order marks.
final _unsafe = RegExp('[\x00-\x08\x0b-\x1f\x7f-\x9f'
    '\u202a-\u202e\u2066-\u2069\ufeff]');

/// [source] with `\n` line ends, without anything a terminal would act on.
String cleanMarkdown(String source) => source
    .replaceAll('\r\n', '\n')
    .replaceAll(RegExp('[\r\u2028\u2029]'), '\n')
    .replaceAll(_escapes, '')
    .replaceAll(_unsafe, '');

/// [_unsafe] without the carriage return, and one that is not a line end.
final _unsafeInCode = RegExp('[\x00-\x08\x0b\x0c\x0e-\x1f\x7f-\x9f'
    '\u202a-\u202e\u2066-\u2069\ufeff]');
final _loneReturn = RegExp('\r(?!\n)');

/// [code] without anything a terminal would act on. Line ends stay as they
/// are; a return without a line feed goes, because it would overwrite text.
String cleanCode(String code) => code
    .replaceAll(_escapes, '')
    .replaceAll(_unsafeInCode, '')
    .replaceAll(_loneReturn, '');

/// Parses [source] into blocks and link references. Escape sequences and
/// control characters are removed first (see [cleanMarkdown]).
MdDocument parseMarkdown(String source) {
  final parser = _BlockParser();
  final (blocks, _) = parser.parse(cleanMarkdown(source).split('\n'), 0);
  return MdDocument(blocks, parser.references);
}

/// Quotes and lists nested deeper than this are read as paragraph text.
const _maxDepth = 16;

final _blank = RegExp(r'^[ \t]*$');
final _heading = RegExp(r'^ {0,3}(#{1,6})(?:[ \t]+(.*))?$');
final _headingEnd = RegExp(r'(?:^|[ \t])#+[ \t]*$');
final _fence = RegExp(r'^( {0,3})(`{3,}|~{3,})(.*)$');
final _quote = RegExp(r'^ {0,3}>');
final _item = RegExp(r'^( {0,3})([-+*]|\d{1,9}[.)])(?=[ \t]|$)');
final _setext = RegExp(r'^ {0,3}(=+|-+)[ \t]*$');
final _task = RegExp(r'^\[([ xX])\][ \t]+(?=\S)');
final _alignCell = RegExp(r'^:?-+:?$');
final _comment = RegExp(r'^ {0,3}<!--');
final _definition = RegExp(
  r'^ {0,3}\[(?!\^)((?:[^\[\]\\]|\\.){1,999})\]:[ \t]*'
  r'(<(?:[^<>\\]|\\.)*>|[^\s<]\S*)'
  r'''(?:[ \t]+(?:"(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*'|\((?:[^()\\]|\\.)*\)))?[ \t]*$''',
);

/// Whether [line] is a thematic break: three or more of one of `-`, `*`, `_`.
bool _isRule(String line) {
  int? mark;
  var count = 0;
  for (var i = 0; i < line.length; i++) {
    final c = line.codeUnitAt(i);
    if (c == 0x20 || c == 0x09) {
      if (count == 0 && i > 2) return false;
      continue;
    }
    if (c != 0x2d && c != 0x2a && c != 0x5f) return false;
    if (c != (mark ??= c)) return false;
    count++;
  }
  return count >= 3;
}

int _indentOf(String line) {
  var i = 0;
  while (i < line.length && line.codeUnitAt(i) == 0x20) {
    i++;
  }
  return i;
}

/// [line] with the tabs of its indentation as spaces. [column] is where the
/// line starts, for the four-column tab stops.
String _expandIndent(String line, [int column = 0]) {
  var i = 0;
  var tab = false;
  for (; i < line.length; i++) {
    final c = line.codeUnitAt(i);
    if (c == 0x09) {
      tab = true;
    } else if (c != 0x20) {
      break;
    }
  }
  if (!tab) return line;
  var at = column;
  for (var j = 0; j < i; j++) {
    at += line.codeUnitAt(j) == 0x09 ? 4 - at % 4 : 1;
  }
  return ' ' * (at - column) + line.substring(i);
}

String _dropIndent(String line, int count) {
  final indent = _indentOf(line);
  return line.substring(indent < count ? indent : count);
}

/// Index right after the closing `-->` (or `>` for `<!-->` / `<!--->`),
/// or -1 when [text] does not close the comment opened at [open].
int _commentEnd(String text, int open) {
  if (open + 4 < text.length && text.codeUnitAt(open + 4) == 0x3e) {
    return open + 5;
  }
  if (open + 5 < text.length &&
      text.codeUnitAt(open + 4) == 0x2d &&
      text.codeUnitAt(open + 5) == 0x3e) {
    return open + 6;
  }
  final end = text.indexOf('-->', open + 4);
  return end < 0 ? -1 : end + 3;
}

bool _opensFence(RegExpMatch match) =>
    match[2]!.startsWith('~') || !match[3]!.contains('`');

/// Whether [line] can end a paragraph without a blank line.
bool _interrupts(String line, int depth) {
  if (_heading.hasMatch(line) || _isRule(line) || _comment.hasMatch(line)) {
    return true;
  }
  if (_fence.firstMatch(line) case final open? when _opensFence(open)) {
    return true;
  }
  if (depth >= _maxDepth) return false;
  if (_quote.hasMatch(line)) return true;
  final item = _item.firstMatch(line);
  if (item == null || _blank.hasMatch(line.substring(item.end))) return false;
  // "in\n1998. It" is not a list, so only a list from 1 can interrupt.
  final marker = item[2]!;
  return marker.length == 1 ||
      int.parse(marker.substring(0, marker.length - 1)) == 1;
}

String _stripQuote(String line, RegExpMatch match) {
  final rest = _expandIndent(line.substring(match.end), match.end);
  return rest.startsWith(' ') ? rest.substring(1) : rest;
}

(int, bool, String) _stripItem(String line, RegExpMatch match) {
  final rest = _expandIndent(line.substring(match.end), match.end);
  final spaces = _indentOf(rest);
  final empty = spaces == rest.length;
  // Five or more spaces: one after the marker, then indented code.
  final gap = empty || spaces > 4 ? 1 : spaces;
  return (match.end + gap, empty, empty ? '' : rest.substring(gap));
}

(String, String)? _parseDefinition(String line) {
  final match = _definition.firstMatch(line);
  if (match == null) return null;
  final label = normalizeLabel(match[1]!);
  if (label.isEmpty) return null;
  final raw = match[2]!;
  if (raw.length > _maxDestination + 2) return null;
  final dest = _destination(raw);
  return dest.length > _maxDestination ? null : (label, dest);
}

List<Align>? _delimiterRow(String line) {
  var pipe = false;
  var dash = false;
  for (var i = 0; i < line.length; i++) {
    switch (line.codeUnitAt(i)) {
      case 0x7c:
        pipe = true;
      case 0x2d:
        dash = true;
      case 0x3a || 0x20 || 0x09:
        break;
      default:
        return null;
    }
  }
  if (!dash || !pipe) return null;
  final aligns = <Align>[];
  for (final cell in _cells(line)) {
    if (!_alignCell.hasMatch(cell)) return null;
    aligns.add(switch ((cell.startsWith(':'), cell.endsWith(':'))) {
      (true, true) => Align.center,
      (false, true) => Align.right,
      _ => Align.left,
    });
  }
  return aligns;
}

/// The trimmed cells of a table row. `\|` is a pipe inside a cell.
List<String> _cells(String line) {
  final row = line.trim();
  final cells = <String>[];
  final cell = StringBuffer();
  var start = row.startsWith('|') ? 1 : 0;
  for (var i = start; i < row.length; i++) {
    final c = row.codeUnitAt(i);
    if (c == 0x5c && i + 1 < row.length) {
      if (row.codeUnitAt(i + 1) == 0x7c) {
        cell.write(row.substring(start, i));
        start = i + 1;
      }
      i++;
    } else if (c == 0x7c) {
      cell.write(row.substring(start, i));
      cells.add(cell.toString().trim());
      cell.clear();
      start = i + 1;
    }
  }
  cell.write(row.substring(start));
  // A pipe at the end closes the last cell.
  if (cell.isNotEmpty || cells.isEmpty) cells.add(cell.toString().trim());
  return cells;
}

/// Tracks the open block at the tail of a blockquote or list item so lazy
/// continuation only joins an active paragraph.
final class _ContainerTail {
  _ContainerTail(this.depth);

  final int depth;
  String? _fenceMark;
  bool _inComment = false;
  bool _inTable = false;
  bool _inIndented = false;
  String? _paragraphLine;
  _ContainerTail? _child;
  int _childIndent = -1;
  bool _childBlanks = false;
  bool _childEmpty = false;

  void add(String rawLine) {
    if (_fenceMark != null) {
      final close = _fence.firstMatch(rawLine);
      if (close != null &&
          close[2]!.startsWith(_fenceMark!) &&
          _blank.hasMatch(close[3]!)) {
        _fenceMark = null;
      }
      return;
    }
    if (_inComment) {
      final close = rawLine.indexOf('-->');
      if (close < 0) return;
      _inComment = false;
      final rest = _skipComments(rawLine, close + 3);
      if (rest == null) return;
      rawLine = rest;
    }

    var line = _expandIndent(rawLine);
    if (_child != null) {
      if (_childIndent < 0) {
        if (_quote.firstMatch(line) case final match?) {
          _child!.add(_stripQuote(line, match));
          return;
        }
        if (_child!.canContinue(line)) {
          _child!.add(line);
          return;
        }
        _child = null;
      } else {
        if (_blank.hasMatch(line)) {
          if (_childEmpty) {
            _child = null;
            _childIndent = -1;
            _childBlanks = false;
            _childEmpty = false;
          } else {
            _childBlanks = true;
            _child!.add('');
            return;
          }
        } else if (_indentOf(line) >= _childIndent) {
          _childBlanks = false;
          _childEmpty = false;
          _child!.add(line.substring(_childIndent));
          return;
        } else if (!_childBlanks && _child!.canContinue(line)) {
          _child!.add(line);
          return;
        } else {
          _child = null;
          _childIndent = -1;
          _childBlanks = false;
          _childEmpty = false;
        }
      }
    }

    while (true) {
      if (_blank.hasMatch(line)) {
        _inTable = false;
        _inIndented = false;
        _paragraphLine = null;
        return;
      }
      if (_inTable) {
        if (!_interrupts(line, depth)) return;
        _inTable = false;
      }
      if (_inIndented) {
        if (_indentOf(line) >= 4) return;
        _inIndented = false;
      }
      if (_paragraphLine != null) {
        if (_setext.hasMatch(line)) {
          _paragraphLine = null;
          return;
        }
        if (_paragraphLine!.contains('|')) {
          final aligns = _delimiterRow(line);
          if (aligns != null &&
              _cells(_paragraphLine!).length == aligns.length) {
            _paragraphLine = null;
            _inTable = true;
            return;
          }
        }
        if (!_interrupts(line, depth)) {
          _paragraphLine = line;
          return;
        }
        _paragraphLine = null;
      }

      if (_indentOf(line) >= 4) {
        _inIndented = true;
        return;
      }
      if (_fence.firstMatch(line) case final open? when _opensFence(open)) {
        _fenceMark = open[2]!;
        return;
      }
      if (_heading.hasMatch(line) || _isRule(line)) return;
      if (depth < _maxDepth) {
        if (_quote.firstMatch(line) case final match?) {
          _child = _ContainerTail(depth + 1)..add(_stripQuote(line, match));
          _childIndent = -1;
          _childBlanks = false;
          _childEmpty = false;
          return;
        }
        if (_item.firstMatch(line) case final match?) {
          final (indent, empty, first) = _stripItem(line, match);
          final task = _task.firstMatch(first);
          final body = task == null ? first : first.substring(task.end);
          _child = _ContainerTail(depth + 1)..add(body);
          _childIndent = indent;
          _childBlanks = false;
          _childEmpty = empty;
          return;
        }
      }
      if (_comment.hasMatch(line)) {
        final rest = _skipComments(line, line.indexOf('<!--'));
        if (rest == null) return;
        line = _expandIndent(rest);
        continue;
      }
      if (_parseDefinition(line) != null) return;
      _paragraphLine = line;
      return;
    }
  }

  String? _skipComments(String text, int pos) {
    var at = pos;
    while (true) {
      while (at < text.length &&
          (text.codeUnitAt(at) == 0x20 || text.codeUnitAt(at) == 0x09)) {
        at++;
      }
      if (!text.startsWith('<!--', at)) {
        return at >= text.length ? null : text.substring(at);
      }
      final close = _commentEnd(text, at);
      if (close < 0) {
        _inComment = true;
        return null;
      }
      at = close;
    }
  }

  int _read = 0;

  /// Whether [next], which lacks the prefix of the container, still belongs to
  /// the paragraph at the end of [inner], the lines of the container so far.
  ///
  /// Reads [inner] only now: most containers never have such a line, and
  /// reading every line at every level would be slow in deep nesting.
  bool continues(List<String> inner, String next) {
    if (_blank.hasMatch(next)) return false;
    while (_read < inner.length) {
      add(inner[_read++]);
    }
    return canContinue(next);
  }

  bool canContinue(String next) {
    if (_blank.hasMatch(next) ||
        _setext.hasMatch(next) ||
        _item.hasMatch(next) ||
        _interrupts(next, 0)) {
      return false;
    }
    if (_child != null) return _child!.canContinue(next);
    return _paragraphLine != null;
  }
}

final class _BlockParser {
  final references = <String, String>{};

  /// Parses [lines], and reports whether a blank line separates two blocks.
  (List<MdBlock>, bool) parse(List<String> lines, int depth) {
    final blocks = <MdBlock>[];
    var gap = false;
    var loose = false;
    // No `-->` after the current line, so a comment there never ends.
    var openComment = false;
    void add(MdBlock block) {
      if (gap && blocks.isNotEmpty) loose = true;
      gap = false;
      blocks.add(block);
    }

    var i = 0;
    while (i < lines.length) {
      final line = lines[i] = _expandIndent(lines[i]);
      if (_blank.hasMatch(line)) {
        gap = true;
        i++;
        continue;
      }

      if (_indentOf(line) >= 4) {
        final code = <String>[];
        for (; i < lines.length; i++) {
          final next = lines[i] = _expandIndent(lines[i]);
          if (_indentOf(next) < 4 && !_blank.hasMatch(next)) break;
          code.add(_dropIndent(next, 4));
        }
        while (_blank.hasMatch(code.last)) {
          code.removeLast();
          i--;
        }
        add(MdCode(code, ''));
        continue;
      }

      if (_fence.firstMatch(line) case final open? when _opensFence(open)) {
        final mark = open[2]!;
        final indent = open[1]!.length;
        final code = <String>[];
        for (i++; i < lines.length; i++) {
          final next = lines[i];
          final close = _fence.firstMatch(next);
          if (close != null &&
              close[2]!.startsWith(mark) &&
              _blank.hasMatch(close[3]!)) {
            i++;
            break;
          }
          code.add(indent == 0 ? next : _dropIndent(next, indent));
        }
        add(MdCode(code, _language(open[3]!)));
        continue;
      }

      if (_heading.firstMatch(line) case final match?) {
        final text = (match[2] ?? '').replaceFirst(_headingEnd, '').trim();
        add(MdHeading(match[1]!.length, text));
        i++;
        continue;
      }

      if (_isRule(line)) {
        add(const MdRule());
        i++;
        continue;
      }

      if (depth < _maxDepth && _quote.hasMatch(line)) {
        final inner = <String>[];
        final tail = _ContainerTail(depth + 1);
        for (; i < lines.length; i++) {
          final next = _expandIndent(lines[i]);
          if (_quote.firstMatch(next) case final match?) {
            final stripped = _stripQuote(next, match);
            inner.add(stripped);
          } else if (!_isTable(lines, i) && tail.continues(inner, next)) {
            inner.add(next);
          } else {
            break;
          }
        }
        add(MdQuote(parse(inner, depth + 1).$1));
        continue;
      }

      if (depth < _maxDepth && _item.hasMatch(line)) {
        final (list, end) = _parseList(lines, i, depth);
        add(list);
        i = end;
        continue;
      }

      if (!openComment && _comment.hasMatch(line)) {
        var end = i;
        var at = line.indexOf('<!--');
        var lastLine = -1;
        var lastPos = -1;
        while (true) {
          var close = _commentEnd(lines[end], at);
          if (close < 0) {
            end++;
            while (end < lines.length && !lines[end].contains('-->')) {
              end++;
            }
            if (end >= lines.length) {
              openComment = true;
              break;
            }
            close = lines[end].indexOf('-->') + 3;
          }
          final rest = lines[end];
          while (close < rest.length &&
              (rest.codeUnitAt(close) == 0x20 ||
                  rest.codeUnitAt(close) == 0x09)) {
            close++;
          }
          lastLine = end;
          lastPos = close;
          if (!rest.startsWith('<!--', close)) break;
          at = close;
        }
        if (lastLine >= 0) {
          i = lastLine;
          if (lastPos >= lines[i].length) {
            i++;
          } else {
            lines[i] = lines[i].substring(lastPos);
          }
          continue;
        }
      }

      final table = _parseTable(lines, i);
      if (table != null) {
        add(table.$1);
        i = table.$2;
        continue;
      }

      if (_parseDefinition(line) case (final label, final dest)) {
        references.putIfAbsent(label, () => dest);
        i++;
        continue;
      }

      // A paragraph, or a heading underlined with = or -.
      final text = <String>[line];
      int? level;
      for (i++; i < lines.length; i++) {
        final next = lines[i] = _expandIndent(lines[i]);
        if (_blank.hasMatch(next)) break;
        if (_setext.firstMatch(next) case final match?) {
          level = match[1]!.startsWith('=') ? 1 : 2;
          i++;
          break;
        }
        if (_interrupts(next, depth) || _isTable(lines, i)) break;
        text.add(next);
      }
      // Two spaces at the end of a line are a hard break, so keep them.
      final body = text.map((l) => l.trimLeft()).join('\n').trimRight();
      add(level == null ? MdParagraph(body) : MdHeading(level, body));
    }
    return (blocks, loose);
  }

  (MdList, int) _parseList(List<String> lines, int from, int depth) {
    final first = _item.firstMatch(lines[from])!;
    final marker = first[2]!;
    final kind = marker[marker.length - 1];
    final items = <MdItem>[];
    var loose = false;
    var i = from;
    var blanks = 0;
    while (i < lines.length) {
      final line = lines[i] = _expandIndent(lines[i]);
      final match = _item.firstMatch(line);
      if (match == null || !match[2]!.endsWith(kind) || _isRule(line)) break;

      final (indent, empty, firstLine) = _stripItem(line, match);
      var firstInner = firstLine;
      bool? checked;
      if (_task.firstMatch(firstInner) case final task?) {
        checked = task[1] != ' ';
        firstInner = firstInner.substring(task.end);
      }
      final inner = <String>[firstInner];
      final tail = _ContainerTail(depth + 1);
      blanks = 0;
      for (i++; i < lines.length; i++) {
        final next = lines[i] = _expandIndent(lines[i]);
        if (_blank.hasMatch(next)) {
          // An item can start with at most one blank line.
          if (empty && inner.length == 1) break;
          blanks++;
          inner.add('');
        } else if (_indentOf(next) >= indent) {
          blanks = 0;
          final stripped = next.substring(indent);
          inner.add(stripped);
        } else if (blanks == 0 &&
            !_isTable(lines, i) &&
            tail.continues(inner, next)) {
          inner.add(next);
        } else {
          break;
        }
      }
      inner.length -= blanks;
      if (blanks > 0 && i < lines.length) {
        final next = _item.firstMatch(lines[i]);
        if (next != null && next[2]!.endsWith(kind) && !_isRule(lines[i])) {
          loose = true;
        }
      }

      final (children, gaps) = parse(inner, depth + 1);
      if (gaps) loose = true;
      items.add(MdItem(children, checked));
    }
    final start = kind == '.' || kind == ')'
        ? int.parse(marker.substring(0, marker.length - 1))
        : null;
    // Leave blank lines at the end to the caller: they can make it loose.
    return (MdList(items, start: start, loose: loose), i - blanks);
  }

  static String _language(String info) {
    final trimmed = info.trim();
    final end = trimmed.indexOf(RegExp(r'[\s{,]'));
    return end < 0 ? trimmed : trimmed.substring(0, end);
  }

  // ── Tables ─────────────────────────────────────────────────────────────────

  static bool _isTable(List<String> lines, int at) {
    if (at + 1 >= lines.length || !lines[at].contains('|')) return false;
    final aligns = _delimiterRow(lines[at + 1]);
    return aligns != null && _cells(lines[at]).length == aligns.length;
  }

  (MdTable, int)? _parseTable(List<String> lines, int from) {
    if (!_isTable(lines, from)) return null;
    final aligns = _delimiterRow(lines[from + 1])!;
    final rows = <List<String>>[];
    var i = from + 2;
    for (; i < lines.length; i++) {
      final line = _expandIndent(lines[i]);
      if (_blank.hasMatch(line) || _interrupts(line, 0)) break;
      final cells = _cells(line);
      rows.add(cells.length > aligns.length
          ? cells.sublist(0, aligns.length)
          : cells);
    }
    return (MdTable(aligns, _cells(lines[from]), rows), i);
  }
}

/// [label] as link references compare it: any case, any white space.
String normalizeLabel(String label) =>
    label.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

// ── Inlines ──────────────────────────────────────────────────────────────────

/// Text attributes of an [MdSpan], as bits.
abstract final class MdFlag {
  /// Bold text.
  static const strong = 1;

  /// Italic text.
  static const emphasis = 2;

  /// Struck-through text.
  static const strike = 4;

  /// Inline code.
  static const code = 8;

  /// The alt text of an image.
  static const image = 16;
}

/// A run of text with one look. A `\n` in [text] is a hard line break.
final class MdSpan {
  /// Creates a span of [text] with [flags], inside [link] when it is not null.
  const MdSpan(this.text, this.flags, this.link);

  /// The text of the span.
  final String text;

  /// Bits of [MdFlag].
  final int flags;

  /// The link this span is in, or null.
  final MdLink? link;
}

/// One link. Spans of the same link share the instance.
final class MdLink {
  /// Creates a link to [destination].
  const MdLink(this.destination);

  /// The URL or path the link points to, with escapes and entities decoded.
  final String destination;
}

/// Text plus the attributes that start or end around it.
final class _Piece {
  _Piece(this.text);
  String text;

  /// [MdFlag] bits of [text] itself.
  int flags = 0;

  /// Levels of strong, emphasis and strike that end before [text]...
  int closeStrong = 0, closeEmphasis = 0, closeStrike = 0;

  /// ...and start after it.
  int openStrong = 0, openEmphasis = 0, openStrike = 0;

  /// A link that starts at this piece, or ends at it.
  MdLink? linkStart, linkEnd;

  /// The delimiter run this is the text of.
  _Delimiter? run;
}

/// A run of `*`, `_` or `~~` that may open or close emphasis.
final class _Delimiter {
  _Delimiter(this.order, this.piece, this.char, this.length, this.canOpen,
      this.canClose)
      : original = length;
  final int order;
  final _Piece piece;
  final int char;
  final int original;
  int length;
  final bool canOpen, canClose;
  _Delimiter? previous, next;
}

final class _Bracket {
  _Bracket(this.piece, this.textStart, this.image, this.delimiter);
  final _Piece piece;
  final int textStart;
  final bool image;

  /// The last delimiter before the bracket.
  final _Delimiter? delimiter;
}

/// Parses the inline markup of [text].
List<MdSpan> parseInlines(String text, Map<String, String> references) =>
    _InlineParser(text, references).parse();

final _bareUrl = RegExp(r'https?://[^\s<>\]`"|]+', caseSensitive: false);
final _autolink = RegExp(r'<([a-zA-Z][a-zA-Z0-9+.\-]{1,31}:[^\s<>]{0,2000})>');
final _autoEmail =
    RegExp(r'<([\w.!#$%&*+/=?^`{|}~\-]{1,64}@[a-zA-Z0-9.\-]{1,255})>');
// One capital letter is a Dart type parameter, as in `Box<A extends num>`.
final _tag = RegExp(
  r'<(/?)(?![A-Z][\s>])([a-zA-Z][a-zA-Z0-9]{0,15})(?:\s[^<>]{0,2000})?/?>',
);
final _entity = RegExp(
    r'&(?:#([0-9]{1,7})|#[xX]([0-9a-fA-F]{1,6})|([a-zA-Z][a-zA-Z0-9]{1,31}));');
final _destToken = RegExp(
  r'\\([!-/:-@\[-`{-~])'
  r'|&(?:#([0-9]{1,7})|#[xX]([0-9a-fA-F]{1,6})|([a-zA-Z][a-zA-Z0-9]{1,31}));',
);
final _unicodePunctuation = RegExp(r'[\p{P}\p{S}]', unicode: true);
final _unicodeSpace = RegExp(r'\s');

/// The longest link destination that is read. It also bounds every scan.
const _maxDestination = 2000;

final class _InlineParser {
  _InlineParser(this.text, this.references);

  final String text;
  final Map<String, String> references;

  final _pieces = <_Piece>[];
  final _brackets = <_Bracket>[];

  /// How many brackets from the bottom cannot be links any more.
  int _inactive = 0;
  _Delimiter? _lastDelimiter;
  int _pos = 0;

  /// Start of the literal text not yet in [_pieces].
  int _plain = 0;
  bool _openComment = false;

  /// Where the backtick runs of each length start.
  Map<int, List<int>>? _backticks;

  List<MdSpan> parse() {
    while (_pos < text.length) {
      switch (text.codeUnitAt(_pos)) {
        case 0x5c: // \
          _backslash();
        case 0x60: // `
          _codeSpan();
        case 0x2a || 0x5f || 0x7e: // * _ ~
          _delimiterRun();
        case 0x5b: // [
          _openBracket(1);
        case 0x21 when text.startsWith('![', _pos):
          _openBracket(2);
        case 0x5d: // ]
          _closeBracket();
        case 0x3c: // <
          _angle();
        case 0x26: // &
          final match = _entity.matchAsPrefix(text, _pos);
          final value = match == null ? null : _decodeEntity(match);
          if (value == null) {
            _pos++;
          } else {
            _replace(match!.end, value);
          }
        case 0x0a: // \n
          _lineEnd();
        case 0x68 || 0x48: // h H
          _url();
        default:
          _pos++;
      }
    }
    _flush(text.length);
    _emphasis(null);
    return _spans();
  }

  // ── Pieces ─────────────────────────────────────────────────────────────────

  void _flush(int end) {
    if (end > _plain) _pieces.add(_Piece(text.substring(_plain, end)));
    _plain = end;
  }

  /// Adds the text before [_pos], then [value] in place of the text to [end].
  _Piece _replace(int end, String value, [int flags = 0]) {
    _flush(_pos);
    final piece = _Piece(value)..flags = flags;
    _pieces.add(piece);
    _pos = _plain = end;
    return piece;
  }

  void _backslash() {
    final next = _pos + 1;
    if (next < text.length) {
      if (text.codeUnitAt(next) == 0x0a) {
        _replace(next + 1, '\n');
        return;
      }
      if (_isAsciiPunctuation(text.codeUnitAt(next))) {
        _replace(next + 1, text[next]);
        return;
      }
    }
    _pos++;
  }

  void _lineEnd() {
    var end = _pos;
    while (end > _plain && text.codeUnitAt(end - 1) == 0x20) {
      end--;
    }
    final hard = _pos - end >= 2;
    _flush(end);
    _pieces.add(_Piece(hard ? '\n' : ' '));
    _pos = _plain = _pos + 1;
  }

  void _codeSpan() {
    var end = _pos;
    while (end < text.length && text.codeUnitAt(end) == 0x60) {
      end++;
    }
    final length = end - _pos;
    final starts = (_backticks ??= _indexBackticks())[length];
    // Runs before this one can never close a later one, so drop them.
    while (starts != null && starts.isNotEmpty && starts.last <= _pos) {
      starts.removeLast();
    }
    if (starts == null || starts.isEmpty) {
      _pos = end;
      return;
    }
    final close = starts.last;
    var code = text.substring(end, close).replaceAll('\n', ' ');
    if (code.length > 1 &&
        code.startsWith(' ') &&
        code.endsWith(' ') &&
        code.trim().isNotEmpty) {
      code = code.substring(1, code.length - 1);
    }
    _replace(close + length, code, MdFlag.code);
  }

  /// Backtick run starts by length, the last one first.
  Map<int, List<int>> _indexBackticks() {
    final runs = <int, List<int>>{};
    for (var i = text.length - 1; i >= 0; i--) {
      if (text.codeUnitAt(i) != 0x60) continue;
      final end = i;
      while (i > 0 && text.codeUnitAt(i - 1) == 0x60) {
        i--;
      }
      (runs[end - i + 1] ??= []).add(i);
    }
    return runs;
  }

  void _url() {
    final match = _pos > 0 && _isWord(text.codeUnitAt(_pos - 1))
        ? null
        : _bareUrl.matchAsPrefix(text, _pos);
    if (match == null) {
      _pos++;
      return;
    }
    var url = match[0]!;
    var unopened = 0;
    for (var i = 0; i < url.length; i++) {
      final c = url.codeUnitAt(i);
      if (c == 0x29) unopened++;
      if (c == 0x28) unopened--;
    }
    var end = url.length;
    for (; end > 0; end--) {
      final last = url.codeUnitAt(end - 1);
      if (last == 0x29 && unopened > 0) {
        unopened--;
      } else if (!'.,;:!?\'*_~'.contains(String.fromCharCode(last))) {
        break;
      }
    }
    url = url.substring(0, end);
    if (url.length <= 'https://'.length) {
      _pos++;
      return;
    }
    _link(_replace(_pos + end, url), url);
  }

  void _link(_Piece piece, String destination) =>
      piece.linkStart = piece.linkEnd = MdLink(destination);

  void _angle() {
    if (_autolink.matchAsPrefix(text, _pos) case final match?) {
      _link(_replace(match.end, match[1]!), match[1]!);
      return;
    }
    if (_autoEmail.matchAsPrefix(text, _pos) case final match?) {
      _link(_replace(match.end, match[1]!), 'mailto:${match[1]}');
      return;
    }
    if (!_openComment && text.startsWith('<!--', _pos)) {
      final end = _commentEnd(text, _pos);
      if (end >= 0) {
        _replace(end, '');
        return;
      }
      _openComment = true;
    }
    final match = _tag.matchAsPrefix(text, _pos);
    final name = match?[2]!.toLowerCase();
    if (_blockTags.contains(name)) {
      _replace(match!.end, '').flags = _softBreak;
    } else if (name == 'br') {
      _replace(match!.end, '\n');
    } else if (name == 'td' || name == 'th') {
      _replace(match!.end, ' ');
    } else if (_inlineTags.contains(name)) {
      _replace(match!.end, '');
    } else {
      // Not HTML that we know: `List<int>` has to stay readable.
      _pos++;
    }
  }

  /// Marks a piece that starts a new line unless one just started.
  static const _softBreak = 1 << 8;

  // ── Links ──────────────────────────────────────────────────────────────────

  void _openBracket(int length) {
    final image = length == 2;
    final piece = _replace(_pos + length, image ? '![' : '[');
    _brackets.add(_Bracket(piece, _pos, image, _lastDelimiter));
  }

  void _closeBracket() {
    if (_brackets.isEmpty) {
      _pos++;
      return;
    }
    final open = _brackets.removeLast();
    if (_brackets.length < _inactive) {
      _inactive = _brackets.length;
      if (!open.image) {
        _pos++;
        return;
      }
    }
    final (destination, end) = _linkTarget(open) ?? (null, 0);
    if (destination == null) {
      _pos++;
      return;
    }
    final close = _replace(end, '');
    _emphasis(open.delimiter);
    open.piece.text = '';
    if (open.image) {
      open.piece.flags = _imageStart;
      close.flags = _imageEnd;
      return;
    }
    open.piece.linkStart = close.linkEnd = MdLink(destination);
    // Links do not nest: brackets around this one are plain text.
    _inactive = _brackets.length;
  }

  static const _imageStart = 1 << 9;
  static const _imageEnd = 1 << 10;

  /// The destination and end of the link whose text ends at [_pos].
  (String, int)? _linkTarget(_Bracket open) {
    final after = _pos + 1;
    if (after < text.length && text.codeUnitAt(after) == 0x28) {
      if (_inlineTarget(after + 1) case final target?) return target;
    }
    String? lookUp(int start, int end) => end - start > 999 || end <= start
        ? null
        : references[normalizeLabel(text.substring(start, end))];
    if (after < text.length && text.codeUnitAt(after) == 0x5b) {
      final limit = after + 1001 < text.length ? after + 1001 : text.length;
      for (var i = after + 1; i < limit; i++) {
        final c = text.codeUnitAt(i);
        if (c == 0x5c) {
          i++;
          continue;
        }
        if (c == 0x5b) break;
        if (c != 0x5d) continue;
        final found = i == after + 1
            ? lookUp(open.textStart, _pos)
            : lookUp(after + 1, i);
        return found == null ? null : (found, i + 1);
      }
    }
    if (references.isEmpty) return null;
    final found = lookUp(open.textStart, _pos);
    return found == null ? null : (found, after);
  }

  /// Reads `url "title")` from [start].
  (String, int)? _inlineTarget(int start) {
    var i = _skipSpace(start);
    final from = i;
    if (i < text.length && text.codeUnitAt(i) == 0x3c) {
      final maxEnd = from + _maxDestination + 2;
      final limit = maxEnd < text.length ? maxEnd : text.length;
      for (i++; i < limit; i++) {
        final c = text.codeUnitAt(i);
        if (c == 0x3e) break;
        if (c == 0x0a || c == 0x3c) return null;
        if (c == 0x5c &&
            i + 1 < limit &&
            _isAsciiPunctuation(text.codeUnitAt(i + 1))) {
          i++;
        }
      }
      if (i >= limit) return null;
      i++;
    } else {
      final maxEnd = from + _maxDestination + 1;
      final limit = maxEnd < text.length ? maxEnd : text.length;
      var depth = 0;
      for (; i < limit; i++) {
        final c = text.codeUnitAt(i);
        if (c == 0x20 || c == 0x0a || c == 0x09) break;
        if (c == 0x28) depth++;
        if (c == 0x29 && depth-- == 0) break;
        if (c == 0x5c &&
            i + 1 < limit &&
            _isAsciiPunctuation(text.codeUnitAt(i + 1))) {
          i++;
        }
      }
      if (depth > 0 || i >= limit) return null;
    }
    final destination = _destination(text.substring(from, i));

    final space = _skipSpace(i);
    if (space > i && space < text.length) {
      final close = switch (text.codeUnitAt(space)) {
        0x22 => 0x22,
        0x27 => 0x27,
        0x28 => 0x29,
        _ => null,
      };
      if (close != null) {
        final end = space + _maxDestination < text.length
            ? space + _maxDestination
            : text.length;
        var j = space + 1;
        while (j < end && text.codeUnitAt(j) != close) {
          j += text.codeUnitAt(j) == 0x5c ? 2 : 1;
        }
        if (j >= end) return null;
        i = _skipSpace(j + 1);
      } else {
        i = space;
      }
    } else {
      i = space;
    }
    return i < text.length && text.codeUnitAt(i) == 0x29
        ? (destination, i + 1)
        : null;
  }

  /// The first position from [i] that is not white space. Looks at most 100
  /// characters ahead, so that repeated calls stay cheap.
  int _skipSpace(int i) {
    final limit = i + 100;
    while (i < text.length && i < limit) {
      final c = text.codeUnitAt(i);
      if (c != 0x20 && c != 0x0a && c != 0x09) break;
      i++;
    }
    return i;
  }

  // ── Emphasis ───────────────────────────────────────────────────────────────

  void _delimiterRun() {
    final char = text.codeUnitAt(_pos);
    var end = _pos;
    while (end < text.length && text.codeUnitAt(end) == char) {
      end++;
    }
    final length = end - _pos;
    if (char == 0x7e && length != 2) {
      _pos = end;
      return;
    }
    final before = _pos == 0 ? ' ' : _charBefore(_pos);
    final after = end == text.length ? ' ' : _charAt(end);
    final spaceBefore = _unicodeSpace.hasMatch(before);
    final spaceAfter = _unicodeSpace.hasMatch(after);
    final markBefore = _isPunctuation(before);
    final markAfter = _isPunctuation(after);
    final left = !spaceAfter && (!markAfter || spaceBefore || markBefore);
    final right = !spaceBefore && (!markBefore || spaceAfter || markAfter);
    final word = char == 0x5f;
    final canOpen = left && (!word || !right || markBefore);
    final canClose = right && (!word || !left || markAfter);
    if (!canOpen && !canClose) {
      _pos = end;
      return;
    }
    final piece = _replace(end, '');
    final delimiter = _Delimiter(_pos, piece, char, length, canOpen, canClose)
      ..previous = _lastDelimiter;
    piece.run = delimiter;
    _lastDelimiter?.next = delimiter;
    _lastDelimiter = delimiter;
  }

  /// Pairs the delimiters after [bottom], as in the CommonMark algorithm.
  void _emphasis(_Delimiter? bottom) {
    // For each kind of closer, how far back the search for an opener failed.
    final floors = <int, int>{};
    final start = bottom?.order ?? -1;
    var closer = _lastDelimiter;
    if (closer == null || closer.order <= start) return;
    while (closer!.previous != null && closer.previous!.order > start) {
      closer = closer.previous;
    }
    while (closer != null) {
      if (!closer.canClose) {
        closer = closer.next;
        continue;
      }
      final kind =
          closer.char * 8 + closer.original % 3 * 2 + (closer.canOpen ? 1 : 0);
      final floor = floors[kind] ?? start;
      var opener = closer.previous;
      while (opener != null && opener.order > floor) {
        if (opener.char == closer.char &&
            opener.canOpen &&
            // The "multiple of 3" rule, for `*a**b*`.
            !((opener.canClose || closer.canOpen) &&
                closer.original % 3 != 0 &&
                (opener.original + closer.original) % 3 == 0)) {
          break;
        }
        opener = opener.previous;
      }
      if (opener == null || opener.order <= floor) {
        floors[kind] = closer.previous?.order ?? start;
        final next = closer.next;
        if (!closer.canOpen) _unlink(closer);
        closer = next;
        continue;
      }

      final both = opener.length >= 2 && closer.length >= 2;
      if (closer.char == 0x7e) {
        opener.piece.openStrike++;
        closer.piece.closeStrike++;
      } else if (both) {
        opener.piece.openStrong++;
        closer.piece.closeStrong++;
      } else {
        opener.piece.openEmphasis++;
        closer.piece.closeEmphasis++;
      }
      opener.length -= both ? 2 : 1;
      closer.length -= both ? 2 : 1;
      // Delimiters between the two can no longer match anything.
      opener.next = closer;
      closer.previous = opener;
      if (opener.length == 0) _unlink(opener);
      if (closer.length == 0) {
        final next = closer.next;
        _unlink(closer);
        closer = next;
      }
    }
    _lastDelimiter = bottom;
    bottom?.next = null;
  }

  void _unlink(_Delimiter delimiter) {
    delimiter.previous?.next = delimiter.next;
    delimiter.next?.previous = delimiter.previous;
  }

  // ── Result ─────────────────────────────────────────────────────────────────

  List<MdSpan> _spans() {
    final spans = <MdSpan>[];
    var strong = 0, emphasis = 0, strike = 0, image = 0;
    MdLink? link;
    var lineStart = true;
    for (final piece in _pieces) {
      strong -= piece.closeStrong;
      emphasis -= piece.closeEmphasis;
      strike -= piece.closeStrike;
      if (piece.flags & _imageStart != 0) image++;
      if (piece.flags & _imageEnd != 0) image--;
      link ??= piece.linkStart;
      final run = piece.run;
      var value =
          run == null ? piece.text : String.fromCharCode(run.char) * run.length;
      if (piece.flags & _softBreak != 0 && !lineStart) value = '\n';
      if (value.isNotEmpty) {
        spans.add(MdSpan(
          value,
          (piece.flags & MdFlag.code) |
              (strong > 0 ? MdFlag.strong : 0) |
              (emphasis > 0 ? MdFlag.emphasis : 0) |
              (strike > 0 ? MdFlag.strike : 0) |
              (image > 0 ? MdFlag.image : 0),
          link,
        ));
        if (value.trim().isNotEmpty) {
          lineStart = false;
        } else if (value.contains('\n')) {
          lineStart = true;
        }
      }
      if (identical(piece.linkEnd, link)) link = null;
      strong += piece.openStrong;
      emphasis += piece.openEmphasis;
      strike += piece.openStrike;
    }
    return spans;
  }

  // ── Characters ─────────────────────────────────────────────────────────────

  String _charAt(int i) {
    final unit = text.codeUnitAt(i);
    return unit & 0xfc00 == 0xd800 &&
            i + 1 < text.length &&
            text.codeUnitAt(i + 1) & 0xfc00 == 0xdc00
        ? text.substring(i, i + 2)
        : text[i];
  }

  String _charBefore(int i) {
    final unit = text.codeUnitAt(i - 1);
    return unit & 0xfc00 == 0xdc00 &&
            i > 1 &&
            text.codeUnitAt(i - 2) & 0xfc00 == 0xd800
        ? text.substring(i - 2, i)
        : text[i - 1];
  }

  static bool _isPunctuation(String char) {
    final unit = char.codeUnitAt(0);
    return unit < 0x80
        ? _isAsciiPunctuation(unit)
        : _unicodePunctuation.hasMatch(char);
  }

  static bool _isWord(int c) =>
      c >= 0x30 && c <= 0x39 ||
      c >= 0x41 && c <= 0x5a ||
      c >= 0x61 && c <= 0x7a ||
      c == 0x5f;
}

bool _isAsciiPunctuation(int c) =>
    c >= 0x21 && c <= 0x2f ||
    c >= 0x3a && c <= 0x40 ||
    c >= 0x5b && c <= 0x60 ||
    c >= 0x7b && c <= 0x7e;

/// A destination as written, without `<>`, escapes and entities.
String _destination(String raw) {
  var url = raw.trim();
  if (url.length > 1 && url.startsWith('<') && url.endsWith('>')) {
    url = url.substring(1, url.length - 1);
  }
  return url.replaceAllMapped(
    _destToken,
    (m) => m[1] ?? _decodeEntity(m, offset: 1) ?? m[0]!,
  );
}

/// The text of an entity, or null when its name is unknown.
///
/// A control character comes back as U+FFFD: `&#27;` must not be a way to
/// put an escape code into the terminal.
String? _decodeEntity(Match match, {int offset = 0}) {
  if (match[3 + offset] case final name?) return _entities[name];
  final code = match[1 + offset] != null
      ? int.parse(match[1 + offset]!)
      : int.parse(match[2 + offset]!, radix: 16);
  if (code == 0x09 || code == 0x0a || code == 0x0d) return ' ';
  if (code == 0 || code > 0x10ffff || code >= 0xd800 && code <= 0xdfff) {
    return '\ufffd';
  }
  final char = String.fromCharCode(code);
  return _unsafe.hasMatch(char) || code == 0x2028 || code == 0x2029
      ? '\ufffd'
      : char;
}

/// The entities that people write. Others stay as they are.
const _entities = {
  'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'", //
  'nbsp': '\u00a0', 'ensp': ' ', 'emsp': ' ', 'thinsp': ' ', 'shy': '',
  'copy': '©', 'reg': '®', 'trade': '™', 'deg': '°', 'micro': 'µ',
  'hellip': '…', 'mdash': '—', 'ndash': '–', 'minus': '−',
  'lsquo': '‘', 'rsquo': '’', 'sbquo': '‚', 'ldquo': '“', 'rdquo': '”',
  'bdquo': '„', 'laquo': '«', 'raquo': '»', 'lsaquo': '‹', 'rsaquo': '›',
  'bull': '•', 'middot': '·', 'sect': '§', 'para': '¶', 'dagger': '†',
  'larr': '←', 'uarr': '↑', 'rarr': '→', 'darr': '↓', 'harr': '↔',
  'lArr': '⇐', 'rArr': '⇒', 'hArr': '⇔',
  'times': '×', 'divide': '÷', 'plusmn': '±', 'ne': '≠', 'le': '≤',
  'ge': '≥', 'asymp': '≈', 'infin': '∞', 'sum': '∑', 'radic': '√',
  'frac12': '½', 'frac14': '¼', 'frac34': '¾',
  'sup1': '¹', 'sup2': '²', 'sup3': '³',
  'cent': '¢', 'pound': '£', 'yen': '¥', 'euro': '€',
  'iexcl': '¡', 'iquest': '¿', 'check': '✓', 'hearts': '♥',
  'alpha': 'α', 'beta': 'β', 'gamma': 'γ', 'delta': 'δ', 'lambda': 'λ',
  'mu': 'μ', 'pi': 'π', 'sigma': 'σ', 'omega': 'ω', 'Delta': 'Δ',
  'Omega': 'Ω',
  'lbrace': '{', 'rbrace': '}', 'lbrack': '[', 'rbrack': ']',
  'lpar': '(', 'rpar': ')', 'vert': '|', 'verbar': '|', 'ast': '*',
  'lowbar': '_', 'grave': '`', 'num': '#', 'bsol': r'\', 'sol': '/',
  'excl': '!', 'colon': ':', 'commat': '@', 'dollar': r'$', 'percnt': '%',
};

/// HTML tags that start a new line. The tags themselves are dropped.
const _blockTags = {
  'address', 'article', 'aside', 'blockquote', 'center', 'dd', 'details', //
  'div', 'dl', 'dt', 'figcaption', 'figure', 'footer', 'form', 'h1', 'h2',
  'h3', 'h4', 'h5', 'h6', 'header', 'hr', 'li', 'main', 'nav', 'ol', 'p',
  'pre', 'section', 'summary', 'table', 'tbody', 'tfoot', 'thead', 'tr', 'ul',
};

/// HTML tags that are dropped.
const _inlineTags = {
  'a', 'abbr', 'b', 'cite', 'code', 'del', 'dfn', 'em', 'font', 'i', //
  'iframe', 'img', 'input', 'ins', 'kbd', 'mark', 'picture', 'q', 's', 'samp',
  'small', 'source', 'span', 'strike', 'strong', 'sub', 'sup', 'svg', 'tt', 'u',
  'var', 'video', 'wbr',
};
