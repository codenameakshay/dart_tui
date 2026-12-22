import 'dart:math';

import 'package:dart_tui/dart_tui.dart';
import 'package:test/test.dart';

const _red = '\x1b[31m';
const _bold = '\x1b[1m';
const _off = '\x1b[0m';
const _link = '\x1b]8;;https://dart.dev\x1b\\';
const _unlink = '\x1b]8;;\x1b\\';
const _mark = Style(isReverse: true, profile: ColorProfile.noColor);

List<String> _rows(ViewportModel v) => v.view().content.split('\n');

ViewportModel _view(String content, int width,
        {int height = 99, bool softWrap = false}) =>
    ViewportModel(
      content: content,
      width: width,
      height: height,
      softWrap: softWrap,
      highlightStyle: _mark,
      selectedHighlightStyle: _mark,
    );

void main() {
  group('escape sequences', () {
    test('are kept whole, and take no cells', () {
      expect(_rows(_view('${_bold}hello$_off', 20)), ['${_bold}hello$_off']);
      expect(_rows(_view('${_bold}hello$_off', 3, softWrap: true)),
          ['${_bold}hel$_off', '${_bold}lo$_off']);
    });

    test('keep the style over a soft wrap, and close it on every row', () {
      final v = _view('ab ${_red}cdefgh$_off ij', 5, softWrap: true);
      expect(_rows(v), ['ab ${_red}cd$_off', '${_red}efgh$_off ', 'ij']);
      expect(v.totalLines, 3);
    });

    test('keep a hyperlink over a soft wrap and a sideways scroll', () {
      const content = 'go ${_link}there$_unlink now';
      expect(_rows(_view(content, 5, softWrap: true)), [
        'go ${_link}th$_unlink',
        '${_link}ere$_unlink n',
        'ow',
      ]);
      expect(_rows(_view(content, 3).scrollRight(5)), ['${_link}ere$_unlink']);
    });

    test('count as nothing in a sideways scroll', () {
      final v = _view('${_red}0123456789$_off tail', 4);
      expect(_rows(v), ['${_red}0123$_off']);
      expect(_rows(v.scrollRight(3)), ['${_red}3456$_off']);
      expect(_rows(v.scrollRight(8)), ['${_red}89$_off t']);
      expect(_rows(v.scrollRight(99)), ['tail']);
      expect(v.scrollRight(99).xOffset, 11);
    });

    test('left open go on in the next line, but not in the gutter', () {
      final v = ViewportModel(
        content: '${_red}one\ntwo\n\nthree$_off four',
        width: 20,
        height: 2,
        gutterBuilder: (c) => '${c.index} ',
      );
      expect(_rows(v), ['0 ${_red}one$_off', '1 ${_red}two$_off']);
      expect(_rows(v.scrollTo(2)), ['2 ', '3 ${_red}three$_off four']);
    });

    test('that end a style one by one do not pile up', () {
      final v = _view(
          List.filled(3000, '${_red}a\x1b[39m\x1b[1;4mb\x1b[22m c\x1b[24m d')
              .join('\n'),
          20,
          height: 2);
      expect(_rows(v.scrollTo(2990)).last,
          '${_red}a\x1b[39m\x1b[1;4mb\x1b[22m c\x1b[24m d$_off');
    });

    test('carry only the styles that are still on', () {
      for (final (codes, open) in [
        ('\x1b[1m\x1b[31m', '\x1b[1;31m'),
        ('\x1b[31;1;42m\x1b[39;22m', '\x1b[42m'),
        ('\x1b[38;5;0m\x1b[2;4m\x1b[92m', '\x1b[92;2;4m'),
        ('\x1b[1;38;2;0;22;0m\x1b[7;27m', '\x1b[1;38;2;0;22;0m'),
        ('\x1b[4:3m\x1b[58;5;1m\x1b[53m\x1b[55;59m', '\x1b[4:3m'),
        ('\x1b[38:2::1:2:3m\x1b[9m\x1b[29m', '\x1b[38:2::1:2:3m'),
        ('\x1b[1m\x1b[0;3m', '\x1b[3m'),
        ('\x1b[1m\x1b[m', ''),
      ]) {
        final v = _view('${codes}x\ny', 9);
        expect(_rows(v).last, open.isEmpty ? 'y' : '${open}y$_off',
            reason: codes.replaceAll('\x1b', 'E'));
      }
    });

    test('split open styles that are too long for tmux in one sequence', () {
      // tmux 3.4 ignores one with more than 63 characters or 23 numbers.
      const colours = '38;2;200;100;100;48;2;100;100;200;58;2;200;200;100';
      String open(String codes) =>
          _rows(_view('\x1b[${codes.replaceAll(';;', 'm\x1b[')}mx\ny', 9))
              .last
              .split('y')
              .first;
      // Exactly 63 and 64 characters.
      const most = '1;3;4;5;7;53;$colours', over = '1;3;4;5;7;8;9;$colours';
      expect((most.length, over.length), (63, 64));
      expect(open('1;3;4;5;7;53;;$colours'), '\x1b[${most}m');
      expect(open('1;3;4;5;7;8;9;;$colours'), startsWith('\x1b[1m\x1b[3m'));
      const at = '1;3;4:3;7;9;53'; // 65 with the colours.
      expect(
        open('$at;;$colours'),
        '\x1b[1m\x1b[3m\x1b[4:3m\x1b[7m\x1b[9m\x1b[53m'
        '\x1b[38;2;200;100;100m\x1b[48;2;100;100;200m\x1b[58;2;200;200;100m',
      );
      // Short, but 23 and 24 numbers.
      const numbers = '38;2;0;0;1;48;2;0;0;1;58;2;0;0;1;1;2;3;4;5;7;8;9';
      expect(open(numbers), '\x1b[${numbers}m');
      expect(open('$numbers;;53'), startsWith('\x1b[38;2;0;0;1m\x1b[48;'));
    });

    test('that are cut off cannot swallow what comes after the row', () {
      for (final junk in ['\x1b', '\x1bO']) {
        for (final softWrap in [false, true]) {
          final out =
              _rows(_view('${_red}ab$junk', 9, softWrap: softWrap)).single;
          expect(out, '${_red}ab$_off');
        }
      }
    });

    test('that are cut off include double-ESC and incomplete ESC nF sequences',
        () {
      for (final junk in ['\x1b\x1b', '\x1b(', '\x1b)', '\x1b#', '\x1b((']) {
        for (final softWrap in [false, true]) {
          final out =
              _rows(_view('${_red}ab$junk', 9, softWrap: softWrap)).single;
          expect(out, '${_red}ab$_off');
        }
      }
    });

    test('do not leave stray codes on ASCII lines scrolled out of view', () {
      final v = ViewportModel(
        content: '${_red}0123456789\nabc\nabé$_off',
        width: 4,
        height: 3,
        softWrap: false,
      ).scrollRight(5);
      expect(_rows(v), ['${_red}5678$_off', '', '']);
    });

    test('do not emit stray codes before a soft-wrap boundary', () {
      expect(
        _rows(_view('ab${_red}cd$_off', 2, softWrap: true)),
        ['ab', '${_red}cd$_off'],
      );
      expect(
        _rows(_view('ab${_link}cd$_unlink', 2, softWrap: true)),
        ['ab', '${_link}cd$_unlink'],
      );
    });

    test('do not emit stray codes before a horizontal slice boundary', () {
      expect(_rows(_view('ab${_red}cd$_off', 2)), ['ab']);
      expect(_rows(_view('ab${_link}cd$_unlink', 2)), ['ab']);
    });

    test('do not emit stray codes when a styled wide character overflows width',
        () {
      expect(_rows(_view('$_red日$_off', 1)), ['']);
    });

    test('do not emit stray codes on a line that resets inherited style', () {
      expect(
        _rows(_view('${_red}first\n${_off}second', 10, softWrap: true)),
        ['${_red}first$_off', 'second'],
      );
    });

    test('do not emit stray codes on an escape-only line', () {
      expect(
        _rows(_view('a\n$_red\nb$_off', 10, softWrap: true)),
        ['a', '', '${_red}b$_off'],
      );
    });

    test('do not stop a line style in a wrapped row', () {
      final v = ViewportModel(
        content: '${_red}abcdef$_off',
        width: 3,
        height: 2,
        lineStyleBuilder: (_) =>
            const Style(isDim: true, profile: ColorProfile.noColor),
      );
      expect(_rows(v),
          ['\x1b[2m${_red}abc$_off$_off', '\x1b[2m${_red}def$_off$_off']);
    });
  });

  test('styled text has the rows and columns of the same plain text', () {
    final random = Random(6);
    const parts = [
      'a',
      'word',
      ' ',
      '日本',
      '👩‍👩‍👧',
      'e\u0301',
      '-',
      '👍🏽',
      '42 '
    ];
    const codes = [_red, _bold, _off, _link, _unlink, '\x1b[38;5;0m'];
    for (var round = 0; round < 400; round++) {
      final plain = StringBuffer();
      final styled = StringBuffer();
      for (var i = random.nextInt(30); i >= 0; i--) {
        final part =
            random.nextInt(8) == 0 ? '\n' : parts[random.nextInt(parts.length)];
        plain.write(part);
        while (random.nextInt(3) == 0) {
          styled.write(codes[random.nextInt(codes.length)]);
        }
        styled.write(part);
      }
      final width = 2 + random.nextInt(12);
      final x = random.nextInt(14);
      for (final softWrap in [false, true]) {
        final a = _view('$plain', width, softWrap: softWrap).scrollRight(x);
        final b = _view('$styled', width, softWrap: softWrap).scrollRight(x);
        final reason = '$round: $width, $x, $softWrap, ${[plain, styled]}';
        expect(stripAnsi(b.view().content), a.view().content, reason: reason);
        expect(b.totalLines, a.totalLines, reason: reason);
        for (final row in _rows(b)) {
          expect(getWidth(row), lessThanOrEqualTo(width), reason: reason);
          // Nothing stays open at the end of a row.
          expect(balanced(row), isTrue, reason: '$reason: ${[row]}');
        }
        final found = b.withSearch('a');
        expect(found.highlights.length, a.withSearch('a').highlights.length);
        expect(
          stripAnsi(found.view().content),
          a
              .withSearch('a')
              .view()
              .content
              .replaceAll(RegExp('\x1b.[0-9]*m'), ''),
          reason: reason,
        );
      }
    }
  });

  group('highlights in styled text', () {
    test('search reads the text only, not the escape sequences', () {
      final v = _view('${_red}mad$_off man', 20).withSearch('m');
      expect(
          [for (final h in v.highlights) (h.start, h.end)], [(0, 1), (4, 5)]);
      expect(_view('${_red}x$_off', 9).withSearch('31').highlights, isEmpty);
    });

    test('a match over a change of style is found', () {
      final v = _view('${_red}wo${_off}rd', 9).withSearch('word');
      expect(v.highlights, hasLength(1));
      expect(_rows(v).single,
          '$_red${_mark.render('wo')}$_off${_mark.render('rd')}');
    });

    test('the style of the text goes on after a highlight', () {
      final v = _view('${_red}one two six$_off end', 20).withSearch('two');
      expect(
        _rows(v).single,
        '${_red}one $_off$_red${_mark.render('two')}$_off$_red six$_off end',
      );
    });

    test('stay on their text after a wrap and a sideways scroll', () {
      const content = '${_red}abc${_off}def${_bold}ghi$_off';
      final wrapped = _view(content, 5, softWrap: true).withSearch('efg');
      expect(_rows(wrapped), [
        '${_red}abc${_off}d${_mark.render('e')}',
        '${_mark.render('f')}$_bold${_mark.render('g')}$_off${_bold}hi$_off',
      ]);
      final scrolled = _view(content, 5).withSearch('efg');
      expect(scrolled.xOffset, 2);
      expect(stripAnsi(scrolled.view().content), 'cdefg');
      expect(_view(content, 3).withSearch('efg').xOffset, 4);
    });

    test('explicit ranges count graphemes without escape sequences', () {
      final v = _view('$_red日本$_off!', 9)
          .withHighlights([const ViewportHighlight(line: 0, start: 1, end: 3)]);
      expect(_rows(v).single,
          '$_red日$_off$_red${_mark.render('本')}$_off${_mark.render('!')}');
      expect(
        _view('${_red}ab$_off', 9).withHighlights(
            [const ViewportHighlight(line: 0, start: 0, end: 3)]).highlights,
        isEmpty,
      );
    });

    test('selected highlight takes precedence over an earlier overlapping one',
        () {
      final v = ViewportModel(
        content: 'abcdef',
        width: 20,
        height: 1,
        highlightStyle:
            const Style(isUnderline: true, profile: ColorProfile.noColor),
        selectedHighlightStyle: _mark,
      ).withHighlights(
        const [
          ViewportHighlight(line: 0, start: 0, end: 5),
          ViewportHighlight(line: 0, start: 2, end: 4),
        ],
        selectedIndex: 1,
      );
      expect(
        _rows(v).single,
        '\x1b[4mab$_off${_mark.render('cd')}\x1b[4me${_off}f',
      );
    });

    test('sideways scroll measures ANSI-split grapheme clusters by token', () {
      final v = _view('🇺$_red🇸', 2).scrollRight(2);
      expect(v.xOffset, 2);
      expect(_rows(v), ['$_red🇸$_off']);
    });

    test('search scroll measures ANSI-split grapheme clusters by token', () {
      final v = _view('🇺$_red🇸\n0123456789', 2).withSearch('🇸');
      expect(v.xOffset, 2);
      expect(_rows(v).first, '$_red${_mark.render('🇸')}$_off');
    });

    test('does not scroll past the selected match when height is non-positive',
        () {
      final zero = ViewportModel(
        content: 'match 0\nline 1\nline 2',
        width: 20,
        height: 0,
      ).withSearch('match');
      expect(zero.yOffset, 0);
      expect(stripAnsi(zero.resize(20, 1).view().content), 'match 0');

      final negative = ViewportModel(
        content: 'match 0\nline 1\nline 2',
        width: 20,
        height: -2,
      ).withSearch('match');
      expect(negative.yOffset, 0);
      expect(stripAnsi(negative.resize(20, 1).view().content), 'match 0');
    });
  });

  test('a wide character that the left edge cuts leaves a blank', () {
    final v = _view('日本語\nabcdef', 4);
    expect(_rows(v), ['日本', 'abcd']);
    expect(_rows(v.scrollRight(1)), [' 本', 'bcde']);
    expect(_rows(v.scrollRight(2)), ['本語', 'cdef']);
    expect(_rows(_view('$_red日本$_off', 3).scrollRight(1)), ['$_red 本$_off']);
    final marked = _view('日本語\nabcdef', 4).withHighlights(
        [const ViewportHighlight(line: 0, start: 1, end: 2)]).scrollRight(1);
    expect(_rows(marked).first, ' ${_mark.render('本')}');
  });

  group('resize', () {
    final text = List.generate(30, (i) => 'line $i ${'word ' * 8}').join('\n');

    test('keeps the text at the top when lines wrap in other places', () {
      final v =
          ViewportModel(content: text, width: 60, height: 10).scrollTo(12);
      final narrow = v.resize(20, 10);
      expect(narrow.totalLines, greaterThan(v.totalLines));
      expect(_rows(narrow).first, startsWith('line 12'));
      expect(_rows(narrow.resize(60, 10)).first, startsWith('line 12'));
    });

    test('stays inside the content, at any size', () {
      final v = ViewportModel(content: text, width: 60, height: 5).scrollTo(99);
      expect(v.atBottom, isTrue);
      final tall = v.resize(60, 25);
      expect((tall.yOffset, tall.atBottom), (5, true));
      expect(v.resize(60, 99).yOffset, 0);
      expect(v.resize(60, 5), same(v));
      for (final (w, h) in [(0, 0), (1, 1), (-1, 3), (3, -1)]) {
        final small = v.resize(w, h);
        expect(small.view, returnsNormally);
        expect(small.resize(60, 5).view, returnsNormally);
        expect(small.resize(60, 5).yOffset, inInclusiveRange(0, 25));
      }
      expect(ViewportModel().resize(3, 3).yOffset, 0);
    });

    test('keeps options, highlights and the clamped sideways scroll', () {
      final v = ViewportModel(
        content: '0123456789 match',
        width: 5,
        height: 1,
        softWrap: false,
        fillHeight: true,
        mouseWheelDelta: 7,
        gutterBuilder: (_) => '>',
      ).withSearch('match');
      expect(v.xOffset, 12);
      final wide = v.resize(12, 2);
      expect(wide.xOffset, 5);
      expect(wide.highlights, v.highlights);
      expect(wide.selectedHighlightIndex, 0);
      expect(wide.searchQuery, 'match');
      expect((wide.fillHeight, wide.softWrap, wide.mouseWheelDelta),
          (true, false, 7));
      expect(_rows(wide), hasLength(2));
    });

    test('handles negative width with softWrap false and a gutter', () {
      final small = ViewportModel(
        content: '0123456789',
        width: 5,
        height: 1,
        softWrap: false,
        gutterBuilder: (_) => '>',
      ).scrollRight(4).resize(-1, 3);
      expect(small.view().content, '');
      expect(small.resize(5, 1).view().content, '>4567');
    });
  });

  group('gutter', () {
    test('does not overflow with a blank when filling the width', () {
      final v = ViewportModel(
        content: '日本語',
        width: 2,
        height: 1,
        softWrap: false,
        gutterBuilder: (_) => '12',
      ).scrollRight(1);
      expect(v.view().content, '12');
    });

    test('does not emit stray codes when filling the width', () {
      final v = ViewportModel(
        content: '${_red}abc$_off',
        width: 2,
        height: 1,
        softWrap: false,
        gutterBuilder: (_) => '12',
      );
      expect(v.view().content, '12');
    });

    test('caches gutter width across rows during view()', () {
      var calls = 0;
      final v = ViewportModel(
        content: 'abcd\nefgh\nijkl\nmnop',
        width: 10,
        height: 4,
        softWrap: false,
        gutterBuilder: (c) {
          calls++;
          return '${c.index} ';
        },
      );
      calls = 0;
      expect(_rows(v), ['0 abcd', '1 efgh', '2 ijkl', '3 mnop']);
      expect(calls, inInclusiveRange(4, 12));
    });
  });
}

/// Whether [row] ends with no colour and no link open.
bool balanced(String row) {
  final sgr = RegExp('\x1b\\[([0-9;]*)m').allMatches(row).lastOrNull?[1];
  final link = RegExp('\x1b\\]8;;([^\x1b]*)').allMatches(row).lastOrNull?[1];
  return (sgr ?? '0') == '0' && (link ?? '').isEmpty;
}
