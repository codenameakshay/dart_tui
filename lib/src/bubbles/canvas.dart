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
///   Style().backgroundColorRgb(40, 40, 60).withWidth(60).withHeight(20).render(''),
///   zIndex: 0,
/// );
/// canvas.paint(5, 3,
///   Style().foregroundColorRgb(203, 166, 247).bold().render('Hello!'),
///   zIndex: 1,
/// );
/// final output = canvas.render();
/// ```
///
/// Higher [zIndex] layers overwrite lower ones at overlapping cells.
/// All layers are collapsed into a flat string when [render] is called.
///
/// What a layer leaves visible of the ones below keeps its colours, text
/// attributes and OSC 8 hyperlinks. When a layer covers half of a
/// double-width character, the other half becomes a blank in that
/// character's style, so every row stays exactly [width] columns wide.
/// Escape sequences other than styling and hyperlinks are dropped, and a tab
/// becomes blanks up to the next multiple of 8 columns.
final class Canvas {
  // One whole escape sequence: CSI, a string (OSC, DCS, ...) up to BEL or ST,
  // SS3, or two characters.
  static final RegExp _escapeRe = RegExp(r'\x1b(?:\[[\x20-\x3f]*[\x40-\x7e]'
      r'|[\]PX^_][^\x07\x1b\n]*(?:\x07|\x1b\\)'
      r'|O[^\x1b\n]|[^\[\]PX^_O\x1b\n])');

  Canvas(this.width, this.height)
      : assert(width > 0 && height > 0,
            'Canvas width and height must be positive');

  final int width;
  final int height;

  final List<_Layer> _layers = [];
  var _nextLayerOrder = 0;

  /// Paint [content] at column [x], row [y] with optional [zIndex].
  ///
  /// [content] may contain ANSI escape codes (e.g. from [Style.render]).
  /// Multi-line content (newlines) is supported: each line is painted on
  /// successive rows starting from [y].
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
  /// Layers are drawn in ascending [zIndex] order (lower z first, higher z on top).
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
        if (u == 0x0a || u == 0x1b) break;
        if (u < 0x20 || u > 0x7e) ascii = false;
        end++;
      }
      if (row < 0 || col >= width) {
        i = end;
        continue;
      }
      if (ascii) {
        for (var k = i; k < end && col < width; k++, col++) {
          if (col < 0) continue;
          last = row * width + col;
          grid.put(last, _asciiChars[text.codeUnitAt(k)], pen);
        }
        i = end;
        continue;
      }
      for (final char in text.substring(i, end).characters) {
        if (col >= width) break;
        if (char == '\t') {
          final stop = col + 8 - (col - layer.x) % 8;
          for (; col < stop && col < width; col++) {
            if (col >= 0) grid.put(row * width + col, ' ', pen);
          }
          continue;
        }
        final cells = graphemeWidth(char);
        if (cells == 0) {
          if (last >= 0) grid.combine(last, char);
          continue;
        }
        if (cells == 2 && (col < 0 || col + 1 >= width)) {
          // Half of it is outside the canvas.
          final visible = col < 0 ? col + 1 : col;
          if (visible >= 0) grid.put(row * width + visible, ' ', pen);
          last = -1;
        } else if (col >= 0) {
          last = row * width + col;
          grid.put(last, char, pen, wide: cells == 2);
        }
        col += cells;
      }
      i = end;
    }
  }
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
  static final RegExp _colorRe =
      RegExp(r'^\x1b\[([34])8;(?:2;\d+;\d+;\d+|5;\d+)m$');

  final AnsiStateTracker _state = AnsiStateTracker();
  String _foreground = '';
  String _background = '';

  /// The SGR sequences that turn the current style on, or ''.
  String sgr = '';

  /// The open OSC 8 sequence, or ''.
  String link = '';

  void accept(String sequence) {
    if (sequence == '\x1b[0m') {
      if (_state.sgrOpenSequence.isNotEmpty) _state.accept(sequence);
      _foreground = _background = sgr = '';
      return;
    }
    switch (_colorRe.firstMatch(sequence)?.group(1)) {
      case '3':
        _foreground = sequence;
      case '4':
        _background = sequence;
      default:
        // Any other sequence may change the colours too: keep the order.
        if (_foreground.isNotEmpty) _state.accept(_foreground);
        if (_background.isNotEmpty) _state.accept(_background);
        _foreground = _background = '';
        _state.accept(sequence);
        link = _state.hyperlinkOpenSequence;
    }
    sgr = '${_state.sgrOpenSequence}$_foreground$_background';
  }
}

/// The painted cells, row by row. The second cell of a double-width
/// grapheme holds ''.
final class _Grid {
  _Grid(this.width, int height)
      : _chars = List.filled(width * height, ' '),
        _sgr = List.filled(width * height, ''),
        _links = List.filled(width * height, '');

  final int width;
  final List<String> _chars;
  final List<String> _sgr;
  final List<String> _links;

  void put(int cell, String char, _Pen pen, {bool wide = false}) {
    _split(cell);
    _chars[cell] = char;
    _sgr[cell] = pen.sgr;
    _links[cell] = pen.link;
    if (!wide) return;
    _split(cell + 1);
    _chars[cell + 1] = '';
    _sgr[cell + 1] = pen.sgr;
    _links[cell + 1] = pen.link;
  }

  /// Turns a double-width grapheme that covers [cell] into two blanks.
  void _split(int cell) {
    if (_chars[cell].isEmpty) {
      _chars[cell - 1] = _chars[cell] = ' ';
    } else if ((cell + 1) % width != 0 && _chars[cell + 1].isEmpty) {
      _chars[cell] = _chars[cell + 1] = ' ';
    }
  }

  /// Adds the zero-width [mark] to the grapheme at [cell]. Control characters
  /// and joiners that could change its width are dropped.
  void combine(int cell, String mark) {
    final rune = mark.runes.first;
    if (rune < 0xa0 || rune == 0x200d) return;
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

/// A [Canvas]-backed [Model]-compatible helper that wraps a [Canvas] in a
/// static (non-interactive) view. Useful for compositing views inside larger
/// layouts.
///
/// For interactive canvases, embed [Canvas] in your own [Model.view()].
final class CanvasView {
  CanvasView(this.canvas);
  final Canvas canvas;

  /// Returns the rendered canvas content as a plain string.
  String render() => canvas.render();
}
