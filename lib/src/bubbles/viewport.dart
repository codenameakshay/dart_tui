import 'dart:math' as math;

import 'package:characters/characters.dart';

import '../ansi_state.dart';
import '../cmd.dart';
import '../grapheme_width.dart';
import '../model.dart';
import '../msg.dart';
import '../view.dart';
import 'style.dart';

typedef ViewportGutterBuilder = String Function(ViewportGutterContext context);
typedef ViewportLineStyleBuilder = Style Function(int lineIndex);

final class ViewportGutterContext {
  const ViewportGutterContext({
    required this.index,
    required this.totalLines,
    required this.isSoftWrap,
  });

  final int index;
  final int totalLines;
  final bool isSoftWrap;

  @override
  bool operator ==(Object other) =>
      other is ViewportGutterContext &&
      other.index == index &&
      other.totalLines == totalLines &&
      other.isSoftWrap == isSoftWrap;

  @override
  int get hashCode => Object.hash(index, totalLines, isSoftWrap);
}

/// A range of graphemes in one line of the content, not counting escape
/// sequences.
final class ViewportHighlight {
  const ViewportHighlight({
    required this.line,
    required this.start,
    required this.end,
  })  : assert(line >= 0),
        assert(start >= 0),
        assert(end > start);

  final int line;
  final int start;
  final int end;
}

/// Scrollable content pane with soft wrapping, gutters, and search highlights.
///
/// The content can be styled text. Escape sequences take no cells, and every
/// row opens and closes the colours and hyperlinks it shows, so they go on
/// after a wrap and never run into the gutter or what is next to the pane.
final class ViewportModel extends Model {
  ViewportModel({
    this.content = '',
    this.width = 80,
    this.height = 24,
    this.yOffset = 0,
    this.xOffset = 0,
    this.softWrap = true,
    this.wordWrap = false,
    this.fillHeight = false,
    this.gutterBuilder,
    this.lineStyleBuilder,
    this.highlightStyle = const Style(isUnderline: true),
    this.selectedHighlightStyle = const Style(isReverse: true),
    this.mouseWheelEnabled = true,
    this.mouseWheelDelta = 3,
    this.horizontalStep = 6,
    List<ViewportHighlight> highlights = const <ViewportHighlight>[],
    this.selectedHighlightIndex = -1,
    this.searchQuery = '',
    this.searchCaseSensitive = false,
  })  : highlights = List<ViewportHighlight>.unmodifiable(highlights),
        _logicalLines = _splitLines(content),
        _rows = _computeRows(content, width, softWrap, wordWrap, gutterBuilder),
        _derived = _ViewportDerived();

  ViewportModel._reuseRows({
    required this.content,
    required this.width,
    required this.height,
    required this.yOffset,
    required this.xOffset,
    required this.softWrap,
    required this.wordWrap,
    required this.fillHeight,
    required this.gutterBuilder,
    required this.lineStyleBuilder,
    required this.highlightStyle,
    required this.selectedHighlightStyle,
    required this.mouseWheelEnabled,
    required this.mouseWheelDelta,
    required this.horizontalStep,
    required List<ViewportHighlight> highlights,
    required this.selectedHighlightIndex,
    required this.searchQuery,
    required this.searchCaseSensitive,
    required List<String> logicalLines,
    required List<_ViewportRow> rows,
    required _ViewportDerived derived,
  })  : highlights = List<ViewportHighlight>.unmodifiable(highlights),
        _logicalLines = logicalLines,
        _rows = rows,
        _derived = derived;

  final String content;
  final int width;
  final int height;
  final int yOffset;
  final int xOffset;
  final bool softWrap;

