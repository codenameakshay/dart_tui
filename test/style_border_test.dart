import 'dart:math';

// Tests for border color, border title, and combined Style pipeline.
import 'package:dart_tui/dart_tui.dart';
import 'package:test/test.dart';

void main() {
  group('Border coloring', () {
    test('borderForeground wraps border chars in RGB ANSI open sequence', () {
      final out = const Style(
        border: Border.rounded,
        borderForeground: RgbColor(203, 166, 247),
      ).render('x');
      // Open: \x1b[38;2;203;166;247m
      expect(out, contains('\x1b[38;2;203;166;247m'));
      // Border chars are present
      expect(out, contains('╭'));
      expect(out, contains('╯'));
    });

    test('borderBackground wraps border chars in RGB bg sequence', () {
      final out = const Style(
        border: Border.box,
        borderBackground: RgbColor(49, 50, 68),
      ).render('hello');
      expect(out, contains('\x1b[48;2;49;50;68m'));
      expect(out, contains('┌'));
    });

    test('borderForeground and borderBackground can combine', () {
      final out = const Style(
        border: Border.thick,
        borderForeground: RgbColor(255, 0, 0),
        borderBackground: RgbColor(0, 0, 255),
      ).render('test');
      expect(out, contains('\x1b[38;2;255;0;0m'));
      expect(out, contains('\x1b[48;2;0;0;255m'));
    });

    test(
        'no borderForeground/borderBackground: border chars have no color codes',
        () {
      final out = const Style(border: Border.rounded).render('text');
      final lines = out.split('\n');
      // Top border line should have no RGB codes
      expect(lines.first, isNot(contains('\x1b[38;2;')));
      expect(lines.first, isNot(contains('\x1b[48;2;')));
    });

    test('border content is separate from border coloring', () {
      // Content color should not bleed into border characters
      final out = const Style(
        border: Border.rounded,
        foregroundRgb: RgbColor(100, 200, 50), // content color
        borderForeground: RgbColor(203, 166, 247), // border color
      ).render('x');
      expect(out, contains('\x1b[38;2;203;166;247m')); // border color
      expect(out, contains('\x1b[38;2;100;200;50m')); // content color
    });
  });

  group('Border title', () {
    test('borderTitle is embedded in the top edge', () {
      final out = const Style(
        border: Border.rounded,
        borderTitle: 'My Box',
      ).render('content');
      // The title should appear somewhere in the first line
      expect(out.split('\n').first, contains('My Box'));
    });

    test('borderTitle with left alignment has no dashes on the left', () {
      final out = const Style(
        border: Border.rounded,
        borderTitle: 'Title',
        borderTitleAlignment: Align.left,
        width: 20,
      ).render('hi');
      final topLine = out.split('\n').first;
      // The top-left corner should be immediately followed by the title
      // (0 dashes before it when left-aligned)
      expect(topLine.contains('╭Title'), isTrue);
    });

    test('borderTitle with right alignment has no dashes on the right', () {
      final out = const Style(
        border: Border.rounded,
        borderTitle: 'Title',
        borderTitleAlignment: Align.right,
        width: 20,
      ).render('hi');
      final topLine = out.split('\n').first;
      expect(topLine.contains('Title╮'), isTrue);
    });

    test('borderTitle with center alignment has dashes on both sides', () {
      final out = const Style(
        border: Border.rounded,
        borderTitle: 'T',
        borderTitleAlignment: Align.center,
        width: 15,
      ).render('hi');
      final topLine = out.split('\n').first;
      // There should be dashes on both sides of the title
      final titleIdx = topLine.indexOf('T');
      expect(titleIdx, greaterThan(1)); // at least one dash before
      expect(titleIdx, lessThan(topLine.length - 2)); // and after
    });

    test('top border without title is just horizontal dashes', () {
      final out = const Style(border: Border.rounded).withWidth(10).render('x');
      final topLine = stripAnsi(out.split('\n').first);
      // All inner chars should be '─'
      final inner = topLine.substring(1, topLine.length - 1);
      expect(inner.split(''), everyElement(equals('─')));
    });
  });

  group('Style pipeline combinations', () {
    test('border + padding + alignment all applied correctly', () {
      final out = const Style(
        border: Border.rounded,
        padding: EdgeInsets.all(1),
        width: 20,
        align: Align.center,
      ).render('hi');
      final lines = out.split('\n');
      // Has top border
      expect(lines.first, contains('╭'));
      // Has bottom border
      expect(lines.last, contains('╰'));
      // Content is padded
      expect(lines.length, greaterThan(3));
    });

    test('maxHeight truncates excess lines', () {
      final out = const Style().withMaxHeight(2).render('a\nb\nc\nd');
      final lines = out.split('\n');
      expect(lines.length, 2);
    });

    test('border + maxHeight limits rows', () {
      final out = const Style(
        border: Border.box,
        maxHeight: 2,
      ).render('line1\nline2\nline3\nline4');
      final lines = out.split('\n');
      // top border + 2 content lines + bottom border = 4
      expect(lines.length, 4);
    });

    test('width + height + vertical alignment middle', () {
      final out = const Style(
        width: 10,
        height: 5,
        alignVertical: AlignVertical.middle,
      ).render('hi');
      final lines = out.split('\n');
      expect(lines.length, 5);
      // Middle line should contain 'hi'
      expect(lines[2], contains('hi'));
    });

    test('CJK content with border aligns correctly', () {
      // Each CJK char is 2 columns wide
      final out = const Style(border: Border.rounded).render('你好');
      expect(out, contains('你好'));
      expect(out, contains('╭'));
    });
  });

  group('border foreground per background and profile', () {
    const adaptive = AdaptiveColor(
      light: RgbColor(1, 1, 1),
      dark: RgbColor(2, 2, 2),
    );
    const complete = CompleteColor(ansi256: 99, ansi: 5);
    const base = Style(
      border: Border.normal,
      borderForeground: RgbColor(3, 3, 3),
      profile: ColorProfile.trueColor,
    );
    setUp(() {
      final dark = Style.hasDarkBackground;
      addTearDown(() => Style.hasDarkBackground = dark);
    });
    String open(Style style) => style.render('x').split('+').first;

    test('adaptive follows the background', () {
      final style = base.withAdaptiveBorderForeground(adaptive);
      Style.hasDarkBackground = true;
      expect(open(style), '\x1b[38;2;2;2;2m');
      Style.hasDarkBackground = false;
      expect(open(style), '\x1b[38;2;1;1;1m');
      expect(open(const Style().inherit(style).withBorder(Border.normal)),
          '\x1b[38;2;1;1;1m');
      expect(open(style.withHeight(null)), '\x1b[38;2;1;1;1m');
    });

    test('complete follows the profile and falls back for a missing one', () {
      final style = base.withBorderForegroundComplete(complete);
      expect(open(style), '\x1b[38;2;3;3;3m');
      expect(open(style.withProfile(ColorProfile.ansi256)), '\x1b[38;5;99m');
      expect(open(style.withProfile(ColorProfile.ansi)), '\x1b[35m');
      expect(open(style.withProfile(ColorProfile.noColor)), '');
      expect(open(style.withHeight(null).withProfile(ColorProfile.ansi)),
          '\x1b[35m');
      expect(
          open(const Style(border: Border.normal)
              .inherit(style)
              .withProfile(ColorProfile.ansi)),
          '\x1b[35m');
    });
  });

  group('a coloured border around styled text', () {
    const red = RgbColor(255, 0, 0);
    const blue = RgbColor(0, 0, 255);
    const green = RgbColor(0, 255, 0);
    const text = 'bold 38;2;255;0;0 48;2;0;0;255';
    const edge = 'bold 38;2;0;255;0 48;2;0;0;255';
    const base = Style(
      isBold: true,
      foregroundRgb: red,
      backgroundRgb: blue,
      border: Border.normal,
      borderForeground: green,
      profile: ColorProfile.trueColor,
    );

    /// What each run of cells on [line] looks like.
    List<(String, String)> runs(String line) {
      final runs = <(String, String)>[];
      for (final (char, look) in _looks(line)) {
        if (runs.isNotEmpty && runs.last.$2 == look) {
          runs.last = ('${runs.last.$1}$char', look);
        } else {
          runs.add((char, look));
        }
      }
      return runs;
    }

    test('keeps the style of the text on every line', () {
      final lines = base.render('hi yo\nx').split('\n');
      expect(runs(lines[0]), [('+-----+', edge)]);
      expect(runs(lines[1]), [('|', edge), ('hi yo', text), ('|', edge)]);
      expect(runs(lines[2]), [('|', edge), ('x    ', text), ('|', edge)]);
      expect(runs(lines[3]), [('+-----+', edge)]);
    });

    test('keeps it with only a border background', () {
      const style = Style(
        isBold: true,
        border: Border.normal,
        borderBackground: green,
        profile: ColorProfile.trueColor,
      );
      const side = 'bold 48;2;0;255;0';
      expect(runs(style.render('hi').split('\n')[1]),
          [('|', side), ('hi', 'bold'), ('|', side)]);
    });

    test('keeps it without a left border', () {
      final style = base.withBorderSides(showLeft: false);
      expect(
          runs(style.render('hi').split('\n')[1]), [('hi', text), ('|', edge)]);
    });

    test('keeps the edge after a styled title', () {
      final style = base.withWidth(5);
      expect(runs(style.withBorderTitle('T').render('hi').split('\n').first),
          [('+T----+', edge)]);
      final styled = style.withBorderTitle('\x1b[4mT\x1b[0m').render('hi');
      final top = runs(styled.split('\n').first);
      expect(top.first, ('+', edge));
      expect(top.last, ('----+', edge));
      final long = style.withBorderTitle('\x1b[4mTITLES\x1b[0m').render('hi');
      expect(runs(long.split('\n').first).last, ('+', edge));
    });

    test('has the same border on both sides after an inner reset', () {
      final line = base.render('a \x1b[4mb\x1b[0m').split('\n')[1];
      expect(runs(line).first, ('|', edge));
      expect(runs(line).last, ('|', edge));
      expect(runs(line)[1], ('a ', text));
    });

    test('looks the same next to a margin background', () {
      const margin = '48;2;9;9;9';
      for (final style in [
        base,
        const Style(
          isBold: true,
          foregroundRgb: red,
          backgroundRgb: blue,
          border: Border.normal,
          profile: ColorProfile.trueColor,
        ),
        base.withBorderSides(showLeft: false),
        base.withBorderSides(showRight: false),
        base.withBorder(Border.none),
      ]) {
        final plain = style.render('hi').split('\n');
        final lines = style
            .withMargin(const EdgeInsets.symmetric(horizontal: 1))
            .withMarginBackground(const RgbColor(9, 9, 9))
            .render('hi')
            .split('\n');
        for (final (y, line) in lines.indexed) {
          final cells = _looks(line);
          expect(cells.sublist(1, cells.length - 1), _looks(plain[y]));
          expect(cells.first.$2, endsWith(margin));
          expect(cells.last, (' ', margin));
        }
      }
    });

    test('keeps an underline off the margin background on its right', () {
      final line = const Style(
        isUnderline: true,
        margin: EdgeInsets.symmetric(horizontal: 1),
        marginBackground: RgbColor(9, 9, 9),
        profile: ColorProfile.trueColor,
      ).render('hi');
      expect(runs(line).sublist(1), [('hi', 'underline'), (' ', '48;2;9;9;9')]);
    });

    test('paints the right margin like the left one', () {
      final lines = base
          .withMargin(const EdgeInsets.symmetric(horizontal: 1))
          .render('hi')
          .split('\n');
      expect(runs(lines[0]), [(' ', text), ('+--+', edge), (' ', text)]);
      expect(runs(lines[1]).first, (' ', text));
      expect(runs(lines[1]).last, (' ', text));
    });

    test('keeps it on wrapped lines and around spaces without a line', () {
      final wrapped = base.withWidth(3).withWordWrap(true).render('one two');
      for (final line in wrapped.split('\n').sublist(1, 3)) {
        expect(runs(line)[1].$2, text);
      }
      final lined = base.underline().withUnderlineSpaces(false).render('hi yo');
      expect(runs(lined.split('\n')[1]).sublist(1, 4),
          [('hi', '$text underline'), (' ', text), ('yo', '$text underline')]);
    });

    test('keeps the underline colour, and one link per line', () {
      const line = RgbColor(1, 2, 3);
      final out = base
          .underline()
          .withUnderlineColor(line)
          .withHyperlink('u')
          .render('hi yo')
          .split('\n')[1];
      expect(out.split('hi').first, endsWith('m'));
      final before = out.split('hi').first.split('\x1b[0m').last;
      expect(before, contains('\x1b[58;2;1;2;3m'));
      expect(']8;;u'.allMatches(out), hasLength(1));
      expect(out.indexOf(']8;;\x1b'), greaterThan(out.indexOf('yo')));
    });

    test('looks inside like the same style without a border colour', () {
      final random = Random(11);
      T pick<T>(List<T> list) => list[random.nextInt(list.length)];
      // Bold and the text colour do not show on a blank.
      List<(String, String)> visible(String line) => [
            for (final (char, look) in _looks(line))
              (
                char,
                char != ' '
                    ? look
                    : look
                        .split(' ')
                        .where((p) => p.startsWith('48') || p == 'underline')
                        .join(' '),
              ),
          ];
      const parts = [
        'ab', ' ', 'c d', '界', '\n', '\x1b[38;5;1m', '\x1b[1mx\x1b[0m', //
        '\x1b[48;5;2m', '\x1b[4m',
      ];
      for (var i = 0; i < 1500; i++) {
        final content = [
          for (var n = random.nextInt(7); n >= 0; n--) pick(parts),
        ].join();
        final margin = random.nextInt(3);
        final plain = Style(
          isBold: pick([null, true]),
          foregroundRgb: pick([null, red]),
          backgroundRgb: pick([null, blue]),
          isUnderline: pick([null, true]),
          underlineSpaces: random.nextBool(),
          border: Border.normal,
          margin: EdgeInsets.all(margin),
          width: pick([null, 1, 3, 8]),
          wordWrap: random.nextBool(),
          align: pick(Align.values),
          borderTitle: pick(['', 'T']),
          profile: ColorProfile.trueColor,
        );
        final coloured = plain.withBorderForeground(green);
        final before = plain.render(content).split('\n');
        final after = coloured.render(content).split('\n');
        expect(after, hasLength(before.length));
        for (var y = margin + 1; y < after.length - margin - 1; y++) {
          final a = visible(before[y]), b = visible(after[y]);
          final left = margin, right = b.length - margin - 1;
          expect(b[left].$2, b[right].$2, reason: 'borders of case $i');
          expect(b.sublist(left + 1, right), a.sublist(left + 1, right),
              reason: 'case $i, row $y: ${after[y]}');
        }
      }
    });

    test('has the same border on both sides after a reset in the text', () {
      const bold = Style(
        isBold: true,
        backgroundRgb: blue,
        border: Border.normal,
        width: 4,
        profile: ColorProfile.trueColor,
      );
      for (final (style, content) in [
        (bold, '\x1b[4mab'),
        (bold, '\x1b[4mab\x1b[0m'),
        (bold, '\x1b[4mab\x1b[m'),
        (bold, '\x1b[4mab\x1b[24m'),
        (bold, '\x1b[4mabcdef'),
        (bold, '\x1b[4mabcdef\x1b[0m'),
        (bold.withWordWrap(true), '\x1b[4mabc def\x1b[0m'),
        (bold.withWordWrap(true), '\x1b[4mabcdef\x1b[0m'),
      ]) {
        for (final line in style.render(content).split('\n')) {
          final cells = _looks(line);
          expect(cells.first.$2, 'bold 48;2;0;0;255');
          expect(cells.last.$2, cells.first.$2, reason: line);
        }
      }
    });

    test('has the same corners on both sides of a title with a reset', () {
      const style = Style(
        isBold: true,
        backgroundRgb: blue,
        border: Border.normal,
        profile: ColorProfile.trueColor,
      );
      for (final title in ['\x1b[4mT\x1b[0m', '\x1b[4mlong title\x1b[0m']) {
        for (final box in [style, style.withBorderForeground(green)]) {
          final top =
              _looks(box.withBorderTitle(title).render('abcd').split('\n')[0]);
          expect(top.last, ('+', top.first.$2));
          expect(top.first.$2, startsWith('bold'));
        }
      }
      // A link in the title ends no style.
      const link = '\x1b]8;;u\x1b\\T\x1b]8;;\x1b\\';
      expect(style.withBorderTitle(link).render('ab').split('\n')[0],
          '\x1b[1m\x1b[48;2;0;0;255m+$link-+\x1b[0m');
    });

    test('adds nothing where the right border was right', () {
      const style = Style(isBold: true, border: Border.normal);
      const link = '\x1b]8;;u\x1b\\ab\x1b]8;;\x1b\\';
      expect(style.render('ab').split('\n')[1], '\x1b[1m|ab|\x1b[0m');
      expect(style.render(link).split('\n')[1], '\x1b[1m|$link|\x1b[0m');
      expect(style.render('\x1b[4mab').split('\n')[1],
          '\x1b[1m|\x1b[4mab\x1b[0m\x1b[1m|\x1b[0m');
      expect(
        const Style(border: Border.normal).render('\x1b[4mab\x1b[0m'),
        '+--+\n|\x1b[4mab\x1b[0m|\n+--+',
      );
    });

    test('writes the same bytes as before without text styling', () {
      const plain = Style(
        border: Border.normal,
        borderForeground: green,
        profile: ColorProfile.trueColor,
      );
      const open = '\x1b[38;2;0;255;0m';
      expect(
        plain.render('hi'),
        '$open+--+\x1b[0m\n$open|\x1b[0mhi$open|\x1b[0m\n$open+--+\x1b[0m',
      );
    });
  });

  group('a border title with styles of its own', () {
    const border = RgbColor(0, 0, 255);
    const blue = '\x1b[38;2;0;0;255m';
    const red = Style(foregroundRgb: RgbColor(255, 0, 0));
    late ColorProfile saved;
    setUp(() {
      saved = Style.defaultProfile;
      Style.defaultProfile = ColorProfile.trueColor;
    });
    tearDown(() => Style.defaultProfile = saved);

    final titles = {
      'a reset at its end': red.render(' Log '),
      'a reset in its middle': ' ${red.render('Lo')}g ',
      'a hyperlink': red.withHyperlink('https://example.com').render(' Log '),
    };
    const boxes = {
      'no text style': Style(border: Border.rounded, borderForeground: border),
      'a text style': Style(
          border: Border.rounded,
          borderForeground: border,
          foregroundRgb: RgbColor(0, 255, 0),
          isBold: true),
    };

    titles.forEach((titleName, title) => boxes.forEach((boxName, box) {
          test('$titleName, $boxName: the border keeps its colour', () {
            for (final align in Align.values) {
              final edge = box
                  .withBorderTitle(title, alignment: align)
                  .withWidth(14)
                  .render('x')
                  .split('\n')
                  .first;
              expect(stripAnsi(edge), hasLength(16));
              // The text style of the box lies under its border too.
              final corner = _looks(edge).first;
              expect(corner.$1, '╭');
              var seen = 0;
              for (final (char, look) in _looks(edge)) {
                if (!'╭─╮'.contains(char)) continue;
                expect(look, corner.$2, reason: '${align.name}: $char');
                seen++;
              }
              expect(seen, 11);
              expect(edge, contains(blue));
              final letter = _looks(edge).firstWhere((c) => c.$1 == 'L');
              expect(letter.$2, isNot(corner.$2), reason: align.name);
            }
          });
        }));

    test('a title that is cut keeps the colour of the corner', () {
      final edge = boxes['no text style']!
          .withBorderTitle(red.render(' much too long '))
          .withWidth(6)
          .render('x')
          .split('\n')
          .first;
      expect(stripAnsi(edge), '╭ much ╮');
      expect(_looks(edge).first, ('╭', '38;2;0;0;255'));
      expect(_looks(edge).last, ('╮', _looks(edge).first.$2));
    });

    test('compound resets and open styles after a reset keep the edge clean',
        () {
      const bgOnly = Style(
        border: Border.rounded,
        borderBackground: RgbColor(255, 255, 0),
      );
      const adaptive = Style(
        border: Border.rounded,
        adaptiveBorderForeground: AdaptiveColor(
          light: RgbColor(10, 20, 30),
          dark: border,
        ),
      );
      const complete = Style(
        border: Border.rounded,
        borderForegroundComplete: CompleteColor(
          trueColor: border,
          ansi256: 21,
          ansi: 4,
        ),
      );
      final cases = <(String, Style, String)>[
        ('bare ESC[m', boxes['no text style']!, '\x1b[31m Log \x1b[m'),
        ('reset after code', boxes['no text style']!, '\x1b[31;0m Log '),
        (
          'trailing empty param',
          boxes['no text style']!,
          '\x1b[31m Log \x1b[31;m',
        ),
        (
          'reset after 256 colour',
          boxes['no text style']!,
          '\x1b[38;5;196;0m Log ',
        ),
        (
          'several resets',
          boxes['no text style']!,
          '${red.render('A')} ${red.render('B')}',
        ),
        ('wide title', boxes['no text style']!, red.render(' 日本 ')),
        ('ESC[0;31m on bg-only border', bgOnly, '\x1b[0;31m Log '),
        ('ESC[0;41m on fg border', boxes['no text style']!, '\x1b[0;41m Log '),
        ('ESC[0;1m on fg border', boxes['no text style']!, '\x1b[0;1m Log '),
        (
          'reset then open underline',
          boxes['no text style']!,
          '\x1b[31mA\x1b[0m\x1b[4mB',
        ),
        (
          'reset then default fg and underline colour',
          boxes['no text style']!,
          '\x1b[31m Log \x1b[0m\x1b[39;59m',
        ),
        (
          'reset then default fg',
          boxes['no text style']!,
          '\x1b[31m Log \x1b[0m\x1b[39m',
        ),
        (
          'reset then 39;59 then open bg with text style',
          boxes['a text style']!,
          '\x1b[0m\x1b[39;59m\x1b[41m Log ',
        ),
        (
          'reset then 39 then open bg with text style',
          boxes['a text style']!,
          '\x1b[0m\x1b[39m\x1b[41m Log ',
        ),
        (
          'ESC[0;41m with text style',
          boxes['a text style']!,
          '\x1b[0;41m Log '
        ),
        (
          'BEL hyperlink with reset',
          boxes['no text style']!,
          '\x1b]8;;https://e.x\x07\x1b[31m Log \x1b[0m\x1b]8;;\x07',
        ),
        (
          'reset then unfinished CSI',
          boxes['no text style']!,
          '\x1b[31m Log \x1b[0m\x1b[',
        ),
        (
          'very long title with reset',
          boxes['no text style']!,
          '${'\x1b[31m' * 2000} Log \x1b[0m',
        ),
        (
          'very long title with open style after reset',
          boxes['a text style']!,
          '\x1b[0m${'\x1b[41m' * 2000} Log ',
        ),
        ('adaptive border', adaptive, red.render(' Log ')),
        ('complete border', complete, red.render(' Log ')),
        (
          'sides off',
          boxes['no text style']!.withBorderSides(showLeft: false),
          red.render(' Log '),
        ),
      ];
      for (final (name, box, title) in cases) {
        for (final align in Align.values) {
          final lines = box
              .withBorderTitle(title, alignment: align)
              .withWidth(14)
              .render('x')
              .split('\n');
          final expectedLook = _looks(lines.last).first.$2;
          expect(expectedLook, isNotEmpty, reason: name);
          for (final (char, look) in _looks(lines.first)) {
            if (!'╭─╮'.contains(char)) continue;
            expect(look, expectedLook, reason: '$name (${align.name}): $char');
          }
        }
      }
      // Adaptive border keeps its colour on light backgrounds too.
      final savedDark = Style.hasDarkBackground;
      addTearDown(() => Style.hasDarkBackground = savedDark);
      Style.hasDarkBackground = false;
      final lightLines = adaptive
          .withBorderTitle(red.render(' Log '))
          .withWidth(14)
          .render('x')
          .split('\n');
      expect(_looks(lightLines.last).first.$2, '38;2;10;20;30');
      for (final (char, look) in _looks(lightLines.first)) {
        if (!'╭─╮'.contains(char)) continue;
        expect(look, '38;2;10;20;30', reason: 'light adaptive: $char');
      }
      Style.hasDarkBackground = savedDark;

      // Per-profile border colour (16-colour) and margins also keep the edge.
      Style.defaultProfile = ColorProfile.ansi;
      final ansiLines = complete
          .withBorderTitle(red.render(' Log '))
          .withMargin(const EdgeInsets.all(1))
          .withMarginBackground(const RgbColor(10, 10, 10))
          .withWidth(14)
          .render('x')
          .split('\n');
      final ansiExpected = _looks(ansiLines[ansiLines.length - 2])[1].$2;
      expect(ansiExpected, '34');
      for (final (char, look) in _looks(ansiLines[1])) {
        if (!'╭─╮'.contains(char)) continue;
        expect(look, ansiExpected, reason: 'ansi margin: $char');
      }
    });

    test('a wide title that is cut leaves no gap in the edge', () {
      const noBorderColor = Style(border: Border.rounded);
      const styledNoBorder = Style(
        border: Border.rounded,
        foregroundRgb: RgbColor(0, 255, 0),
        isBold: true,
      );
      for (final box in [
        noBorderColor,
        styledNoBorder,
        boxes['no text style']!,
        boxes['a text style']!,
      ]) {
        final hasBorderColor = box.borderForeground != null;
        for (final title in [
          '日本語',
          red.render('日本語'),
          if (hasBorderColor) '\x1b[0;41m日本語',
        ]) {
          for (final width in [0, 1, 2, 3, 4, 5, 6, 7, 8]) {
            for (final align in Align.values) {
              final lines = box
                  .withBorderTitle(title, alignment: align)
                  .withWidth(width)
                  .render('x')
                  .split('\n');
              expect(
                [for (final line in lines) getWidth(line)],
                [width + 2, width + 2, width + 2],
                reason: 'w=$width ${align.name} title=$title',
              );
              final expectedLook = _looks(lines.last).first.$2;
              for (final (char, look) in _looks(lines.first)) {
                if (!'╭─╮'.contains(char)) continue;
                expect(look, expectedLook,
                    reason: 'w=$width ${align.name} $char');
              }
            }
          }
        }
      }
      for (final title in ['日本語', red.render('日本語')]) {
        for (final (align, edge) in [
          (Align.left, '╭日本─╮'),
          (Align.center, '╭日本─╮'),
          (Align.right, '╭─日本╮'),
        ]) {
          final box = boxes['no text style']!
              .withBorderTitle(title, alignment: align)
              .withWidth(5);
          expect(stripAnsi(box.render('x')).split('\n'),
              [edge, '│x    │', '╰─────╯']);
        }
      }
    });

    test('without a reset, the bytes stay as they were', () {
      const link = '\x1b]8;;https://e.x\x1b\\ L \x1b]8;;\x1b\\';
      const linkWithZero = '\x1b]8;;https://e.x/\x1b[0m\x1b\\ L \x1b]8;;\x1b\\';
      const text = '\x1b[1m\x1b[38;2;0;255;0m';
      String top(Style box, String title, Align align) => box
          .withBorderTitle(title, alignment: align)
          .withWidth(9)
          .render('x')
          .split('\n')
          .first;
      final [plain, styled] = boxes.values.toList();
      final longNoReset = '${'\x1b[31m' * 2000} L ';
      for (final (box, title, align, bytes) in [
        (plain, ' L ', Align.left, '$blue╭ L ──────╮\x1b[0m'),
        (plain, ' L ', Align.center, '$blue╭─── L ───╮\x1b[0m'),
        (plain, ' L ', Align.right, '$blue╭────── L ╮\x1b[0m'),
        (plain, link, Align.left, '$blue╭$link──────╮\x1b[0m'),
        (plain, linkWithZero, Align.left, '$blue╭$linkWithZero──────╮\x1b[0m'),
        (plain, '\x1b[1m L ', Align.left, '$blue╭\x1b[1m L ──────╮\x1b[0m'),
        (
          plain,
          '\x1b[38;5;0m L ',
          Align.left,
          '$blue╭\x1b[38;5;0m L ──────╮\x1b[0m',
        ),
        (
          plain,
          '\x1b[38;2;0;0;0m L ',
          Align.left,
          '$blue╭\x1b[38;2;0;0;0m L ──────╮\x1b[0m',
        ),
        (
          plain,
          '\x1b[48;5;0m L ',
          Align.left,
          '$blue╭\x1b[48;5;0m L ──────╮\x1b[0m',
        ),
        (
          plain,
          '\x1b[48;2;0;0;0m L ',
          Align.left,
          '$blue╭\x1b[48;2;0;0;0m L ──────╮\x1b[0m',
        ),
        (
          plain,
          '\x1b[1;38;5;0m L ',
          Align.left,
          '$blue╭\x1b[1;38;5;0m L ──────╮\x1b[0m',
        ),
        (
          plain,
          '\x1b[4:0m L ',
          Align.left,
          '$blue╭\x1b[4:0m L ──────╮\x1b[0m',
        ),
        (
          plain,
          '\x1b[>0m L ',
          Align.left,
          '$blue╭\x1b[>0m L ──────╮\x1b[0m',
        ),
        (
          plain,
          '\x1b[0 m L ',
          Align.left,
          '$blue╭\x1b[0 m L ──────╮\x1b[0m',
        ),
        (
          plain,
          '\x1b[+0m L ',
          Align.left,
          '$blue╭\x1b[+0m L ──────╮\x1b[0m',
        ),
        (
          plain,
          '\x1b[39m L ',
          Align.left,
          '$blue╭\x1b[39m L ──────╮\x1b[0m',
        ),
        (
          plain,
          '\x1b[39;59m L ',
          Align.left,
          '$blue╭\x1b[39;59m L ──────╮\x1b[0m',
        ),
        (
          plain,
          '\x1b[0',
          Align.left,
          '$blue╭\x1b[0───────╮\x1b[0m',
        ),
        (
          plain,
          '\x1b]8;;u',
          Align.left,
          '$blue╭\x1b]8;;u────╮\x1b[0m',
        ),
        (
          plain,
          '\x1b[0\x1b[31m L ',
          Align.left,
          '$blue╭\x1b[0\x1b[31m L ────╮\x1b[0m',
        ),
        (
          plain,
          longNoReset,
          Align.left,
          '$blue╭$longNoReset──────╮\x1b[0m',
        ),
        (const Style(border: Border.rounded), ' L ', Align.left, '╭ L ──────╮'),
        (
          const Style(
            border: Border.rounded,
            borderForegroundComplete: CompleteColor(ansi: 4),
          ),
          red.render(' L '),
          Align.left,
          '╭${red.render(' L ')}──────╮',
        ),
        (
          styled,
          ' L ',
          Align.left,
          '$text$blue╭ L ──────╮\x1b[0m$text\x1b[0m\x1b[0m'
        ),
        (
          styled,
          '\x1b[>0m L ',
          Align.left,
          '$text$blue╭\x1b[>0m L ──────╮\x1b[0m$text\x1b[0m\x1b[0m'
        ),
      ]) {
        expect(top(box, title, align), bytes, reason: '$title, ${align.name}');
      }
    });
  });
}

/// Every character of [line] with its bold, colours and underline.
List<(String, String)> _looks(String line) {
  var bold = '', fg = '', bg = '', under = '';
  final cells = <(String, String)>[];
  final pattern =
      RegExp('\x1b\\[([0-9;:]*)m|\x1b\\][^\x1b\x07]*(?:\x07|\x1b\\\\)|(.)');
  for (final match in pattern.allMatches(line)) {
    if (match[2] case final char?) {
      final look = [bold, fg, bg, under].where((part) => part != '');
      cells.add((char, look.join(' ')));
      continue;
    }
    final raw = match[1];
    if (raw == null) continue;
    final parts = raw.isEmpty ? const ['0'] : raw.split(';');
    for (var i = 0; i < parts.length;) {
      final part = parts[i];
      final code = part.isEmpty ? 0 : int.tryParse(part);
      if (code == 38 || code == 48 || code == 58) {
        final mode = i + 1 < parts.length ? int.tryParse(parts[i + 1]) : null;
        final span = mode == 2 ? 5 : (mode == 5 ? 3 : 2);
        if (i + span <= parts.length) {
          final value = parts.sublist(i, i + span).join(';');
          if (code == 38) fg = value;
          if (code == 48) bg = value;
        }
        i += span;
        continue;
      }
      i++;
      switch (code) {
        case 0:
          bold = fg = bg = under = '';
        case 1:
          bold = 'bold';
        case 4:
          under = 'underline';
        case 22:
          bold = '';
        case 24:
          under = '';
        case 39:
          fg = '';
        case 49:
          bg = '';
        case final c? when (c >= 30 && c <= 37) || (c >= 90 && c <= 97):
          fg = '$c';
        case final c? when (c >= 40 && c <= 47) || (c >= 100 && c <= 107):
          bg = '$c';
      }
    }
  }
  return cells;
}
