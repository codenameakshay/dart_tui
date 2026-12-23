/// Fuzzy matching shared by the list filter and the command palette. Internal:
/// not exported.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:characters/characters.dart';

/// Whether every item of [query] is in [text], in the same order.
///
/// `ListModel` calls this on lower-cased code units. [FuzzyText.match] calls
/// it first on folded grapheme clusters before scoring.
bool isSubsequence<T>(List<T> text, List<T> query) {
  var found = 0;
  for (var i = 0; i < text.length && found < query.length; i++) {
    if (text[i] == query[found]) found++;
  }
  return found == query.length;
}

/// The words of [query], each as folded grapheme clusters.
List<List<String>> fuzzyTerms(String query) => [
      for (final word in query.split(_whitespace))
        if (word.isNotEmpty) [for (final g in word.characters) foldGrapheme(g)],
    ];

final _whitespace = RegExp(r'\s+');

/// A text to search, folded once: lower case, without accents, one entry per
/// grapheme cluster.
final class FuzzyText {
  /// Folds [text] into grapheme clusters, ready for [match].
  FuzzyText(String text) : this._(text.characters.toList(growable: false));

  FuzzyText._(List<String> graphemes)
      : _folded = [for (final g in graphemes) foldGrapheme(g)],
        _bonus = _bonuses(graphemes);

  final List<String> _folded;

  /// What a match at each position is worth on top of [_hit].
  final Uint8List _bonus;

  /// The number of grapheme clusters in the text.
  int get length => _folded.length;

  // A run is worth a little more than a new word, so "co" finds "Commit"
  // before "Close Others", while the letters of words beat scattered ones.
  static const _hit = 16;
  static const _start = 14;
  static const _word = 10;
  static const _camel = 9;
  static const _run = 11;
  static const _gapOpen = 3;
  static const _gapNext = 1;
  static const _never = -1 << 30;
  static const _dpLimit = 1000000;

  /// Scores how well folded [query] matches here, or returns null when it is
  /// not a subsequence. Higher is better, and an empty [query] scores 0.
  ///
  /// Adds the 0-based matched grapheme indices to [marks]. Falls back to a
  /// greedy match when `length * query.length > 1000000`.
  int? match(List<String> query, {Set<int>? marks}) {
    final (n, m) = (_folded.length, query.length);
    if (m == 0) return 0;
    if (!isSubsequence(_folded, query)) return null;
    if (m == n || n > _dpLimit ~/ m) return _scoreGreedy(query, marks);

    // scores[j]: the best score with the query so far ending at position j.
    var scores = Int32List(n);
    var previous = Int32List(n);
    final from = marks == null ? null : Int32List(n * m);
    for (var i = 0; i < m; i++) {
      final wanted = query[i];
      var gap = _never; // Best end before j - 1, less the cost of the gap.
      var gapFrom = -1;
      for (var j = 0; j < n; j++) {
        if (i > 0 && j > 1) {
          gap -= _gapNext;
          final opened = previous[j - 2] - _gapOpen;
          if (opened > gap) (gap, gapFrom) = (opened, j - 2);
        }
        if (_folded[j] != wanted) {
          scores[j] = _never;
          continue;
        }
        final bonus = _bonus[j];
        if (i == 0) {
          scores[j] = _hit + bonus;
          continue;
        }
        final int run =
            j == 0 ? _never : previous[j - 1] + math.max(_run, bonus);
        final jump = gap + bonus;
        final best = math.max(run, jump);
        scores[j] = best < _never ~/ 2 ? _never : best + _hit;
        from?[i * n + j] = run >= jump ? j - 1 : gapFrom;
      }
      (scores, previous) = (previous, scores);
    }

    var end = 0;
    for (var j = 1; j < n; j++) {
      if (previous[j] > previous[end]) end = j;
    }
    if (marks != null) {
      for (var i = m - 1, j = end; i >= 0; j = from![i * n + j], i--) {
        marks.add(j);
      }
    }
    return previous[end];
  }

  int _scoreGreedy(List<String> query, Set<int>? marks) {
    var score = 0;
    var last = -1;
    for (var i = 0, j = 0; i < query.length; i++, j++) {
      while (_folded[j] != query[i]) {
        j++;
      }
      final bonus = _bonus[j];
      if (i == 0) {
        score += _hit + bonus;
      } else if (j == last + 1) {
        score += _hit + math.max(_run, bonus);
      } else {
        score += _hit + bonus - _gapOpen - (j - last - 2) * _gapNext;
      }
      marks?.add(j);
      last = j;
    }
    return score;
  }

  /// The score when a word or camel-case part starts with folded [query], or
  /// null. An empty [query] scores 0. The score is 5 below a word-start match
  /// from [match].
  int? matchWordStart(List<String> query) {
    final m = query.length;
    if (m == 0) return 0;
    for (var j = 0; j + m <= _folded.length; j++) {
      if (_bonus[j] == 0) continue;
      var i = 0;
      while (i < m && _folded[j + i] == query[i]) {
        i++;
      }
      if (i == m) return _hit * m + _run * (m - 1) + _word - 5;
    }
    return null;
  }

