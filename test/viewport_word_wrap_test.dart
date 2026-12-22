import 'dart:math';

import 'package:dart_tui/dart_tui.dart';
import 'package:test/test.dart';

const _red = '\x1b[31m';
const _off = '\x1b[0m';
const _mark = Style(isReverse: true, profile: ColorProfile.noColor);

List<String> _rows(ViewportModel v) => v.view().content.split('\n');

ViewportModel _view(String content, int width,
        {int height = 999,
        bool wordWrap = true,
        bool softWrap = true,
        ViewportGutterBuilder? gutter}) =>
    ViewportModel(
      content: content,
      width: width,
      height: height,
      softWrap: softWrap,
      wordWrap: wordWrap,
      gutterBuilder: gutter,
      highlightStyle: _mark,
      selectedHighlightStyle: _mark,
    );

void main() {
  test('is off by default, and needs softWrap', () {
    expect(ViewportModel().wordWrap, isFalse);
    expect(_rows(_view('hello big world', 7, wordWrap: false)),
        ['hello b', 'ig worl', 'd']);
    final off = _view('hello big world', 7, softWrap: false);
    expect(_rows(off), ['hello b']);
    expect(_rows(off.scrollRight(6)), ['big wor']);
  });

  test('breaks at spaces, and cuts only words longer than the row', () {
    for (final (text, width, rows) in [
      ('hello big world', 9, ['hello big', 'world']),
      ('hello big world', 10, ['hello big ', 'world']),
      ('hello big world', 8, ['hello ', 'big ', 'world']),
      ('a incredible b', 5, ['a ', 'incre', 'dible', 'b']),
      ('incredible', 5, ['incre', 'dible']),
      ('incredibly x', 5, ['incre', 'dibly', 'x']),
      ('fits', 4, ['fits']),
      ('', 4, ['']),
      ('ab\n\ncd', 4, ['ab', '', 'cd']),
      ('a b c', 1, ['a', 'b', 'c']),
    ]) {
      expect(_rows(_view(text, width)), rows, reason: '"$text" at $width');
      // The same through the path for styled text.
      expect(_rows(_view('$text\x1b[0m', width)).map(stripAnsi).toList(), rows,
          reason: 'styled "$text" at $width');
    }
  });

  test('spaces at a break stay at the end, and are never wider than the row',
      () {
    for (final suffix in ['', '\x1b[0m']) {
      List<String> at(String text, int width) =>
          _rows(_view('$text$suffix', width)).map(stripAnsi).toList();
      expect(at('ab    cd', 4), ['ab  ', 'cd']);
      expect(at('abcd cd', 4), ['abcd', 'cd']);
      expect(at('abcd    ', 4), ['abcd']);
      expect(at('      cd', 4), ['    ', 'cd']);
      expect(at('  ab cd', 5), ['  ab ', 'cd']);
      expect(at('        ', 4), ['    ']);
    }
  });

  test('works with wide characters', () {
    expect(_rows(_view('日本 語 text', 6)), ['日本 ', '語 ', 'text']);
    expect(_rows(_view('ab 日本語', 5)), ['ab ', '日本', '語']);
    expect(_rows(_view('a 日本語', 5)), ['a ', '日本', '語']);
    expect(
        _rows(_view('ok 👩‍👩‍👧 e\u0301t', 5)), ['ok 👩‍👩‍👧', 'e\u0301t']);
  });

  test('keeps colours and links over a break', () {
    const open = '\x1b]8;;https://dart.dev\x1b\\';
    const close = '\x1b]8;;\x1b\\';
    expect(_rows(_view('go ${_red}far away$_off now', 6)),
        ['go ${_red}far$_off', '${_red}away$_off ', 'now']);
    expect(_rows(_view('see ${open}the docs$close!', 8)),
        ['see ${open}the $close', '${open}docs$close!']);
    // The break is in a word with two styles: the whole word moves.
    expect(
        _rows(_view('ab c${_red}d${_off}e', 5)), ['ab ', 'c${_red}d${_off}e']);
  });

  test('a style that starts at a space that is not drawn does not leak', () {
    expect(_rows(_view('abcd$_red ef$_off', 4)), ['abcd', '${_red}ef$_off']);
  });

  test('search and highlights go over a break and a space that is not drawn',
      () {
    final v = _view('abcd efgh ij', 4).withSearch('cd ef');
    expect(_rows(v), [
      'ab${_mark.render('cd')}',
      '${_mark.render('ef')}gh',
      'ij',
    ]);
    final far = _view('abcd efgh ij', 4, height: 1);
    expect(far.withSearch('ij').yOffset, 2);
    expect(far.withSearch('gh i').yOffset, 1);
    final styled = _view('ab$_red cd ef$_off', 4).withSearch('b cd e');
    expect(_rows(styled).map(stripAnsi), ['ab ', 'cd ', 'ef']);
    expect(
        '\x1b[7m'.allMatches(styled.view().content), hasLength(greaterThan(2)));
  });

  test('works with a gutter', () {
    final v = _view('one two three\nfour', 7,
        gutter: (c) => c.isSoftWrap ? '| ' : '${c.index} ');
    expect(_rows(v), ['0 one ', '| two ', '| three', '1 four']);
  });

  test('resize keeps the option and the text at the top', () {
    final text = List.generate(30, (i) => 'line $i ${'word ' * 8}').join('\n');
    final v = _view(text, 60, height: 5).scrollTo(12);
    final narrow = v.resize(13, 5);
    expect(narrow.wordWrap, isTrue);
    expect(_rows(narrow).first, startsWith('line 12'));
    expect(_rows(narrow.scrollBy(1)).first, 'word word ');
    expect(_rows(narrow.resize(60, 5)).first, startsWith('line 12'));
    expect(narrow.setContent('a b').wordWrap, isTrue);
  });

  test('random text: loses nothing, fits, and breaks only where it should', () {
    final random = Random(8);
    const words = [
      'a',
      'to',
      'word',
      'longerword',
      '日本',
      '文',
      '👩‍👩‍👧',
      'e\u0301',
      '-'
    ];
    const codes = [_red, '\x1b[1m', _off, '\x1b[39m', '\x1b[38;5;0m'];
    for (var round = 0; round < 1500; round++) {
      final ascii = random.nextBool();
      final plain = StringBuffer();
      final styled = StringBuffer();
      for (var i = random.nextInt(25); i >= 0; i--) {
        final part = random.nextInt(9) == 0
            ? '\n'
            : random.nextInt(5) < 2
                ? ' ' * (1 + random.nextInt(4))
                : words[random.nextInt(ascii ? 4 : words.length)];
        plain.write(part);
        if (random.nextInt(3) == 0) {
          styled.write(codes[random.nextInt(codes.length)]);
        }
        styled.write(part);
      }
      final text = '$plain';
      final width = 2 + random.nextInt(14);
      final reason = 'round $round, width $width: ${[text]}';
      final view = _view(text, width);
      final rows = _rows(view);

      // Styling changes nothing about the rows.
      final other = _view('$styled', width);
      expect(_rows(other).map(stripAnsi), rows, reason: reason);
      expect(other.totalLines, view.totalLines, reason: reason);
      for (final row in _rows(other)) {
        final last = RegExp('\x1b\\[([0-9;]*)m').allMatches(row).lastOrNull;
        expect(last?[1] ?? '0', '0', reason: '$reason: open in ${[row]}');
      }

      // Walk the text: every row is the next part of it.
      var at = 0;
      for (final (i, row) in rows.indexed) {
        expect(getWidth(row), lessThanOrEqualTo(width), reason: reason);
        expect(text.startsWith(row, at), isTrue, reason: '$reason, row $i');
        at += row.length;
        if (at == text.length) {
          expect(i, rows.length - 1, reason: reason);
          continue;
        }
        if (text[at] == '\n') {
          at++;
          continue;
        }
        // A soft wrap. Only spaces that do not fit may be skipped.
        final hidden = RegExp(' *').matchAsPrefix(text, at)!.end;
        if (hidden > at) {
          expect(getWidth(row), width, reason: '$reason, row $i');
          at = hidden;
          if (at < text.length && text[at] == '\n') at++;
        } else if (!row.endsWith(' ')) {
          // Cut in a word: it has no space before it in the row, and fills it.
          expect(row, isNot(contains(' ')), reason: '$reason, row $i');
          expect(getWidth(row), greaterThanOrEqualTo(width - 1),
              reason: '$reason, row $i');
        } else {
          // A break at a space: the next word would not have fit.
          final word = RegExp(r'[^ \n]*').matchAsPrefix(text, at)![0]!;
          expect(getWidth(row) + getWidth(word), greaterThan(width),
              reason: '$reason, row $i');
        }
      }
      expect(at, text.length, reason: reason);

      // A search finds and draws the same text as without word wrap.
      final query = words[random.nextInt(words.length)];
      final found = view.withSearch(query);
      expect(
          found.highlights.length,
          _view(text, width, wordWrap: false)
              .withSearch(query)
              .highlights
              .length,
          reason: reason);
      expect(_rows(found).map(stripAnsi), rows, reason: reason);
      final marked = RegExp('\x1b\\[7m(.*?)\x1b\\[0m')
          .allMatches(found.view().content)
          .map((m) => m[1]!)
          .join();
      expect(marked, query * found.highlights.length, reason: reason);
    }
  });
}
