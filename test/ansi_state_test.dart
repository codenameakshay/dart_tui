import 'dart:math';

import 'package:dart_tui/src/ansi_state.dart';
import 'package:dart_tui/src/bubbles/style.dart';
import 'package:test/test.dart';

void main() {
  group('SGR color operands', () {
    for (final code in [38, 48, 58]) {
      for (final operands in [
        '2;0;128;255',
        '2;255;0;128',
        '2;255;128;0',
        '2;0;0;0',
        '5;0',
      ]) {
        for (final suffix in ['', ';4']) {
          final sequence = '\x1b[$code;$operands${suffix}m';
          test('$code;$operands$suffix preserves preceding styling', () {
            final state = AnsiStateTracker()..accept('\x1b[1m');
            expect(state.sgrOpenSequence, '\x1b[1m');

            state.accept(sequence);

            expect(state.sgrOpenSequence, '\x1b[1m$sequence');
            expect(state.closeSequence, '\x1b[0m');
          });
        }
      }
    }

    test('multiple colors and colon subparameters are not resets', () {
      const sequence = '\x1b[38;2;0;128;0;48;5;0;58:2::0:0:0;4:3m';
      final state = AnsiStateTracker()
        ..accept('\x1b[1m')
        ..accept(sequence);

      expect(state.sgrOpenSequence, '\x1b[1m$sequence');
      expect(state.closeSequence, '\x1b[0m');
    });
  });

  group('actual SGR resets', () {
    for (final parameters in ['', '0', '00', '1;0', '38;2;255;128;0;0']) {
      test('$parameters clears active state', () {
        final state = AnsiStateTracker()..accept('\x1b[1m');
        expect(state.sgrOpenSequence, '\x1b[1m');

        state.accept('\x1b[${parameters}m');

        expect(state.sgrOpenSequence, isEmpty);
        expect(state.closeSequence, isEmpty);
      });
    }

    for (final parameters in ['1;0;32', ';32', '0;38;2;255;128;0']) {
      test('$parameters clears old state but retains new styling', () {
        final state = AnsiStateTracker()..accept('\x1b[3m');
        state.accept('\x1b[${parameters}m');

        expect(state.sgrOpenSequence, '\x1b[${parameters}m');
        expect(state.closeSequence, '\x1b[0m');
      });
    }
  });

  group('private sequences ending in m are not SGR', () {
    for (final sequence in [
      '\x1b[>4;2m', // xterm modifyOtherKeys
      '\x1b[>4;0m',
      '\x1b[>4m',
      '\x1b[?4m',
      '\x1b[<0m',
      '\x1b[=0m',
    ]) {
      test(sequence.substring(1), () {
        expect((AnsiStateTracker()..accept(sequence)).openSequence, isEmpty);
        final state = AnsiStateTracker()
          ..accept('\x1b[1m')
          ..accept(sequence);
        expect(state.openSequence, '\x1b[1m');
      });
    }

    test('balancing does not repeat them on the next line', () {
      expect(balanceAnsiState('\x1b[>4;2ma\nb'), '\x1b[>4;2ma\nb');
    });
  });

  group('broken escapes', () {
    List<(String, int, bool)> tokens(String input) => [
          for (final token in tokenizeAnsi(input))
            (token.value, token.width, token.isControl),
        ];

    test('ESC O at the end takes no cells and is not a complete control', () {
      expect(tokens('a\x1bO'), [('a', 1, false), ('\x1bO', 0, false)]);
      expect(tokens('a\x1bOPb'),
          [('a', 1, false), ('\x1bOP', 0, true), ('b', 1, false)]);
      expect(stripAnsi('a\x1bO'), 'a');
      expect(getWidth('a\x1bO'), 1);
    });

    test('an escape before an emoji keeps the emoji whole', () {
      expect(tokens('\x1b🙂b'),
          [('\x1b', 0, false), ('🙂', 2, false), ('b', 1, false)]);
      expect(tokens('\x1bO🙂b'),
          [('\x1bO', 0, false), ('🙂', 2, false), ('b', 1, false)]);
      expect(stripAnsi('\x1b🙂b'), '🙂b');
      expect(stripAnsi('\x1bO🙂b'), '🙂b');
      expect(stripAnsi('\x1b界b'), '界b');
    });

    for (final (name, broken, left) in [
      ('ESC', '\x1b', ''),
      ('ESC O', '\x1bO', ''),
      ('CSI', '\x1b[3', '[3'),
    ]) {
      test('a broken $name does not swallow what follows', () {
        expect(stripAnsi('a$broken\x1b[31mb'), 'a${left}b');
        expect(stripAnsi('a$broken\nbc'), 'a$left\nbc');
        expect(stripAnsi('a$broken🙂bc'), 'a$left🙂bc');
        expect(
          balanceAnsiState('\x1b[31ma$broken\nb'),
          '\x1b[31ma$broken\x1b[0m\n\x1b[31mb\x1b[0m',
        );
      });
    }

    test('a DCS string without an end does not hide a later OSC string', () {
      expect(stripAnsi('a\x1bPq\x1b]0;t\x07b\x1b]0;u\x07c'), 'a\x1bPqbc');
      expect(stripAnsi('\x1b]a\x1b]b\x1bPc\x1b[31md'), '\x1b]a\x1b]b\x1bPcd');
    });

    test('only ST ends a DCS string', () {
      expect(stripAnsi('a\x1bPq\x07x\x1b\\b'), 'ab');
      expect(stripAnsi('a\x1b]0;t\x07b'), 'ab');
    });

    test('character set sequences are whole controls', () {
      expect(tokens('\x1b(Bb'), [('\x1b(B', 0, true), ('b', 1, false)]);
      expect(stripAnsi('a\x1b(B\x1b[mb'), 'ab');
      expect(tokens('a\x1b('), [('a', 1, false), ('\x1b(', 0, false)]);
      expect(tokens('\x1b(🙂'), [('\x1b(', 0, false), ('🙂', 2, false)]);
      expect(stripAnsi('a\x1b(\x1b[31mb'), 'ab');
    });

    test('stripping never joins a broken escape to later text', () {
      // Keeping the first ESC here would leave ESC c, a full terminal reset.
      expect(stripAnsi('\x1b\x1b[31mc'), 'c');
    });
  });

  for (final color in ['38;2;255;128;0', '48;5;0', '58;2;0;255;0']) {
    final open = '\x1b[1m\x1b[${color}m';

    test('truncate closes zero-valued color $color', () {
      expect(truncate('${open}Hello world', 5), '${open}Hello\x1b[0m');
    });

    test('truncateLeft reopens zero-valued color $color', () {
      expect(truncateLeft('${open}Hello world', 5), '${open}world\x1b[0m');
    });

    test('line balancing closes and reopens zero-valued color $color', () {
      expect(
        balanceAnsiState('${open}Hello\nworld'),
        '${open}Hello\x1b[0m\n${open}world\x1b[0m',
      );
    });
  }

  group('balanceAnsiState with limitStyles', () {
    /// Every character of [text] with what is on for it.
    List<String> cells(String text) {
      final cells = <String>[];
      final codes = StringBuffer();
      String? look; // Of the characters since the last code.
      for (final token in tokenizeAnsi(text)) {
        if (token.isControl) {
          if (token.value == '\x1b[0m') codes.clear();
          codes.write(token.value);
          look = null;
        } else {
          look ??=
              '${_sgrState('$codes').entries.map((e) => '$e').toList()..sort()}';
          cells.add('${token.value} $look');
        }
      }
      return cells;
    }

    test('draws the same picture, and the same bytes for short styles', () {
      final random = Random(13);
      const codes = [
        '1', '2', '22', '4', '4:3', '24', '31', '39', '48;5;7', '49', '0', //
        '38;2;1;2;3', '1;32', '38:2::4:5:6', '58;5;1', '59', '7', '27',
      ];
      var limited = 0;
      for (var i = 0; i < 60; i++) {
        final isLong = i.isEven;
        final text = [
          for (var n = isLong ? 250 : 20; n > 0; n--)
            '\x1b[${codes[random.nextInt(isLong && i % 4 == 0 ? 9 : codes.length)]}m'
                '${const ['a', 'b\n', ' ', '界\n'][random.nextInt(4)]}',
        ].join();
        final plain = balanceAnsiState(text);
        final short = balanceAnsiState(text, limitStyles: true);
        if (short != plain) limited++;
        if (!isLong) expect(short, plain);
        expect(cells(short), cells(plain), reason: 'case $i');
      }
      expect(limited, greaterThan(5));
    });

    test('an end in the text goes on ending the outer style', () {
      // Bold and red end on the first line, long before the limit.
      final text = '\x1b[22;39m${'\x1b[4mab\x1b[24m\n' * 100}';
      for (final border in [Border.none, Border.normal]) {
        final lines = Style(isBold: true, foreground256: 1, border: border)
            .render(text)
            .split('\n');
        for (final line in lines.sublist(1, 100)) {
          final state = _sgrState(line.split('a').first);
          expect(state.keys, ['underline'], reason: line);
        }
        expect(lines[99].length, lessThan(300));
      }
    });

    test('a reset before other codes goes on ending the outer style', () {
      final text = '\x1b[0;31m${'\x1b[4mab\x1b[24m\n' * 100}';
      for (final border in [Border.none, Border.normal]) {
        final lines =
            Style(isBold: true, border: border).render(text).split('\n');
        for (final line in lines.sublist(1, 100)) {
          final state = _sgrState(line.split('a').first);
          expect(state.keys, unorderedEquals(['fg', 'underline']));
        }
      }
    });

    test('Style.render and truncateLeft do not grow with every line', () {
      final text = '\x1b[31ma\n' * 2000;
      for (final style in const [
        Style(isBold: true),
        Style(isUnderline: true, underlineSpaces: false),
      ]) {
        expect(style.render(text).length, lessThan(100000));
      }
      expect(truncateLeft(text, 1999).length, lessThan(100000));
    });
  });

  group('dropEndedStyles', () {
    String reduced(String sequences, {bool keepEnds = false}) {
      final state = AnsiStateTracker();
      for (final token in tokenizeAnsi(sequences)) {
        state.accept(token.value);
      }
      state.dropEndedStyles(keepEnds: keepEnds);
      return state.openSequence.replaceAll('\x1b', '');
    }

    test('keeps only what is still on', () {
      expect(reduced('\x1b[31m\x1b[39m'), '');
      expect(reduced('\x1b[1;31m\x1b[22m'), '[31m');
      expect(reduced('\x1b[31m\x1b[32m\x1b[4:3m\x1b[41m'), '[32;4:3;41m');
      expect(reduced('\x1b[38;2;0;0;1m\x1b[1m\x1b[48;5;0m'),
          '[38;2;0;0;1;1;48;5;0m');
      expect(reduced('\x1b[21m\x1b[24m\x1b[53m\x1b[55m'), '');
    });

    test('keepEnds keeps the codes that end a style', () {
      String kept(String sequences) => reduced(sequences, keepEnds: true);
      expect(kept('\x1b[1;31m\x1b[22;39m'), '[22m[39m');
      expect(kept('\x1b[22m\x1b[1m\x1b[2m'), '[22m[1m[2m');
      expect(kept('\x1b[3m\x1b[0;31m\x1b[4m'), '[0;31m[4m');
      // 23 also ends the font of code 20.
      expect(kept('\x1b[20m\x1b[23m\x1b[3m'), '[3m');
      expect(kept('\x1b[20m\x1b[23m\x1b[20m'), '[23m[20m');
      // A colour without all its operands leaves the one before it.
      expect(kept('\x1b[31m\x1b[38:5m\x1b[38:2:1m'), '[31m');
      expect(
          kept('\x1b[31m\x1b[38:5:7m\x1b[48:2:1:2:3m'), '[38:5:7m[48:2:1:2:3m');
    });

    test('keepEnds writes no sequence that is too long for tmux', () {
      final sequence = reduced(
        '\x1b[22;1;23;4:3;27m\x1b[38;2;200;100;100m'
        '\x1b[48;2;100;100;200m\x1b[58;2;200;200;100m',
        keepEnds: true,
      );
      for (final one in sequence.split('m')) {
        expect(one.length, lessThan(64));
        expect(one.split(';').length, lessThanOrEqualTo(24));
      }
    });

    test('keeps the hyperlink', () {
      expect(reduced('\x1b]8;;u\x1b\\\x1b[1m\x1b[22m'), ']8;;u\\');
    });

    test('a colour without all its operands does not take the next code', () {
      expect(reduced('\x1b[38;2;1m\x1b[1m'), '[1m');
      expect(reduced('\x1b[48;5m\x1b[4m'), '[4m');
    });

    test('reads colour modes as numbers', () {
      expect(reduced('\x1b[38;05;196m\x1b[1m'), '[38;05;196;1m');
      expect(reduced('\x1b[48;02;1;2;3m\x1b[4m'), '[48;02;1;2;3;4m');
    });

    test('keeps the order of codes it does not know', () {
      expect(reduced('\x1b[10m\x1b[11m\x1b[10m'), '[11;10m');
      expect(reduced('\x1b[51m\x1b[54m\x1b[51m'), '[54;51m');
      // Nothing to undo, so the first place stays.
      expect(reduced('\x1b[10m\x1b[1m\x1b[10m'), '[10;1m');
    });

    test('means the same as the sequences it replaces', () {
      final random = Random(9);
      const codes = [
        '0', '', '1', '2', '3', '4', '4:3', '5', '7', '8', '9', '21', '22', //
        '23', '24', '25', '27', '28', '29', '31', '39', '41', '49', '53', '55',
        '58;5;0', '59', '94', '104', '38;2;0;0;7', '48;5;0', '38:2::0:1:2',
        '58:2::1:1:1', '1;31', '22;42', '0;4',
      ];
      for (var i = 0; i < 5000; i++) {
        final sequences = [
          for (var n = random.nextInt(9); n >= 0; n--)
            '\x1b[${codes[random.nextInt(codes.length)]}m',
        ].join();
        final after = reduced(sequences).replaceAll('[', '\x1b[');
        expect(_sgrState(after), _sgrState(sequences), reason: sequences);
      }
    });
  });
}

/// What a terminal has on after [sequences]: attributes and colours by name.
Map<String, String> _sgrState(String sequences) {
  const on = {
    '1': 'bold', '2': 'dim', '3': 'italic', '4': 'underline', '5': 'blink', //
    '7': 'reverse', '8': 'hidden', '9': 'strike', '21': 'underline',
    '53': 'overline', '38': 'fg', '48': 'bg', '58': 'line',
  };
  const off = {
    '22': ['bold', 'dim'], '23': ['italic'], '24': ['underline'], //
    '25': ['blink'], '27': ['reverse'], '28': ['hidden'], '29': ['strike'],
    '39': ['fg'], '49': ['bg'], '55': ['overline'], '59': ['line'],
  };
  final state = <String, String>{};
  for (final match in RegExp('\x1b\\[([^m]*)m').allMatches(sequences)) {
    final codes = match[1]!.split(';');
    while (codes.isNotEmpty) {
      var value = codes.removeAt(0);
      final code = value.split(':').first;
      if (const ['38', '48', '58'].contains(value)) {
        final operands = codes.first == '2' ? 4 : 2;
        value = [value, ...codes.take(operands)].join(';');
        codes.removeRange(0, operands);
      }
      final number = int.tryParse(code) ?? 0;
      if (number == 0) {
        state.clear();
      } else if (off[code] case final names?) {
        names.forEach(state.remove);
      } else if (number >= 30 && number <= 37 || number >= 90 && number <= 97) {
        state['fg'] = value;
      } else if (number >= 40 && number <= 47 ||
          number >= 100 && number <= 107) {
        state['bg'] = value;
      } else {
        state[on[code]!] = value;
      }
    }
  }
  return state;
}
