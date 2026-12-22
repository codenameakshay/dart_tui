import 'package:characters/characters.dart';

import '../ansi_state.dart';
import '../grapheme_width.dart';
import 'style.dart';

/// An instruction to paint [content] at ([x], [y]) with a given [zIndex].
final class _Layer {
  const _Layer({
    required this.x,
    required this.y,
    required this.zIndex,
    required this.order,
    required this.content,
  });
  final int x;
  final int y;
  final int zIndex;
  final int order;
  final String content;
}

/// A 2-D painting surface for compositing styled text blocks at arbitrary
/// positions with z-index layering.
///
/// Usage:
/// ```dart
/// final canvas = Canvas(60, 20);
/// canvas.paint(0, 0,
///   const Style().backgroundColorRgb(40, 40, 60).withWidth(60)
///       .withHeight(20).render(''),
///   zIndex: 0,
/// );
/// canvas.paint(5, 3,
///   const Style().foregroundColorRgb(203, 166, 247).bold().render('Hello!'),
///   zIndex: 1,
/// );
/// final output = canvas.render();
/// ```
///
/// Higher `zIndex` layers overwrite lower ones at overlapping cells.
/// All layers are collapsed into a flat string when [render] is called.
///
/// What a layer leaves visible of the ones below keeps its colours, text
/// attributes and OSC 8 hyperlinks. When a layer covers half of a
/// double-width character, the other half becomes a blank in that
/// character's style, so every row stays exactly [width] columns wide.
/// Escape sequences other than styling and hyperlinks are dropped, and a tab
/// becomes blanks up to the next tab stop (every 8 columns from the layer's
/// `x`).
final class Canvas {
  // One whole ECMA-48 escape sequence: CSI, a string (OSC, DCS, ...) up to BEL
  // or ST, SS3, nF, or a single Fp/Fe/Fs final byte.
  static final RegExp _escapeRe = RegExp(
    r'\x1b(?:\[[\x20-\x3f]*[\x40-\x7e]'
    r'|[\]PX^_][^\x07\x1b\n]*(?:\x07|\x1b\\)'
    r'|O[\x20-\x7e]'
    r'|[\x20-\x2f]+[\x30-\x7e]'
    r'|[\x30-\x4e\x51-\x57\x59\x5a\x5c\x60-\x7e])',
  );

  /// Creates a canvas of [width] columns by [height] rows.
  ///
  /// Both [width] and [height] must be positive (`width > 0 && height > 0`).
  Canvas(this.width, this.height)
      : assert(width > 0 && height > 0,
            'Canvas width and height must be positive');

  /// The number of columns. It must be positive, which only an assert checks.
  final int width;

  /// The number of rows. It must be positive, which only an assert checks.
  final int height;

  final List<_Layer> _layers = [];
  var _nextLayerOrder = 0;

  /// Paint [content] at column [x], row [y] with optional [zIndex] (defaults
  /// to 0).
  ///
  /// [content] may contain ANSI escape codes (e.g. from [Style.render]).
  /// Multi-line content (newlines) is supported: each line is painted on
  /// successive rows starting from [y]. Content outside `0..width-1` and
  /// `0..height-1` is clipped.
  ///
  /// If [style] is provided it is applied to [content] before painting.
  void paint(int x, int y, String content, {int zIndex = 0, Style? style}) {
    final rendered = style != null ? style.render(content) : content;
    _layers.add(_Layer(
      x: x,
      y: y,
      zIndex: zIndex,
      order: _nextLayerOrder++,
      content: rendered,
    ));
  }

  /// Clear all layers, resetting the canvas to blank.
  void clear() => _layers.clear();

  /// Collapse all layers into a final string ready for display.
  ///
  /// Layers are drawn in ascending `zIndex` order (lower z first, higher z on
  /// top).
  String render() {
    final grid = _Grid(width, height);
    final sorted = List<_Layer>.from(_layers)
      ..sort((a, b) {
        final zOrder = a.zIndex.compareTo(b.zIndex);
        return zOrder != 0 ? zOrder : a.order.compareTo(b.order);
      });
    for (final layer in sorted) {
      _paintLayer(grid, layer);
    }
    return grid.toString();
  }

