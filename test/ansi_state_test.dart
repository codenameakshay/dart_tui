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
}
