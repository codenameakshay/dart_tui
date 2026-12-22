// The parts of a full-screen app together: styled text in a viewport with a
// scrollbar, and modals and toasts over split panes with clickable zones.
// Each part has its own tests. These find faults that only show when one
// part's output goes through another.
import 'dart:math';

import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/src/ansi_state.dart';
import 'package:test/test.dart';

/// A character and what a terminal has switched on for it.
typedef _Cell = (String text, String style);

/// The rows of [text] as a terminal shows them.
List<List<_Cell>> _draw(String text) {
  final rows = [<_Cell>[]];
  final on = <int, String>{}; // By the first code that sets it.
  var link = '';
  for (final AnsiToken(:value, :isControl) in tokenizeAnsi(text)) {
    if (value == '\n') {
      rows.add([]);
    } else if (!isControl) {
      final style = [for (final code in on.keys.toList()..sort()) on[code]];
      rows.last.add((value, '${style.join(' ')}|$link'));
    } else if (_sgr.firstMatch(value) case final match?) {
      final codes = match[1]!.isEmpty ? ['0'] : match[1]!.split(';');
      for (var i = 0; i < codes.length; i++) {
        final code = int.parse(codes[i]);
        switch (code) {
          case 0:
            on.clear();
          case 22:
            on
              ..remove(1)
              ..remove(2);
          case >= 23 && <= 29:
            on.remove(code - 20);
          case 39 || 49:
            on.remove(code - 1);
          case 38 || 48:
            final end = i + (codes[i + 1] == '2' ? 5 : 3);
            on[code] = codes.sublist(i, end).join(';');
            i = end - 1;
          case >= 30 && <= 37 || >= 90 && <= 97:
            on[38] = '$code';
          case >= 40 && <= 47 || >= 100 && <= 107:
            on[48] = '$code';
          default:
            on[code] = '$code';
        }
      }
    } else if (_link.firstMatch(value) case final match?) {
      link = match[1]!;
    }
  }
  return rows;
}

final _sgr = RegExp(r'^\x1b\[([0-9;]*)m$');
final _link = RegExp(r'^\x1b\]8;[^;]*;(.*?)(?:\x07|\x1b\\)$');

/// Whether [row] leaves a style or link on for what is next to it.
bool _leaks(String row) {
  final state = AnsiStateTracker();
  for (final token in tokenizeAnsi(row)) {
    if (token.isControl) state.accept(token.value);
  }
  return state.closeSequence.isNotEmpty;
}

const _words = [
  'one', 'a', 'Layout', '日本語', '👍🏽', 'xxxxxxxxxxxxxx', //
  'é', '✓', 'of', 'the-end', '  ', '⚠️',
];

/// Random lines, and the same lines with styles, links and zones.
({String plain, String styled}) _randomText(int seed) {
  final random = Random(seed);
  final plain = StringBuffer(), styled = StringBuffer();
  for (var i = 0; i < 40; i++) {
    final word = _words[random.nextInt(_words.length)];
    final end = i % 9 == 8 ? '\n' : ' ';
    plain.write('$word$end');
    styled
      ..write(switch (random.nextInt(7)) {
        0 => '\x1b[31m$word\x1b[39m',
        1 => '\x1b[1;44m$word\x1b[0m',
        2 => '\x1b[4m$word\x1b[24m',
        3 => '\x1b]8;;https://example.com\x1b\\$word\x1b]8;;\x1b\\',
        4 => '\x1b[38;2;9;99;200m$word', // Stays on until something ends it.
        5 => markZone('$i', word),
        _ => word,
      })
      ..write(end);
  }
  return (plain: '$plain', styled: '$styled');
}

/// The characters of [cells] that show, with their styles.
List<_Cell> _visible(Iterable<_Cell> cells) => [
      for (final cell in cells)
        if (cell.$1.trim().isNotEmpty) cell
    ];

