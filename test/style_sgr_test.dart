// Tests for new SGR attributes: reverse, blink, overline, and related flags.
import 'package:dart_tui/dart_tui.dart';
import 'package:test/test.dart';

const _sgrReset = '\x1b[0m';

void main() {
  group('rich underline styles', () {
    const expected = {
      UnderlineStyle.single: '\x1b[4m',
      UnderlineStyle.double: '\x1b[4:2m',
      UnderlineStyle.curly: '\x1b[4:3m',
      UnderlineStyle.dotted: '\x1b[4:4m',
      UnderlineStyle.dashed: '\x1b[4:5m',
    };

    for (final entry in expected.entries) {
      test('${entry.key.name} emits its SGR underline form', () {
        final out = const Style().withUnderlineStyle(entry.key).render('text');
        expect(out, contains(entry.value));
      });
    }

    test('none explicitly disables an inherited underline', () {
      final style = const Style(underlineStyle: UnderlineStyle.none)
          .inherit(const Style(underlineStyle: UnderlineStyle.curly));
      expect(style.render('text'), isNot(contains('\x1b[4')));
    });

    test('underline color emits RGB state and an explicit reset', () {
      final out = const Style(
        underlineStyle: UnderlineStyle.curly,
        underlineColor: RgbColor(12, 34, 56),
      ).render('text');
      expect(out, contains('\x1b[58;2;12;34;56m'));
      expect(out, contains('\x1b[59m'));
    });

    test('underline(bool) maps to single and none', () {
      expect(const Style().underline().underlineStyle, UnderlineStyle.single);
      expect(
          const Style().underline(false).underlineStyle, UnderlineStyle.none);
    });
  });

  group('OSC 8 hyperlinks', () {
    test('renders a balanced URL and parameter pair', () {
      final out = const Style(
        hyperlinkUrl: 'https://example.com',
        hyperlinkParams: 'id=docs',
      ).render('docs');
      expect(out, startsWith('\x1b]8;id=docs;https://example.com\x1b\\'));
      expect(out, endsWith('\x1b]8;;\x1b\\'));
      expect(stripAnsi(out), 'docs');
    });

    test('removes terminal controls from URL and parameters', () {
      final out = const Style()
          .withHyperlink(
            'https://safe.example/\x1b]8;;evil\x07\u009bpath',
            params: 'id=x\x1b\\\nnext\u007f',
          )
          .render('safe');
      expect(out, isNot(contains('evil\x07')));
      expect(out, isNot(contains('\u009b')));
      expect(out, isNot(contains('\n')));
      expect(out, contains('https://safe.example/]8;;evilpath'));
      expect(out, contains('id=xnext'));
    });

    test('empty URL does not emit OSC 8', () {
      expect(const Style(hyperlinkUrl: '').render('plain'), 'plain');
    });
  });

  group('SGR reverse (SGR 7)', () {
    test('isReverse emits \\x1b[7m', () {
      final out = const Style().reverse().render('text');
      expect(out, contains('\x1b[7m'));
      expect(out, contains('text'));
      expect(out, endsWith(_sgrReset));
    });

    test('reverse(false) does not emit \\x1b[7m', () {
      final out = const Style().reverse(false).render('text');
      expect(out, isNot(contains('\x1b[7m')));
    });

    test('isReverse null default does not emit \\x1b[7m', () {
      final out = const Style().render('text');
      expect(out, isNot(contains('\x1b[7m')));
    });
  });

  group('SGR blink (SGR 5)', () {
    test('isBlink emits \\x1b[5m', () {
      final out = const Style().blink().render('blink');
      expect(out, contains('\x1b[5m'));
      expect(out, contains('blink'));
    });

    test('blink(false) does not emit \\x1b[5m', () {
      final out = const Style().blink(false).render('text');
      expect(out, isNot(contains('\x1b[5m')));
    });
  });

  group('SGR overline (SGR 53)', () {
    test('isOverline emits \\x1b[53m', () {
      final out = const Style().overline().render('over');
      expect(out, contains('\x1b[53m'));
    });

    test('overline(false) does not emit \\x1b[53m', () {
      final out = const Style().overline(false).render('text');
      expect(out, isNot(contains('\x1b[53m')));
    });
  });

  group('Style.Inherit', () {
    test('child inherits isBold from parent when unset', () {
      final parent = const Style(isBold: true);
      final child = const Style().inherit(parent);
      final out = child.render('hi');
      expect(out, contains('\x1b[1m'));
    });

    test('explicitly false child does not inherit parent true', () {
      final parent = const Style(isBold: true);
      final child = const Style(isBold: false).inherit(parent);
      // isBold is explicitly false — the explicit value wins
      // Note: false is the same as null for rendering (both → not bold)
      // but inherit() distinguishes: false stays false, null is replaced
      final out = child.render('hi');
      // false → not bold → no bold sequence
      expect(out, isNot(contains('\x1b[1m')));
    });

    test('child inherits foregroundRgb from parent', () {
      final parent = const Style(foregroundRgb: RgbColor(203, 166, 247));
      final child = const Style().inherit(parent);
      final out = child.render('hi');
      expect(out, contains('\x1b[38;2;203;166;247m'));
    });

    test('child with own color does not adopt parent color', () {
      final parent = const Style(foregroundRgb: RgbColor(255, 0, 0));
      final child =
          const Style(foregroundRgb: RgbColor(0, 255, 0)).inherit(parent);
      final out = child.render('hi');
      expect(out, contains('\x1b[38;2;0;255;0m'));
      expect(out, isNot(contains('\x1b[38;2;255;0;0m')));
    });

    test('child inherits isItalic from parent', () {
      final parent = const Style(isItalic: true);
      final child = const Style().inherit(parent);
      expect(child.render('x'), contains('\x1b[3m'));
    });

    test('unsetBold removes explicit value and allows inheritance', () {
      const s = Style(isBold: true);
      final unset = s.unsetBold();
      expect(unset.isBold, isNull);
    });
  });

  group('underlineSpaces / strikethroughSpaces', () {
    test('underline with underlineSpaces=false wraps each word', () {
      final out = const Style(isUnderline: true, underlineSpaces: false)
          .render('hello world');
      // Should re-apply SGR codes around each word
      expect(out.split('\x1b[0m').length, greaterThan(2));
    });

    test('underline with underlineSpaces=true (default) wraps whole string',
        () {
      final out = const Style(isUnderline: true).render('hello world');
      // Standard: single open sequence, single close
      expect(out, startsWith('\x1b[4m'));
      expect(out, endsWith(_sgrReset));
    });
  });

  group('Style.transform', () {
    test('transform function is applied to rendered output', () {
      final out = Style(transform: (s) => s.toUpperCase()).render('hello');
      expect(out, equals('HELLO'));
    });

    test('transform receives ANSI-wrapped string', () {
      String? received;
      const Style(isBold: true).copyWith(
        transform: (s) {
          received = s;
          return s;
        },
      ).render('x');
      expect(received, contains('\x1b[1m'));
    });
  });

  group('CompleteColor', () {
    test('trueColor profile uses trueColor from CompleteColor', () {
      final out = const Style(
        foregroundComplete: CompleteColor(
          trueColor: RgbColor(100, 200, 50),
          ansi256: 42,
          ansi: 2,
        ),
        profile: ColorProfile.trueColor,
      ).render('x');
      expect(out, contains('\x1b[38;2;100;200;50m'));
    });

    test('ansi256 profile uses ansi256 from CompleteColor', () {
      final out = const Style(
        foregroundComplete: CompleteColor(
          trueColor: RgbColor(100, 200, 50),
          ansi256: 42,
          ansi: 2,
        ),
        profile: ColorProfile.ansi256,
      ).render('x');
      expect(out, contains('\x1b[38;5;42m'));
    });

    test('ansi profile uses ansi16 from CompleteColor', () {
      final out = const Style(
        foregroundComplete: CompleteColor(
          trueColor: RgbColor(100, 200, 50),
          ansi256: 42,
          ansi: 2,
        ),
        profile: ColorProfile.ansi,
      ).render('x');
      // ansi16 index 2 = green (32m)
      expect(out, matches(RegExp(r'\x1b\[3[0-7]m')));
    });

    test('noColor profile emits no color codes even with CompleteColor', () {
      final out = const Style(
        foregroundComplete: CompleteColor(
          trueColor: RgbColor(100, 200, 50),
          ansi256: 42,
          ansi: 2,
        ),
        profile: ColorProfile.noColor,
      ).render('x');
      expect(out, equals('x'));
    });
  });

  group('a 16-colour slot belongs to its colour', () {
    const slot = CompleteColor(ansi: 8);
    const grey = RgbColor(166, 173, 200), red = RgbColor(255, 0, 0);
    const adaptive = AdaptiveColor(light: red, dark: red);
    String at(ColorProfile profile, Style style) =>
        style.withProfile(profile).render('x').replaceAll('\x1b[0m', '');
    String at16(Style style) => at(ColorProfile.ansi, style);

    test('a new colour drops it, for the text and the background', () {
      for (final old in const [
        Style(foregroundRgb: grey, foregroundComplete: slot),
        Style(foreground256: 146, foregroundComplete: slot),
        Style(
            adaptiveForeground: AdaptiveColor(light: grey, dark: grey),
            foregroundComplete: slot),
      ]) {
        expect(at16(old), '\x1b[90mx');
        expect(at16(old.withAdaptiveForeground(adaptive)), '\x1b[91mx');
        for (final next in [
          old.foregroundColorRgb(255, 0, 0),
          old.foregroundColor256(196),
          old.copyWith(foregroundRgb: red),
          old.withAdaptiveForeground(adaptive),
        ]) {
          expect(next.foregroundComplete, isNull);
        }
      }
      for (final old in const [
        Style(backgroundRgb: grey, backgroundComplete: slot),
        Style(background256: 146, backgroundComplete: slot),
        Style(
            adaptiveBackground: AdaptiveColor(light: grey, dark: grey),
            backgroundComplete: slot),
      ]) {
        expect(at16(old), '\x1b[100mx');
        expect(at16(old.withAdaptiveBackground(adaptive)), '\x1b[101mx');
        for (final next in [
          old.backgroundColorRgb(255, 0, 0),
          old.backgroundColor256(196),
          old.copyWith(backgroundRgb: red),
          old.withAdaptiveBackground(adaptive),
        ]) {
          expect(next.backgroundComplete, isNull);
        }
      }
      const rgb = Style(foregroundRgb: grey, foregroundComplete: slot);
      expect(at16(rgb.foregroundColorRgb(255, 0, 0)), '\x1b[91mx');
      const index = Style(foreground256: 146, foregroundComplete: slot);
      expect(at16(index.foregroundColor256(196)), '\x1b[91mx');
    });

    test('it stays when there was no colour to replace', () {
      final style = const Style()
          .withForegroundComplete(const CompleteColor(ansi: 4))
          .foregroundColorRgb(255, 0, 0);
      expect(at16(style), '\x1b[34mx');
      expect(at(ColorProfile.trueColor, style), '\x1b[38;2;255;0;0mx');
      final behind = const Style()
          .withBackgroundComplete(const CompleteColor(ansi: 4))
          .backgroundColorRgb(255, 0, 0);
      expect(at16(behind), '\x1b[44mx');
    });

    test('a CompleteColor for more than 16 colours stays', () {
      for (final complete in const [
        CompleteColor(trueColor: grey, ansi: 8),
        CompleteColor(ansi256: 146, ansi: 8),
        CompleteColor(),
      ]) {
        final style = Style(foregroundRgb: grey, foregroundComplete: complete)
            .foregroundColorRgb(255, 0, 0);
        expect(style.foregroundComplete, same(complete));
        final behind = Style(backgroundRgb: grey, backgroundComplete: complete)
            .backgroundColorRgb(255, 0, 0);
        expect(behind.backgroundComplete, same(complete));
      }
    });

    test('other changes keep it, and text and background are apart', () {
      const style = Style(
          foregroundRgb: grey,
          foregroundComplete: slot,
          backgroundRgb: grey,
          backgroundComplete: CompleteColor(ansi: 4));
      for (final next in [
        style.bold(),
        style.unsetBold(),
        style.withWidth(3),
        style.withWidth(null),
        style.withBorderForeground(red),
        style.copyWith(isItalic: true),
        const Style(isItalic: true).inherit(style),
      ]) {
        expect(next.foregroundComplete, same(slot));
        expect(next.backgroundComplete, same(style.backgroundComplete));
      }
      final text = style.foregroundColorRgb(255, 0, 0);
      expect(text.foregroundComplete, isNull);
      expect(text.backgroundComplete, same(style.backgroundComplete));
      final back = style.backgroundColorRgb(255, 0, 0);
      expect(back.backgroundComplete, isNull);
      expect(back.foregroundComplete, same(slot));
      final given =
          style.copyWith(foregroundRgb: red, foregroundComplete: slot);
      expect(given.foregroundComplete, same(slot));
    });

    test('a new border colour drops it too, but nothing else does', () {
      String edge(Style style) =>
          style.withProfile(ColorProfile.ansi).render('x').split('╭').first;
      const rgb = Style(
          border: Border.rounded,
          borderForeground: grey,
          borderForegroundComplete: slot);
      const old = AdaptiveColor(light: grey, dark: grey);
      const adaptiveOld = Style(
          border: Border.rounded,
          adaptiveBorderForeground: old,
          borderForegroundComplete: slot);
      for (final style in [rgb, adaptiveOld]) {
        expect(edge(style), '\x1b[90m');
        expect(edge(style.withAdaptiveBorderForeground(adaptive)), '\x1b[91m');
        expect(
            style.withBorderForeground(red).borderForegroundComplete, isNull);
        for (final next in [
          style.foregroundColorRgb(255, 0, 0),
          style.backgroundColorRgb(255, 0, 0),
          style.withBorderBackground(red),
          style.withBorderTitle('T'),
          style.withBorder(Border.thick),
          style.unsetBold(),
          style.withWidth(3),
          style.withWidth(null),
          style.copyWith(borderForeground: red, borderForegroundComplete: slot),
          const Style(isItalic: true).inherit(style),
        ]) {
          expect(next.borderForegroundComplete, same(slot));
        }
      }
      expect(edge(rgb.withBorderForeground(red)), '\x1b[91m');
      expect(edge(rgb.copyWith(borderForeground: red)), '\x1b[91m');
      expect(
        edge(rgb.copyWith(
          borderForeground: const RgbColor(0, 0, 255),
          adaptiveBorderForeground: adaptive,
        )),
        '\x1b[91m',
      );

      // There was no colour that it could belong to, or it has more profiles.
      const alone =
          Style(border: Border.rounded, borderForegroundComplete: slot);
      expect(edge(alone.withBorderForeground(red)), '\x1b[90m');
      expect(edge(alone.withAdaptiveBorderForeground(adaptive)), '\x1b[90m');
      for (final complete in const [
        CompleteColor(trueColor: grey, ansi: 8),
        CompleteColor(ansi256: 146, ansi: 8),
        CompleteColor(),
      ]) {
        final full = rgb.withBorderForegroundComplete(complete);
        expect(full.withBorderForeground(red).borderForegroundComplete,
            same(complete));
      }
    });

    test('the boxes of a theme take another border colour', () {
      String edge(Style style) =>
          style.withProfile(ColorProfile.ansi).render('x').split('╭').first;
      for (final (box, before) in [
        (Theme.catppuccin.modalStyles.box, '\x1b[95m'),
        (Theme.catppuccin.toastStyles.success, '\x1b[92m'),
      ]) {
        expect(edge(box), before);
        expect(edge(box.withBorderForeground(red)), '\x1b[91m');
      }
    });
  });

  group('styles that skip spaces', () {
    const close = '\x1b[0m';
    for (final (name, style, open, off) in [
      (
        'underlineSpaces',
        const Style(isUnderline: true, underlineSpaces: false),
        '\x1b[4m',
        '\x1b[24m',
      ),
      (
        'strikethroughSpaces',
        const Style(isStrikethrough: true, strikethroughSpaces: false),
        '\x1b[9m',
        '\x1b[29m',
      ),
    ]) {
      test('$name writes plain text as before', () {
        expect(style.render('a b'), '${open}a$close ${open}b$close');
      });

      test('$name keeps inner colours after a space', () {
        const red = '\x1b[31m';
        expect(
          style.render('${red}a b$close c'),
          '$open${red}a$open$red$off $open${red}b$close$close ${open}c$close',
        );
      });

      test('$name keeps the background of a space', () {
        const bg = '\x1b[48;5;4m';
        final out = style.backgroundColor256(4).render('a b');
        expect(out, '$open${bg}a$open$bg$off ${open}b$close');
        const innerBg = '\x1b[41m';
        expect(style.render('${innerBg}a b'), contains('$innerBg$off '));
        // An inner reset does not leave a gap in the outer background.
        expect(style.backgroundColor256(4).render('\x1b[1ma$close b'),
            contains('$close$open$bg$off '));
      });

      test('$name keeps one link over all words', () {
        final out = style.withHyperlink('u').render('a b c');
        expect(']8;;u'.allMatches(out), hasLength(1));
        expect(']8;;'.allMatches(out), hasLength(2));
        expect(stripAnsi(out), 'a b c');
      });

      test('$name goes on with the outer link after an inner one', () {
        final out = style
            .withHyperlink('out')
            .render('\x1b]8;;in\x1b\\a\x1b]8;;\x1b\\ b');
        expect(out.split(' ').last, startsWith('\x1b]8;;out\x1b\\'));
      });

      test('$name does not break hyperlinks that contain a space', () {
        const link = '\x1b]8;;https://a.b/c d\x1b\\';
        final outer = style.withHyperlink('https://a.b/c d').render('a b\nc');
        expect(stripAnsi(outer), 'a b\nc  ');
        final rest =
            outer.replaceAll(link, '').replaceAll('\x1b]8;;\x1b\\', '');
        expect(rest, isNot(contains(']8;')));
        final inner = style.render('${link}x\x1b]8;;\x1b\\');
        expect(inner, contains('${link}x'));
      });

      test('$name keeps an inner hyperlink after a space', () {
        const link = '\x1b]8;;in\x1b\\', linkEnd = '\x1b]8;;\x1b\\';
        final out = style.withHyperlink('out').render('${link}a b$linkEnd');
        final words = out.split(link).last.split(linkEnd).first;
        expect(stripAnsi(words), 'a b');
      });

      test('$name does not repeat every ended colour at each space', () {
        final text = [
          for (var i = 0; i < 500; i++) '\x1b[38;2;1;2;${i % 256}mw\x1b[39m',
        ].join(' ');
        expect(style.render(text).length, lessThan(text.length * 20));
      });

      test('$name leaves a mark on a space after it', () {
        expect(style.render('a \u0301b'), '${open}a$close $open\u0301b$close');
      });
    }
  });

  group('inherit takes a colour from the parent only when there is none', () {
    const red = RgbColor(255, 0, 0);
    const blue = RgbColor(0, 0, 255);
    CompleteColor complete(RgbColor rgb, int index, int ansi) =>
        CompleteColor(trueColor: rgb, ansi256: index, ansi: ansi);
    AdaptiveColor adaptive(RgbColor rgb) =>
        AdaptiveColor(light: rgb, dark: rgb);

    // Every way to set each colour, for a red child and a blue parent.
    final groups = <String, List<Style> Function(RgbColor, int, int)>{
      'text': (rgb, index, ansi) => [
            Style(foregroundRgb: rgb),
            Style(foreground256: index),
            Style(foregroundComplete: complete(rgb, index, ansi)),
            Style(adaptiveForeground: adaptive(rgb)),
          ],
      'background': (rgb, index, ansi) => [
            Style(backgroundRgb: rgb),
            Style(background256: index),
            Style(backgroundComplete: complete(rgb, index, ansi)),
            Style(adaptiveBackground: adaptive(rgb)),
          ],
      'border': (rgb, index, ansi) => [
            Style(borderForeground: rgb),
            Style(borderForegroundComplete: complete(rgb, index, ansi)),
            Style(adaptiveBorderForeground: adaptive(rgb)),
          ],
    };
    for (final MapEntry(key: name, value: styles) in groups.entries) {
      for (final profile in [
        ColorProfile.trueColor,
        ColorProfile.ansi256,
        ColorProfile.ansi,
      ]) {
        test('$name, ${profile.name}', () {
          String render(Style style) =>
              style.withProfile(profile).withBorder(Border.normal).render('x');
          final parents = styles(blue, 21, 12);
          for (final (i, child) in styles(red, 196, 9).indexed) {
            for (final (j, parent) in parents.indexed) {
              expect(render(child.inherit(parent)), render(child),
                  reason: 'child $i, parent $j');
            }
          }
          for (final parent in parents) {
            expect(render(const Style().inherit(parent)), render(parent));
            expect(render(const Style(isBold: true).inherit(parent)),
                render(parent.bold()));
          }
        });
      }
    }

    test('and a CompleteColor without a value for the profile is one', () {
      const child = Style(
        foregroundComplete: CompleteColor(),
        backgroundComplete: CompleteColor(),
        borderForegroundComplete: CompleteColor(),
        border: Border.normal,
        profile: ColorProfile.trueColor,
      );
      const parent = Style(
        foregroundRgb: blue,
        backgroundRgb: blue,
        borderForeground: blue,
      );
      expect(child.inherit(parent).render('x'), '+-+\n|x|\n+-+');
    });

    test('and each colour on its own', () {
      final merged = const Style(foregroundRgb: red).inherit(const Style(
        foreground256: 21,
        background256: 21,
        borderForeground: blue,
      ));
      expect(merged.foreground256, isNull);
      expect(merged.background256, 21);
      expect(merged.borderForeground, blue);
    });
  });
}