  /// Whether [softWrap] breaks lines at ASCII spaces (`' '`) instead of at
  /// any character. Default false. Does nothing without [softWrap].
  ///
  /// A word is cut only when it is longer than the row. So is long text
  /// without spaces, such as Japanese.
  ///
  /// Spaces at a break stay at the end of the row, so the next row starts with
  /// a word. Spaces that do not fit there are not drawn, but still count for
  /// [ViewportHighlight] and search.
  final bool wordWrap;
  final bool fillHeight;
  final ViewportGutterBuilder? gutterBuilder;
  final ViewportLineStyleBuilder? lineStyleBuilder;
  final Style highlightStyle;
  final Style selectedHighlightStyle;
  final bool mouseWheelEnabled;
  final int mouseWheelDelta;
  final int horizontalStep;
  final List<ViewportHighlight> highlights;
  final int selectedHighlightIndex;
  final String searchQuery;
  final bool searchCaseSensitive;

  final List<String> _logicalLines;
  final List<_ViewportRow> _rows;
  final _ViewportDerived _derived;

  // These values are stable for the lifetime of a model. Caching them avoids
  // rescanning all content once per visible row during a frame.
  int get _gutterWidthValue =>
      _derived.gutterWidth ??= _gutterWidth(_logicalLines, gutterBuilder);
  int get _visibleContentWidth {
    if (width <= 0) return 0;
    return gutterBuilder == null
        ? width
        : (width - _gutterWidthValue).clamp(0, width);
  }

  int get _longestLineWidthValue =>
      _derived.longestLineWidth ??= _computeLongestLineWidth();
  Map<int, List<int>> get _highlightIndicesByLine =>
      _derived.highlightIndicesByLine ??= _indexHighlightsByLine(highlights);

  /// The rows of the content, as they are wrapped at this [width].
  int get totalLines => _rows.length;

  /// The columns of the content: its longest line, or [visibleColumns] with
  /// [softWrap], which leaves nothing to scroll sideways.
  int get totalColumns => softWrap ? visibleColumns : _longestLineWidthValue;

  /// The columns of the content that show at once: [width] without the gutter.
  int get visibleColumns => _visibleContentWidth;

  int get logicalLineCount => _logicalLines.length;
  bool get atTop => yOffset <= 0;
  bool get atBottom => yOffset >= _maxYOffset;
  double get scrollPercent =>
      totalLines <= height ? 1.0 : yOffset.clamp(0, _maxYOffset) / _maxYOffset;
  double get horizontalScrollPercent =>
      _maxXOffset == 0 ? 1.0 : xOffset.clamp(0, _maxXOffset) / _maxXOffset;

  int get _maxYOffset => (totalLines - height).clamp(0, totalLines);
  int _computeLongestLineWidth() {
    var longest = 0;
    for (final line in _logicalLines) {
      final lineWidth = _lineCellWidth(line);
      if (lineWidth > longest) longest = lineWidth;
    }
    return longest;
  }

  int get _maxXOffset => (_longestLineWidthValue - _visibleContentWidth)
      .clamp(0, _longestLineWidthValue);

