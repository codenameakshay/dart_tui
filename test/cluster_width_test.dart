// Clusters of more than two cells, such as the Hindi न्दी (three).
import 'dart:math';

import 'package:characters/characters.dart';
import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/src/ansi_state.dart';
import 'package:dart_tui/src/bubbles/chart.dart' show ChartGrid;
import 'package:dart_tui/src/renderer.dart';
import 'package:dart_tui/testing.dart' show CaptureSink;
import 'package:test/test.dart';

const _wide = 'न्दी'; // 3 cells
const _text = 'a${_wide}bहिन्दी กำ नमस्ते';

/// Whether [part] is made of whole clusters of [_text].
bool _isWhole(String part) => part.characters
    .every((char) => char == ' ' || _text.characters.contains(char));

/// The screen after [output], one string per cell, '' for a covered cell.
List<List<String>> _screen(String output, int columns, int rows) {
  final screen = List.generate(rows, (_) => List.filled(columns, ' '));
  var y = 0, x = 0;
  final pattern = RegExp('\x1b\\[(\\d+);(\\d+)H|\x1b\\[K|'
      '\x1b[\\[=>][^a-zA-Z]*[a-zA-Z]|([^\x1b]+)');
  for (final match in pattern.allMatches(output)) {
    if (match[1] != null) {
      y = int.parse(match[1]!) - 1;
      x = int.parse(match[2]!) - 1;
    } else if (match[0] == '\x1b[K') {
      screen[y].fillRange(x, columns, ' ');
    } else if (match[3] case final text?) {
      for (final char in text.characters) {
        for (var i = 0; i < getWidth(char); i++) {
          screen[y][x++] = i == 0 ? char : '';
        }
      }
    }
  }
  return screen;
}