void main() {
  setUp(() {
    final profile = Style.defaultProfile;
    Style.defaultProfile = ColorProfile.trueColor;
    addTearDown(() => Style.defaultProfile = profile);
  });

  test('styled text wraps like plain text and keeps its styles', () {
    for (var seed = 0; seed < 60; seed++) {
      final (:plain, :styled) = _randomText(seed);
      final wanted = _visible(_draw(styled).expand((row) => row));
      final wordWrap = seed.isEven;
      var text = ViewportModel(content: styled, wordWrap: wordWrap);
      var same = ViewportModel(content: plain, wordWrap: wordWrap);
      for (final width in [30, 5, 17]) {
        final reason = 'seed $seed, width $width, wordWrap $wordWrap';
        text = text.resize(width, 200);
        same = same.resize(width, 200);
        final rows = text.view().content.split('\n');
        expect(rows.map(stripAnsi).join('\n'), same.view().content,
            reason: reason);
        expect(rows.where(_leaks), isEmpty, reason: reason);
        // Each row alone, because that is how Layout and Canvas place it.
        expect(_visible(rows.expand((row) => _draw(row).single)), wanted,
            reason: reason);

        final scrolled = text.resize(width, 3).scrollTo(2);
        final bar = ScrollbarModel().follow(scrolled);
        expect((bar.total, bar.visible, bar.offset), (same.totalLines, 3, 2),
            reason: reason);
      }
    }
  });

  test('a search marks the same letters in styled and in plain text', () {
    String marks(String content) => ViewportModel(
          content: content,
          width: 12,
          height: 200,
          wordWrap: true,
          highlightStyle: const Style(isReverse: true),
        )
            .withSearch('Layout')
            .view()
            .content
            .split('\n')
            .map((row) => [
                  for (final (_, style) in _draw(row).single)
                    style.split(RegExp('[ |]')).contains('7') ? '^' : '.',
                ].join())
            .join('\n');
    var marked = 0;
    for (var seed = 0; seed < 30; seed++) {
      final (:plain, :styled) = _randomText(seed);
      expect(marks(styled), marks(plain), reason: 'seed $seed');
      marked += '^'.allMatches(marks(plain)).length;
    }
    expect(marked, greaterThan(0));
  });

  for (final profile in [ColorProfile.trueColor, ColorProfile.ansi]) {
    test('a modal and toasts over split panes ($profile)', () {
      Style.defaultProfile = profile;
      final text =
          ViewportModel(content: _randomText(3).styled, wordWrap: true);
      final screen = Layout.column([
        SplitPaneModel(ratio: 0.4).layout(
          Layout((w, h) => [
                for (var i = 0; i < h; i++)
                  markZone(
                      'row:$i',
                      const Style(foregroundRgb: RgbColor(1, 200, 9))
                          .withWidth(w)
                          .render('item $i 日本')),
              ].join('\n')),
          Layout.row([
            Layout((w, h) => Style(
                  border: Border.rounded,
                  borderForeground: const RgbColor(90, 90, 200),
                  isBold: true,
                  width: w,
                  height: h - 2,
                ).render(
                    text.resize(max(1, w - 2), max(1, h - 2)).view().content)),
            Layout(
              size: const LayoutSize.fixed(1),
              (w, h) => ScrollbarModel().follow(text.resize(20, h)).render(h),
            ),
          ]),
        ),
        Layout(
          size: const LayoutSize.fixed(1),
          (w, h) =>
              StatusBarModel(left: markZone('menu', '[Menu]'), right: '12:4')
                  .render(w),
        ),
      ]);

      var compared = 0;
      for (final (width, height) in [(80, 24), (25, 8), (1, 1)]) {
        final frame = screen.render(width, height);
        final behind = _draw(frame);
        for (final (child, dim) in [
          (DialogModel.confirm('Delete 日本語 ✓?'), false),
          (DialogModel.confirm('Delete 日本語 ✓?'), true),
          (
            CommandPaletteModel<int>(commands: [
              for (var i = 0; i < 30; i++)
                PaletteCommand('Command $i ✓', group: 'G${i % 3}', value: i),
            ]),
            false
          ),
        ]) {
          final size = WindowSizeMsg(width, height);
          final modal = ModalModel(dim: dim).open(child).$1.update(size).$1;
          final rect = modal.rect!;
          final view = modal.over(newView(frame));
          final toasts = ToastModel().update(size).$1;
          for (final shown in [
            view,
            toasts.show('Saved ✓ 日本').$1.over(view),
          ]) {
            final rows = shown.content.split('\n');
            final reason = '$width x $height, dim $dim, ${child.runtimeType}';
            expect(rows, hasLength(height), reason: reason);
            expect(rows.map(getWidth), everyElement(width), reason: reason);
            expect(rows.where(_leaks), isEmpty, reason: reason);
          }

          // Rows without the modal are the same, character by character.
          final drawn = _draw(view.content);
          for (var y = 0; y < height; y++) {
            if (y >= rect.y && y < rect.bottom) continue;
            expect(drawn[y].map((cell) => cell.$1),
                behind[y].map((cell) => cell.$1),
                reason: '$width x $height, row $y');
            compared++;
          }

          // A covered zone cannot be clicked. The dimmed view has no zones.
          final zones = MouseZones(view.content), free = MouseZones(frame);
          for (var y = 0; y < height; y++) {
            for (var x = 0; x < width; x++) {
              // Next to the box, half of a wide character can be covered.
              if (!rect.contains(x, y) &&
                  (rect.contains(x - 1, y) || rect.contains(x + 1, y))) {
                continue;
              }
              final wanted = dim || rect.contains(x, y) ? null : free.at(x, y);
              expect(zones.at(x, y), wanted,
                  reason: '$width x $height at $x,$y, dim $dim');
            }
          }
        }
      }
      expect(compared, greaterThan(20));
    });
  }
}