  ViewportModel _copy({
    String? content,
    int? width,
    int? height,
    int? yOffset,
    int? xOffset,
    bool? softWrap,
    bool? fillHeight,
    List<ViewportHighlight>? highlights,
    int? selectedHighlightIndex,
    String? searchQuery,
    bool? searchCaseSensitive,
  }) {
    final nextContent = content ?? this.content;
    final nextWidth = width ?? this.width;
    final nextSoftWrap = softWrap ?? this.softWrap;
    final nextHighlights = highlights ?? this.highlights;
    if (gutterBuilder == null &&
        identical(nextContent, this.content) &&
        nextWidth == this.width &&
        nextSoftWrap == this.softWrap) {
      return ViewportModel._reuseRows(
        content: this.content,
        width: this.width,
        height: height ?? this.height,
        yOffset: yOffset ?? this.yOffset,
        xOffset: xOffset ?? this.xOffset,
        softWrap: this.softWrap,
        wordWrap: wordWrap,
        fillHeight: fillHeight ?? this.fillHeight,
        gutterBuilder: gutterBuilder,
        lineStyleBuilder: lineStyleBuilder,
        highlightStyle: highlightStyle,
        selectedHighlightStyle: selectedHighlightStyle,
        mouseWheelEnabled: mouseWheelEnabled,
        mouseWheelDelta: mouseWheelDelta,
        horizontalStep: horizontalStep,
        highlights: nextHighlights,
        selectedHighlightIndex:
            selectedHighlightIndex ?? this.selectedHighlightIndex,
        searchQuery: searchQuery ?? this.searchQuery,
        searchCaseSensitive: searchCaseSensitive ?? this.searchCaseSensitive,
        logicalLines: _logicalLines,
        rows: _rows,
        derived: identical(nextHighlights, this.highlights)
            ? _derived
            : _derived.withoutHighlightIndex(),
      );
    }
    return ViewportModel(
      content: nextContent,
      width: nextWidth,
      height: height ?? this.height,
      yOffset: yOffset ?? this.yOffset,
      xOffset: xOffset ?? this.xOffset,
      softWrap: nextSoftWrap,
      wordWrap: wordWrap,
      fillHeight: fillHeight ?? this.fillHeight,
      gutterBuilder: gutterBuilder,
      lineStyleBuilder: lineStyleBuilder,
      highlightStyle: highlightStyle,
      selectedHighlightStyle: selectedHighlightStyle,
      mouseWheelEnabled: mouseWheelEnabled,
      mouseWheelDelta: mouseWheelDelta,
      horizontalStep: horizontalStep,
      highlights: highlights ?? this.highlights,
      selectedHighlightIndex:
          selectedHighlightIndex ?? this.selectedHighlightIndex,
      searchQuery: searchQuery ?? this.searchQuery,
      searchCaseSensitive: searchCaseSensitive ?? this.searchCaseSensitive,
    );
  }

  ViewportModel setContent(String newContent) => _copy(
        content: newContent,
        yOffset: 0,
        xOffset: 0,
        highlights: const <ViewportHighlight>[],
        selectedHighlightIndex: -1,
        searchQuery: '',
      );

  ViewportModel scrollTo(int line) =>
      _copy(yOffset: line.clamp(0, _maxYOffset));
  ViewportModel scrollBy(int delta) => scrollTo(yOffset + delta);
  ViewportModel scrollLeft(int columns) =>
      _withXOffset(xOffset - columns.clamp(0, _maxXOffset));
  ViewportModel scrollRight(int columns) =>
      _withXOffset(xOffset + columns.clamp(0, _maxXOffset));

  /// Scrolls sideways so that [column] is the first one that shows. Does
  /// nothing with [softWrap].
  ViewportModel scrollToColumn(int column) => _withXOffset(column);

  /// The same content, options and highlights in another size.
  ///
  /// The text at the top stays at the top, also when lines now wrap in other
  /// places, as far as the end of the content allows.
  ViewportModel resize(int width, int height) {
    if (width == this.width && height == this.height) return this;
    final next = _copy(width: width, height: height);
    var top = yOffset.clamp(0, _rows.length - 1);
    if (!identical(next._rows, _rows)) {
      final first = _rows[top];
      top = next._rows.lastIndexWhere((row) =>
          row.logicalIndex < first.logicalIndex ||
          (row.logicalIndex == first.logicalIndex && row.start <= first.start));
    }
    return next._copy(
      yOffset: top.clamp(0, next._maxYOffset),
      xOffset: softWrap ? xOffset : xOffset.clamp(0, next._maxXOffset),
    );
  }

  ViewportModel _withXOffset(int offset) {
    if (softWrap) return this;
    return _copy(xOffset: offset.clamp(0, _maxXOffset));
  }

  ViewportModel withHighlights(
    List<ViewportHighlight> ranges, {
    int selectedIndex = 0,
  }) {
    final valid = ranges
        .where((range) =>
            range.line < _logicalLines.length &&
            range.end <= _graphemes(_logicalLines[range.line]).length)
        .toList(growable: false);
    if (valid.isEmpty) return clearHighlights();
    final selected = selectedIndex.clamp(0, valid.length - 1);
    return _copy(
      highlights: valid,
      selectedHighlightIndex: selected,
      searchQuery: '',
    )._ensureSelectedVisible();
  }

