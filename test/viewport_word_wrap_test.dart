import 'dart:math';

import 'package:characters/characters.dart';
import 'package:dart_tui/dart_tui.dart';
import 'package:test/test.dart';

const _red = '\x1b[31m';
const _off = '\x1b[0m';
const _open = '\x1b]8;;https://dart.dev\x1b\\';
const _open2 = '\x1b]8;;https://pub.dev\x1b\\';
const _close = '\x1b]8;;\x1b\\';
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

bool _balanced(String row) {
  final sgr = RegExp('\x1b\\[([0-9;]*)m').allMatches(row).lastOrNull?[1];
  final link = RegExp('\x1b\\]8;;([^\x1b]*)').allMatches(row).lastOrNull?[1];
  return (sgr ?? '0') == '0' && (link ?? '').isEmpty;
}

List<(int, int, int)> _ranges(ViewportModel v) =>
    [for (final h in v.highlights) (h.line, h.start, h.end)];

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
      expect(_rows(_view('$text$_off', width)).map(stripAnsi).toList(), rows,
          reason: 'styled "$text" at $width');
    }
  });

  test('spaces at a break stay at the end, and are never wider than the row',
      () {
    for (final suffix in ['', _off]) {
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

  test('only U+0020 spaces act as word-wrap breaks', () {
    expect(_rows(_view('ab\tcd', 4)), ['ab\tcd']);
    expect(_rows(_view('ab\u00a0cd', 4)), ['ab\u00a0c', 'd']);
    expect(_rows(_view('ab\u3000cd', 5)), ['ab\u3000c', 'd']);
  });

  test('zero-width characters and tabs after dropped spaces start a new row',
      () {
    expect(_rows(_view('abcd \t', 4)), ['abcd', '\t']);
    expect(_rows(_view('abcd \t', 4).withSearch('\t')),
        ['abcd', _mark.render('\t')]);
    expect(_rows(_view('abcd \t', 4).withSearch(' ')), ['abcd', '\t']);

    expect(_rows(_view('abcd \r\nefgh', 4)), ['abcd', '\r', 'efgh']);
    expect(_rows(_view('abcd \r\nefgh', 4).withSearch('\r')),
        ['abcd', _mark.render('\r'), 'efgh']);
    expect(_rows(_view('abcd \r\nefgh', 4).withSearch(' ')),
        ['abcd', '\r', 'efgh']);

    expect(_rows(_view('ab  \t  cd', 3)), ['ab ', '\t  ', 'cd']);

    final vs16Rows = _rows(_view('abcd $_off\ufe0f', 4));
    expect(vs16Rows, ['abcd', '\ufe0f']);
    for (final row in vs16Rows) {
      expect(getWidth(row), lessThanOrEqualTo(4));
    }

    expect(
        _rows(_view('abcd $_red\u0301$_off', 4)), ['abcd', '$_red\u0301$_off']);
    expect(_rows(_view('abcd $_red\u0301$_off', 4).withSearch('\u0301')),
        ['abcd', '$_red${_mark.render('\u0301')}$_off']);
    expect(_rows(_view('abcd $_red\u0301$_off', 4).withSearch(' ')),
        ['abcd', '$_red\u0301$_off']);

    expect(_rows(_view('abcd$_red \t$_off efgh', 4)),
        ['abcd', '$_red\t$_off ', 'efgh']);
  });

  test('keeps colours and links over a break', () {
    expect(_rows(_view('go ${_red}far away$_off now', 6)),
        ['go ${_red}far$_off', '${_red}away$_off ', 'now']);
    expect(_rows(_view('see ${_open}the docs$_close!', 8)),
        ['see ${_open}the $_close', '${_open}docs$_close!']);
    expect(
        _rows(_view('ab c${_red}d${_off}e', 5)), ['ab ', 'c${_red}d${_off}e']);
  });

  test('a style that starts at a space that is not drawn does not leak', () {
    expect(_rows(_view('abcd$_red ef$_off', 4)), ['abcd', '${_red}ef$_off']);
  });

  test('handles OSC 8 links and SGR styles around dropped spaces', () {
    expect(_rows(_view('${_open}abcd$_close ef', 4)),
        ['${_open}abcd$_close', 'ef']);
    expect(_rows(_view('${_open}abcd $_close ef', 4)),
        ['${_open}abcd$_close', 'ef']);
    expect(_rows(_view('${_red}abcd$_off ef', 4)), ['${_red}abcd$_off', 'ef']);

    expect(
        _rows(_view('abcd$_open ef$_close', 4)), ['abcd', '${_open}ef$_close']);
    expect(_rows(_view('abcd $_open ef$_close', 4)),
        ['abcd', '${_open}ef$_close']);

    expect(_rows(_view('abcd $_open $_close ef', 4)), ['abcd', 'ef']);
    expect(_rows(_view('abcd $_red $_off ef', 4)), ['abcd', 'ef']);

    expect(_rows(_view('${_open}abcd $_open2 ef$_close', 4)),
        ['${_open}abcd$_close', '${_open2}ef$_close']);

    expect(_rows(_view('abcd $_open \nnext$_close', 4)),
        ['abcd', '${_open}next$_close']);
    expect(_rows(_view('abcd $_red \nnext$_off', 4)),
        ['abcd', '${_red}next$_off']);

    final linked = _view('${_open}abcd efgh$_close', 4).withSearch('cd ef');
    final linkedRows = _rows(linked);
    expect(linkedRows, [
      '${_open}ab$_close$_open${_mark.render('cd')}$_close',
      '$_open${_mark.render('ef')}$_close${_open}gh$_close',
    ]);
    for (final row in linkedRows) {
      expect(_balanced(row), isTrue);
    }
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

  test(
      'scrolls to the drawn row when a selected highlight starts on a dropped space',
      () {
    final single = _view('abcd efgh', 4, height: 1).withSearch(' ef');
    expect(single.yOffset, 1);
    expect(_rows(single), ['${_mark.render('ef')}gh']);

    final multi =
        _view('0000\n1111\nabcd efgh', 4, height: 2).withSearch(' ef');
    expect(multi.yOffset, 2);
    expect(_rows(multi), ['abcd', '${_mark.render('ef')}gh']);

    expect(_view('abcd   efgh', 4, height: 1).withSearch('  ef').yOffset, 1);
    expect(
        _view('abcd efgh', 4, height: 1).scrollTo(1).withSearch(' ef').yOffset,
        1);

    final nav =
        _view('0000\nabcd efgh\nabcd efgh', 4, height: 1).withSearch(' ef');
    expect(nav.yOffset, 2);
    expect(nav.highlightNext().yOffset, 4);
    expect(nav.highlightNext().highlightPrevious().yOffset, 2);
    expect(nav.highlightPrevious().yOffset, 4);

    expect(_view('abcd   efgh', 4, height: 1).withSearch(' ').yOffset, 0);
    expect(_view('abcd   efgh', 4, height: 1).withSearch('  ').yOffset, 0);

    expect(_view('ab   cd', 4, height: 1).withSearch('  cd').yOffset, 0);
    expect(_view('ab   cd', 4, height: 1).withSearch(' cd').yOffset, 1);
  });

  test('works with a gutter', () {
    final v = _view('one two three\nfour', 7,
        gutter: (c) => c.isSoftWrap ? '| ' : '${c.index} ');
    expect(_rows(v), ['0 one ', '| two ', '| three', '1 four']);
  });

  test('handles non-positive widths and width 1 with wide characters', () {
    for (final width in [0, -1, -5]) {
      final v = _view('hello big world', width, height: 5);
      expect(v.view().content, '', reason: 'width $width');
      final wide = v.resize(6, 5);
      expect(wide.wordWrap, isTrue, reason: 'width $width');
      expect(_rows(wide), ['hello ', 'big ', 'world'], reason: 'width $width');
    }

    expect(_rows(_view('a 日本 b', 1)), ['a', '日', '本', 'b']);
    expect(_rows(_view('日 ', 1)), ['日']);
    expect(_rows(_view('  日  ', 1)), [' ', '日']);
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

  test('every copy path preserves wordWrap with and without a gutter', () {
    final gutters = <ViewportGutterBuilder?>[
      null,
      (c) => c.isSoftWrap ? '| ' : '${c.index} ',
    ];
    for (final gutter in gutters) {
      final label = gutter == null ? 'without gutter' : 'with gutter';
      final base =
          _view('one two three\none two three', 8, height: 1, gutter: gutter);
      final horiz = _view('one two three four', 8,
          height: 1, softWrap: false, gutter: gutter);

      final replaced = base.setContent('ab cdefgh');
      expect(replaced.wordWrap, isTrue, reason: 'setContent ($label)');
      expect(_rows(replaced), [gutter == null ? 'ab ' : '0 ab '],
          reason: 'setContent wrap ($label)');

      final to = base.scrollTo(2);
      expect((to.wordWrap, to.yOffset), (true, 2), reason: 'scrollTo ($label)');

      final by = base.scrollBy(1);
      expect((by.wordWrap, by.yOffset), (true, 1), reason: 'scrollBy ($label)');

      final right = horiz.scrollRight(4);
      expect((right.wordWrap, right.xOffset), (true, 4),
          reason: 'scrollRight ($label)');

      final left = right.scrollLeft(2);
      expect((left.wordWrap, left.xOffset), (true, 2),
          reason: 'scrollLeft ($label)');

      final resized = base.resize(12, 2);
      expect(resized.wordWrap, isTrue, reason: 'resize ($label)');

      final highlighted = base.withHighlights(
        const [ViewportHighlight(line: 0, start: 0, end: 3)],
      );
      expect(highlighted.wordWrap, isTrue, reason: 'withHighlights ($label)');

      final searched = base.withSearch('two');
      expect((searched.wordWrap, searched.highlights.length), (true, 2),
          reason: 'withSearch ($label)');

      final cleared = searched.clearHighlights();
      expect((cleared.wordWrap, cleared.highlights.isEmpty), (true, true),
          reason: 'clearHighlights ($label)');

      final next = searched.highlightNext();
      expect((next.wordWrap, next.selectedHighlightIndex), (true, 1),
          reason: 'highlightNext ($label)');

      final prev = searched.highlightPrevious();
      expect((prev.wordWrap, prev.selectedHighlightIndex), (true, 1),
          reason: 'highlightPrevious ($label)');

      final keyed = base
          .update(KeyPressMsg(const TeaKey(code: KeyCode.rune, text: 'j')))
          .$1 as ViewportModel;
      expect((keyed.wordWrap, keyed.yOffset), (true, 1),
          reason: 'update KeyMsg ($label)');

      final wheeled = base
          .update(MouseWheelMsg(
            const Mouse(x: 0, y: 0, button: MouseButton.wheelDown),
          ))
          .$1 as ViewportModel;
      expect((wheeled.wordWrap, wheeled.yOffset), (true, 3),
          reason: 'update MouseWheelMsg ($label)');
    }
  });

  test('one long line without spaces wraps as fast as many short ones', () {
    // Relative, so that a busy machine does not fail it: both have the same
    // number of characters and rows.
    const rows = 2500;
    int best(String content) {
      var micros = 1 << 62;
      for (var i = 0; i < 5; i++) {
        final watch = Stopwatch()..start();
        final view = _view(content, 80);
        micros = min(micros, watch.elapsedMicroseconds);
        expect(view.totalLines, rows);
      }
      return micros;
    }

    final short = best(List.filled(rows, 'a' * 80).join('\n'));
    final long = best('a' * 80 * rows);
    // About 0.4 now, and 300 when every row searches the whole line again.
    expect(long, lessThan(short * 10));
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
    const codes = [
      _red,
      '\x1b[1m',
      _off,
      '\x1b[39m',
      '\x1b[38;5;0m',
      _open,
      _close,
    ];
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
      final width = 1 + random.nextInt(14);
      final reason = 'round $round, width $width: ${[text]}';
      final view = _view(text, width);
      final rows = _rows(view);

      final other = _view('$styled', width);
      expect(_rows(other).map(stripAnsi), rows, reason: reason);
      expect(other.totalLines, view.totalLines, reason: reason);
      for (final row in _rows(other)) {
        expect(_balanced(row), isTrue, reason: '$reason: open in ${[row]}');
      }

      var at = 0;
      for (final (i, row) in rows.indexed) {
        final maxRowWidth =
            width == 1 && row.characters.length == 1 ? 2 : width;
        expect(getWidth(row), lessThanOrEqualTo(maxRowWidth), reason: reason);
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
        // A soft wrap: only trailing spaces that do not fit may be skipped.
        final hidden = RegExp(' *').matchAsPrefix(text, at)!.end;
        if (hidden > at) {
          expect(getWidth(row), greaterThanOrEqualTo(width),
              reason: '$reason, row $i');
          at = hidden;
          if (at < text.length && text[at] == '\n') at++;
        } else if (!row.endsWith(' ')) {
          // Mid-word cut: no space in the row, and the next grapheme would not fit.
          expect(row, isNot(contains(' ')), reason: '$reason, row $i');
          final next = text.substring(at).characters.first;
          expect(getWidth(row), greaterThanOrEqualTo(1),
              reason: '$reason, row $i');
          expect(getWidth(row) + getWidth(next), greaterThan(width),
              reason: '$reason, row $i');
        } else {
          // Break at a space: the next word would not have fit.
          final word = RegExp(r'[^ \n]*').matchAsPrefix(text, at)![0]!;
          expect(getWidth(row) + getWidth(word), greaterThan(width),
              reason: '$reason, row $i');
        }
      }
      expect(at, text.length, reason: reason);

      final query = words[random.nextInt(words.length)];
      final expectedRanges =
          _ranges(_view(text, width, wordWrap: false).withSearch(query));
      final found = view.withSearch(query);
      expect(_ranges(found), expectedRanges, reason: reason);
      expect(_rows(found).map(stripAnsi), rows, reason: reason);
      final marked = RegExp('\x1b\\[7m(.*?)\x1b\\[0m')
          .allMatches(found.view().content)
          .map((m) => m[1]!)
          .join();
      expect(marked, query * found.highlights.length, reason: reason);

      final styledFound = other.withSearch(query);
      expect(_ranges(styledFound), expectedRanges, reason: reason);
      expect(_rows(styledFound).map(stripAnsi), rows, reason: reason);
      for (final row in _rows(styledFound)) {
        expect(_balanced(row), isTrue, reason: '$reason: ${[row]}');
      }
    }
  });
}
