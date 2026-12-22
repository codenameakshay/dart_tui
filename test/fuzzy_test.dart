// Tests for the fuzzy matching shared by ListModel and CommandPaletteModel.
import 'dart:math';

import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/src/fuzzy.dart';
import 'package:test/test.dart';

/// The filter ListModel had before the matching moved to fuzzy.dart.
bool oldFuzzyMatch(String text, String query) {
  if (query.isEmpty) return true;
  var ti = 0;
  var qi = 0;
  while (ti < text.length && qi < query.length) {
    if (text[ti] == query[qi]) {
      qi++;
    }
    ti++;
  }
  return qi == query.length;
}

int? score(String text, String query) =>
    FuzzyText(text).match(fuzzyTerms(query).single);

List<int> marks(String text, String query) {
  final marks = <int>{};
  FuzzyText(text).match(fuzzyTerms(query).single, marks: marks);
  return marks.toList()..sort();
}

String fold(String text) => fuzzyTerms(text).single.join();

void main() {
  test('ListModel matches the same items in the same order as before', () {
    final random = Random(7);
    // Accents, a decomposed accent, emoji with shared surrogates, wide text.
    const alphabet = [
      'a', 'b', 'c', 'A', 'B', 'é', 'e\u0301', 'e', 'İ', 'i', 'ß', '日', //
      '😀', '😁', '👩‍👩‍👧', ' ', '-',
    ];
    String word(int length) => [
          for (var i = 0; i < length; i++)
            alphabet[random.nextInt(alphabet.length)],
        ].join();
    final items = [for (var i = 0; i < 300; i++) ListItem(title: word(8))];
    for (var i = 0; i < 300; i++) {
      final query = word(1 + random.nextInt(3));
      expect(
        ListModel(items: items, filter: query).filteredItems,
        [
          for (final item in items)
            if (oldFuzzyMatch(item.title.toLowerCase(), query.toLowerCase()))
              item,
        ],
        reason: query,
      );
    }
    // An accent still counts in a list: that would be a new match.
    expect(
        ListModel(items: const [ListItem(title: 'Café')], filter: 'cafe')
            .filteredItems,
        isEmpty);
  });

  test('a better kind of match scores higher', () {
    // Each text beats the next one for the same query.
    for (final (query, texts) in [
      ('set', ['Settings', 'Open Settings', 'Reset', 'Close the tab']),
      ('nf', ['New File', 'xNewFile', 'Unfold', 'inner life']),
      ('ab', ['about', 'x about', 'x a b', 'cab', 'xaxxb', 'xaxxxxxb']),
    ]) {
      final scores = [for (final text in texts) score(text, query)!];
      for (var i = 1; i < scores.length; i++) {
        expect(scores[i - 1], greaterThan(scores[i]),
            reason: '$query: ${texts[i - 1]} > ${texts[i]}');
      }
    }
  });

  test('marks the best positions, not the first ones', () {
    expect(marks('Close All Editors', 'all'), [6, 7, 8]);
    expect(marks('Git: Commit', 'com'), [5, 6, 7]);
    expect(marks('Go to Line', 'gtl'), [0, 3, 6]);
    expect(marks('toggleWordWrap', 'tww'), [0, 6, 10]);
    expect(marks('parseHTTPServer', 'hs'), [5, 9]);
    expect(marks('${'x' * 200}a${'x' * 200}b', 'ab'), [200, 401]);
  });

  test('positions count grapheme clusters', () {
    expect(marks('👩‍👩‍👧 e\u0301t日本', 'et本'), [2, 3, 5]);
    expect(marks('👩‍👩‍👧 a', '👩‍👩‍👧'), [0]);
    expect(score('👩‍👩‍👧', '👩'), isNull);
  });

  test('case and accents do not count', () {
    expect(fold('ÉÈe\u0301éẾÑßŁØİı'), 'eeeeenßloii');
    expect(fold('ΆςЁй'), 'ασеи');
    expect(fold('日か\u3099'), '日か\u3099');
    expect(fold('\u0301'), '\u0301');
    expect(score('Über', 'uber'), isNotNull);
    expect(score('Uber', 'ÜBER'), isNotNull);
  });

  test('the score is the best over all alignments', () {
    // A slow reference that tries every alignment, with the same rules.
    final random = Random(3);
    for (var round = 0; round < 400; round++) {
      final text = [
        for (var i = 0; i < 9; i++) 'abAB -'[random.nextInt(6)],
      ].join();
      final query = [
        for (var i = 0; i < 1 + random.nextInt(3); i++) 'ab'[random.nextInt(2)],
      ].join();
      int bonus(int j) {
        final sep = RegExp('[ -]');
        final upper = RegExp('[A-Z]');
        if (j == 0) return 14;
        if (sep.hasMatch(text[j])) return 0;
        if (sep.hasMatch(text[j - 1])) return 10;
        if (!upper.hasMatch(text[j])) return 0;
        final next = j + 1 < text.length ? text[j + 1] : ' ';
        return !upper.hasMatch(text[j - 1]) || RegExp('[a-z]').hasMatch(next)
            ? 9
            : 0;
      }

      int? best(int i, int last) {
        if (i == query.length) return 0;
        int? top;
        for (var j = last + 1; j < text.length; j++) {
          if (text[j].toLowerCase() != query[i]) continue;
          final rest = best(i + 1, j);
          if (rest == null) continue;
          final gap = j - last - 1;
          final int here = 16 +
              (i > 0 && gap == 0 ? max<int>(11, bonus(j)) : bonus(j)) -
              (i > 0 && gap > 0 ? 2 + gap : 0);
          if (top == null || here + rest > top) top = here + rest;
        }
        return top;
      }

      expect(score(text, query), best(0, -1), reason: '"$query" in "$text"');
      final found = <int>{};
      if (FuzzyText(text).match(fuzzyTerms(query).single, marks: found) !=
          null) {
        expect([for (final i in found.toList()..sort()) text[i].toLowerCase()],
            query.split(''));
      }
    }
  });

  test('empty queries match with score 0 on empty and non-empty text', () {
    expect(FuzzyText('').match(const []), 0);
    expect(FuzzyText('abc').match(const []), 0);
    expect(FuzzyText('').matchWordStart(const []), 0);
    expect(FuzzyText('abc').matchWordStart(const []), 0);
  });

  test('very long titles and queries match without OOM', () {
    final exactMarks = <int>{};
    final exactScore = FuzzyText('a' * 100000)
        .match(List.filled(100000, 'a'), marks: exactMarks);
    expect(exactScore, 16 * 100000 + 14 + 11 * 99999);
    expect(exactMarks, hasLength(100000));

    final gapMarks = <int>{};
    final gapScore = FuzzyText('a${'x' * 10000}${'a' * 90000}')
        .match(List.filled(90001, 'a'), marks: gapMarks);
    expect(gapScore, isNotNull);
    expect(gapMarks, hasLength(90001));
    expect(gapMarks.contains(0), isTrue);
    expect(gapMarks.contains(100000), isTrue);
  });
}