void main() {
  test('truncate and truncateLeft keep whole clusters and the width', () {
    for (var width = 0; width <= getWidth(_text) + 1; width++) {
      for (final part in [truncate(_text, width), truncateLeft(_text, width)]) {
        expect(getWidth(part), lessThanOrEqualTo(width));
        expect(_isWhole(part), isTrue, reason: '$width: $part');
      }
    }
    expect(truncate('a${_wide}b', 3), 'a');
    expect(truncateLeft('a界', 1), '');
    expect(truncateLeft('a界b', 2), 'b');
    expect(truncateLeft('a界b', 3), '界b');
    expect(truncate('a${_wide}b', 4), 'a$_wide');
  });

  test('Style fills, wraps and frames them', () {
    for (var width = 3; width < 20; width++) {
      for (final wordWrap in [true, false]) {
        final out = Style(width: width, wordWrap: wordWrap).render(_text);
        for (final line in out.split('\n')) {
          expect(getWidth(line), width);
          expect(_isWhole(line), isTrue, reason: line);
        }
        if (!wordWrap) continue;
        expect(out.replaceAll(RegExp(r'\s'), ''), _text.replaceAll(' ', ''));
      }
    }
    final box = const Style(border: Border.normal).render('$_wide\nabc');
    expect(box, '+---+\n|$_wide|\n|abc|\n+---+');
  });

  test('CellRenderer clears and moves by their cells', () {
    final sink = StringBuffer();
    final renderer = CellRenderer(
      output: CaptureSink(sink),
      defaultAltScreen: true,
      defaultHideCursor: false,
    );
    for (final frame in [
      'a${_wide}bc',
      'a${_wide}bX',
      'axyzbX',
      'a${_wide}bX',
      'aq',
      'नमस्ते กำ|',
    ]) {
      renderer.render(View(content: frame));
      final cells = [
        for (final char in frame.characters) ...[
          char,
          for (var i = 1; i < getWidth(char); i++) '',
        ],
      ];
      expect(_screen('$sink', 12, 1).single.take(cells.length), cells,
          reason: frame);
      expect(
          _screen('$sink', 12, 1).single.skip(cells.length), everyElement(' '));
    }
  });

  test('an inline CellRenderer frame drops one that does not fit', () {
    final sink = StringBuffer();
    CellRenderer(
      output: CaptureSink(sink),
      defaultAltScreen: false,
      defaultHideCursor: false,
      terminalColumns: () => 3,
      terminalLines: () => 5,
    ).render(View(content: 'a$_wide'));
    expect('$sink', isNot(contains(_wide)));
  });

  test('Canvas keeps rows as wide as the canvas', () {
    final canvas = Canvas(8, 1)
      ..paint(0, 0, '........')
      ..paint(1, 0, '${_wide}b');
    expect(canvas.render(), '.${_wide}b...');
    expect(getWidth(canvas.render()), 8);
  });

  test('Canvas blanks a cluster that is covered or cut in part', () {
    String over(int x, String text) => (Canvas(5, 1)
          ..paint(1, 0, _wide)
          ..paint(x, 0, text))
        .render();
    expect(over(1, 'x'), ' x   ');
    expect(over(2, 'x'), '  x  ');
    expect(over(3, 'x'), '   x ');
    expect(over(0, 'x'), 'x$_wide ');
    expect(over(0, _wide), '$_wide  ');
    for (final (x, row) in [(-1, '     '), (2, '  $_wide'), (3, '     ')]) {
      expect((Canvas(5, 1)..paint(x, 0, _wide)).render(), row);
    }
    expect((Canvas(5, 1)..paint(-2, 0, '${_wide}ab')).render(), ' ab  ');
  });

  test('Canvas rows are exact whatever is painted where', () {
    final random = Random(17);
    const parts = ['a', 'bc', '界', '🙂', 'कि', _wide, ' ', '\u200b', 'é', '\n'];
    for (var i = 0; i < 3000; i++) {
      final canvas = Canvas(1 + random.nextInt(9), 1 + random.nextInt(3));
      for (var layer = random.nextInt(4); layer >= 0; layer--) {
        final text = [
          for (var n = random.nextInt(7); n >= 0; n--)
            parts[random.nextInt(parts.length)],
        ].join();
        canvas.paint(random.nextInt(13) - 4, random.nextInt(3) - 1, text);
      }
      final rows = canvas.render().split('\n');
      expect(rows, hasLength(canvas.height));
      for (final row in rows) {
        expect(getWidth(row), canvas.width, reason: 'case $i: "$row"');
      }
    }
  });

  test('Canvas gives a mark no cell of its own', () {
    String paint(String text) => (Canvas(6, 1)..paint(0, 0, text)).render();
    // Alone, each of these marks measures one cell or two.
    for (final (letter, mark) in [
      ('ก', '\u0e31'),
      ('क', '\u094d'),
      ('か', '\u3099'),
    ]) {
      final blanks = ' ' * (5 - getWidth(letter));
      expect(paint('$letter\u200b${mark}b'), '$letter${mark}b$blanks');
      expect(stripAnsi(paint('$letter\x1b[31m${mark}b')),
          '$letter${mark}b$blanks');
      for (var x = 0; x < 6; x++) {
        final canvas = Canvas(6, 1)
          ..paint(0, 0, letter)
          ..paint(x, 0, '${mark}b');
        expect(getWidth(canvas.render()), 6, reason: '$letter $x');
      }
    }
    // The letter after a virama keeps its cells.
    expect(stripAnsi(paint('न\x1b[31m\u094dदीb')), '${_wide}b  ');
  });

  test('tables, charts and inputs line up', () {
    final table = TableModel(
      columns: const [
        TableColumn(title: 'A', width: 6),
        TableColumn(title: 'B', width: 3),
      ],
      rows: const [
        ['abc', 'x'],
        [_wide, 'x'],
        ['हिन्दी', 'x'],
      ],
    ).view().content.split('\n').where((line) => line.contains('x'));
    expect(
        table.map((line) => getWidth(stripAnsi(line).split('x').first)).toSet(),
        hasLength(1));

    final bars = BarChartModel(
      bars: const [ChartBar(_wide, 1), ChartBar('abc', 1)],
      width: 20,
      height: 4,
    ).view().content.split('\n');
    expect(bars.map((line) => getWidth(line)).toSet(), hasLength(1));

    final length = _text.characters.length;
    for (var i = 0; i <= length; i++) {
      final column = getWidth(_text.characters.take(i).string);
      expect(
          TextInputModel(value: _text, cursorPos: i).view().cursor?.x, column);
      expect(
        TextAreaModel(value: _text, width: 40, maxHeight: 2, cursorCol: i)
            .view()
            .cursor
            ?.x,
        column,
      );
    }
  });

  test('ViewportModel cuts and wraps between them', () {
    for (var width = 3; width < 20; width++) {
      for (final softWrap in [true, false]) {
        final view = ViewportModel(
          content: _text,
          width: width,
          height: 9,
          softWrap: softWrap,
        ).view().content;
        for (final line in view.split('\n')) {
          expect(getWidth(line), lessThanOrEqualTo(width));
          expect(_isWhole(line), isTrue, reason: line);
        }
      }
    }
  });

  test('ViewportModel keeps columns when the left edge cuts one', () {
    String at(int offset, {int highlight = 1, int width = 6}) => ViewportModel(
          content: 'a${_wide}bc\n${'x' * 20}',
          width: width,
          height: 1,
          softWrap: false,
          highlightStyle: Style(transform: (text) => '<$text>'),
          highlights: [
            ViewportHighlight(line: 0, start: highlight, end: highlight + 1),
          ],
        ).scrollRight(offset).view().content;
    expect(at(1), '<$_wide>bc');
    expect(at(2), '<  >bc');
    expect(at(3), '< >bc');
    expect(at(4), 'bc');
    expect(at(2, width: 1), '< >');
    // A highlight of another character leaves the blanks alone.
    expect(at(2, highlight: 0), '  bc');
    expect(at(2, highlight: 2), '  <b>c');
  });

  test('ChartGrid blanks all cells of one that it covers in part', () {
    for (var x = 0; x < 3; x++) {
      final grid = ChartGrid(5, 1)
        ..text(0, 0, '${_wide}ab', const Style(), 5)
        ..put(x, 0, '|', const Style());
      expect(grid.render(), '${'   '.replaceRange(x, x + 1, '|')}ab');
    }
  });

  test('U+FEFF takes no cell in a CellRenderer frame or a Canvas', () {
    final sink = StringBuffer();
    CellRenderer(
      output: CaptureSink(sink),
      defaultAltScreen: true,
      defaultHideCursor: false,
    )
      ..render(View(content: 'xyz'))
      ..render(View(content: '\ufeffa\u200bb'));
    expect(_screen('$sink', 4, 1).single, ['a', 'b', ' ', ' ']);
    expect((Canvas(4, 1)..paint(0, 0, 'a\u200bb\ufeff')).render(), 'ab  ');
  });

  test('colour codes before a mark do not change the width', () {
    for (final (letter, mark) in [
      ('क', 'ि'),
      ('क्', 'ष'),
      ('ก', 'ำ'),
      ('น', '\u0e49\u0e33'), // tone mark and SARA AM
      ('क', '\u0902\u093f'),
      ('カ', 'ﾞ'),
    ]) {
      final text = '$letter\x1b[31m$mark';
      expect(tokenizeAnsi(text).fold<int>(0, (w, token) => w + token.width),
          getWidth(text));
    }
    // A virama alone takes a cell, so the parts here are wider than the whole.
    expect(getWidth(truncateLeft('aक\x1b[31m\u094db', 1)), 1);
  });
}
