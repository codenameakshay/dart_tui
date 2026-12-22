import 'dart:math';

import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/testing.dart';
import 'package:test/test.dart';

import '../example/gmail/app/model.dart';
import '../example/gmail/gmail/models.dart';
import '../example/gmail/gmail/source.dart';
import '../example/layout.dart';

List<int> sizesOf(int total, List<LayoutSize> sizes, {int gap = 0}) =>
    [for (final s in splitCells(total, sizes, gap: gap)) s.size];

/// Fails unless [frame] is exactly [width] x [height] cells.
void expectExact(String frame, int width, int height, {String? reason}) {
  final lines = frame.split('\n');
  expect(lines, hasLength(height), reason: reason);
  for (final line in lines) {
    expect(getWidth(line), width, reason: '$reason: ${line.codeUnits}');
  }
}

/// A child that fills its area with [char].
Layout pane(String char,
        {LayoutSize size = const LayoutSize.fill(), Object? id}) =>
    Layout(
      (w, h) => List.filled(h, char * w).join('\n'),
      size: size,
      id: id ?? char,
    );

void main() {
  group('splitCells', () {
    test('fixed first, then percent, then fill shares the rest', () {
      expect(
        sizesOf(100, const [
          LayoutSize.fixed(10),
          LayoutSize.percent(40),
          LayoutSize.fill(),
          LayoutSize.fill(weight: 2),
        ]),
        [10, 40, 17, 33],
      );
    });

    test('percent is of the space left after the gaps', () {
      expect(
        splitCells(101, const [LayoutSize.percent(50), LayoutSize.percent(50)],
            gap: 1),
        [(start: 0, size: 50), (start: 51, size: 50)],
      );
    });

    test('rounding: the largest fraction gets the cell, ties go first', () {
      expect(
          sizesOf(81, const [LayoutSize.percent(50), LayoutSize.percent(50)]),
          [41, 40]);
      expect(
          sizesOf(100, const [
            LayoutSize.percent(33.3),
            LayoutSize.percent(33.3),
            LayoutSize.percent(33.4),
          ]),
          [33, 33, 34]);
      expect(
          sizesOf(11, const [
            LayoutSize.fill(),
            LayoutSize.fill(),
            LayoutSize.fill(),
          ]),
          [4, 4, 3]);
      // Unequal weights/percents with equal fractional remainders still tie
      // in favor of the earlier child (no float drift).
      expect(
          sizesOf(20, const [
            LayoutSize.fill(weight: 1),
            LayoutSize.fill(weight: 4),
            LayoutSize.fill(weight: 1),
          ]),
          [4, 13, 3]);
      expect(
          sizesOf(2, const [
            LayoutSize.fill(weight: 4),
            LayoutSize.fill(weight: 1),
            LayoutSize.fill(weight: 1),
          ]),
          [2, 0, 0]);
      expect(
          sizesOf(2, const [
            LayoutSize.fill(weight: 1),
            LayoutSize.fill(weight: 7),
            LayoutSize.fill(weight: 2),
          ]),
          [0, 2, 0]);
      expect(
          sizesOf(14, const [
            LayoutSize.percent(10),
            LayoutSize.percent(60),
            LayoutSize.percent(30),
          ]),
          [2, 8, 4]);
      expect(
          sizesOf(2, const [
            LayoutSize.percent(10),
            LayoutSize.percent(70),
            LayoutSize.percent(20),
          ]),
          [0, 2, 0]);
    });

    test('min and max bound percent and fill, the others take the difference',
        () {
      const sidebar = LayoutSize.percent(42, min: 36, max: 60);
      expect(sizesOf(50, const [sidebar, LayoutSize.fill()]), [36, 14]);
      expect(sizesOf(100, const [sidebar, LayoutSize.fill()]), [42, 58]);
      expect(sizesOf(200, const [sidebar, LayoutSize.fill()]), [60, 140]);
      // One child is held at its max and another at its min.
      expect(
          sizesOf(100, const [
            LayoutSize.fill(max: 10),
            LayoutSize.fill(min: 60),
            LayoutSize.fill(),
          ]),
          [10, 60, 30]);
    });

    test('space nobody can take stays empty at the end', () {
      expect(
        splitCells(50, const [LayoutSize.fixed(10), LayoutSize.fill(max: 5)],
            gap: 2),
        [(start: 0, size: 10), (start: 12, size: 5)],
      );
    });

    test('too small: fill, percent, gaps, then the last children', () {
      const sizes = [
        LayoutSize.fixed(10),
        LayoutSize.percent(50, min: 5),
        LayoutSize.fill(min: 5),
      ];
      expect(sizesOf(42, sizes, gap: 1), [10, 20, 10]);
      expect(sizesOf(32, sizes, gap: 1), [10, 15, 5]);
      expect(sizesOf(27, sizes, gap: 1), [10, 10, 5]);
      expect(sizesOf(22, sizes, gap: 1), [10, 5, 5]);
      expect(splitCells(21, sizes, gap: 1), [
        (start: 0, size: 10),
        (start: 11, size: 5),
        (start: 16, size: 5),
      ]);
      expect(sizesOf(17, sizes, gap: 1), [10, 5, 2]);
      expect(sizesOf(12, sizes, gap: 1), [10, 2, 0]);
      expect(sizesOf(3, sizes, gap: 1), [3, 0, 0]);
      expect(sizesOf(0, sizes, gap: 1), [0, 0, 0]);
    });

    test('percentages over 100 shrink in proportion', () {
      expect(
          sizesOf(90, const [LayoutSize.percent(100), LayoutSize.percent(50)]),
          [60, 30]);
    });

    test('odd values do not throw', () {
      expect(splitCells(10, const []), isEmpty);
      expect(sizesOf(-5, const [LayoutSize.fill()]), [0]);
      expect(
          sizesOf(10, const [LayoutSize.fixed(-3), LayoutSize.fill()], gap: -4),
          [0, 10]);
      expect(
          sizesOf(10, const [
            LayoutSize.fill(weight: 0, min: 2),
            LayoutSize.fill(weight: -1),
            LayoutSize.percent(-20),
          ]),
          [2, 0, 0]);
      // min wins over max.
      expect(sizesOf(10, const [LayoutSize.fill(min: 6, max: 2)]), [6]);
    });

    test('huge and non-finite inputs do not throw or overflow', () {
      expect(
          sizesOf(
              100, const [LayoutSize.percent(double.nan), LayoutSize.fill()]),
          [0, 100]);
      expect(
          sizesOf(100, const [
            LayoutSize.percent(double.negativeInfinity),
            LayoutSize.fill(),
          ]),
          [0, 100]);
      expect(
          sizesOf(100, const [
            LayoutSize.percent(double.infinity),
            LayoutSize.fill(),
          ]),
          [100, 0]);
      expect(
          sizesOf(100, const [
            LayoutSize.percent(double.infinity),
            LayoutSize.percent(double.infinity),
          ]),
          [50, 50]);
      expect(
          sizesOf(100,
              const [LayoutSize.percent(1e308), LayoutSize.percent(1e308)]),
          [50, 50]);
      expect(sizesOf(3000000000, const [LayoutSize.fill()]), [3000000000]);
      expect(sizesOf(3000000000, const [LayoutSize.fill(min: 2200000000)]),
          [3000000000]);
      expect(
          sizesOf(3000000000, const [LayoutSize.percent(50, min: 2200000000)]),
          [2200000000]);
      expect(
          sizesOf(100, const [
            LayoutSize.fill(weight: 100000000000000000),
            LayoutSize.fill(weight: 100000000000000000),
          ]),
          [50, 50]);
      expect(
          sizesOf(100, List.filled(4, const LayoutSize.fill(weight: 1 << 62))),
          [25, 25, 25, 25]);
      expect(
          splitCells(
              100,
              const [
                LayoutSize.fill(),
                LayoutSize.fill(),
                LayoutSize.fill(),
              ],
              gap: 1 << 62),
          [
            (start: 0, size: 0),
            (start: 100, size: 0),
            (start: 100, size: 0),
          ]);
      expect(
          sizesOf(
              100,
              const [
                LayoutSize.fixed(1 << 62),
                LayoutSize.fixed(1 << 62),
                LayoutSize.fixed(1 << 62),
                LayoutSize.fill(),
              ],
              gap: 1),
          [100, 0, 0, 0]);
      expect(
          sizesOf(
              0x7fffffffffffffff, const [LayoutSize.fill(), LayoutSize.fill()]),
          [4611686018427387904, 4611686018427387903]);
      expect(
          sizesOf(0x7fffffffffffffff,
              const [LayoutSize.percent(50), LayoutSize.percent(50)]),
          [4611686018427387904, 4611686018427387903]);
    });

    test('always adds up, over random sizes and constraints', () {
      final random = Random(1);
      int? maybe(int limit) => random.nextBool() ? null : random.nextInt(limit);
      for (var round = 0; round < 20000; round++) {
        final specs = [
          for (var i = random.nextInt(7); i >= 0; i--)
            (
              kind: random.nextInt(3),
              amount: random.nextInt(60),
              min: maybe(25) ?? 0,
              max: maybe(60),
            ),
        ];
        final sizes = [
          for (final s in specs)
            switch (s.kind) {
              0 => LayoutSize.fixed(s.amount),
              1 => LayoutSize.percent(s.amount * 1.7, min: s.min, max: s.max),
              _ => LayoutSize.fill(weight: s.amount, min: s.min, max: s.max),
            },
        ];
        final total = random.nextInt(240);
        final gap = random.nextInt(4);
        final spans = splitCells(total, sizes, gap: gap);
        final reason = 'round $round: $total gap $gap $specs -> $spans';

        int low(int i) => specs[i].kind == 0 ? specs[i].amount : specs[i].min;
        final lows = [for (var i = 0; i < specs.length; i++) low(i)];
        final fits = lows.fold<int>(0, (a, b) => a + b) <= total;

        expect(spans, hasLength(sizes.length), reason: reason);
        var end = 0;
        for (final (i, span) in spans.indexed) {
          expect(span.size, greaterThanOrEqualTo(0), reason: reason);
          expect(span.start - end, inInclusiveRange(0, i == 0 ? 0 : gap),
              reason: reason);
          end = span.start + span.size;
          if (fits) {
            final s = specs[i];
            final high = s.kind == 0 ? s.amount : max(s.max ?? 1000, s.min);
            expect(span.size, inInclusiveRange(lows[i], high), reason: reason);
          } else {
            // Children are served in order: a short one leaves nothing.
            if (span.size < lows[i]) expect(end, total, reason: reason);
          }
        }
        expect(end, lessThanOrEqualTo(total), reason: reason);

        final canGrow = [
          for (final (i, s) in specs.indexed)
            if (s.kind == 2 &&
                s.amount > 0 &&
                (s.max == null || spans[i].size < max(s.max!, s.min)))
              i,
        ];
        if (!fits || canGrow.isNotEmpty) {
          expect(end, total, reason: reason);
        }
        // Fill children away from their bounds share by weight.
        final free = canGrow.where((i) => spans[i].size > lows[i]).toList();
        for (final a in free) {
          for (final b in free) {
            final perA = (spans[a].size - 1) / specs[a].amount;
            final perB = (spans[b].size + 1) / specs[b].amount;
            expect(perA, lessThanOrEqualTo(perB + 1e-9), reason: reason);
          }
        }
      }
    });
  });

  group('Layout', () {
    final screen = Layout.column(id: 'all', [
      pane('h', size: const LayoutSize.fixed(1)),
      Layout.row(id: 'body', gap: 1, [
        pane('a', size: const LayoutSize.percent(25)),
        Layout.column([pane('b'), pane('c', size: const LayoutSize.fixed(1))]),
      ]),
    ]);

    test('renders nested rows and columns', () {
      expect(
        screen.render(13, 4),
        'hhhhhhhhhhhhh\n'
        'aaa bbbbbbbbb\n'
        'aaa bbbbbbbbb\n'
        'aaa ccccccccc',
      );
    });

    test('rects match what is drawn, at every size', () {
      expect(screen.rects(13, 4), const {
        'all': CellRect(0, 0, 13, 4),
        'h': CellRect(0, 0, 13, 1),
        'body': CellRect(0, 1, 13, 3),
        'a': CellRect(0, 1, 3, 3),
        'b': CellRect(4, 1, 9, 2),
        'c': CellRect(4, 3, 9, 1),
      });
      for (var w = 0; w < 30; w++) {
        for (var h = 0; h < 9; h++) {
          final frame = screen.render(w, h);
          if (w == 0 || h == 0) {
            expect(frame, '');
          } else {
            expectExact(frame, w, h, reason: '$w x $h');
          }
          final lines = frame.split('\n');
          final rects = screen.rects(w, h);
          for (final id in const ['h', 'a', 'b', 'c']) {
            for (var y = 0; y < h; y++) {
              for (var x = 0; x < w; x++) {
                expect(lines[y][x] == id, rects[id]!.contains(x, y),
                    reason: '$id at $x,$y in $w x $h');
              }
            }
          }
        }
      }
    });

    test('a child gets its exact size, and is not built without cells', () {
      final built = <(int, int)>[];
      final layout = Layout.row([
        pane('x', size: const LayoutSize.fixed(5)),
        Layout(id: 'late', (w, h) {
          built.add((w, h));
          return '';
        }),
      ]);
      layout.render(5, 3);
      expect(built, isEmpty);
      expect(layout.rects(5, 3)['late'], const CellRect(5, 0, 0, 3));
      expect(layout.rects(5, 3)['late']!.isEmpty, isTrue);
      layout.render(12, 3);
      expect(built, [(7, 3)]);
    });

    test('rects builds nothing, and rejects a repeated id', () {
      final layout = Layout.row([
        Layout(id: 1, (_, __) => fail('built')),
        Layout((_, __) => fail('built')),
      ]);
      expect(layout.rects(9, 2), const {1: CellRect(0, 0, 5, 2)});
      expect(() => Layout.row([pane('a'), pane('a')]).rects(9, 2),
          throwsArgumentError);
    });

    test('no children gives a blank area; no size gives nothing', () {
      expect(const Layout.row([]).render(3, 2), '   \n   ');
      expect(const Layout.column([]).render(3, 2), '   \n   ');
      expect(screen.render(0, 5), '');
      expect(screen.render(5, -1), '');
    });
  });

  group('child output', () {
    String fit(String content, int w, int h) =>
        Layout((_, __) => content).render(w, h);

    test('is padded and clipped', () {
      expect(fit('ab', 4, 2), 'ab  \n    ');
      expect(fit('abcdef\nx\ny', 3, 2), 'abc\nx  ');
    });

    test('half a wide character becomes a space', () {
      expect(fit('a漢字', 4, 1), 'a漢 ');
      expect(fit('👩‍💻b', 1, 1), ' ');
      expect(fit('👩‍💻b', 3, 1), '👩‍💻b');
      // Text after the clipped character does not move into its place.
      expect(fit('漢a', 1, 1), ' ');
    });

    test('styles end at the edge and go on in the next line', () {
      expect(fit('\x1b[31mabcdef\ngh\x1b[0m', 3, 2),
          '\x1b[31mabc\x1b[0m\n\x1b[31mgh\x1b[0m ');
      // The reset is past the edge, so line 2 is plain.
      expect(fit('\x1b[31mabcdef\x1b[0m\ngh', 3, 2), '\x1b[31mabc\x1b[0m\ngh ');
      final row = Layout.row([
        Layout((_, __) => '\x1b[1;44mopen'),
        Layout((_, __) => 'plain'),
      ]);
      expect(row.render(12, 1), '\x1b[1;44mopen\x1b[0m  plain ');
    });

    test('a hyperlink is closed at the edge', () {
      expect(fit('\x1b]8;;https://a.b\x1b\\link', 2, 1),
          '\x1b]8;;https://a.b\x1b\\li\x1b]8;;\x1b\\');
    });

    test('tabs, CRLF, control characters and broken escapes stay inside', () {
      expect(fit('a\tb', 8, 1), 'a    b  ');
      expect(fit('a\tb', 3, 1), 'a  ');
      expect(fit('ab\r\ncd\r\n', 3, 2), 'ab \ncd ');
      expect(fit('a\bb\x07\x9bc', 4, 1), 'abc ');
      // A sequence cut off at the end must not swallow the next child.
      final row = Layout.row([
        Layout((_, __) => 'ab\x1b[3'),
        Layout((_, __) => 'mm'),
      ]);
      expect(row.render(8, 1), 'ab[3mm  ');
      // A truncated SS3 (\x1bO) must not swallow padding or the next child.
      final ss3 = fit('a\x1bO', 3, 1);
      expectExact(ss3, 3, 1);
      expect(ss3, 'aO ');
      final ss3Row = Layout.row([
        Layout((_, __) => 'a\x1bO', size: const LayoutSize.fixed(1)),
        Layout((_, __) => 'xy'),
      ]).render(3, 1);
      expectExact(ss3Row, 3, 1);
      expect(ss3Row, 'axy');
      // A tab clipped at the edge behaves like 4 spaces: no styles past it.
      expect(fit('\x1b[31ma\t\x1b[32m', 3, 1), '\x1b[31ma  \x1b[0m');
      expect(
        fit('\x1b[31mabc\t\x1b[32m\nx', 3, 2),
        '\x1b[31mabc\x1b[0m\n\x1b[31m\x1b[32mx\x1b[0m  ',
      );
    });

    test('SGR with colons and ASCII fast path match slow path', () {
      const samples = [
        '\x1b[4:3mhello\nworld',
        '\x1b[38:2::255:0:0mabcdef\x1b[0m\nghi',
        '\x1b[38:2::0:0:0mopen\nnext',
        '\x1b[1;44mexact\x1b[0m',
        '\x1b[31mab\x1b[32m',
        '\x1b[mplain',
      ];
      for (final s in samples) {
        final slow = [for (final l in s.split('\n')) '\r$l'].join('\n');
        for (final w in const [1, 3, 5, 8]) {
          final fastOut = fit(s, w, 2);
          final slowOut = fit(slow, w, 2);
          expect(fastOut, slowOut, reason: 'w=$w sample=${s.codeUnits}');
          expectExact(fastOut, w, 2);
        }
      }
    });

    test('an emoji joiner at the edge does not merge the neighbours', () {
      final row = Layout.row([
        Layout((_, __) => '👩\u200d'),
        Layout((_, __) => '💻'),
      ]);
      expect(row.render(4, 1), '👩💻');
    });

    test('is exact for random text, styles and sizes', () {
      const parts = [
        'a', 'word ', '漢', '한', '👩‍💻', '🇮🇳', '❤️', 'e\u0301', '\u0301', //
        '\u200d', '🏽', '\t', '\r\n', '\n', '\x07', '\x1b', '\x1b[',
        '\x1b[31m', '\x1b[1m', '\x1b[48;2;0;0;1m', '\x1b[0m', '\x1b[m',
        '\x1b]8;;https://a.b\x07', '\x1b]8;;\x1b\\', '\x1b[2',
      ];
      final random = Random(2);
      for (var round = 0; round < 5000; round++) {
        String text() => [
              for (var i = random.nextInt(25); i > 0; i--)
                parts[random.nextInt(parts.length)],
            ].join();
        final contents = [text(), text(), text()];
        final layout = Layout.row(gap: random.nextInt(3), [
          Layout((_, __) => contents[0]),
          Layout.column([
            Layout((_, __) => contents[1]),
            Layout((_, __) => contents[2]),
          ]),
        ]);
        final w = 1 + random.nextInt(20);
        final h = 1 + random.nextInt(5);
        final frame = layout.render(w, h);
        expectExact(frame, w, h, reason: 'round $round $w x $h $contents');
      }
    });
  });

  group('example/layout.dart', () {
    test('matches the golden, and focus follows a click', () async {
      final t = TuiTester(LayoutDemo(), width: 72, height: 16);
      addTearDown(t.dispose);
      await t.waitFor((s) => s.contains('focus: main'));
      expectScreen(t.screen, 'test/goldens/layout_demo.txt');

      await t.send(
          MouseClickMsg(const Mouse(x: 2, y: 3, button: MouseButton.left)));
      expect(t.screen, contains('focus: sidebar'));
    });

    test('fits every size, down to nothing', () async {
      final t = TuiTester(LayoutDemo(), width: 40, height: 10);
      addTearDown(t.dispose);
      for (final (w, h) in const [(120, 40), (30, 8), (7, 3), (1, 1)]) {
        await t.resize(w, h);
        expectExact(t.styledScreen, w, h, reason: '$w x $h');
      }
      await t.resize(0, 0);
      expect(t.screen, '');
    });
  });

  group('example/gmail', () {
    test('fits every size, and shows the list and the message', () async {
      final t = TuiTester(AppModel(source: _FakeMail()), width: 100);
      addTearDown(t.dispose);
      await t.waitFor((s) => s.contains('Body of message 0'));
      expect(t.screen, contains('Subject 1'));
      for (final (w, h) in const [(100, 24), (160, 50), (48, 12), (9, 4)]) {
        await t.resize(w, h);
        expectExact(t.styledScreen, w, h, reason: '$w x $h');
      }
      await t.resize(1, 1);
      expectExact(t.styledScreen, 1, 1);
    });

    test('a click selects a row, and a click on the message focuses it',
        () async {
      final t = TuiTester(AppModel(source: _FakeMail()), width: 100);
      addTearDown(t.dispose);
      await t.waitFor((s) => s.contains('Body of message 0'));
      await t.send(
          MouseClickMsg(const Mouse(x: 5, y: 5, button: MouseButton.left)));
      await t.waitFor((s) => s.contains('Body of message 2'));
      await t.send(
          MouseClickMsg(const Mouse(x: 60, y: 5, button: MouseButton.left)));
      expect((t.model! as AppModel).focus, FocusPane.viewport);
    });

    test('resize clamps scroll offset so the message stays visible', () async {
      final t = TuiTester(AppModel(source: _LongMail()), width: 60, height: 18);
      addTearDown(t.dispose);
      await t.waitFor((s) => s.contains('Line 0'));
      await t.send(KeyPressMsg(const TeaKey(code: KeyCode.tab)));
      await t.send(KeyPressMsg(const TeaKey(code: KeyCode.rune, text: 'G')));
      expect((t.model! as AppModel).viewport.yOffset, greaterThan(0));
      await t.resize(120, 60);
      expect((t.model! as AppModel).viewport.yOffset, 0);
      expect(t.screen, contains('Line 0'));
      expect(t.screen, contains('Line 29'));
    });

    test('clicks on list border or offscreen 0x0 header are ignored', () async {
      final t = TuiTester(AppModel(source: _FakeMail()), width: 100, height: 6);
      addTearDown(t.dispose);
      await t.waitFor((s) => s.contains('Subject 0'));
      // At height 6, list is y=2..4: top border y=2, 1 row y=3, bottom border y=4.
      await t.send(
          MouseClickMsg(const Mouse(x: 5, y: 4, button: MouseButton.left)));
      expect((t.model! as AppModel).cursor, 0);
      // At 0x0, clicking where a tab used to be must not switch tabs.
      await t.resize(0, 0);
      expect(t.screen, '');
      await t.send(
          MouseClickMsg(const Mouse(x: 35, y: 0, button: MouseButton.left)));
      expect((t.model! as AppModel).query, 'in:inbox');
    });
  });
}

