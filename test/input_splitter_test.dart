import 'dart:convert';
import 'dart:math';

import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/src/input_splitter.dart';
import 'package:test/test.dart';

const _elements = [
  // Keys: text, control keys, an arrow, F1, Alt+B, a kitty key.
  'a', 'é', '👍', ' ', '\r', '\x7f', '\x1b[A', '\x1bOP', '\x1bb', '\x1b[97;5u',
  // Replies: modes, background with both endings, cursor, capability.
  '\x1b[?2026;2\$y', '\x1b]11;rgb:1e1e/1e1e/2e2e\x07',
  '\x1b]11;rgb:1e1e/1e1e/2e2e\x1b\\', '\x1b[12;40R', '\x1bP1+r524742=31\x1b\\',
  // The mouse, focus, and a paste that holds an escape sequence.
  '\x1b[<0;10;5M', '\x1b[I', '\x1b[200~pasté \x1b[A\rtwo\x1b[201~',
];

void main() {
  test('each byte goes to one message or stays, in order and at a boundary',
      () {
    for (var seed = 0; seed < 3000; seed++) {
      final random = Random(seed);
      final input = <int>[];
      // Where a key or sequence starts; an extra ESC is a key of its own.
      final starts = <int>{};
      for (var i = random.nextInt(8) + 1; i > 0; i--) {
        for (var esc = max(0, random.nextInt(6) - 3); esc > 0; esc--) {
          starts.add(input.length);
          input.add(0x1b);
        }
        starts.add(input.length);
        input.addAll(utf8.encode(_elements[random.nextInt(_elements.length)]));
      }
      starts.add(input.length);
      // The program ends anywhere, also in the middle of a sequence.
      final cut = random.nextInt(input.length + 1);
      final reason =
          'seed $seed, cut $cut of ${jsonEncode(utf8.decode(input))}';

      final splitter = InputSplitter();
      final given = <int>[];
      void take(List<(Msg, List<int>)> entries) {
        for (final (msg, bytes) in entries) {
          if (bytes.isEmpty) continue;
          expect(starts, contains(given.length), reason: '$msg in $reason');
          given.addAll(bytes);
        }
      }

      for (var i = 0; i < cut; i++) {
        take(splitter.feed(input[i]));
        // The Escape timer runs out after a pause. Only an ESC at the end that
        // starts a sequence cannot be told from the key then.
        if (splitter.hasPendingLoneEscape &&
            (splitter.rest.length > 2 || starts.contains(i + 1)) &&
            random.nextInt(3) == 0) {
          take(splitter.takeLoneEscape());
        }
      }
      expect([...given, ...splitter.rest], input.sublist(0, cut),
          reason: reason);
      expect(starts, contains(given.length), reason: 'the rest in $reason');
    }
  });

  List<(String, String)> split(InputSplitter splitter, String input) => [
        for (final byte in utf8.encode(input))
          for (final (msg, bytes) in splitter.feed(byte))
            (
              msg is KeyMsg ? msg.key : '${msg.runtimeType}',
              utf8.decode(bytes)
            ),
      ];

  test('Esc right before a reply leaves the start of the reply', () {
    final splitter = InputSplitter();
    expect(split(splitter, '\x1b\x1b[?20'), [('esc', '\x1b')]);
    expect(utf8.decode(splitter.rest), '\x1b[?20');
    expect(split(splitter, '26;2\$y'), [('ModeReportMsg', '\x1b[?2026;2\$y')]);
    expect(splitter.rest, isEmpty);
  });

  test('two Escape keys have a byte each', () {
    final splitter = InputSplitter();
    expect(split(splitter, '\x1b\x1b'), isEmpty);
    expect([
      for (final (_, bytes) in splitter.takeLoneEscape()) bytes
    ], [
      [0x1b],
      [0x1b],
    ]);
    expect(splitter.rest, isEmpty);
  });

  test('a sequence without a message is dropped, also right after Esc', () {
    for (final unknown in [
      '\x1b[?62;1;2c',
      '\x1b]0;title\x07',
      '\x1b]0;title\x1b\\',
      '\x1bP1\$r0m\x1b\\',
    ]) {
      final splitter = InputSplitter();
      expect(split(splitter, '${unknown}a'), [('a', 'a')]);
      expect(split(splitter, '\x1b$unknown'), [('esc', '\x1b')]);
      expect(splitter.rest, isEmpty, reason: jsonEncode(unknown));
    }
  });

  test('a paste right after Esc is one piece', () {
    const paste = '\x1b[200~one\rtwo\x1b[201~';
    final splitter = InputSplitter();
    expect(split(splitter, '\x1b$paste'), [
      ('esc', '\x1b'),
      ('PasteStartMsg', ''),
      ('PasteMsg', paste),
      ('PasteEndMsg', ''),
    ]);
    split(splitter, '\x1b[200~half');
    expect(utf8.decode(splitter.rest), '\x1b[200~half');
  });

  test('leftover keeps keys and pastes, not replies and mouse events', () {
    final splitter = InputSplitter();
    final entries = [
      for (final byte in utf8.encode('a\x1b[?2026;2\$y\x1b[<0;1;1M'
          '\x1b[200~p\x1b[201~b\x1b]11;rgb'))
        ...splitter.feed(byte),
    ];
    expect(utf8.decode(splitter.leftover(entries.skip(1))),
        '\x1b[200~p\x1b[201~b\x1b]11;rgb');
  });
}
