import 'dart:math';

import 'package:dart_tui/dart_tui.dart';
import 'package:test/test.dart';

/// Pieces that mean something in markdown, or that terminals act on.
const _pieces = [
  '#', '## ', '>', '> ', '-', '- ', '* ', '+ ', '1. ', '10) ', '*', '**', //
  '***', '_', '__', '~~', '~', '`', '``', '```', '```dart\n', '~~~', '[', ']',
  '(', ')', '![', '](', '[ ] ', '[x] ', '|', '|-|', '|:-:|', ' | ', '---',
  '===', '<', '>', '</', '<br>', '<p>', '</p>', '<!--', '-->', '&', '&amp;',
  '&#27;', '&#x9b;', '&#', ';', '\\', '\\\n', '  \n', '\n', '\n\n', '\n    ',
  '\n  ', '\t', ' ', '    ', 'https://a.b', 'mailto:', 'javascript:', ': ',
  '"', "'", ':', '/', '=', '!', 'word', 'a', 'longer-word-here', 'x y z',
  '中文', 'ﾊ', '✅', '👨‍👩‍👧', '🇫🇷', '🇫', 'é', 'e\u0301', '\u0301', '\u20e3',
  '\ufe0f', '\u200d', '\u200b', '\u00a0', '\u202e', '\u2028', '\ufeff', '\r',
  '\r\n', '\x00', '\x07', '\x1b', '\x1b[31m', '\x1b]8;;', '\x1b\\', '\x9b',
  '\x7f', '\ud800', '\udc00',
];

const _document = '''
# Changelog

## [1.2.0] - 2026-01-02

- **Breaking:** `foo()` returns a `Future<int>` ([#12](https://a.b/12)).
  - nested *item* with ~~old~~ text

    ```dart
    final x = <int>[1, 2];
    ```
1. one
2. two

> quote
> > deeper

| a | b |
|:--|--:|
| 1 | `x\\|y` |

[1.2.0]: https://a.b/compare
''';

/// The codes that the renderer writes: styles, and links with a safe scheme.
final _ownCodes = RegExp(
    '\x1b\\[[0-9;:]*m|\x1b]8;;(?:(?:https?://|mailto:)[\x21-\x7e]*)?\x1b\\\\',
    caseSensitive: false);
final _controls =
    RegExp('[\x00-\x09\x0b-\x1f\x7f-\x9f\u202a-\u202e\u2066-\u2069\ufeff]');

String _generate(Random random) {
  final out = StringBuffer();
  if (random.nextBool()) {
    // Mutate a real document: cut, repeat and insert.
    var text = _document;
    for (var i = random.nextInt(12); i >= 0; i--) {
      final at = random.nextInt(text.length + 1);
      final to = min(text.length, at + random.nextInt(12));
      final piece = _pieces[random.nextInt(_pieces.length)];
      text = switch (random.nextInt(3)) {
        0 => text.replaceRange(at, to, ''),
        1 => text.replaceRange(at, at, piece * (1 + random.nextInt(3))),
        _ => text.replaceRange(at, at, text.substring(at, to)),
      };
    }
    return text;
  }
  for (var i = random.nextInt(60); i >= 0; i--) {
    out.write(_pieces[random.nextInt(_pieces.length)]);
  }
  return out.toString();
}

void _check(String source, int width, String reason, {int? maxLength}) {
  for (final plain in [true, false]) {
    final out = renderMarkdown(source,
        width: width, plain: plain, hyperlinks: width.isEven);
    final text = plain ? out : out.replaceAll(_ownCodes, '');
    expect(text, isNot(contains(_controls)), reason: reason);
    if (maxLength != null) {
      expect(text.length, lessThan(maxLength), reason: reason);
    }
    for (final line in text.split('\n')) {
      if (getWidth(line) > width) {
        fail('${getWidth(line)} cells in a width of $width: '
            '${line.codeUnits}\n$reason');
      }
    }
  }
}

void main() {
  test('random and mutated markdown never throws, leaks or overflows', () {
    // About 10 seconds, or 40,000 documents on a fast machine. A failure
    // prints its seed: _generate(Random(seed)) makes the document again.
    final time = Stopwatch()..start();
    var seed = 0;
    for (; seed < 40000 && time.elapsedMilliseconds < 10000; seed++) {
      final random = Random(seed);
      final source = _generate(random);
      final width = 1 + random.nextInt(random.nextBool() ? 12 : 100);
      try {
        _check(source, width, 'seed $seed');
      } on TestFailure {
        rethrow;
      } catch (error, stack) {
        fail('seed $seed, width $width: $error\n$stack\n${source.codeUnits}');
      }
    }
    expect(seed, greaterThan(200));
  }, timeout: const Timeout(Duration(minutes: 2)));

  group('10,000 times', () {
    const n = 10000;
    final inputs = {
      for (final piece in [
        ..._pieces,
        '[a](', '[a](<b', '[a](b "', '[a](b (', '[a][', '[a][b]', '[]', //
        '**a ', '*a **b ', '*a_ ', 'a*b_', '`a``b```c', '[*a', '*a**',
        '> - ', '- > ', '* + - ', '[x]: ', '[x]: y\n', 'a|b\n-|-\n', '|a',
        '<a ', '<!-- ', '<!--\n', '> <!--\n', '- a\n', '```\n', '\x1b[',
        '\x1b]', 'http://', 'http://x)', '![[a](b)](c)', '\\_',
      ])
        piece: piece * n,
      'nested brackets': '[a]: b\n\n${'[' * n}a${']' * n}',
      'nested links': '${'[' * n}a${'](b)' * n}',
      'nested images': '${'![' * n}a${'](b)' * n}',
      'nested emphasis': '${'*a **a ' * n}${' b** b*' * n}',
      'stars': '${'*' * n}a${'*' * n}',
      'table header': '| ${'h' * n} |\n|-|\n${'a\n' * n}',
      'single-line comments': '<!-- -->' * n,
      'long ref def': '[a]: ${'x' * n}\n\n${'[a]' * 1000}',
      // Six columns force narrow-table list mode at width 20 (6 * 4 - 3 > 20).
      'table br label':
          '| x${'<br>' * 1000}x | b | c | d | e | f |\n|-|-|-|-|-|-|\n'
              '${'| 1 |\n' * 1000}',
      'table mark label':
          '| x${'\u0301' * 1000} | b | c | d | e | f |\n|-|-|-|-|-|-|\n'
              '${'| 1 |\n' * 1000}',
    };
    inputs.forEach((name, source) {
      test(name.codeUnits.take(20).toString(), () {
        final time = Stopwatch()..start();
        _check(source, 20, name, maxLength: 500000);
        // Each takes well under 0.5 s. A quadratic scan would take minutes.
        expect(time.elapsedMilliseconds, lessThan(15000));
      });
    });
  });

  test('single-line comments scale linearly', () {
    final source = '<!-- -->' * 60000;
    final time = Stopwatch()..start();
    final out = renderMarkdown(source, width: 20, plain: true);
    time.stop();
    expect(out, isEmpty);
    // Linear parsing takes tens of milliseconds; O(N^2) slicing takes seconds.
    expect(time.elapsedMilliseconds, lessThan(1500));
  });
}
