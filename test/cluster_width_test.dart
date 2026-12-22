// Clusters of more than two cells, such as the Hindi न्दी (three).
import 'package:characters/characters.dart';
import 'package:dart_tui/dart_tui.dart';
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
}
