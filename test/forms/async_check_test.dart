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

  test('dynamic options changing a select value drops its old running check',
      () async {
    final server = Server();
    final t = start(Form([
      Group([
        Field.select(key: 'country', title: 'Country', options: ['US', 'UK']),
        Field.selectOf<String>(
          key: 'city',
          title: 'City',
          optionsFor: (v) => v.get<String>('country') == 'US'
              ? const [Option('NYC', 'NYC')]
              : const [Option('London', 'London')],
          validateAsync: server.check(debounce: never),
        ),
      ]),
    ]));
    await t.press('tab');
    await t.press('enter');
    expect(server.asked, ['NYC']);
    await t.press('shift+tab');
    await t.press('down'); // country -> UK, city -> London
    server.answer(0, 'NYC full.');
    await pumpEventQueue();
    await t.press('up'); // country -> US, city -> NYC again
    expect(formOf(t).isChecking, isFalse);
    await t.press('tab');
    await t.press('enter');
    expect(server.asked, ['NYC', 'NYC']);
    server.answer(1);
    expect(((await t.done()).outcome as FormValues).toMap(),
        {'country': 'US', 'city': 'NYC'});
  });

  test('dynamic options becoming empty drops its old running check', () async {
    final server = Server();
    final t = start(Form([
      Group([
        Field.select(key: 'country', title: 'Country', options: ['US', 'UK']),
        Field.selectOf<String>(
          key: 'city',
          title: 'City',
          optionsFor: (v) => v.get<String>('country') == 'US'
              ? const [Option('NYC', 'NYC')]
              : const [],
          validateAsync: server.check(debounce: never),
        ),
      ]),
    ]));
    await t.press('tab');
    await t.press('enter');
    expect(server.asked, ['NYC']);
    await t.press('shift+tab');
    await t.press('down'); // options become empty while check 0 is running
    server.answer(0, 'NYC full.');
    await pumpEventQueue();
    await t.press('up'); // options return to NYC
    expect(formOf(t).isChecking, isFalse);
    await t.press('tab');
    await t.press('enter');
    expect(server.asked, ['NYC', 'NYC']);
    server.answer(1);
    expect((await t.done()).outcome, isNotNull);
  });

  test('an embedded form ignores checks and keys after cancel or submit',
      () async {
    var calls = 0;
    final answer = Completer<String?>();
    var form = Form([
      Group([
        Field.input(
          key: 'a',
          title: 'A',
          validateAsync: AsyncCheck((_) {
            calls++;
            return answer.future;
          }, debounce: Duration.zero),
        ),
      ]),
    ]);
    final (edited, dueCmd) = form.update(keyPressFor('x'));
    form = edited as Form;
    expect(form.isChecking, isTrue);

    final (cancelledForm, _) = form.update(keyPressFor('esc'));
    form = cancelledForm as Form;
    expect(form.cancelled, isTrue);
    expect(form.isChecking, isFalse);
    expect(plainScreen(form.view().content), isNot(contains('checking')));

    final dueMsg = await dueCmd!();
    final (afterDue, startCmd) = form.update(dueMsg!);
    expect(startCmd, isNull);
    expect(calls, 0);

    final (afterEnter, enterCmd) =
        (afterDue as Form).update(keyPressFor('enter'));
    expect((afterEnter as Form).submitted, isFalse);
    expect(afterEnter.outcome, isNull);
    expect(enterCmd, isNull);

    // A submitted embedded form also ignores late keys, cancel and check results.
    final subAnswer = Completer<String?>();
    var sub = Form([
      Group([
        Field.input(
          key: 'a',
          initial: 'v',
          hidden: (v) => v.get<bool>('skip') == true,
          validateAsync: AsyncCheck((_) => subAnswer.future, debounce: never),
        ),
        Field.confirm(key: 'skip', title: 'Skip?'),
      ]),
    ]);
    final (s1, checkCmd) = sub.update(keyPressFor('tab'));
    final (s2, _) = (s1 as Form).update(keyPressFor('y'));
    final (s3, _) = (s2 as Form).update(keyPressFor('enter'));
    sub = s3 as Form;
    expect(sub.submitted, isTrue);
    expect(sub.isChecking, isFalse);
    final checkFut = Future.sync(checkCmd!);
    subAnswer.complete('Late error.');
    final doneMsg = await checkFut;
    final (s4, _) = sub.update(doneMsg!);
    expect((s4 as Form).groups.first.fields.first.error, isNull);
    final (s5, _) = s4.update(keyPressFor('esc'));
    expect((s5 as Form).cancelled, isFalse);
    final (s6, _) = s5.update(keyPressFor('n'));
    expect((s6 as Form).values.get<bool>('skip'), isTrue);
  });

  test('a hidden field does not keep isChecking true or fire a debounced check',
      () async {
    var calls = 0;
    var form = Form([
      Group([
        Field.input(
          key: 'a',
          title: 'A',
          hidden: (v) => v.get<String>('a') == 'h',
          validateAsync: AsyncCheck((_) {
            calls++;
            return null;
          }, debounce: Duration.zero),
        ),
        Field.confirm(key: 'ok', title: 'OK?'),
      ]),
    ]);
    final (f1, dueCmd) = form.update(keyPressFor('h'));
    form = f1 as Form;
    expect(form.isChecking, isFalse);
    expect(dueCmd, isNull);

    // Also when hidden by another field while debounce is already due.
    var otherCalls = 0;
    var form2 = Form([
      Group([
        Field.confirm(key: 'hide', title: 'Hide?'),
        Field.input(
          key: 'b',
          title: 'B',
          hidden: (v) => v.get<bool>('hide') == true,
          validateAsync: AsyncCheck((_) {
            otherCalls++;
            return null;
          }, debounce: Duration.zero),
        ),
      ]),
    ]);
    final (h1, _) = form2.update(keyPressFor('tab'));
    final (h2, hDueCmd) = (h1 as Form).update(keyPressFor('x'));
    final (h3, _) = (h2 as Form).update(keyPressFor('shift+tab'));
    final (h4, _) = (h3 as Form).update(keyPressFor('y'));
    form2 = h4 as Form;
    expect(form2.isChecking, isFalse);
    final hDueMsg = await hDueCmd!();
    final (h5, hStartCmd) = form2.update(hDueMsg!);
    expect(hStartCmd, isNull);
    expect(otherCalls, 0);
    expect(calls, 0);
    expect((h5 as Form).isChecking, isFalse);
  });

  test(
      'a failed check on a later page does not interrupt waiting on an earlier page',
      () async {
    final server = Server();
    final t = start(Form([
      Group([
        Field.input(
            key: 'a',
            title: 'A',
            initial: '1',
            validateAsync: server.check(debounce: never)),
      ]),
      Group([
        Field.input(
            key: 'b',
            title: 'B',
            initial: '2',
            validateAsync: server.check(debounce: never)),
      ]),
      Group([
        Field.input(
            key: 'c',
            title: 'C',
            initial: '3',
            validateAsync: server.check(debounce: never)),
      ]),
    ]));
    await t.press('enter'); // check 0: a='1'
    server.answer(0);
    await t.waitFor((s) => s.contains('› B'));
    await t.press('enter'); // check 1: b='2'
    server.answer(1);
    await t.waitFor((s) => s.contains('› C'));
    await t.type('x');
    await t.press('enter'); // check 2: c='3x'
    await t.press('shift+tab');
    await t.press('shift+tab');
    expect(formOf(t).groupIndex, 0);
    await t.type('x');
    await t.press('enter'); // check 3: a='1x', waiting on page 0
    server.answer(2, 'C is bad.');
    await _until(() => formOf(t).groups[2].fields[0].error == 'C is bad.');
    expect(formOf(t).groupIndex, 0,
        reason: 'still waiting for page 0 to finish');
    expect(t.screen, contains('checking… · esc cancel'));
    server.answer(3);
    await t.waitFor((s) => s.contains('› B'));
    expect(formOf(t).groupIndex, 1);
    await t.press('enter');
    await t.waitFor((s) => s.contains('› C'));
    expect(t.screen, contains('✗ C is bad.'));
  });

  test('no-op arrow at date max preserves failed async check error', () async {
    final server = Server();
    final t = start(Form([
      Group([
        Field.date(
          key: 'day',
          title: 'Day',
          initial: CalendarDate(2026, 3, 31),
          max: CalendarDate(2026, 3, 31),
          validateAsync: AsyncCheck(
            (d) => server.check(debounce: never).check('$d'),
            debounce: never,
          ),
        ),
      ]),
    ]));
    await t.press('enter');
    server.answer(0, 'Booked out.');
    await t.waitFor((s) => s.contains('✗ Booked out.'));
    await t.press('end');
    await t.press('up'); // clamped to 2026-03-31
    expect(t.screen, contains('✗ Booked out.'));
  });
}

Future<void> _until(bool Function() test) async {
  while (!test()) {
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
}