  ViewportModel withSearch(
    String query, {
    bool caseSensitive = false,
  }) {
    if (query.isEmpty || content.isEmpty) return clearHighlights();
    final ranges = _literalMatches(_logicalLines, query, caseSensitive);
    if (ranges.isEmpty) {
      return _copy(
        highlights: const <ViewportHighlight>[],
        selectedHighlightIndex: -1,
        searchQuery: query,
        searchCaseSensitive: caseSensitive,
      );
    }
    return _copy(
      highlights: ranges,
      selectedHighlightIndex: 0,
      searchQuery: query,
      searchCaseSensitive: caseSensitive,
    )._ensureSelectedVisible();
  }

  ViewportModel clearHighlights() => _copy(
        highlights: const <ViewportHighlight>[],
        selectedHighlightIndex: -1,
        searchQuery: '',
      );

  ViewportModel highlightNext() {
    if (highlights.isEmpty) return this;
    final next = (selectedHighlightIndex + 1) % highlights.length;
    return _copy(selectedHighlightIndex: next)._ensureSelectedVisible();
  }

  ViewportModel highlightPrevious() {
    if (highlights.isEmpty) return this;
    final current = selectedHighlightIndex < 0 ? 0 : selectedHighlightIndex;
    final previous = (current - 1 + highlights.length) % highlights.length;
    return _copy(selectedHighlightIndex: previous)._ensureSelectedVisible();
  }