  void _paintLayer(_Grid grid, _Layer layer) {
    final text = layer.content;
    final pen = _Pen();
    var row = layer.y;
    if (row >= height) return;
    var col = layer.x;
    // The cell of the last grapheme, which a combining mark joins, or -1.
    var last = -1;
    var i = 0;
    while (i < text.length) {
      final unit = text.codeUnitAt(i);
      if (unit == 0x0a) {
        if (++row >= height) return;
        col = layer.x;
        last = -1;
        i++;
        continue;
      }
      if (unit == 0x0d) {
        i++;
        continue;
      }
      if (unit == 0x1b) {
        final sequence = _escapeRe.matchAsPrefix(text, i)?.group(0);
        if (sequence != null) pen.accept(sequence);
        // The introducer of a broken sequence is dropped, its text is kept.
        i += sequence?.length ?? 1;
        continue;
      }

      // A run of text up to the next escape sequence or line break.
      var end = i;
      var ascii = true;
      while (end < text.length) {
        final u = text.codeUnitAt(end);
        if (u == 0x0a || u == 0x1b || u == 0x0d) break;
        if (u < 0x20 || u > 0x7e) ascii = false;
        end++;
      }
      if (row < 0) {
        i = end;
        continue;
      }
      if (col >= width && (ascii || last < 0)) {
        if (ascii && end > i) last = -1;
        i = end;
        if (row == height - 1 && last < 0) return;
        continue;
      }
      if (ascii) {
        var k = i;
        for (; k < end && col < width; k++, col++) {
          if (col < 0) continue;
          last = row * width + col;
          grid.put(last, _asciiChars[text.codeUnitAt(k)], pen);
        }
        if (k < end) last = -1;
        i = end;
        if (row == height - 1 && col >= width && last < 0) return;
        continue;
      }
      // Whether an escape sequence, or a character that is dropped, may have
      // split the next grapheme from the one before it.
      var isSplit = true;
      for (final char in text.substring(i, end).characters) {
        if (char == '\t') {
          last = -1;
          isSplit = true;
          if (col >= width) break;
          final stop = col + 8 - (col - layer.x) % 8;
          for (; col < stop && col < width; col++) {
            if (col >= 0) grid.put(row * width + col, ' ', pen);
          }
          continue;
        }
        final cells = graphemeWidth(char);
        // A mark such as U+0E31 has a cell only when measured alone: in a row
        // it joins what is on its left.
        if (cells == 0 || isSplit && _marksRe.hasMatch(char)) {
          if (last >= 0) grid.combine(last, char);
          isSplit = true;
          continue;
        }
        isSplit = false;
        if (col >= width) {
          last = -1;
          break;
        }
        if (cells > 1 && (col < 0 || col + cells > width)) {
          // Part of it is outside the canvas.
          for (var c = col < 0 ? 0 : col; c < col + cells && c < width; c++) {
            grid.put(row * width + c, ' ', pen);
          }
          last = -1;
        } else if (col >= 0) {
          last = row * width + col;
          final cellChar =
              char.endsWith('\u200d') ? _stripTrailingZwj(char) : char;
          grid.put(last, cellChar, pen, cells: cells);
        }
        col += cells;
      }
      i = end;
      if (row == height - 1 && col >= width && last < 0) return;
    }
  }
}

final _marksRe = RegExp(r'^[\p{Mn}\p{Me}\u200c\u200d]+$', unicode: true);

String _stripTrailingZwj(String char) {
  var end = char.length;
  while (end > 0 && char.codeUnitAt(end - 1) == 0x200d) {
    end--;
  }
  return end == char.length ? char : char.substring(0, end);
}

final List<String> _asciiChars =
    List.generate(128, String.fromCharCode, growable: false);

/// The styling in force while a layer is painted.
///
/// [AnsiStateTracker] keeps every sequence since the last reset, so a line
/// that changes colour at every character (a gradient) would carry a longer
/// prefix in each cell. A plain foreground or background colour replaces the
/// one before it here instead.
final class _Pen {
  static final RegExp _sgrRe = RegExp(r'^\x1b\[[0-9;:]*m$');
  static final RegExp _fgRe =
      RegExp(r'^\x1b\[(?:3[0-7]|9[0-7]|38;(?:2;\d+;\d+;\d+|5;\d+))m$');
  static final RegExp _bgRe =
      RegExp(r'^\x1b\[(?:4[0-7]|10[0-7]|48;(?:2;\d+;\d+;\d+|5;\d+))m$');
  static final RegExp _attrRe =
      RegExp(r'^\x1b\[(?:[1234579]|53|4:[0-5]|2[234579]|55)m$');

  final AnsiStateTracker _state = AnsiStateTracker();
  String _foreground = '';
  String _background = '';
  String _lastAttr = '';
  String? _sgrCache = '';

  /// The SGR sequences that turn the current style on, or ''.
  String get sgr =>
      _sgrCache ??= '${_state.sgrOpenSequence}$_foreground$_background';

  /// The open OSC 8 sequence, or ''.
  String link = '';

