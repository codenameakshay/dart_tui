import 'dart:convert';
import 'dart:math';

import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/src/input_decoder.dart';
import 'package:test/test.dart';

void main() {
  test('long fragmented string sequences resume scanning at the last byte', () {
    final decoder = TerminalInputDecoder();
    final data = utf8.encode('\x1b]99;${'x' * 10000}\x07a');
    final messages = <Msg>[];

    for (final byte in data) {
      messages.addAll(decoder.feed([byte]));
    }

    expect(messages, hasLength(1));
    expect((messages.single as KeyPressMsg).keyEvent.text, 'a');
  });

  test('long fragmented capability responses resume DCS scanning', () {
    final decoder = TerminalInputDecoder();
    final data = utf8.encode('\x1bP+r${'61' * 5000}\x1b\\a');
    final messages = <Msg>[];

    for (final byte in data) {
      messages.addAll(decoder.feed([byte]));
    }

    expect(messages, hasLength(2));
    expect(messages.first, isA<CapabilityMsg>());
    expect((messages.last as KeyPressMsg).keyEvent.text, 'a');
  });

  test('long fragmented CSI responses resume scanning', () {
    final decoder = TerminalInputDecoder();
    final data = utf8.encode('\x1b[${'1;' * 5000}za');
    final messages = <Msg>[];

    for (final byte in data) {
      messages.addAll(decoder.feed([byte]));
    }

    expect(messages, hasLength(1));
    expect((messages.single as KeyPressMsg).keyEvent.text, 'a');
  });

  test('compaction keeps a partial sequence after consumed input', () {
    final decoder = TerminalInputDecoder();
    final prefix = utf8.encode('a' * 5000);
    final partial = utf8.encode('\x1b]99;${'x' * 10000}');
    final messages = <Msg>[];
    messages.addAll(decoder.feed([...prefix, ...partial]));
    messages.addAll(decoder.feed([0x07, 0x61]));

    expect(messages.length, greaterThan(1));
    expect((messages.last as KeyPressMsg).keyEvent.text, 'a');
  });

  test('fragmented bracketed paste preserves Unicode text', () {
    final decoder = TerminalInputDecoder();
    final data = utf8.encode('\x1b[200~नमस्ते🙂\x1b[201~');
    final messages = <Msg>[];

    for (final byte in data) {
      messages.addAll(decoder.feed([byte]));
    }

    expect(messages.whereType<PasteMsg>().single.content, 'नमस्ते🙂');
    expect(messages.whereType<PasteStartMsg>(), hasLength(1));
    expect(messages.whereType<PasteEndMsg>(), hasLength(1));
  });

  group('ESC before a sequence', () {
    // Each input after one ESC, with what the two give together.
    const cases = {
      // A key without Alt gets it: some terminals send Alt that way.
      '\x1b[A': ['alt+up'],
      '\x1b[H': ['alt+home'],
      '\x1b[F': ['alt+end'],
      '\x1b[Z': ['alt+shift+tab'],
      '\x1b[3~': ['alt+delete'],
      '\x1b[15~': ['alt+f5'],
      '\x1b[1;5C': ['ctrl+alt+right'],
      '\x1bOA': ['alt+up'],
      '\x1bOP': ['alt+f1'],
      // Anything else leaves the ESC an Escape key.
      '\x1b[1;3A': ['esc', 'alt+up'],
      '\x1b[1;1:3A': ['esc', 'KeyReleaseMsg up'],
      '\x1b[?2026;2\$y': ['esc', 'ModeReportMsg'],
      '\x1b[5;7R': ['esc', 'CursorPositionMsg'],
      '\x1b[?1u': ['esc', 'KeyboardEnhancementsMsg'],
      '\x1b[<0;3;4M': ['esc', 'MouseClickMsg'],
      '\x1b[I': ['esc', 'FocusMsg'],
      '\x1b[O': ['esc', 'BlurMsg'],
      '\x1b[200~hi\x1b[201~': [
        'esc',
        'PasteStartMsg',
        'PasteMsg hi',
        'PasteEndMsg',
      ],
      '\x1b]11;rgb:1111/2222/3333\x07': ['esc', 'BackgroundColorMsg'],
      '\x1b]11;rgb:1111/2222/3333\x1b\\': ['esc', 'BackgroundColorMsg'],
      '\x1bP1+r626f6c64=31\x1b\\': ['esc', 'CapabilityMsg'],
      '\x1b[?62c': ['esc'], // a reply that gives no message
      '\x1bOx': ['esc', 'unknown'], // an SS3 key that no table has
      '\x1bx': ['esc', 'alt+x'],
      '\x1b\x1b[A': ['esc', 'alt+up'],
    };

    for (final MapEntry(key: input, value: expected) in cases.entries) {
      test('${jsonEncode(input)} gives ${expected.join(', ')}', () {
        final bytes = utf8.encode('\x1b$input');
        for (final after in ['', 'z']) {
          final all = [...bytes, ...utf8.encode(after)];
          final want = [...expected, if (after.isNotEmpty) after];
          final whole = TerminalInputDecoder();
          expect(whole.feed(all).map(_name), want);
          expect(whole.hasPendingLoneEscape, isFalse);
          for (var at = 1; at < all.length; at++) {
            final split = TerminalInputDecoder();
            expect(
              [
                ...split.feed(all.sublist(0, at)),
                ...split.feed(all.sublist(at))
              ].map(_name),
              want,
              reason: 'split at $at',
            );
          }
          final single = TerminalInputDecoder();
          expect(
              [
                for (final byte in all) ...single.feed([byte])
              ].map(_name),
              want);
        }
      });
    }

    test('two ESC and nothing more are two key presses after the timeout', () {
      final decoder = TerminalInputDecoder();
      expect(decoder.feed([0x1b, 0x1b]), isEmpty);
      expect(decoder.hasPendingLoneEscape, isTrue);
      expect(decoder.takeLoneEscapeIfStillPending().map(_name), ['esc', 'esc']);
      expect(decoder.hasPendingLoneEscape, isFalse);
      expect(decoder.takeLoneEscapeIfStillPending(), isEmpty);
      expect(decoder.feed([0x78]).map(_name), ['x']);
    });

    test('the timeout gives the ESC and keeps the unfinished sequence', () {
      for (final (first, rest, last) in [
        ('\x1b[', '?2026;2\$y', 'ModeReportMsg'),
        ('\x1b[', 'A', 'up'),
        ('\x1b[1;5', 'C', 'ctrl+right'),
        ('\x1bO', 'A', 'up'),
      ]) {
        final decoder = TerminalInputDecoder();
        expect(decoder.feed(utf8.encode('\x1b$first')), isEmpty);
        expect(decoder.hasPendingLoneEscape, isTrue, reason: first);
        expect(decoder.takeLoneEscapeIfStillPending().map(_name), ['esc']);
        expect(decoder.hasPendingLoneEscape, isFalse, reason: first);
        expect(decoder.feed(utf8.encode(rest)).map(_name), [last]);
      }
    });

    test('the ESC does not wait for a reply that has begun', () {
      for (final reply in ['\x1b[?', '\x1b[<', '\x1b[>', '\x1b]', '\x1bP']) {
        final decoder = TerminalInputDecoder();
        expect(decoder.feed(utf8.encode('\x1b$reply')).map(_name), ['esc'],
            reason: jsonEncode(reply));
        expect(decoder.hasPendingLoneEscape, isFalse);
      }
    });

    test('the key keeps its other fields', () {
      final msg = TerminalInputDecoder()
          .feed(utf8.encode('\x1b\x1b[97:65:98;2:2;65u'))
          .single as KeyPressMsg;
      final key = msg.keyEvent;
      expect(key.modifiers, {KeyMod.alt, KeyMod.shift});
      expect(key.text, 'A');
      expect(key.codePoint, 97);
      expect(key.shiftedCode, 65);
      expect(key.baseCode, 98);
      expect(key.associatedText, 'A');
      expect(key.isRepeat, isTrue);
    });

    test('a long unfinished sequence after an ESC resumes scanning', () {
      // The fastest of three runs, one byte at a time.
      Duration time(String input, List<String> want) {
        final bytes = utf8.encode(input);
        final runs = <Duration>[];
        for (var run = 0; run < 3; run++) {
          final decoder = TerminalInputDecoder();
          final messages = <Msg>[];
          final clock = Stopwatch()..start();
          for (final byte in bytes) {
            messages.addAll(decoder.feed([byte]));
          }
          runs.add(clock.elapsed);
          expect(messages.map(_name), want);
        }
        return runs.reduce((a, b) => a < b ? a : b);
      }

      final sequence = '\x1b[${'1;' * 20000}za';
      final alone = time(sequence, ['a']);
      final afterEscape = time('\x1b$sequence', ['esc', 'a']);
      // Scanning from the start for each byte takes over 100 times as long.
      expect(afterEscape, lessThan(alone * 25));
    });
  });

  test('keys and replies glued together: none is lost, no reply is text', () {
    // What each input gives, and what it gives right after an ESC.
    const inputs = <String, (List<String>, List<String>)>{
      'a': (['a'], ['alt+a']),
      '\r': (['enter'], ['alt+enter']),
      'é': (['é'], ['alt+é']),
      '\x1b[A': (['up'], ['alt+up']),
      '\x1b[1;2B': (['shift+down'], ['alt+shift+down']),
      '\x1b[5~': (['pgup'], ['alt+pgup']),
      '\x1bOQ': (['f2'], ['alt+f2']),
      '\x1b[?2027;0\$y': (['ModeReportMsg'], ['esc', 'ModeReportMsg']),
      '\x1b]11;rgb:0/0/0\x07': (
        ['BackgroundColorMsg'],
        ['esc', 'BackgroundColorMsg']
      ),
      '\x1b]10;rgb:0/0/0\x1b\\': (
        ['ForegroundColorMsg'],
        ['esc', 'ForegroundColorMsg']
      ),
      '\x1b[3;4R': (['CursorPositionMsg'], ['esc', 'CursorPositionMsg']),
      '\x1b[<64;1;1M': (['MouseWheelMsg'], ['esc', 'MouseWheelMsg']),
      '\x1b[I': (['FocusMsg'], ['esc', 'FocusMsg']),
      '\x1b[200~[A\x1b[201~': (
        ['PasteStartMsg', 'PasteMsg [A', 'PasteEndMsg'],
        ['esc', 'PasteStartMsg', 'PasteMsg [A', 'PasteEndMsg']
      ),
    };
    final random = Random(1);
    for (var round = 0; round < 3000; round++) {
      final bytes = <int>[];
      final want = <String>[];
      var escape = false;
      for (var n = 1 + random.nextInt(8); n > 0; n--) {
        if (random.nextInt(3) == 0) {
          if (escape) want.add('esc');
          escape = true;
          bytes.add(0x1b);
          continue;
        }
        final MapEntry(key: input, value: (alone, afterEscape)) =
            inputs.entries.elementAt(random.nextInt(inputs.length));
        bytes.addAll(utf8.encode(input));
        want.addAll(escape ? afterEscape : alone);
        escape = false;
      }
      if (escape) want.add('esc');

      final decoder = TerminalInputDecoder();
      final got = <Msg>[];
      for (var at = 0; at < bytes.length;) {
        final end = min(bytes.length, at + 1 + random.nextInt(6));
        got.addAll(decoder.feed(bytes.sublist(at, end)));
        at = end;
      }
      got.addAll(decoder.takeLoneEscapeIfStillPending());
      expect(got.map(_name), want,
          reason: 'round $round: ${jsonEncode(utf8.decode(bytes))}');
    }
  });
}

/// The keystroke of a key press, or the type of another message.
String _name(Msg msg) => switch (msg) {
      KeyPressMsg() => msg.key,
      KeyReleaseMsg() => 'KeyReleaseMsg ${msg.key}',
      PasteMsg() => 'PasteMsg ${msg.content}',
      _ => '${msg.runtimeType}',
    };