final class _LongMail extends _FakeMail {
  @override
  Future<Message> read(String id) async => Message(
        id: id,
        threadId: id,
        from: const EmailAddress(name: 'Sender', email: 's@example.com'),
        to: const [EmailAddress(email: 'me@example.com')],
        cc: const [],
        subject: 'Subject $id',
        date: 'Tue, 21 Apr 2020 14:48:58 +0000',
        bodyText: [
          for (var i = 0; i < 30; i++)
            'Line $i of a message that wraps on narrow windows',
        ].join('\n'),
      );
}

final class _FakeMail implements GmailSource {
  @override
  Future<List<MessageSummary>> search(String query, {int max = 50}) async => [
        for (var i = 0; i < 5; i++)
          MessageSummary(
            id: '$i',
            from: 'Sender $i <s$i@example.com>',
            subject: 'Subject $i',
            date: 'Tue, 21 Apr 2020 14:48:58 +0000',
          ),
      ];

  @override
  Future<Message> read(String id) async => Message(
        id: id,
        threadId: id,
        from: const EmailAddress(name: 'Sender', email: 's@example.com'),
        to: const [EmailAddress(email: 'me@example.com')],
        cc: const [],
        subject: 'Subject $id',
        date: 'Tue, 21 Apr 2020 14:48:58 +0000',
        bodyText: 'Body of message $id',
      );
}