  void accept(String sequence) {
    if (sequence == '\x1b[0m' || sequence == '\x1b[m') {
      if (_state.sgrOpenSequence.isNotEmpty) _state.accept('\x1b[0m');
      _foreground = _background = _lastAttr = '';
      _sgrCache = '';
      return;
    }
    if (!_sgrRe.hasMatch(sequence)) {
      if (sequence.startsWith('\x1b]')) {
        _state.accept(sequence);
        link = _state.hyperlinkOpenSequence;
      }
      return;
    }
    if (sequence == '\x1b[39m') {
      _foreground = _state.sgrOpenSequence.isEmpty ? '' : sequence;
      _sgrCache = null;
      return;
    }
    if (sequence == '\x1b[49m') {
      _background = _state.sgrOpenSequence.isEmpty ? '' : sequence;
      _sgrCache = null;
      return;
    }
    if (_fgRe.hasMatch(sequence)) {
      if (_foreground != sequence) {
        _foreground = sequence;
        _sgrCache = null;
      }
      return;
    }
    if (_bgRe.hasMatch(sequence)) {
      if (_background != sequence) {
        _background = sequence;
        _sgrCache = null;
      }
      return;
    }
    if (_attrRe.hasMatch(sequence)) {
      if (_lastAttr != sequence) {
        _state.accept(sequence);
        _lastAttr = sequence;
        _sgrCache = null;
      }
      return;
    }
    if (_foreground.isNotEmpty) _state.accept(_foreground);
    if (_background.isNotEmpty) _state.accept(_background);
    _foreground = _background = _lastAttr = '';
    _state.accept(sequence);
    _sgrCache = null;
  }
}

/// The painted cells, row by row. The cells of a wide grapheme after its first
/// one hold ''.
final class _Grid {
  _Grid(this.width, int height)
      : _chars = List.filled(width * height, ' '),
        _sgr = List.filled(width * height, ''),
        _links = List.filled(width * height, '');

  final int width;
  final List<String> _chars;
  final List<String> _sgr;
  final List<String> _links;

  void put(int cell, String char, _Pen pen, {int cells = 1}) {
    _split(cell);
    _chars[cell] = char;
    _sgr[cell] = pen.sgr;
    _links[cell] = pen.link;
    if (cells == 1) return;
    for (var i = cell + 1; i < cell + cells; i++) {
      _split(i);
      _chars[i] = '';
      _sgr[i] = pen.sgr;
      _links[i] = pen.link;
    }
  }

  /// Turns a grapheme of several cells that covers [cell] into blanks.
  void _split(int cell) {
    if (_chars[cell].isNotEmpty &&
        ((cell + 1) % width == 0 || _chars[cell + 1].isNotEmpty)) {
      return;
    }
    _blank(cell);
  }

  // Apart from [_split], which runs for every cell, so that can be inlined.
  void _blank(int cell) {
    var start = cell, end = cell + 1;
    while (_chars[start].isEmpty) {
      start--;
    }
    while (end % width != 0 && _chars[end].isEmpty) {
      end++;
    }
    _chars.fillRange(start, end, ' ');
  }

  /// Adds the zero-width [mark] to the grapheme at [cell]. Control characters,
  /// joiners that could change its width, and zero-width spaces are dropped.
  void combine(int cell, String mark) {
    for (final rune in mark.runes) {
      if (rune < 0xa0 || rune == 0x200b || rune == 0x200d || rune == 0xfeff) {
        return;
      }
    }
    final joined = _chars[cell] + mark;
    if (graphemeWidth(joined) == graphemeWidth(_chars[cell])) {
      _chars[cell] = joined;
    }
  }

  @override
  String toString() {
    final out = StringBuffer();
    for (var start = 0; start < _chars.length; start += width) {
      if (start > 0) out.write('\n');
      var sgr = '';
      var link = '';
      for (var cell = start; cell < start + width; cell++) {
        final char = _chars[cell];
        if (char.isEmpty) continue;
        final nextLink = _links[cell];
        if (!identical(nextLink, link) && nextLink != link) {
          out.write(nextLink.isEmpty ? _linkClose : nextLink);
          link = nextLink;
        }
        final nextSgr = _sgr[cell];
        if (!identical(nextSgr, sgr) && nextSgr != sgr) {
          if (sgr.isNotEmpty) out.write('\x1b[0m');
          out.write(nextSgr);
          sgr = nextSgr;
        }
        out.write(char);
      }
      if (sgr.isNotEmpty) out.write('\x1b[0m');
      if (link.isNotEmpty) out.write(_linkClose);
    }
    return out.toString();
  }

  static const _linkClose = '\x1b]8;;\x1b\\';
}

/// A [Canvas]-backed `Model`-compatible helper that wraps a [Canvas] in a
/// static (non-interactive) view. Useful for compositing views inside larger
/// layouts.
///
/// For interactive canvases, embed [Canvas] in your own `Model.view`.
final class CanvasView {
  /// A view that shows [canvas] as text.
  CanvasView(this.canvas);

  /// The canvas that [render] draws.
  final Canvas canvas;

  /// The canvas as one string; see [Canvas.render].
  String render() => canvas.render();
}
