// Tests for Canvas compositing: z-index, CJK, ANSI preservation.
import 'package:dart_tui/dart_tui.dart';
import 'package:test/test.dart';

String plain(String s) => stripAnsi(s);

List<String> lines(String s) => s.split('\n');

void main() {
  final profile = Style.defaultProfile;
  tearDown(() => Style.defaultProfile = profile);

  group('Canvas basics', () {
    test('canvas renders blank cells when nothing is painted', () {
      final c = Canvas(5, 3);
      final out = c.render();
      final ls = lines(out);
      expect(ls.length, 3);
      for (final l in ls) {
        expect(plain(l), equals(' ' * 5));
      }
    });

    test('painted text appears at correct position', () {
      final c = Canvas(10, 3);
      c.paint(2, 1, 'Hi');
      final ls = lines(c.render());
      expect(plain(ls[1]).substring(2, 4), equals('Hi'));
    });

    test('paint at (0,0) starts from top-left', () {
      final c = Canvas(5, 2);
      c.paint(0, 0, 'AB');
      final ls = lines(c.render());
      expect(plain(ls[0]).substring(0, 2), equals('AB'));
    });

    test('multi-line content spans rows', () {
      final c = Canvas(10, 5);
      c.paint(1, 1, 'row1\nrow2');
      final ls = lines(c.render());
      expect(plain(ls[1]).substring(1, 5), equals('row1'));
      expect(plain(ls[2]).substring(1, 5), equals('row2'));
    });

    test('out-of-bounds paint is clipped, does not throw', () {
      final c = Canvas(5, 3);
      c.paint(3, 0, 'overflow');
      expect(plain(lines(c.render())[0]), equals('   ov'));
    });

    test('negative x/y are clipped, does not throw', () {
      final c = Canvas(5, 3);
      c.paint(-2, -1, 'test\nabcd');
      final ls = lines(c.render());
      expect(plain(ls[0]), equals('cd   '));
      expect(plain(ls[1]), equals('     '));
    });

    test('y >= height and x >= width are clipped without throwing', () {
      final c = Canvas(5, 3);
      c.paint(0, 3, 'below');
      c.paint(5, 0, 'right');
      expect(plain(c.render()), equals('     \n     \n     '));
    });
  });

  group('Canvas z-index', () {
    test('higher z-index overwrites lower z-index at same cell', () {
      final c = Canvas(5, 1);
      c.paint(0, 0, 'AAAAA', zIndex: 0);
      c.paint(1, 0, 'B', zIndex: 1);
      final out = plain(c.render());
      expect(out[1], equals('B'));
      expect(out[0], equals('A'));
    });

    test('lower z-index does not overwrite higher z-index', () {
      final c = Canvas(5, 1);
      c.paint(0, 0, 'BBBBB', zIndex: 2);
      c.paint(2, 0, 'A', zIndex: 1);
      final out = plain(c.render());
      // The 'B' at position 2 should remain (higher z wins)
      expect(out[2], equals('B'));
    });

    test('same z-index: later paint wins (insertion order)', () {
      final c = Canvas(3, 1);
      c.paint(0, 0, 'AAA', zIndex: 0);
      c.paint(1, 0, 'B', zIndex: 0);
      final out = plain(c.render());
      expect(out[1], equals('B'));
    });

    test('equal z-index layers preserve insertion order across many paints',
        () {
      final c = Canvas(1, 1);
      for (var i = 0; i < 20; i++) {
        c.paint(0, 0, String.fromCharCode(65 + i), zIndex: 0);
      }
      expect(plain(c.render()), 'T');
    });
  });

  group('Canvas clear', () {
    test('clear removes all layers', () {
      final c = Canvas(5, 2);
      c.paint(0, 0, 'hello');
      c.clear();
      final out = plain(c.render());
      expect(out, equals('     \n     '));
    });
  });

  group('Canvas CJK / double-width', () {
    test('CJK character occupies 2 columns, next cell is skipped', () {
      final c = Canvas(6, 1);
      c.paint(0, 0, '你好');
      final out = c.render();
      // 你 and 好 should appear in the output
      expect(out, contains('你'));
      expect(out, contains('好'));
    });

    test('CJK after ASCII is positioned correctly', () {
      final c = Canvas(8, 1);
      c.paint(0, 0, 'AB你');
      final ls = lines(c.render());
      final stripped = plain(ls[0]);
      expect(stripped.startsWith('AB'), isTrue);
      expect(stripped, contains('你'));
    });
  });

  group('Canvas ANSI style preservation', () {
    test('styled content retains ANSI codes in output', () {
      final c = Canvas(10, 1);
      final styled = const Style(isBold: true).render('bold');
      c.paint(0, 0, styled);
      final out = c.render();
      expect(out, contains('\x1b[1m'));
      // All characters of 'bold' should appear (may be interspersed with codes)
      expect(plain(out), contains('b'));
      expect(plain(out), contains('o'));
      expect(plain(out), contains('l'));
      expect(plain(out), contains('d'));
    });

    test('different z-index layers have independent styling', () {
      final c = Canvas(10, 1);
      final red = const Style(foregroundRgb: RgbColor(255, 0, 0)).render('R');
      final blue = const Style(foregroundRgb: RgbColor(0, 0, 255)).render('B');
      c.paint(0, 0, red, zIndex: 0);
      c.paint(5, 0, blue, zIndex: 1);
      final out = c.render();
      expect(out, contains('\x1b[38;2;255;0;0m'));
      expect(out, contains('\x1b[38;2;0;0;255m'));
    });
  });

  group('Canvas keeps what a layer does not cover', () {
    const link = '\x1b]8;;https://dart.dev\x1b\\';
    const unlink = '\x1b]8;;\x1b\\';

    String row(int width, String below, [int x = 0, String above = '']) {
      final c = Canvas(width, 1)..paint(0, 0, below);
      if (above.isNotEmpty) c.paint(x, 0, above, zIndex: 1);
      final out = c.render();
      expect(getWidth(out), width, reason: 'row width of ${plain(out)}');
      return out;
    }

    test('text after a hyperlink that ends with ST', () {
      expect(row(8, 'a${link}bc${unlink}d'), 'a${link}bc${unlink}d    ');
    });

    test('a hyperlink that ends with BEL', () {
      expect(row(3, '\x1b]8;;u\x07ab\x1b]8;;\x07c'),
          '\x1b]8;;u\x07ab\x1b]8;;\x1b\\c');
    });

    test('both sides of a hyperlink with a layer in the middle', () {
      expect(row(5, '${link}abcde$unlink', 2, 'X'),
          '${link}ab${unlink}X${link}de$unlink');
    });

    test('both sides of a styled run with a layer in the middle', () {
      expect(row(5, '\x1b[1;31mabcde\x1b[0m', 2, 'X'),
          '\x1b[1;31mab\x1b[0mX\x1b[1;31mde\x1b[0m');
    });

    test('the second half of a wide character becomes a styled blank', () {
      expect(row(4, '\x1b[41m你好\x1b[0m', 0, 'X'), 'X\x1b[41m 好\x1b[0m');
    });

    test('the first half of a wide character becomes a styled blank', () {
      expect(row(4, '\x1b[41m你好\x1b[0m', 1, 'X'),
          '\x1b[41m \x1b[0mX\x1b[41m好\x1b[0m');
    });

    test('a wide character over the halves of two others', () {
      expect(row(4, '你好', 1, '界'), ' 界 ');
    });

    test('emoji made of several code points', () {
      expect(row(4, '👩‍💻ab', 2, 'X'), '👩‍💻Xb');
      expect(row(4, '👩‍💻ab', 1, 'X'), ' Xab');
    });
  });

  group('Canvas text handling', () {
    String render(int width, String text, {int x = 0, int height = 1}) =>
        (Canvas(width, height)..paint(x, 0, text)).render();

    test('a wide character cut by either edge becomes a blank', () {
      expect(render(3, 'ab你'), 'ab ');
      expect(render(3, '你ab', x: -1), ' ab');
    });

    test('combining marks stay on their character across a style change', () {
      expect(render(3, 'e\u0301x'), 'e\u0301x ');
      expect(render(3, 'e\x1b[1m\u0301x\x1b[0m'), 'e\u0301\x1b[1mx\x1b[0m ');
      expect(render(1, 'e\x1b[1m\u0301'), 'e\u0301');
      expect(render(2, '你\x1b[1m\u0301'), '你\u0301');
    });

    test('combining marks do not attach after a clipped char or tab', () {
      expect(render(2, 'abc\x1b[1m\u0301'), 'ab');
      expect(render(10, 'a\t\u0301b'), 'a       b ');
    });

    test('trailing ZWJ does not fuse with the next cell', () {
      final crossSeq = render(5, '👩\x1b[0m\u0301\u200d💻a');
      expect(getWidth(crossSeq), 5);
      final c = Canvas(5, 1)
        ..paint(0, 0, '👩\u200d')
        ..paint(2, 0, '💻');
      expect(getWidth(c.render()), 5);
    });

    test('underline styles with a colon are escape codes, not text', () {
      expect(render(2, '\x1b[4:3ma\x1b[0mb'), '\x1b[4:3ma\x1b[0mb');
    });

    test('a combined reset clears the style before it', () {
      expect(render(2, '\x1b[1ma\x1b[0;31mb'),
          '\x1b[1ma\x1b[0m\x1b[0;31mb\x1b[0m');
    });

    test('styles carry on to the next row and close at each row end', () {
      expect(render(1, '\x1b[31ma\nb\x1b[0m', height: 2),
          '\x1b[31ma\x1b[0m\n\x1b[31mb\x1b[0m');
    });

    test('a colour change between attributes keeps their order', () {
      expect(
          render(2, '\x1b[31m\x1b[38;5;9ma\x1b[39mb'), '\x1b[38;5;9ma\x1b[0mb');
      expect(render(2, '\x1b[1;31m\x1b[38;5;9ma\x1b[39mb'),
          '\x1b[1;31m\x1b[38;5;9ma\x1b[0m\x1b[1;31m\x1b[39mb\x1b[0m');
    });

    test('control characters and cursor codes do not reach the output', () {
      expect(render(4, 'a\rb\x1b[2K\x1b[Hc\x07'), 'abc ');
      expect(render(10, 'a\tb'), 'a       b ');
      expect(render(4, '\x1b[>4;2mabcd'), 'abcd');
    });

    test('a broken escape sequence keeps the row width', () {
      expect(render(4, 'ab\x1b'), 'ab  ');
      expect(getWidth(render(6, '\x1b]8;;x\ny')), 6);
      expect(render(5, '\x1b(Bhello'), 'hello');
      expect(render(3, '\x1b🙂a'), '🙂a');
      expect(render(10, 'a\x1b\tb'), 'a       b ');
    });

    test('a gradient does not grow with its length', () {
      Style.defaultProfile = ColorProfile.trueColor;
      final line = gradientText('x' * 200, const [
        RgbColor(0, 0, 0),
        RgbColor(255, 255, 255),
      ]);
      expect(render(200, line).length, lessThan(line.length * 2));
    });

    test('ANSI-16, gradientBackground, repeated SGR, and OSC 8 stay linear',
        () {
      Style.defaultProfile = ColorProfile.ansi;
      final ansiLine = gradientText('x' * 200, const [
        RgbColor(0, 0, 0),
        RgbColor(255, 255, 255),
      ]);
      expect(render(200, ansiLine).length, lessThan(ansiLine.length * 2));

      Style.defaultProfile = ColorProfile.trueColor;
      final bgLine = gradientBackground(
        'x' * 200,
        const [RgbColor(0, 0, 0), RgbColor(255, 255, 255)],
        foreground: const Style(isBold: true),
      );
      expect(render(200, bgLine).length, lessThan(bgLine.length * 2));

      expect(render(1, '${'\x1b[31m' * 1000}x'), '\x1b[31mx\x1b[0m');

      final oscLine = List.generate(
        200,
        (i) => '\x1b]8;;https://example.com/$i\x1b\\\x1b[38;2;$i;0;0mx',
      ).join();
      expect(render(200, oscLine).length, lessThan(oscLine.length * 2));
    });
  });
}