  static Uint8List _bonuses(List<String> graphemes) {
    final bonus = Uint8List(graphemes.length);
    for (var i = 0; i < bonus.length; i++) {
      final g = graphemes[i];
      if (i == 0) {
        bonus[i] = _start;
      } else if (_isSeparator(g)) {
        continue;
      } else if (_isSeparator(graphemes[i - 1])) {
        bonus[i] = _word;
      } else if (_isUpper(g)) {
        // fooBar, and the S of HTTPServer.
        final starts = !_isUpper(graphemes[i - 1]) ||
            (i + 1 < bonus.length && _isLower(graphemes[i + 1]));
        if (starts) bonus[i] = _camel;
      }
    }
    return bonus;
  }
}

bool _isUpper(String g) {
  final c = g.codeUnitAt(0);
  return c < 0x80 ? c >= 0x41 && c <= 0x5a : g != g.toLowerCase();
}

bool _isLower(String g) => g != g.toUpperCase();

bool _isSeparator(String g) {
  final c = g.codeUnitAt(0);
  if (c < 0x80) {
    final letter = (c | 0x20) >= 0x61 && (c | 0x20) <= 0x7a;
    return !letter && !(c >= 0x30 && c <= 0x39);
  }
  // Middle dot, dashes, quotes, bullets, CJK punctuation, wide spaces.
  return c == 0xb7 ||
      (c >= 0x2010 && c <= 0x203f) ||
      (c >= 0x3001 && c <= 0x303f) ||
      g.trim().isEmpty;
}

/// [grapheme] in lower case and without accents, so `É`, `é` and `e` followed
/// by U+0301 all give `e`.
///
/// Dart has no Unicode decomposition, so letters that are one code point with
/// their accent come from a table: all of Latin, Cyrillic and modern Greek.
String foldGrapheme(String grapheme) {
  if (grapheme.length == 1 && grapheme.codeUnitAt(0) < 0x80) {
    return _isUpper(grapheme) ? grapheme.toLowerCase() : grapheme;
  }
  final lower = grapheme.toLowerCase();
  final out = StringBuffer();
  for (final rune in lower.runes) {
    if (rune >= 0x300 && rune <= 0x36f) continue; // Combining accents.
    out.write(_unaccented[rune] ?? String.fromCharCode(rune));
  }
  return out.isEmpty ? lower : out.toString();
}

final Map<int, String> _unaccented = {
  for (final MapEntry(key: base, value: letters) in _accented.entries)
    for (final rune in letters.runes) rune: base,
};

/// The lower-case letters that Unicode 16 decomposes into a base letter and
/// U+0300 to U+036F, plus the stroked letters, the dotless i and the final
/// sigma.
const _accented = {
  'a': 'àáâãäåāăąǎǟǡǻȁȃȧḁạảấầẩẫậắằẳẵặ',
  'b': 'ḃḅḇ',
  'c': 'çćĉċčḉ',
  'd': 'ďḋḍḏḑḓđ',
  'e': 'èéêëēĕėęěȅȇȩḕḗḙḛḝẹẻẽếềểễệ',
  'f': 'ḟ',
  'g': 'ĝğġģǧǵḡ',
  'h': 'ĥȟḣḥḧḩḫẖħ',
  'i': 'ìíîïĩīĭįǐȉȋḭḯỉịı',
  'j': 'ĵǰ',
  'k': 'ķǩḱḳḵ',
  'l': 'ĺļľḷḹḻḽł',
  'm': 'ḿṁṃ',
  'n': 'ñńņňǹṅṇṉṋ',
  'o': 'òóôõöōŏőơǒǫǭȍȏȫȭȯȱṍṏṑṓọỏốồổỗộớờởỡợøǿ',
  'p': 'ṕṗ',
  'r': 'ŕŗřȑȓṙṛṝṟ',
  's': 'śŝşšșṡṣṥṧṩ',
  't': 'ţťțṫṭṯṱẗŧ',
  'u': 'ùúûüũūŭůűųưǔǖǘǚǜȕȗṳṵṷṹṻụủứừửữự',
  'v': 'ṽṿ',
  'w': 'ŵẁẃẅẇẉẘ',
  'x': 'ẋẍ',
  'y': 'ýÿŷȳẏẙỳỵỷỹ',
  'z': 'źżžẑẓẕ',
  'æ': 'ǣǽ',
  'α': 'ά',
  'ε': 'έ',
  'η': 'ή',
  'ι': 'ίϊΐ',
  'ο': 'ό',
  'σ': 'ς',
  'υ': 'ύϋΰ',
  'ω': 'ώ',
  'а': 'ӑӓ',
  'г': 'ѓ',
  'е': 'ѐёӗ',
  'ж': 'ӂӝ',
  'з': 'ӟ',
  'и': 'йѝӣӥ',
  'к': 'ќ',
  'о': 'ӧ',
  'у': 'ўӯӱӳ',
  'ч': 'ӵ',
  'ы': 'ӹ',
  'э': 'ӭ',
  'і': 'ї',
  'ә': 'ӛ',
  'ө': 'ӫ',
};
