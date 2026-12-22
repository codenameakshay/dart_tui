import 'package:dart_tui/dart_tui.dart';
import 'package:test/test.dart';

const _sgrReset = '\x1b[0m';

void main() {
  test('truncate closes active SGR and hyperlink state', () {
    const openLink = '\x1b]8;;https://example.com\x1b\\';
    final out = truncate('$openLink\x1b[31mabcdef', 3);

    expect(stripAnsi(out), 'abc');
    expect(out, endsWith('\x1b[0m\x1b]8;;\x1b\\'));
  });

  test('truncate recognizes colon-form SGR as zero-width state', () {
    final out = truncate('\x1b[4:3mabcdef', 3);
    expect(stripAnsi(out), 'abc');
    expect(getWidth(out), 3);
  });

  test('style applies ansi foreground and bold', () {
    final out = const Style().foregroundColor256(39).bold().render('hello');
    expect(out, contains('\x1b[1m'));
    expect(out, contains('\x1b[38;5;39m'));
    expect(out, contains('hello'));
    expect(out, endsWith(_sgrReset));
  });

  test('style applies padding and border', () {
    final out = const Style()
        .withPadding(const EdgeInsets.all(1))
        .withBorder(Border.rounded)
        .render('x');
    expect(out, contains('╭'));
    expect(out, contains('╯'));
    expect(out, contains('x'));
  });

  group('Style width/height constraints', () {
    test('width pads short lines', () {
      final s = const Style().withWidth(10);
      final rendered = s.render('hi');
      // Strip ANSI and check padded
      final plain = rendered.replaceAll(RegExp(r'\x1b\[[0-9;]*m'), '');
      expect(plain.length, greaterThanOrEqualTo(10));
    });

    test('maxWidth truncates long lines', () {
      final s = const Style().withMaxWidth(5);
      final rendered = s.render('hello world');
      final plain = rendered.replaceAll(RegExp(r'\x1b\[[0-9;]*m'), '');
      expect(plain.length, lessThanOrEqualTo(5));
    });

    test('height pads with blank lines', () {
      final s = const Style().withHeight(5);
      final rendered = s.render('line1\nline2');
      expect(rendered.split('\n').length, 5);
    });
  });

  group('Style alignment', () {
    test('center alignment pads both sides', () {
      final s = const Style().withWidth(10).withAlign(Align.center);
      final rendered = s.render('hi');
      final plain = rendered.replaceAll(RegExp(r'\x1b\[[0-9;]*m'), '');
      // Should be padded on both sides
      expect(plain.startsWith(' '), isTrue);
      expect(plain.endsWith(' '), isTrue);
    });

    test('right alignment pads left', () {
      final s = const Style().withWidth(10).withAlign(Align.right);
      final rendered = s.render('hi');
      final plain = rendered.replaceAll(RegExp(r'\x1b\[[0-9;]*m'), '');
      expect(plain.startsWith(' '), isTrue);
    });
  });

  group('Style inline mode', () {
    test('inline collapses newlines', () {
      final s = const Style().withInline(true);
      final rendered = s.render('hello\nworld');
      expect(rendered, isNot(contains('\n')));
    });
  });

  group('Style color profile', () {
    test('noColor profile emits no ANSI color codes', () {
      final s = const Style(
        foreground256: 196,
        profile: ColorProfile.noColor,
      );
      final rendered = s.render('red text');
      expect(rendered, isNot(contains('\x1b[')));
    });

    String code(RgbColor color, ColorProfile profile) =>
        Style(foregroundRgb: color, profile: profile).render('x');

    test('16 colours: the nearest one, so greys stay grey', () {
      for (final (value, sgr) in [
        (0, 30), (30, 30), (64, 30), // near black
        (65, 90), (100, 90), (128, 90), (159, 90), // dark grey
        (161, 37), (192, 37), (223, 37), // light grey
        (224, 97), (255, 97), // white
      ]) {
        expect(code(RgbColor(value, value, value), ColorProfile.ansi),
            '\x1b[${sgr}mx\x1b[0m',
            reason: '$value');
      }
      // Border colours of the Nord, Dracula and Mocha themes were black.
      for (final (r, g, b) in [(76, 86, 106), (98, 114, 164), (88, 91, 112)]) {
        expect(code(RgbColor(r, g, b), ColorProfile.ansi), '\x1b[90mx\x1b[0m');
      }
    });

    test('16 colours: only a colour near black becomes black', () {
      for (var r = 0; r < 256; r += 15) {
        for (var g = 0; g < 256; g += 15) {
          for (var b = 0; b < 256; b += 15) {
            final isBlack =
                code(RgbColor(r, g, b), ColorProfile.ansi).contains('[30m');
            expect(isBlack, r <= 64 && g <= 64 && b <= 64,
                reason: '$r, $g, $b');
          }
        }
      }
    });

    test('256 colours: never one of the 16 that a terminal can change', () {
      for (var r = 0; r < 256; r += 51) {
        for (var g = 0; g < 256; g += 51) {
          for (var b = 0; b < 256; b += 51) {
            final out = code(RgbColor(r, g, b), ColorProfile.ansi256);
            final index = RegExp(r'38;5;(\d+)m').firstMatch(out)![1]!;
            expect(int.parse(index), greaterThanOrEqualTo(16),
                reason: '$r, $g, $b');
          }
        }
      }
      expect(code(const RgbColor(255, 0, 0), ColorProfile.ansi256),
          contains('38;5;196m'));
      // An index that the caller chose is kept.
      expect(
          const Style(foreground256: 9, profile: ColorProfile.ansi256)
              .render('x'),
          contains('38;5;9m'));
    });

    test('ansi profile degrades RGB to ansi16', () {
      final s = const Style(
        foregroundRgb: RgbColor(255, 0, 0),
        profile: ColorProfile.ansi,
      );
      final rendered = s.render('text');
      expect(rendered, '\x1b[91mtext\x1b[0m');
    });
  });

  test('setters that take null remove the value and keep the rest', () {
    String upper(String text) => text.toUpperCase();
    final style = Style(
      isBold: true,
      width: 1,
      height: 2,
      maxWidth: 3,
      maxHeight: 4,
      profile: ColorProfile.ansi,
      transform: upper,
    );
    List<Object?> values(Style style) => [
          style.width,
          style.height,
          style.maxWidth,
          style.maxHeight,
          style.profile,
          style.transform,
        ];
    final all = values(style);
    final removed = [
      style.withWidth(null),
      style.withHeight(null),
      style.withMaxWidth(null),
      style.withMaxHeight(null),
      style.withProfile(null),
      style.withTransform(null),
    ];
    for (final (i, result) in removed.indexed) {
      expect(values(result), [...all]..[i] = null);
      expect(result.isBold, isTrue);
    }
    expect(const Style(height: 3).withHeight(null).render('a'), 'a');
  });
}
