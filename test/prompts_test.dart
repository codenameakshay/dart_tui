import 'package:dart_tui/cli.dart';
import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/testing.dart';
import 'package:test/test.dart';

/// Drives [body] (a prompt helper) with the test harness.
TuiTester _drive(Future<Object?> Function() body) {
  final t = TuiTester.run(body);
  addTearDown(t.dispose);
  return t;
}

void main() {
  group('promptSelect', () {
    test('down + enter selects the second choice', () async {
      final t = _drive(() => promptSelect(['a', 'b', 'c']));
      expectScreen(t.screen, 'test/goldens/prompt_select.txt');
      await t.press('down');
      expectScreen(t.screen, 'test/goldens/prompt_select_down.txt');
      await t.press('enter');
      expect((await t.done()).value, 'b');
    });

    test('ctrl+c cancels and returns null', () async {
      final t = _drive(() => promptSelect(['a', 'b', 'c']));
      await t.press('ctrl+c');
      expect((await t.done()).value, isNull);
    });

    test('empty choices returns null immediately', () async {
      expect(await promptSelect([]), isNull);
    });
  });

  group('promptConfirm', () {
    for (final (key, want) in [
      ('y', true),
      ('n', false),
      ('enter', false), // the default is no
      ('ctrl+c', null),
    ]) {
      test('$key returns $want', () async {
        final t = _drive(() => promptConfirm('ok?'));
        expectScreen(t.screen, 'test/goldens/prompt_confirm.txt');
        await t.press(key);
        expect((await t.done()).value, want);
      });
    }

    test('LF (ctrl+j on some terminals) takes the default, no', () async {
      final t = _drive(() => promptConfirm('ok?'));
      await t.type('\n');
      expect((await t.done()).value, isFalse);
    });
  });

  test('Form.run submits the current confirm value on Enter and LF', () async {
    for (final initial in [true, false]) {
      for (final key in ['\r', '\n']) {
        final form = Form([
          Group([Field.confirm(key: 'ok', title: 'OK?', initial: initial)]),
        ]);
        final t = _drive(form.run);
        await t.type(key);
        final values = (await t.done()).value as FormValues;
        expect(values.get<bool>('ok'), initial,
            reason: 'initial: $initial, key: ${key.codeUnits}');
      }
    }
  });

  group('promptInput', () {
    test('accepts and backspaces an entire emoji grapheme', () async {
      final t = _drive(() => promptInput('name'));
      await t.type('a😀');
      expect(t.screen, 'name a😀█');
      await t.press('backspace');
      await t.press('enter');
      expect((await t.done()).value, 'a');
    });

    test('typing then enter returns the value', () async {
      final t = _drive(() => promptInput('name'));
      await t.type('hi');
      expectScreen(t.screen, 'test/goldens/prompt_input.txt');
      await t.press('enter');
      expect((await t.done()).value, 'hi');
    });

    test('backspace deletes before enter', () async {
      final t = _drive(() => promptInput('name'));
      await t.type('hi');
      await t.press('backspace');
      await t.press('enter');
      expect((await t.done()).value, 'h');
    });

    test('accepts a space between words', () async {
      final t = _drive(() => promptInput('name'));
      await t.type('a b');
      await t.press('enter');
      expect((await t.done()).value, 'a b');
    });

    test('accepts bracketed paste and sanitizes line breaks and controls',
        () async {
      final t = _drive(() => promptInput('name'));
      await t.paste('a\r\nb\tc\x00\x07\x7f\u0085d');
      await t.press('enter');
      expect((await t.done()).value, 'a b cd');
    });

    test('ctrl+c cancels', () async {
      final t = _drive(() => promptInput('name'));
      await t.press('ctrl+c');
      expect((await t.done()).value, isNull);
    });
  });

  test('an answered prompt leaves one line; a cancelled one its frame',
      () async {
    for (final (prompt, keys, line)
        in <(Future<Object?> Function(), List<String>, String)>[
      (() => promptSelect(['a', 'b'], title: 'Pick'), ['down'], 'Pick b'),
      (() => promptMultiSelect(['a', 'b'], title: 'Any'), ['a'], 'Any [a, b]'),
      (() => promptConfirm('Ok?', defaultValue: true), [], 'Ok? Yes'),
      (() => promptInput('Name'), ['A', 'd', 'a'], 'Name Ada'),
      (() => promptInput('Key', hidden: true), ['x'], 'Key ******'),
    ]) {
      for (final (end, folds) in [('enter', true), ('esc', false)]) {
        final t = TuiTester.run(prompt);
        addTearDown(t.dispose);
        for (final key in keys) {
          await t.press(key);
        }
        final before = t.screen;
        await t.press(end);
        final screen = (await t.done()).screen;
        expect(screen, folds ? line : before, reason: '$line, $end');
      }
    }
  });

  test('a label with a space at its end draws like one without', () async {
    final bold = const Style(isBold: true).render;
    final prompts = <String, Future<Object?> Function(String, Logger?)>{
      'input': (label, _) => promptInput(label),
      'confirm': (label, _) => promptConfirm(label),
      'confirm-yes': (label, _) => promptConfirm(label, defaultValue: true),
      'select': (label, _) => promptSelect(['yes'], title: label),
      'multi-select': (label, _) => promptMultiSelect(['yes'], title: label),
      'logger': (label, logger) => logger!.prompt(label, defaultValue: 'app'),
    };
    Future<List<String>> frames(String name, String label) async {
      final t = TuiTester.run(() => prompts[name]!(label, Logger()));
      addTearDown(t.dispose);
      final first = t.screen;
      await t.press('y');
      if (!name.startsWith('confirm')) await t.press('enter');
      return [first, (await t.done()).screen];
    }

    for (final name in prompts.keys) {
      final want = await frames(name, 'Notes:');
      for (final label in ['Notes: ', bold('Notes:'), bold('Notes: ')]) {
        expect(await frames(name, label), want, reason: '$name: $label');
      }
      expect(want.last, startsWith('Notes: '), reason: name);
      expect(want.join(), isNot(contains('Notes:  ')), reason: name);
    }
    for (final name in ['input', 'confirm', 'confirm-yes', 'logger']) {
      for (final label in ['', bold('')]) {
        for (final frame in await frames(name, label)) {
          expect(frame, isNot(startsWith(' ')), reason: '$name: $label');
        }
      }
    }
  });
}
