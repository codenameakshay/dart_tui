// Style.render: styles that span lines, and sizes below zero.
import 'dart:math';

import 'package:dart_tui/dart_tui.dart';
import 'package:test/test.dart';

const _blue = RgbColor(0, 0, 255);
const _blueOpen = '\x1b[38;2;0;0;255m';
const _reset = '\x1b[0m';

void main() {
  setUp(() {
    final profile = Style.defaultProfile;
    Style.defaultProfile = ColorProfile.trueColor;
    addTearDown(() => Style.defaultProfile = profile);
  });

  group('a style that spans lines', () {
    test('keeps its colour on wrapped lines inside a coloured border', () {
      final lines = const Style(
        wordWrap: true,
        width: 5,
        border: Border.normal,
        borderForeground: _blue,
      ).render('\x1b[31mhello world\x1b[0m').split('\n');
      const side = '$_blueOpen|$_reset';
      expect(lines[1], '$side\x1b[31mhello$_reset$side');
      expect(lines[2], '$side\x1b[31mworld$_reset$side');
    });

    test('does not colour a plain border or margin', () {
      final out = const Style(
        wordWrap: true,
        width: 5,
        border: Border.normal,
        margin: EdgeInsets.all(1),
      ).render('\x1b[41mhello world');
      expect(out.split('\n'), [
        '         ',
        ' +-----+ ',
        ' |\x1b[41mhello$_reset| ',
        ' |\x1b[41mworld$_reset| ',
        ' +-----+ ',
        '         ',
      ]);
    });

    test('keeps its colour next to a margin background', () {
      final lines = const Style(
        wordWrap: true,
        width: 5,
        margin: EdgeInsets.only(left: 1),
        marginBackground: _blue,
      ).render('\x1b[31mhello world\x1b[0m').split('\n');
      expect(lines[1], contains('\x1b[31mworld$_reset'));
    });

    test('keeps its link and colour after a line that was cut', () {
      const link = '\x1b]8;;https://example.com\x1b\\';
      const closeLink = '\x1b]8;;\x1b\\';
      expect(
        const Style(width: 3).render('$link\x1b[31mabcdef\ngh'),
        '$link\x1b[31mabc$_reset$closeLink\n'
        '$link\x1b[31mgh $_reset$closeLink',
      );
    });

    test('changes in the part of a line that was cut still count', () {
      const style = Style(width: 3);
      expect(
        style.render('\x1b[31mabcd\x1b[32mef\ngh'),
        '\x1b[31mabc$_reset\n\x1b[31m\x1b[32mgh $_reset',
      );
      expect(
        style.render('\x1b[31mabcdef\x1b[0m\ngh'),
        '\x1b[31mabc$_reset\ngh ',
      );
    });

    test('keeps its colour when a wide character does not fit', () {
      expect(
        const Style(wordWrap: true, width: 1).render('\x1b[31m界a$_reset'),
        '\x1b[31m$_reset \n\x1b[31ma$_reset',
      );
    });

    test('trailing spaces do not wrap into an extra blank line', () {
      const style = Style(wordWrap: true, width: 5);
      expect(style.render('abcde '), 'abcde');
      expect(style.render('\x1b[31mabcde $_reset'), '\x1b[31mabcde$_reset');
    });
  });

  group('a frame around styled text', () {
    test('keeps the outer style on its right side', () {
      const bg = '\x1b[48;5;4m';
      expect(
        const Style(background256: 4, border: Border.normal)
            .render('\x1b[1mhi\x1b[22m')
            .split('\n')[1],
        '$bg|\x1b[1mhi\x1b[22m$_reset$bg|$_reset',
      );
      expect(
        const Style(background256: 4, margin: EdgeInsets.only(right: 1))
            .render('\x1b[31mhi'),
        '$bg\x1b[31mhi$_reset$bg $_reset',
      );
    });

    test('keeps the outer background right of a line that was cut', () {
      const bg = '\x1b[48;5;4m';
      const style = Style(background256: 4, border: Border.normal, width: 3);
      for (final (open, close) in [
        ('\x1b[1m', '\x1b[22m'),
        ('\x1b[31m', '\x1b[39m'),
      ]) {
        expect(
          style.render('${open}ab$close\nabcdef').split('\n')[2],
          '$bg|$open${close}abc$_reset$bg$_reset$bg|$_reset',
        );
      }
      // A full reset in the text, or a cut inside its style, ends the outer
      // style too. The right border starts it again.
      expect(
        style.render('\x1b[1mab$_reset\nabcdef').split('\n').sublist(1, 3),
        ['$bg|\x1b[1mab$_reset $bg|$_reset', '$bg|abc|$_reset'],
      );
      expect(
        style.render('\x1b[1mabc${_reset}def').split('\n')[1],
        '$bg|\x1b[1mabc$_reset$bg|$_reset',
      );
    });

    test('keeps the outer background where a wide character did not fit', () {
      const style = Style(background256: 4, width: 3);
      expect(
        style.render('\x1b[1mab\x1b[22m\n界界').split('\n')[1],
        contains('界$_reset\x1b[48;5;4m '),
      );
      expect(
        const Style(
          background256: 4,
          border: Border.normal,
          width: 1,
          wordWrap: true,
        ).render('\x1b[1m界').split('\n')[1],
        endsWith('$_reset\x1b[48;5;4m |$_reset'),
      );
    });

    test('closes lines that end in CRLF', () {
      expect(
        const Style(border: Border.normal).render('\x1b[31mab\r\ncd'),
        '+--+\n|\x1b[31mab\r$_reset|\n|\x1b[31mcd$_reset|\n+--+',
      );
    });

    test('fills the rows added by height with the margin background', () {
      const style = Style(
        height: 2,
        margin: EdgeInsets.only(left: 1),
        marginBackground: _blue,
      );
      final plain = style.render('ab').split('\n');
      final styled = style.render('\x1b[31mab$_reset').split('\n');
      expect(styled[1], plain[1]);
    });

    test('does not leak a style opened by a border character', () {
      final out = const Style(
        border: Border(
          enabled: true,
          topLeft: '+',
          topRight: '+',
          bottomLeft: '+',
          bottomRight: '+',
          horizontal: '-',
          vertical: '\x1b[32m|',
        ),
      ).render('\x1b[1mhi$_reset');
      expect(out, endsWith(_reset));
    });

    test('does not repeat every earlier colour on each line', () {
      final text = [
        for (var i = 0; i < 400; i++) '\x1b[3${i % 8}mline $i\x1b[39m',
      ].join('\n');
      for (final style in const [
        Style(border: Border.normal),
        Style(width: 4),
      ]) {
        final lines = style.render(text).split('\n');
        expect(lines.map((line) => line.length), everyElement(lessThan(600)));
        final last = lines.lastWhere((line) => line.contains('line'));
        final open = last.substring(0, last.indexOf('line'));
        expect(open, endsWith('\x1b[37m'));
      }
    });
  });

  group('a style that wraps does not run into the padding', () {
    const go = '\x1b[4mgo$_reset';
    const now = '\x1b[4mnow$_reset';
    const text = 'x \x1b[4mgo now$_reset y';

    test('without a border', () {
      expect(
        const Style(wordWrap: true, width: 6).render(text),
        'x $go  \n$now y ',
      );
    });

    test('inside a border', () {
      expect(
        const Style(wordWrap: true, width: 6, border: Border.normal)
            .render(text),
        '+------+\n|x $go  |\n|$now y |\n+------+',
      );
    });

    test('with horizontal padding', () {
      expect(
        const Style(
          wordWrap: true,
          width: 8,
          padding: EdgeInsets.symmetric(horizontal: 1),
        ).render(text),
        ' x $go   \n $now y  ',
      );
    });

    test('and the outer background still fills it', () {
      const bg = '\x1b[48;5;4m';
      expect(
        const Style(wordWrap: true, width: 6, background256: 4)
            .render(text)
            .split('\n')
            .first,
        '${bg}x $go$bg  $_reset',
      );
    });

    test('and a link and colour go on after the wrap', () {
      const open = '\x1b]8;;https://example.com\x1b\\\x1b[31m';
      const close = '$_reset\x1b]8;;\x1b\\';
      expect(
        const Style(wordWrap: true, width: 4).render('${open}go now$close'),
        '${open}go$close  \n${open}now$close ',
      );
    });

    test('on lines that end in CRLF', () {
      expect(
        const Style(wordWrap: true, width: 4).render('\x1b[41mab\r\ncd'),
        '\x1b[41mab\r$_reset  \n\x1b[41mcd$_reset  ',
      );
    });

    test('but without word wrap the output is unchanged', () {
      expect(
        const Style(width: 4).render('\x1b[41mab\ncd'),
        '\x1b[41mab  $_reset\n\x1b[41mcd  $_reset',
      );
    });
  });

  test('truncate closes a style when a code splits a grapheme', () {
    expect(truncate('\x1b[31m1\x1b[1m\ufe0f\u20e3', 1), endsWith(_reset));
  });

  test('styling changes no layout, and a frame changes no content', () {
    final random = Random(7);
    const words = ['a', 'to', 'hello', '界', '🙂🙂', 'wrapping', '', '\n'];
    const codes = ['\x1b[31m', '\x1b[1;44m', '\x1b[0m', '\x1b[4:3m', ''];
    for (var i = 0; i < 2000; i++) {
      final plain = StringBuffer();
      final styled = StringBuffer();
      for (var word = random.nextInt(8); word >= 0; word--) {
        final text = words[random.nextInt(words.length)];
        plain.write('$text ');
        styled
          ..write(codes[random.nextInt(codes.length)])
          ..write('$text ')
          ..write(codes[random.nextInt(codes.length)]);
      }
      final style = Style(
        width: random.nextBool() ? random.nextInt(12) : null,
        height: random.nextBool() ? random.nextInt(5) : null,
        wordWrap: random.nextBool(),
        align: Align.values[random.nextInt(3)],
      );
      final open = style.render('$styled');
      final reason = 'case $i: ${style.width}x${style.height} $styled';
      expect(stripAnsi(open), style.render('$plain'), reason: reason);

      if (style.height == 0) continue;
      final framed = style
          .copyWith(border: Border.normal, borderForeground: _blue)
          .render('$styled')
          .split('\n');
      const side = '$_blueOpen|$_reset';
      expect(
        framed.sublist(1, framed.length - 1),
        [for (final line in open.split('\n')) '$side$line$side'],
        reason: reason,
      );
    }
  });

  group('a size below zero counts as 0', () {
    const text = 'ab cd\n\x1b[31mef\x1b[0m';
    for (final border in [Border.none, Border.normal]) {
      for (final align in Align.values) {
        for (final wordWrap in [false, true]) {
          final style = Style(border: border, align: align, wordWrap: wordWrap);
          test('${border.enabled ? 'border' : 'no border'}, $align, $wordWrap',
              () {
            for (final n in [-1, -2, -50]) {
              expect(style.withHeight(n).render(text),
                  style.withHeight(0).render(text));
              expect(style.withMaxHeight(n).render(text),
                  style.withMaxHeight(0).render(text));
              expect(style.withWidth(n).render(text),
                  style.withWidth(0).render(text));
              expect(style.withMaxWidth(n).render(text),
                  style.withMaxWidth(0).render(text));
              expect(style.withPadding(EdgeInsets.all(n)).render(text),
                  style.render(text));
              expect(style.withMargin(EdgeInsets.all(n)).render(text),
                  style.render(text));
            }
          });
        }
      }
    }

    test('a bordered child in a one-row pane keeps its width', () {
      const h = 1;
      const style = Style(border: Border.normal, height: h - 2);
      expect(style.render('text'), '+----+\n+----+');
      expect(style.withWidth(6).render('text'), '+------+\n+------+');
      expect(style.withWidth(6).withBorderTitle('T').render(''),
          '+T-----+\n+------+');
      expect(const Style(border: Border.normal, maxHeight: 0).render('ab'),
          '+--+\n+--+');
      expect(style.withBorder(Border.none).render('text'), '');
    });

    test('one negative side does not make the blank rows narrower', () {
      expect(
        const Style(padding: EdgeInsets.only(top: 1, left: -2)).render('abcd'),
        '    \nabcd',
      );
      expect(
        const Style(margin: EdgeInsets.only(top: 1, left: -2)).render('abcd'),
        '    \nabcd',
      );
    });

    test('negative padding does not widen the wrap', () {
      expect(
        const Style(
          width: 5,
          wordWrap: true,
          padding: EdgeInsets.only(left: -3),
        ).render('abc defg'),
        'abc  \ndefg ',
      );
    });
  });
}
