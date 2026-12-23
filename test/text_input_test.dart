import 'package:characters/characters.dart';
import 'package:dart_tui/dart_tui.dart';
import 'package:test/test.dart';

KeyPressMsg _k(KeyCode c) => KeyPressMsg(TeaKey(code: c));
KeyPressMsg _rune(String t) => KeyPressMsg(TeaKey(code: KeyCode.rune, text: t));

TextInputModel _apply(TextInputModel m, KeyMsg msg) =>
    m.update(msg).$1 as TextInputModel;

void main() {
  group('TextInputModel editing', () {
    test('non-key message is ignored', () {
      final m = TextInputModel(value: 'x');
      expect(m.update(WindowSizeMsg(10, 10)).$1, same(m));
    });

    test('typing inserts at the cursor', () {
      var m = TextInputModel();
      m = _apply(m, _rune('h'));
      m = _apply(m, _rune('i'));
      expect(m.value, 'hi');
      expect(m.cursorPos, 2);
    });

    test('inserts multi-grapheme text atomically and advances the cursor', () {
      final m = _apply(
        TextInputModel(value: 'ab', cursorPos: 1),
        _rune('❤️c'),
      );

      expect(m.value, 'a❤️cb');
      expect(m.cursorPos, 3);
    });

    test('space key inserts a literal space, not "space"', () {
      final m = _apply(TextInputModel(value: 'a', cursorPos: 1), _rune(' '));
      expect(m.value, 'a ');
    });

    test('insert in the middle', () {
      var m = TextInputModel(value: 'ac', cursorPos: 1);
      m = _apply(m, _rune('b'));
      expect(m.value, 'abc');
      expect(m.cursorPos, 2);
    });

    test('backspace removes before cursor; no-op at start/empty', () {
      expect(
          _apply(TextInputModel(value: 'ab', cursorPos: 2),
                  _k(KeyCode.backspace))
              .value,
          'a');
      expect(
          TextInputModel(value: 'ab', cursorPos: 0)
              .update(_k(KeyCode.backspace))
              .$1,
          isA<TextInputModel>().having((m) => m.value, 'value', 'ab'));
      expect(TextInputModel().update(_k(KeyCode.backspace)).$1,
          isA<TextInputModel>().having((m) => m.value, 'value', ''));
    });

    test('delete removes at cursor; no-op at end', () {
      expect(
          _apply(TextInputModel(value: 'ab', cursorPos: 0), _k(KeyCode.delete))
              .value,
          'b');
      expect(
          _apply(TextInputModel(value: 'ab', cursorPos: 2), _k(KeyCode.delete))
              .value,
          'ab');
    });

    test('delete normalizes a negative cursorPos', () {
      final next = TextInputModel(value: 'ab', cursorPos: -5)
          .update(KeyPressMsg(const TeaKey(code: KeyCode.delete)))
          .$1 as TextInputModel;
      expect(next.value, 'b');
      expect(next.cursorPos, 0);
    });

    test('left/right/home/end move the cursor with clamping', () {
      expect(
          _apply(TextInputModel(value: 'ab', cursorPos: 2), _k(KeyCode.left))
              .cursorPos,
          1);
      expect(
          _apply(TextInputModel(value: 'ab', cursorPos: 0), _k(KeyCode.left))
              .cursorPos,
          0);
      expect(
          _apply(TextInputModel(value: 'ab', cursorPos: 0), _k(KeyCode.right))
              .cursorPos,
          1);
      expect(
          _apply(TextInputModel(value: 'ab', cursorPos: 2), _k(KeyCode.right))
              .cursorPos,
          2);
      expect(
          _apply(TextInputModel(value: 'ab', cursorPos: 1), _k(KeyCode.home))
              .cursorPos,
          0);
      expect(
          _apply(TextInputModel(value: 'ab', cursorPos: 0), _k(KeyCode.end))
              .cursorPos,
          2);
    });

    test('charLimit blocks further input', () {
      final m = TextInputModel(value: 'ab', cursorPos: 2, charLimit: 2);
      expect(_apply(m, _rune('c')).value, 'ab');
    });

    test('charLimit rejects an entire multi-grapheme text event', () {
      final m = TextInputModel(value: 'ab', cursorPos: 2, charLimit: 3);
      final next = _apply(m, _rune('cd'));

      expect(next.value, 'ab');
      expect(next.cursorPos, 2);
    });

    test('unfocused ignores typing', () {
      final m = TextInputModel(focused: false);
      expect(_apply(m, _rune('a')).value, '');
    });

    test('esc is a no-op', () {
      final m = TextInputModel(value: 'a');
      expect(m.update(_k(KeyCode.escape)).$1, same(m));
    });
  });

  group('TextInputModel validation', () {
    test('enter with passing validator does not emit', () {
      final m = TextInputModel(value: 'abc', validate: (v) => v.length >= 3);
      final (_, cmd) = m.update(_k(KeyCode.enter));
      expect(cmd, isNull);
    });

    test('enter with failing validator emits ValidationFailedMsg', () async {
      final m = TextInputModel(value: 'ab', validate: (v) => v.length >= 3);
      final (_, cmd) = m.update(_k(KeyCode.enter));
      expect(cmd, isNotNull);
      final produced = await cmd!();
      expect(produced, isA<ValidationFailedMsg>());
      expect((produced as ValidationFailedMsg).value, 'ab');
    });

    test('enter with no validator is a no-op', () {
      final m = TextInputModel(value: 'x');
      expect(m.update(_k(KeyCode.enter)).$1, same(m));
    });
  });

  group('TextInputModel suggestions', () {
    test('exposes ordered matches and the selected suggestion', () {
      final m = TextInputModel(
        value: 'AP',
        suggestions: ['apple', 'apricot', 'banana', 'AP'],
        suggestionIndex: 1,
      );

      expect(m.matchedSuggestions, ['apple', 'apricot']);
      expect(() => m.matchedSuggestions.add('append'), throwsUnsupportedError);
      expect(m.currentSuggestionIndex, 1);
      expect(m.currentSuggestion, 'apricot');
      expect(_apply(m, _k(KeyCode.tab)).value, 'apricot');
    });

    test('immutable suggestion selection wraps and resets after editing', () {
      final m = TextInputModel(
        value: 'ap',
        suggestions: ['apple', 'apricot'],
      );
      final previous = m.previousSuggestion();
      expect(previous.currentSuggestionIndex, 1);
      expect(previous.nextSuggestion().currentSuggestionIndex, 0);
      expect(_apply(m, _k(KeyCode.down)).currentSuggestionIndex, 1);
      expect(_apply(m, _k(KeyCode.up)).currentSuggestionIndex, 1);
      expect(m.currentSuggestionIndex, 0);

      final edited = _apply(previous, _rune('p'));
      expect(edited.currentSuggestionIndex, 0);
    });

    test('empty matches have no current suggestion', () {
      final m = TextInputModel(value: 'zz', suggestions: ['apple']);
      expect(m.matchedSuggestions, isEmpty);
      expect(m.currentSuggestionIndex, 0);
      expect(m.currentSuggestion, isNull);
    });

    test('tab accepts the active suggestion', () {
      final m = TextInputModel(value: 'ap', suggestions: ['apple', 'apricot']);
      final next = _apply(m, _k(KeyCode.tab));
      expect(next.value, 'apple');
      expect(next.cursorPos, 5);
    });

    test('tab with no matching suggestion is a no-op', () {
      final m = TextInputModel(value: 'zz', suggestions: ['apple']);
      expect(m.update(_k(KeyCode.tab)).$1, same(m));
    });
  });

  group('TextInputModel introspection and movement', () {
    test('cursor column is a grapheme index, not a terminal-cell offset', () {
      final m = TextInputModel(value: '👨‍👩‍👧‍👦é', cursorPos: 1);
      expect(m.cursorColumn, 1);
      expect(m.view().cursor!.x, 2);
    });

    test('moves immutably to input start and end', () {
      final m = TextInputModel(value: '👨‍👩‍👧‍👦é', cursorPos: 1);
      final start = m.moveToStart();
      final end = m.moveToEnd();

      expect(start.cursorColumn, 0);
      expect(end.cursorColumn, 2);
      expect(m.cursorColumn, 1);
    });
  });

  group('TextInputModel view', () {
    test('unfocused empty shows placeholder (with and without label)', () {
      expect(
          TextInputModel(focused: false, placeholder: 'type…').view().content,
          contains('type…'));
      final withLabel =
          TextInputModel(focused: false, placeholder: 'x', label: 'Name')
              .view();
      expect(withLabel.content, contains('Name'));
    });

    test('normal echo shows the value and sets a bar cursor', () {
      final v = TextInputModel(value: 'ab', cursorPos: 1).view();
      expect(v.content, contains('ab'));
      expect(v.cursor, isNotNull);
      expect(v.cursor!.shape, CursorShape.bar);
      expect(v.cursor!.x, 1);
    });

    test('password echo shows bullets', () {
      final v =
          TextInputModel(value: 'abc', echoMode: EchoMode.password).view();
      expect(v.content, contains('•••'));
      expect(v.content, isNot(contains('abc')));
    });

    test('none echo shows nothing for the value', () {
      final v = TextInputModel(value: 'secret', echoMode: EchoMode.none).view();
      expect(v.content, isNot(contains('secret')));
    });

    test('suggestion suffix is rendered after the value', () {
      final v = TextInputModel(value: 'ap', suggestions: ['apple']).view();
      expect(v.content, contains('ple'));
    });

    test('double-width label offsets the cursor', () {
      final v = TextInputModel(value: '你', cursorPos: 1, label: 'X').view();
      // label 'X' + space = width 2, plus one double-width char = 2 → x == 4
      expect(v.cursor!.x, 4);
    });
  });

  group('TextInputModel multi-scalar graphemes', () {
    const family = '\u{1F468}\u200D\u{1F469}\u200D\u{1F467}';

    // The parser delivers one KeyPressMsg per Unicode scalar.
    TextInputModel typeScalars(TextInputModel m, String text) {
      for (final rune in text.runes) {
        m = _apply(m, _rune(String.fromCharCode(rune)));
      }
      return m;
    }

    test('appended scalars match a full segmentation', () {
      // Flags pair regional indicators; typing them one by one at the end must
      // give the same graphemes as segmenting the final value.
      const text = '\u{1F1EE}\u{1F1F3}\u{1F1FA}\u{1F1F8}a\u0301$family';
      var m = typeScalars(TextInputModel(), text);
      expect(m.value, text);
      expect(m.cursorPos, text.characters.length);
      for (var left = text.characters.length; left > 0; left--) {
        m = _apply(m, _k(KeyCode.backspace));
        expect(m.value, text.characters.take(left - 1).toString());
      }
    });

    test('completing a surrogate pair across the cursor resegments the value',
        () {
      for (final suffix in ['', 'Z']) {
        final initial = TextInputModel(
          value: '\u{1F1E6}\uD83C$suffix',
          cursorPos: 2,
        );
        final next = _apply(initial, _rune('\uDDE7'));
        final expected = '\u{1F1E6}\u{1F1E7}$suffix';

        expect(next.value, expected, reason: 'suffix=$suffix');
        expect(next.cursorPos, 1, reason: 'suffix=$suffix');
        expect(next.cursorColumn, 1, reason: 'suffix=$suffix');
        expect(next.view().cursor!.x, 2, reason: 'suffix=$suffix');
        expect(
          _apply(next.copyWith(label: 'copy'), _k(KeyCode.backspace)).value,
          suffix,
          reason: 'backspace must remove the completed flag as one grapheme',
        );
        if (suffix.isNotEmpty) {
          final deleted = _apply(next, _k(KeyCode.delete));
          expect(deleted.value, '\u{1F1E6}\u{1F1E7}');
          expect(deleted.value.characters.length, 1);
        }
      }
    });

    test('completing a surrogate pair can fit a grapheme charLimit', () {
      for (final viaPaste in [false, true]) {
        final initial = TextInputModel(
          value: '\u{1F1E6}\uD83C',
          cursorPos: 2,
          charLimit: 1,
        );
        final next = viaPaste
            ? initial.update(PasteMsg('\uDDE7')).$1 as TextInputModel
            : _apply(initial, _rune('\uDDE7'));

        expect(next.value, '\u{1F1E6}\u{1F1E7}', reason: 'paste=$viaPaste');
        expect(next.value.characters.length, 1, reason: 'paste=$viaPaste');
        expect(next.cursorPos, 1, reason: 'paste=$viaPaste');
        expect(_apply(next, _k(KeyCode.backspace)).value, '',
            reason: 'paste=$viaPaste');
      }
    });

    test('surrogate completion counts a supplementary combining mark', () {
      final initial = TextInputModel(
        value: '\u{1F1E6}\uD83CZ',
        cursorPos: 2,
        charLimit: 2,
      );
      final next = _apply(initial, _rune('\uDDE7\u{E0100}'));

      expect(next.value, '\u{1F1E6}\u{1F1E7}\u{E0100}Z');
      expect(next.value.characters.length, 2);
      expect(next.cursorPos, 1);
      expect(next.cursorColumn, 1);
      expect(next.view().cursor!.x, 2);
      expect(_apply(next, _k(KeyCode.backspace)).value, 'Z');
    });

    test('right-boundary surrogate completion keeps cursor within graphemes',
        () {
      final initial = TextInputModel(value: 'a\uDD65', cursorPos: 1);
      final next = _apply(initial, _rune('\uD834'));

      expect(next.value, 'a\u{1D165}');
      expect(next.value.characters.length, 1);
      expect(next.cursorPos, 1);
      expect(next.cursorColumn, 1);
      expect(next.view().cursor!.x, 2); // The stem takes a cell of its own.
      expect(_apply(next, _k(KeyCode.backspace)).value, '');
    });

    test('combining mark merges into the previous grapheme', () {
      var m = typeScalars(TextInputModel(), 'e\u0301');
      expect(m.value, 'e\u0301');
      expect(m.value.length, 2);
      expect(m.cursorPos, 1);
      expect(m.view, returnsNormally);
      m = _apply(m, _rune('x'));
      expect(m.value, 'e\u0301x');
      expect(m.cursorPos, 2);
    });

    test('backspace after a typed family removes the whole family', () {
      var m = typeScalars(TextInputModel(), family);
      expect(m.value, family);
      expect(m.cursorPos, 1);
      m = _apply(m, _k(KeyCode.backspace));
      expect(m.value, '');
      expect(m.cursorPos, 0);
    });

    for (final (name, cluster) in const [
      ('family', family),
      ('skin tone', '\u{1F44D}\u{1F3FD}'),
      ('flag', '\u{1F1EE}\u{1F1F3}'),
      ('variation selector', '\u2764\uFE0F'),
    ]) {
      test('$name typed before existing text lands after the cluster', () {
        var m = typeScalars(TextInputModel(value: 'Z'), cluster);
        expect(m.value, '${cluster}Z');
        expect(m.cursorPos, 1);
        expect(m.view, returnsNormally);
        m = _apply(m, _rune('x'));
        expect(m.value, '${cluster}xZ');
        expect(m.cursorPos, 2);
      });
    }

    test('charLimit counts graphemes, not scalars', () {
      var m = typeScalars(TextInputModel(charLimit: 1), family);
      expect(m.value, family);
      m = _apply(m, _rune('x'));
      expect(m.value, family);
    });
  });

  group('TextInputModel bracketed paste', () {
    TextInputModel paste(TextInputModel m, String content) =>
        m.update(PasteMsg(content)).$1 as TextInputModel;

    test('inserts at the cursor and advances it', () {
      final m = paste(TextInputModel(value: 'ab', cursorPos: 1), 'XY');
      expect(m.value, 'aXYb');
      expect(m.cursorPos, 3);
    });

    test('turns each newline or tab into one space', () {
      final m = paste(TextInputModel(), 'a\r\nb\rc\nd\te');
      expect(m.value, 'a b c d e');
      expect(m.cursorPos, 9);
    });

    test('drops control characters so ESC cannot reach the terminal', () {
      final m = paste(TextInputModel(), 'a\x1b[31mb\x00\x07\x7fc');
      expect(m.value, 'a[31mbc');
    });

    test('merges multi-scalar graphemes into the surrounding text', () {
      final m = paste(
        TextInputModel(value: 'Z'),
        '\u{1F468}\u200D\u{1F469}',
      );
      expect(m.value, '\u{1F468}\u200D\u{1F469}Z');
      expect(m.cursorPos, 1);
      expect(m.view, returnsNormally);
    });

    test('truncates to charLimit', () {
      final m = paste(
          TextInputModel(value: 'ab', cursorPos: 2, charLimit: 5), 'cdefgh');
      expect(m.value, 'abcde');
      expect(m.cursorPos, 5);
      expect(paste(m, 'x').value, 'abcde');
    });

    test('keeps a combining mark that joins at the cursor under charLimit', () {
      final m = paste(
        TextInputModel(value: 'aZ', cursorPos: 1, charLimit: 2),
        '\u0301x',
      );
      expect(m.value, 'a\u0301Z');
      expect(m.cursorPos, 1);
    });

    test('counts a flag merge with the original suffix when truncating', () {
      final m = paste(
        TextInputModel(value: '\u{1F1E7}Z', cursorPos: 0, charLimit: 3),
        '\u{1F1E6}xy',
      );
      expect(m.value, '\u{1F1E6}\u{1F1E7}Z');
      expect(m.cursorPos, 1);
    });

    test('allows a pasted ZWJ sequence to merge both cursor boundaries', () {
      final m = paste(
        TextInputModel(value: '\u{1F468}\u{1F467}', cursorPos: 1, charLimit: 1),
        '\u200Dx',
      );
      expect(m.value, '\u{1F468}\u200D\u{1F467}');
      expect(m.cursorPos, 1);
    });

    test('keeps the longest ZWJ prefix that merges both cursor boundaries', () {
      final m = paste(
        TextInputModel(value: '\u{1F468}\u{1F467}', cursorPos: 1, charLimit: 1),
        '\u200D\u{1F469}\u200Dx',
      );
      expect(m.value, '\u{1F468}\u200D\u{1F469}\u200D\u{1F467}');
      expect(m.cursorPos, 1);
    });

    test('truncates a large paste without per-grapheme rebuilding', () {
      const limit = 100000;
      final m = paste(TextInputModel(charLimit: limit), 'x' * (limit + 1));
      expect(m.value, 'x' * limit);
      expect(m.cursorPos, limit);
    }, timeout: const Timeout(Duration(seconds: 5)));

    test('is ignored while unfocused', () {
      final m = TextInputModel(value: 'ab', focused: false);
      expect(paste(m, 'x'), same(m));
    });

    test('paste start and end markers are ignored', () {
      final m = TextInputModel(value: 'ab');
      expect(m.update(PasteStartMsg()).$1, same(m));
      expect(m.update(PasteEndMsg()).$1, same(m));
    });
  });

  test('a cursor past the end of the value is at the end', () {
    final cleared =
        TextInputModel(value: 'hello', cursorPos: 5).copyWith(value: '');
    expect(cleared.view().cursor!.x, 0);
    for (final key in [
      KeyCode.backspace,
      KeyCode.delete,
      KeyCode.left,
      KeyCode.right,
    ]) {
      final next = cleared
          .copyWith(value: 'ab')
          .update(KeyPressMsg(TeaKey(code: key)))
          .$1 as TextInputModel;
      expect(next.value, key == KeyCode.backspace ? 'a' : 'ab');
      expect(next.view().cursor!.x, key == KeyCode.right ? 2 : isIn([1, 2]));
    }
  });

  test('the cursor follows what is drawn in a password or hidden field', () {
    int column(EchoMode mode) => TextInputModel(
          label: 'Key',
          value: '日本',
          cursorPos: 2,
          echoMode: mode,
        ).view().cursor!.x;
    expect(column(EchoMode.normal), 8);
    expect(column(EchoMode.password), 6);
    // Its place would tell how long the secret is.
    expect(column(EchoMode.none), 4);
  });
}