  ViewportModel _ensureSelectedVisible() {
    if (selectedHighlightIndex < 0 ||
        selectedHighlightIndex >= highlights.length) {
      return this;
    }
    final selected = highlights[selectedHighlightIndex];
    var rowIndex = _rows.indexWhere((row) =>
        row.logicalIndex == selected.line &&
        selected.start >= row.start &&
        selected.start < row.end);
    if (rowIndex < 0) return this;
    if (selected.start >= _rows[rowIndex].drawnEnd &&
        selected.end > _rows[rowIndex].end &&
        rowIndex + 1 < _rows.length &&
        _rows[rowIndex + 1].logicalIndex == selected.line) {
      rowIndex++;
    }

    var nextY = yOffset.clamp(0, _maxYOffset);
    if (height <= 0) {
      nextY = rowIndex.clamp(0, _maxYOffset);
    } else if (rowIndex < nextY) {
      nextY = rowIndex;
    } else if (rowIndex >= nextY + height) {
      nextY = (rowIndex - height + 1).clamp(0, _maxYOffset);
    }

    var nextX = xOffset.clamp(0, _maxXOffset);
    if (!softWrap && _visibleContentWidth > 0) {
      var startCell = 0;
      var endCell = 0;
      var index = 0;
      for (final grapheme in _graphemes(_logicalLines[selected.line])) {
        if (index >= selected.end) break;
        final cellWidth = graphemeWidth(grapheme);
        if (index < selected.start) startCell += cellWidth;
        endCell += cellWidth;
        index++;
      }
      if (startCell < nextX) {
        nextX = startCell;
      } else if (endCell > nextX + _visibleContentWidth) {
        nextX = (endCell - _visibleContentWidth).clamp(0, _maxXOffset);
      }
    }
    return _copy(yOffset: nextY, xOffset: nextX);
  }

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is MouseWheelMsg && mouseWheelEnabled) {
      final horizontal =
          !softWrap && msg.mouse.modifiers.contains(KeyMod.shift);
      return switch (msg.mouse.button) {
        MouseButton.wheelUp => (
            horizontal
                ? scrollLeft(horizontalStep)
                : scrollBy(-mouseWheelDelta),
            null
          ),
        MouseButton.wheelDown => (
            horizontal
                ? scrollRight(horizontalStep)
                : scrollBy(mouseWheelDelta),
            null
          ),
        MouseButton.wheelLeft => (scrollLeft(horizontalStep), null),
        MouseButton.wheelRight => (scrollRight(horizontalStep), null),
        _ => (this, null),
      };
    }
    if (msg is! KeyMsg) return (this, null);
    return switch (msg.key) {
      'up' || 'k' => (scrollBy(-1), null),
      'down' || 'j' => (scrollBy(1), null),
      'pgup' || 'ctrl+b' => (scrollBy(-height), null),
      'pgdown' || 'ctrl+f' || 'space' => (scrollBy(height), null),
      'home' || 'g' => (scrollTo(0), null),
      'end' || 'G' => (scrollTo(totalLines), null),
      'left' => (scrollLeft(horizontalStep), null),
      'right' => (scrollRight(horizontalStep), null),
      _ => (this, null),
    };
  }

  @override
  View view() {
    if (width <= 0 || height <= 0) return newView('');
    final start = yOffset.clamp(0, _rows.length);
    final end = (start + height).clamp(start, _rows.length);
    final visible = _rows.sublist(start, end);
    final rendered = <String>[
      for (final row in visible) _renderRow(row),
    ];
    if (fillHeight) {
      while (rendered.length < height) {
        rendered.add(_renderFiller(rendered.length + start));
      }
    }
    return newView(rendered.join('\n'));
  }

  String _renderRow(_ViewportRow original) {
    final row = softWrap
        ? original
        : _sliceCells(
            original,
            xOffset.clamp(0, _maxXOffset),
            _visibleContentWidth,
          );
    final line = _renderText(row, lineStyleBuilder?.call(row.logicalIndex));
    final gutter = gutterBuilder?.call(ViewportGutterContext(
          index: original.logicalIndex,
          totalLines: _logicalLines.length,
          isSoftWrap: original.isSoftWrap,
        )) ??
        '';
    return '$gutter$line';
  }

  String _renderFiller(int index) {
    final gutter = gutterBuilder?.call(ViewportGutterContext(
          index: index,
          totalLines: _logicalLines.length,
          isSoftWrap: false,
        )) ??
        '';
    return gutter;
  }

  String _renderText(_ViewportRow row, Style? lineStyle) {
    final lineHighlights = _highlightIndicesByLine[row.logicalIndex];
    if (lineHighlights == null || row.text.isEmpty) {
      final text = '${row.open}${row.text}${row.close}';
      return lineStyle?.render(text) ?? text;
    }
    // A highlight ends with a reset, so every run opens the text's own style.
    final output = StringBuffer();
    final state = AnsiStateTracker();
    Style? currentStyle;
    var run = StringBuffer();

    void flush() {
      if (run.isEmpty) return;
      final value = run.toString();
      final highlighted = '${state.openSequence}'
          '${currentStyle?.render(value) ?? value}${state.closeSequence}';
      output.write(lineStyle?.render(highlighted) ?? highlighted);
      run = StringBuffer();
    }

    var absolute = row.start;
    for (final token in tokenizeAnsi('${row.open}${row.text}')) {
      if (token.isControl) {
        flush();
        state.accept(token.value);
        continue;
      }
      Style? nextStyle;
      for (final h in lineHighlights) {
        final range = highlights[h];
        if (absolute >= range.start && absolute < range.end) {
          if (h == selectedHighlightIndex) {
            nextStyle = selectedHighlightStyle;
            break;
          }
          nextStyle ??= highlightStyle;
        }
      }
      if (!identical(nextStyle, currentStyle)) {
        flush();
        currentStyle = nextStyle;
      }
      run.write(token.value);
      absolute++;
    }
    flush();
    return output.toString();
  }

  static List<String> _splitLines(String content) => content.split('\n');

  static List<_ViewportRow> _computeRows(
    String content,
    int width,
    bool softWrap,
    bool wordWrap,
    ViewportGutterBuilder? gutterBuilder,
  ) {
    final lines = _splitLines(content);
    final available = softWrap
        ? (width - _gutterWidth(lines, gutterBuilder))
            .clamp(1, width > 0 ? width : 1)
        : 1;
    final rows = <_ViewportRow>[];
    // Styling that a line leaves open goes on in the next one.
    final state = AnsiStateTracker();
    for (final (lineIndex, line) in lines.indexed) {
      var open = line.isEmpty ? '' : state.openSequence;
      var close = line.isEmpty ? '' : state.closeSequence;
      if (_isAscii(line)) {
        final step = softWrap ? available : math.max(1, line.length);
        var start = 0;
        do {
          final edge = math.min(start + step, line.length);
          final end = softWrap && wordWrap ? _wordEnd(line, start, edge) : edge;
          final drawnEnd = math.min(edge, end);
          rows.add(_ViewportRow(
              line.substring(start, drawnEnd), lineIndex, start, end,
              drawnEnd: drawnEnd,
              isSoftWrap: start > 0,
              open: open,
              close: close));
          start = end;
        } while (start < line.length);
        continue;
      }
      if (!softWrap && !line.contains('\x1b')) {
        rows.add(_ViewportRow(line, lineIndex, 0, line.characters.length,
            open: open, close: close));
        continue;
      }
      var text = StringBuffer();
      // Escape sequences wait for the next grapheme, so none ends a row.
      final pending = StringBuffer();
      var start = 0;
      var end = 0;
      var drawnEnd = 0;
      var cells = 0;
      void endRow() {
        rows.add(_ViewportRow(text.toString(), lineIndex, start, end,
            drawnEnd: drawnEnd,
            isSoftWrap: start > 0,
            open: end > start ? open : '',
            close: end > start ? close : ''));
        _dropEndedStyles(state);
      }

      final tokens = tokenizeAnsi(line);
      final breaks =
          softWrap && wordWrap ? _wordBreaks(tokens, available) : null;
      for (final token in tokens) {
        if (_isCutEscape(token)) continue;
        if (token.isControl) {
          state.accept(token.value);
          pending.write(token.value);
          continue;
        }
        if (breaks?.contains(end) ??
            softWrap && cells > 0 && cells + token.width > available) {
          endRow();
          text = StringBuffer();
          pending.clear();
          start = end;
          drawnEnd = end;
          cells = 0;
        }
        if (breaks != null && token.isSpace && cells >= available) {
          end++;
          continue;
        }
        if (end == start) {
          open = state.openSequence;
          pending.clear();
        } else if (pending.isNotEmpty) {
          text.write(pending);
          pending.clear();
        }
        end++;
        drawnEnd = end;
        text.write(token.value);
        cells += token.width;
        close = state.closeSequence;
      }
      endRow();
    }
    return List<_ViewportRow>.unmodifiable(rows);
  }

  /// Where the row from [start] ends in a printable ASCII [line] with room up
  /// to [edge]: past any spaces at [edge], or after the last space before it.
  static int _wordEnd(String line, int start, int edge) {
    if (edge == line.length) return edge;
    var end = edge;
    while (end < line.length && line.codeUnitAt(end) == 0x20) {
      end++;
    }
    if (end > edge) return end;
    for (var i = edge - 1; i >= start; i--) {
      if (line.codeUnitAt(i) == 0x20) return i + 1;
    }
    return edge;
  }

  /// [_wordEnd] for all rows of [tokens]: the graphemes that start a new row.
  static Set<int> _wordBreaks(List<AnsiToken> tokens, int available) {
    final breaks = <int>{};
    var cells = 0;
    int? wordStart;
    var wordCells = 0;
    var index = 0;
    for (final token in tokens) {
      if (token.isControl || _isCutEscape(token)) continue;
      if (token.isSpace) {
        wordStart = index + 1;
        wordCells = 0;
      } else {
        if (cells + token.width > available && wordStart != null) {
          breaks.add(wordStart);
          cells = wordCells;
          wordStart = null;
        }
        if (cells + token.width > available && cells > 0) {
          breaks.add(index);
          cells = 0;
        }
        wordCells += token.width;
      }
      cells += token.width;
      index++;
    }
    return breaks;
  }

  static final _sgrRe = RegExp('\x1b\\[([0-9;:]*)m');

  /// Rewrites the SGR sequences of [state] as what they add up to.
  ///
  /// The tracker only forgets on a full reset. A document that ends its
  /// colours with `ESC[39m` would give each row all sequences before it.
  static void _dropEndedStyles(AnsiStateTracker state) {
    if (state.sgrOpenSequence.isEmpty) return;
    final active = <int, String>{}; // By the first code that sets it.
    for (final match in _sgrRe.allMatches(state.sgrOpenSequence)) {
      final parts = match[1]!.split(';');
      for (var i = 0; i < parts.length;) {
        final code = int.tryParse(parts[i].split(':').first) ?? 0;
        var end = i + 1;
        if ((code == 38 || code == 48 || code == 58) && parts[i] == '$code') {
          final mode = end < parts.length ? parts[end] : '';
          end = math.min(i + (mode == '2' ? 5 : 3), parts.length);
        }
        final value = parts.sublist(i, end).join(';');
        i = end;
        switch (code) {
          case 0:
            active.clear();
          case 22:
            active
              ..remove(1)
              ..remove(2);
          case 23 || 24 || 25 || 27 || 28 || 29:
            active.remove(code - 20);
          case 39 || 49 || 59:
            active.remove(code - 1);
          case 55:
            active.remove(53);
          case >= 30 && <= 37 || >= 90 && <= 97:
            active[38] = value;
          case >= 40 && <= 47 || >= 100 && <= 107:
            active[48] = value;
          case 6:
            active[5] = value;
          case 21:
            active[4] = value;
          default:
            active[code] = value;
        }
      }
    }
    state.accept('\x1b[0m');
    if (active.isNotEmpty) state.accept('\x1b[${active.values.join(';')}m');
  }

  /// Whether every code unit of [text] is one grapheme of one cell, so that
  /// the many plain lines need no tokens.
  static bool _isAscii(String text) {
    for (var i = 0; i < text.length; i++) {
      final unit = text.codeUnitAt(i);
      if (unit < 0x20 || unit > 0x7e) return false;
    }
    return true;
  }

  /// An escape sequence without its end, which would swallow what comes next.
  static bool _isCutEscape(AnsiToken token) {
    final value = token.value;
    if (value == '\x1b') return true;
    if (value.length != 2 || value.codeUnitAt(0) != 0x1b) return false;
    final second = value.codeUnitAt(1);
    return second == 0x4f ||
        second == 0x1b ||
        (second >= 0x20 && second <= 0x2f);
  }

  static int _lineCellWidth(String line) {
    if (!line.contains('\x1b')) return textWidth(line);
    var width = 0;
    for (final token in tokenizeAnsi(line)) {
      if (!token.isControl && !_isCutEscape(token)) {
        width += token.width;
      }
    }
    return width;
  }

  /// The graphemes that [ViewportHighlight] counts.
  static Iterable<String> _graphemes(String line) => line.contains('\x1b')
      ? tokenizeAnsi(line)
          .where((token) => !token.isControl && !_isCutEscape(token))
          .map((token) => token.value)
      : line.characters;

  static int _gutterWidth(
    List<String> lines,
    ViewportGutterBuilder? builder,
  ) {
    if (builder == null) return 0;
    var widest = 0;
    for (var i = 0; i < lines.length; i++) {
      for (final soft in const [false, true]) {
        final value = builder(ViewportGutterContext(
          index: i,
          totalLines: lines.length,
          isSoftWrap: soft,
        ));
        final valueWidth = textWidth(stripAnsi(value));
        if (valueWidth > widest) widest = valueWidth;
      }
    }
    return widest;
  }

  static List<ViewportHighlight> _literalMatches(
    List<String> lines,
    String query,
    bool caseSensitive,
  ) {
    final queryChars = query.characters
        .map((char) => caseSensitive ? char : char.toLowerCase())
        .toList();
    if (queryChars.isEmpty) return const <ViewportHighlight>[];
    final matches = <ViewportHighlight>[];
    for (var line = 0; line < lines.length; line++) {
      final chars = _graphemes(lines[line]);
      final comparable = chars
          .map((char) => caseSensitive ? char : char.toLowerCase())
          .toList();
      var start = 0;
      while (start + queryChars.length <= comparable.length) {
        var matchesQuery = true;
        for (var offset = 0; offset < queryChars.length; offset++) {
          if (comparable[start + offset] != queryChars[offset]) {
            matchesQuery = false;
            break;
          }
        }
        if (matchesQuery) {
          matches.add(ViewportHighlight(
            line: line,
            start: start,
            end: start + queryChars.length,
          ));
          start += queryChars.length;
        } else {
          start++;
        }
      }
    }
    return matches;
  }

  static Map<int, List<int>> _indexHighlightsByLine(
    List<ViewportHighlight> highlights,
  ) {
    final index = <int, List<int>>{};
    for (var i = 0; i < highlights.length; i++) {
      (index[highlights[i].line] ??= <int>[]).add(i);
    }
    return index;
  }

  /// The cells of [row] from column [offset] on, at most [width] of them. A
  /// blank stands for the rest of a wide character that the left edge cuts.
  static _ViewportRow _sliceCells(_ViewportRow row, int offset, int width) {
    if (width <= 0) {
      return _ViewportRow('', row.logicalIndex, row.start, row.start);
    }
    if (_isAscii(row.text)) {
      final start = math.min(offset, row.text.length);
      final end = math.min(start + width, row.text.length);
      if (start == end) {
        return _ViewportRow(
            '', row.logicalIndex, row.start + start, row.start + end);
      }
      return _ViewportRow(row.text.substring(start, end), row.logicalIndex,
          row.start + start, row.start + end,
          open: row.open, close: row.close);
    }
    final state = AnsiStateTracker();
    final out = StringBuffer();
    final pending = StringBuffer();
    String? open; // Set at the first grapheme of the slice.
    var close = '';
    var column = 0;
    var cells = 0;
    var start = row.start;
    var end = row.start;
    for (final token in tokenizeAnsi('${row.open}${row.text}')) {
      if (token.isControl) {
        state.accept(token.value);
        if (open != null) pending.write(token.value);
        continue;
      }
      column += token.width;
      if (open == null) {
        if (column <= offset) {
          start = ++end;
          continue;
        }
        if (column - token.width < offset) {
          open = state.openSequence;
          out.write(' ');
          cells = 1;
          end++;
          close = state.closeSequence;
          continue;
        }
        if (token.width > width) break;
        open = state.openSequence;
      } else {
        if (cells + token.width > width) break;
        if (pending.isNotEmpty) {
          out.write(pending);
          pending.clear();
        }
      }
      out.write(token.value);
      cells += token.width;
      end++;
      close = state.closeSequence;
    }
    return _ViewportRow(out.toString(), row.logicalIndex, start, end,
        open: open ?? '', close: open == null ? '' : close);
  }
}

final class _ViewportRow {
  const _ViewportRow(
    this.text,
    this.logicalIndex,
    this.start,
    this.end, {
    int? drawnEnd,
    this.isSoftWrap = false,
    this.open = '',
    this.close = '',
  }) : drawnEnd = drawnEnd ?? end;

  final String text;
  final int logicalIndex;

  /// The graphemes of the line that this row covers, without escape sequences.
  /// [drawnEnd] stops before trailing spaces omitted by [ViewportModel.wordWrap].
  final int start;
  final int end;
  final int drawnEnd;
  final bool isSoftWrap;

  /// Opens the styling that started before [text], and closes what is open
  /// after it.
  final String open;
  final String close;
}

// Shared by cursor/scroll copies whose content layout is unchanged.
final class _ViewportDerived {
  int? longestLineWidth;
  int? gutterWidth;
  Map<int, List<int>>? highlightIndicesByLine;

  _ViewportDerived withoutHighlightIndex() => _ViewportDerived()
    ..longestLineWidth = longestLineWidth
    ..gutterWidth = gutterWidth;
}
