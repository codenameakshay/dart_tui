import 'dart:async';

import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/testing.dart';
import 'package:test/test.dart';

/// A check the test answers by hand.
final class Server {
  final asked = <String>[];
  final _answers = <Completer<String?>>[];

  AsyncCheck<String> check({
    Duration debounce = Duration.zero,
    Duration timeout = const Duration(minutes: 1),
  }) =>
      AsyncCheck((value) {
        asked.add(value);
        final answer = Completer<String?>();
        _answers.add(answer);
        return answer.future;
      }, debounce: debounce, timeout: timeout);

  void answer(int call, [String? error]) => _answers[call].complete(error);
  void fail(int call, Object error) => _answers[call].completeError(error);
}

/// Never due while a test runs, so only leaving the field starts the check.
const never = Duration(hours: 1);

TuiTester start(Form form) {
  final t = TuiTester(form);
  addTearDown(t.dispose);
  return t;
}

Form formOf(TuiTester t) => t.model! as Form;

void main() {
  test('checks a value once it stays the same, and shows both states',
      () async {
    final server = Server();
    final t = start(Form([
      Group([
        Field.input(
          key: 'name',
          title: 'Name',
          validateAsync:
              server.check(debounce: const Duration(milliseconds: 50)),
        ),
      ]),
    ]));
    await t.type('ada');
    expect(server.asked, isEmpty);
    expect(t.screen, contains('Name  checking…'));
    expect(formOf(t).isChecking, isTrue);
    await _until(() => server.asked.isNotEmpty);
    expect(server.asked, ['ada']);
    server.answer(0, 'Taken.');
    await t.waitFor((s) => s.contains('✗ Taken.') && !s.contains('checking'));
    // Moving in the text and a new size keep the answer.
    await t.press('left');
    await t.resize(60, 20);
    expect(t.screen, contains('✗ Taken.'));
    expect(server.asked, ['ada']);
    // A new value does not.
    await t.type('x');
    expect(t.screen, isNot(contains('Taken')));
  });

  test('ignores the answer for a value that has changed', () async {
    final server = Server();
    final t = start(Form([
      Group([
        Field.input(key: 'name', title: 'Name', validateAsync: server.check()),
      ]),
    ]));
    await t.type('a');
    await _until(() => server.asked.length == 1);
    await t.type('b');
    await _until(() => server.asked.length == 2);
    server.answer(0, 'A is taken.');
    await pumpEventQueue();
    await t.press('left');
    expect(t.screen, isNot(contains('taken')));
    expect(t.screen, contains('checking…'));
    server.answer(1);
    await t.waitFor((s) => !s.contains('checking'));
    expect(t.screen, isNot(contains('✗')));
  });

  test('runs the sync validator first', () async {
    final server = Server();
    final t = start(Form([
      Group([
        Field.input(
          key: 'name',
          title: 'Name',
          validate: (v) => v.length < 3 ? 'Too short.' : null,
          validateAsync: server.check(debounce: never),
        ),
      ]),
    ]));
    await t.type('ab');
    expect(t.screen, isNot(contains('checking')));
    await t.press('enter');
    expect(t.screen, contains('Too short.'));
    expect(server.asked, isEmpty);
    await t.type('c');
    await t.press('enter');
    expect(server.asked, ['abc']);
    expect(formOf(t).submitted, isFalse);
  });

  test('submits by itself once the checks pass', () async {
    final server = Server();
    final t = start(Form([
      Group([
        Field.input(
            key: 'name',
            title: 'Name',
            validateAsync: server.check(debounce: never)),
        Field.input(
            key: 'code',
            title: 'Code',
            initial: 'x',
            validateAsync: server.check(debounce: never)),
      ]),
    ]));
    await t.type('ada');
    await t.press('tab');
    expect(server.asked, ['ada'], reason: 'leaving ends the debounce');
    expect(formOf(t).fieldIndex, 1, reason: 'the user can go on');
    await t.press('enter');
    await t.press('enter');
    expect(server.asked, ['ada', 'x'], reason: 'each value is checked once');
    expect(t.screen, endsWith('checking… · esc cancel'));
    server.answer(1);
    await t.waitFor((s) => 'checking'.allMatches(s).length == 2);
    expect(formOf(t).submitted, isFalse);
    server.answer(0);
    expect(((await t.done()).outcome as FormValues).toMap(),
        {'name': 'ada', 'code': 'x'});
  });

  test('goes to the field that failed, and enter runs it again', () async {
    final server = Server();
    final t = start(Form([
      Group([
        Field.input(
            key: 'name',
            title: 'Name',
            validateAsync: server.check(debounce: never)),
        Field.confirm(key: 'ok', title: 'OK?'),
      ]),
    ]));
    await t.type('ada');
    await t.press('tab');
    await t.press('enter');
    server.fail(0, StateError('offline'));
    await t.waitFor((s) => s.contains('› Name'));
    expect(t.screen, contains('✗ The check failed: Bad state: offline.'));
    expect(t.screen, contains('tab next'), reason: 'no longer waiting');
    await t.press('enter');
    expect(server.asked, ['ada', 'ada']);
    expect(t.screen, contains('✗ The check failed'), reason: 'does not jump');
    server.answer(1);
    await t.waitFor((s) => !s.contains('✗'));
    await t.press('enter');
    expect((await t.done()).outcome, isNotNull);
  });

  test('a timeout and a check that throws at once are field errors', () async {
    for (final (check, message) in [
      (
        AsyncCheck<String>((_) => Completer<String?>().future,
            debounce: never, timeout: Duration.zero),
        'took too long'
      ),
      (AsyncCheck<String>((_) => throw 'no disk'), 'failed: no disk'),
      (
        AsyncCheck<String>((_) => throw 'no disk',
            onError: (e) => 'Sorry, $e.'),
        'Sorry, no disk.'
      ),
      (
        AsyncCheck<String>((_) => throw 'no disk', onError: (e) => throw 'x'),
        'failed: no disk'
      ),
    ]) {
      final t = start(Form([
        Group([
          Field.input(key: 'a', title: 'A', initial: 'v', validateAsync: check),
        ]),
      ]));
      await t.press('enter');
      await t.waitFor((s) => s.contains(message));
      expect(t.isRunning, isTrue);
      await t.dispose();
    }
  });

  test('an edit or going back stops a waiting submit', () async {
    for (final key in ['shift+tab', 'y']) {
      final server = Server();
      final t = start(Form([
        Group([
          Field.input(
              key: 'a',
              title: 'A',
              initial: 'v',
              validateAsync: server.check(debounce: never)),
          Field.confirm(key: 'ok', title: 'OK?'),
        ]),
      ]));
      await t.press('tab');
      await t.press('enter');
      expect(t.screen, contains('checking… · esc cancel'));
      await t.press(key);
      expect(t.screen, contains('tab next'));
      server.answer(0);
      await t.waitFor((s) => !s.contains('checking'));
      expect(formOf(t).submitted, isFalse, reason: key);
      await t.dispose();
    }
  });

  test('the next page waits, and going back keeps the check', () async {
    final server = Server();
    final t = start(Form([
      Group([
        Field.confirm(key: 'first', title: 'First?'),
      ]),
      Group([
        Field.input(
            key: 'a',
            title: 'A',
            initial: 'v',
            validateAsync: server.check(debounce: never)),
      ]),
      Group([Field.confirm(key: 'last', title: 'Last?')]),
    ]));
    await t.press('enter');
    await t.press('enter');
    expect(formOf(t).groupIndex, 1);
    await t.press('shift+tab');
    expect(formOf(t).groupIndex, 0);
    server.answer(0, 'Bad.');
    await pumpEventQueue();
    await t.press('enter');
    await t.waitFor((s) => s.contains('✗ Bad.'));
    await t.press('enter');
    server.answer(1);
    await t.waitFor((s) => s.contains('› Last?'));
    expect(server.asked, ['v', 'v']);
  });

  test('cancelling while a check runs returns null', () async {
    final server = Server();
    final t = TuiTester.run(Form([
      Group([
        Field.input(
            key: 'a',
            title: 'A',
            initial: 'v',
            validateAsync: server.check(debounce: never)),
      ]),
    ]).run);
    addTearDown(t.dispose);
    await t.press('enter');
    await t.press('ctrl+c');
    expect((await t.done()).value, isNull);
    server.answer(0, 'late');
  });

  test('a field that is hidden does not hold up the form', () async {
    final server = Server();
    final t = start(Form([
      Group([
        Field.input(
            key: 'a',
            title: 'A',
            initial: 'v',
            hidden: (v) => v.get<bool>('skip') == true,
            validateAsync: server.check(debounce: never)),
        Field.confirm(key: 'skip', title: 'Skip?'),
      ]),
    ]));
    await t.press('tab');
    await t.press('y');
    await t.press('enter');
    expect((await t.done()).outcome, isNotNull);
    expect(server.asked, ['v']);
  });

  test('works for every field that takes a check', () async {
    final asked = <Object?>[];
    AsyncCheck<T> check<T>() => AsyncCheck<T>((value) {
          asked.add(value);
          return null;
        });
    final t = start(Form([
      Group([
        Field.password(key: 'p', initial: 'pw', validateAsync: check()),
        Field.text(key: 't', initial: 'tx', validateAsync: check()),
        Field.select(key: 's', options: ['a'], validateAsync: check()),
        Field.selectOf<int>(
            key: 'n', options: const [Option('1', 1)], validateAsync: check()),
        Field.date(
            key: 'd',
            initial: CalendarDate(2026, 3, 14),
            validateAsync: check()),
        Field.time(key: 'c', initial: ClockTime(9, 0), validateAsync: check()),
        Field.date(key: 'e', optional: true, validateAsync: check()),
        Field.file(key: 'f', validateAsync: check()),
      ]),
    ]));
    for (var i = 0; i < 8; i++) {
      await t.press('tab');
    }
    expect((await t.done()).outcome, isNotNull);
    expect(
        asked, ['pw', 'tx', 'a', 1, CalendarDate(2026, 3, 14), ClockTime(9, 0)],
        reason: 'an empty date and file are not checked');
  });
}

Future<void> _until(bool Function() test) async {
  while (!test()) {
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
}
