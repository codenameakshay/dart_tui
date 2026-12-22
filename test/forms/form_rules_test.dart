import 'dart:async';
import 'dart:convert';

import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/testing.dart';
import 'package:test/test.dart';

const early = 'Must be on or after the departure.';

Map<String, String?> returnRule(FormValues v) {
  final departure = v.get<CalendarDate>('departure')!;
  final back = v.get<CalendarDate>('return');
  return {
    'return': back != null && back.compareTo(departure) < 0 ? early : null,
  };
}

FormField date(String key, int day, {bool Function(FormValues)? hidden}) =>
    Field.date(
        key: key,
        title: key,
        initial: CalendarDate(2026, 3, day),
        hidden: hidden);

Form press(Form form, List<String> keys) =>
    keys.fold(form, (form, key) => form.update(keyPressFor(key)).$1 as Form);

String screen(Form form) => plainScreen(form.view().content);

String? errorOf(Form form, String key) => form.groups
    .expand((g) => g.fields)
    .firstWhere((field) => field.key == key)
    .error;

void main() {
  test('a rule shows its error on the named field, and submits when it holds',
      () {
    var form = Form([
      Group([date('departure', 14), date('return', 13)]),
    ], validate: returnRule);
    form = press(form, ['tab']);
    expect(errorOf(form, 'return'), isNull, reason: 'the page is not done');
    form = press(form, ['enter']);
    expect(form.submitted, isFalse);
    expect(screen(form), contains('› return'));
    expect(screen(form), contains('✗ $early'));
    // The same answer again does not get through or lose the message.
    form = press(form, ['enter', 'left']);
    expect(errorOf(form, 'return'), early);
    form = press(form, ['end', 'up', 'enter']);
    expect(form.submitted, isTrue);
  });

  test('the error clears when either field changes', () {
    final broken = press(
      Form([
        Group([date('departure', 14), date('return', 13)]),
      ], validate: returnRule),
      ['tab', 'enter'],
    );
    expect(errorOf(broken, 'return'), early);
    expect(errorOf(press(broken, ['end', 'up']), 'return'), isNull);
    var other = press(broken, ['shift+tab', 'end']);
    expect(errorOf(other, 'return'), early, reason: 'nothing changed yet');
    other = press(other, ['down']);
    expect(errorOf(other, 'return'), isNull);
    expect(press(other, ['tab', 'enter']).submitted, isTrue);
  });

  test('a page checks its own fields, and submit checks all', () {
    final seen = <Map<String, Object?>>[];
    var form = Form([
      Group([date('departure', 14)]),
      Group([date('return', 13)]),
      Group([Field.confirm(key: 'ok', title: 'ok')]),
    ], validate: (v) {
      seen.add(v.toMap());
      return {
        ...returnRule(v),
        'departure': v.get<bool>('ok')! ? 'Full.' : null
      };
    });
    form = press(form, ['enter']);
    expect(form.groupIndex, 1, reason: 'the return is on a later page');
    form = press(form, ['enter']);
    expect(form.groupIndex, 1);
    expect(errorOf(form, 'return'), early);
    form = press(form, ['end', 'up', 'enter', 'y']);
    expect(form.groupIndex, 2);
    form = press(form, ['enter']);
    expect(form.groupIndex, 0, reason: 'goes back to the field');
    expect(errorOf(form, 'departure'), 'Full.');
    expect(seen.first.keys, ['departure', 'return', 'ok']);
  });

  test('shows every error of the page and goes to the first field', () {
    var form = Form([
      Group([
        for (final key in ['a', 'b', 'c']) Field.input(key: key, title: key),
      ]),
    ], validate: (_) => {'c': 'C.', 'b': 'B.'});
    form = press(form, ['tab', 'tab', 'tab']);
    expect(screen(form), contains('› b'));
    expect([
      for (final k in ['a', 'b', 'c']) errorOf(form, k)
    ], [
      null,
      'B.',
      'C.'
    ]);
  });

  test('ignores hidden fields and refuses unknown keys', () {
    final form = Form([
      Group([
        Field.confirm(key: 'oneWay', title: 'One way?', initial: true),
        date('return', 13, hidden: (v) => v.get<bool>('oneWay')!),
      ]),
    ], validate: (v) {
      expect(v.has('return'), isFalse);
      return {'return': 'Never seen.'};
    });
    expect(press(form, ['enter']).submitted, isTrue);
    for (final message in ['Oops.', null]) {
      final typo = Form([
        Group([date('return', 13)]),
      ], validate: (_) => {'retrun': message});
      expect(() => press(typo, ['enter']), throwsArgumentError);
    }
    final throws = Form([
      Group([date('return', 13)]),
    ], validate: (_) => throw StateError('app bug'));
    expect(() => press(throws, ['enter']), throwsStateError);
  });

  test('runs after the validators of the fields, also for one shown late', () {
    var form = Form([
      Group([
        Field.date(
            key: 'departure',
            title: 'departure',
            hidden: (v) => v.get<bool>('known') != true),
        Field.confirm(key: 'known', title: 'known'),
      ]),
      Group([date('return', 13)]),
    ], validate: returnRule);
    form = press(form, ['y', 'enter']);
    expect(errorOf(form, 'departure'), 'Enter a date.');
    expect(form.groupIndex, 0);
  });

  test('works together with an async check', () async {
    final answers = <Completer<String?>>[];
    final t = TuiTester(Form([
      Group([
        Field.input(
          key: 'code',
          title: 'Code',
          initial: 'x',
          validateAsync: AsyncCheck((_) {
            answers.add(Completer());
            return answers.last.future;
          }, debounce: Duration.zero),
        ),
        Field.confirm(key: 'gift', title: 'Gift?'),
      ]),
    ],
        validate: (v) =>
            {'code': v.get<bool>('gift')! ? null : 'Only for gifts.'}));
    addTearDown(t.dispose);
    await t.press('tab');
    await t.press('enter');
    // The rule does not wait for the check, and its error stays after it.
    expect(t.screen, contains('✗ Only for gifts.'));
    expect(t.screen, contains('checking…'));
    answers.single.complete(null);
    await t.waitFor((s) => !s.contains('checking'));
    expect(t.screen, contains('✗ Only for gifts.'));
    // Clearing the rule keeps the error of a check.
    await t.type('y');
    await t.waitFor((_) => answers.length == 2);
    answers.last.complete('No such code.');
    await t.waitFor((s) => s.contains('No such code.'));
    await t.press('tab');
    await t.press('y');
    expect(t.screen, contains('No such code.'));
    // Leaving the field ran the failed check again, and submit waits for it.
    await t.press('enter');
    expect(t.isRunning, isTrue);
    answers.last.complete(null);
    expect((await t.done()).outcome, isNotNull);
  });

  test('a style change keeps the rules', () {
    final form = Form([
      Group([date('departure', 14), date('return', 13)]),
    ], validate: returnRule)
        .withStyles(FormStyles.light);
    expect(errorOf(press(form, ['tab', 'enter']), 'return'), early);
  });

  test('plain mode asks the named field again, page by page', () async {
    final out = CaptureSink();
    Future<FormValues?> run(String answers) => Form([
          Group([
            Field.date(key: 'departure', title: 'Departure'),
            Field.date(key: 'return', title: 'Return', optional: true),
          ]),
          Group([Field.input(key: 'name', title: 'Name')]),
        ], validate: returnRule)
            .run(options: [
          withPlainMode(),
          withEnvironment(const {}),
          withInput(Stream.value(utf8.encode(answers))),
          withOutput(out),
        ]);
    final values = await run('2026-03-14\n2026-03-13\n2026-03-15\nAda\n');
    expect(values!.toMap(), {
      'departure': CalendarDate(2026, 3, 14),
      'return': CalendarDate(2026, 3, 15),
      'name': 'Ada',
    });
    expect(
      out.text,
      'Departure (YYYY-MM-DD): 2026-03-14\n'
      'Return (YYYY-MM-DD, optional): 2026-03-13\n'
      '✗ $early\n'
      'Return (YYYY-MM-DD, optional) [2026-03-13]: 2026-03-15\n'
      'Name: Ada\n',
    );
    expect(await run('2026-03-14\n2026-03-13\n'), isNull);
  });

  test('submit checks earlier pages before waiting for checks or running rules',
      () async {
    final answers = <Completer<String?>>[];
    final t = TuiTester(Form([
      Group([date('departure', 14)]),
      Group([
        Field.input(
          key: 'code',
          title: 'Code',
          validateAsync: AsyncCheck((_) {
            answers.add(Completer());
            return answers.last.future;
          }, debounce: const Duration(hours: 1)),
        ),
      ]),
    ], validate: (v) {
      return {
        'departure': v.get<String>('code') == 'x' ? 'Closed.' : null,
      };
    }));
    addTearDown(t.dispose);
    await t.press('enter');
    await t.type('x');
    await t.press('enter');
    expect((t.model! as Form).groupIndex, 0);
    expect(t.screen, contains('✗ Closed.'));
    expect(t.screen, isNot(contains('checking… · esc cancel')));
  });

  test('submit validates late-revealed earlier fields before running rules',
      () async {
    Form build() => Form([
          Group([
            Field.date(
              key: 'departure',
              title: 'Departure',
              hidden: (v) => v.get<bool>('book') != true,
            ),
          ]),
          Group([
            Field.confirm(key: 'book', title: 'Book?'),
            date('return', 13),
          ]),
        ], validate: (v) => !v.has('departure') ? const {} : returnRule(v));

    final tui = press(build(), ['y', 'tab', 'enter']);
    expect(tui.groupIndex, 0);
    expect(errorOf(tui, 'departure'), 'Enter a date.');

    final out = CaptureSink();
    final values = await build().run(options: [
      withPlainMode(),
      withEnvironment(const {}),
      withInput(Stream.value(utf8.encode('y\n\n2026-03-14\n2026-03-15\n'))),
      withOutput(out),
    ]);
    expect(values!.toMap(), {
      'departure': CalendarDate(2026, 3, 14),
      'book': true,
      'return': CalendarDate(2026, 3, 15),
    });
  });

  test('submit checks all pages at once and focuses the first broken field',
      () {
    var calls = 0;
    var form = Form([
      Group([Field.input(key: 'a', title: 'A', initial: '1')]),
      Group([Field.input(key: 'b', title: 'B', initial: '2')]),
    ], validate: (v) {
      calls++;
      return v.get<String>('b') == '2x'
          ? {'a': 'Err A.', 'b': 'Err B.'}
          : const {};
    });
    form = press(form, ['enter']);
    expect(calls, 1);
    form = press(form, ['x', 'enter']);
    expect(calls, 2);
    expect(form.groupIndex, 0);
    expect(errorOf(form, 'a'), 'Err A.');
    expect(errorOf(form, 'b'), 'Err B.');
  });

  test('passing rules on retry clears old rule errors on submit', () {
    var blocked = true;
    var form = Form([
      Group([Field.input(key: 'a', title: 'A', initial: 'x')]),
    ], validate: (_) => {'a': blocked ? 'Wait.' : null});
    form = press(form, ['enter']);
    expect(errorOf(form, 'a'), 'Wait.');
    blocked = false;
    form = press(form, ['enter']);
    expect(form.submitted, isTrue);
    expect(errorOf(form, 'a'), isNull);
  });

  test('clearing a rule error keeps a failed check with the same message',
      () async {
    final answers = <Completer<String?>>[];
    final t = TuiTester(Form([
      Group([
        Field.confirm(key: 'gift', title: 'Gift?'),
        Field.input(
          key: 'code',
          title: 'Code',
          initial: 'x',
          validateAsync: AsyncCheck((_) {
            answers.add(Completer());
            return answers.last.future;
          }, debounce: const Duration(hours: 1)),
        ),
      ]),
    ],
        validate: (v) => v.get<bool>('gift')!
            ? const {}
            : {'gift': 'Check gift.', 'code': 'Not allowed.'}));
    addTearDown(t.dispose);
    await t.press('tab');
    await t.press('enter');
    expect(t.screen, contains('› Gift?'));
    expect(t.screen, contains('✗ Not allowed.'));
    answers.single.complete('Not allowed.');
    await t.waitFor((s) => !s.contains('checking'));
    await t.press('y');
    expect(t.screen, isNot(contains('Check gift.')));
    expect(t.screen, contains('✗ Not allowed.'));
  });

  test('multi-select no-op keys keep rule errors and changes clear them', () {
    var form = Form([
      Group([
        Field.multiSelect(
          key: 'tags',
          title: 'Tags',
          options: ['a', 'b'],
          initial: {'a'},
          limit: 1,
        ),
      ]),
    ],
        validate: (v) => v.get<List<String>>('tags')!.contains('b')
            ? const {}
            : {'tags': 'Pick b.'});
    form = press(form, ['enter']);
    expect(errorOf(form, 'tags'), 'Pick b.');
    form = press(form, ['down']);
    expect(errorOf(form, 'tags'), 'Pick b.');
    form = press(form, ['space']);
    expect(errorOf(form, 'tags'), 'Pick b.');
    form = press(form, ['up', 'space']);
    expect(errorOf(form, 'tags'), isNull);
  });

  test('plain mode cancels instead of looping on an empty select rule error',
      () async {
    for (final field in [
      Field.selectOf<String>(key: 'pick', title: 'Pick', options: const []),
      Field.multiSelectOf<String>(
          key: 'pick', title: 'Pick', options: const []),
    ]) {
      var calls = 0;
      final out = CaptureSink();
      final values = await Form([
        Group([field]),
      ], validate: (_) {
        if (++calls > 3) throw StateError('endless loop');
        return {'pick': 'No options.'};
      }).run(options: [
        withPlainMode(),
        withEnvironment(const {}),
        withInput(Stream.value(utf8.encode('1\n2\n'))),
        withOutput(out),
      ]);
      expect(values, isNull);
      expect(calls, 1);
      expect(out.text, '✗ No options.\n');
    }
  });

  test('leaving a field clears a stale paste error even when rules failed', () {
    var form = Form([
      Group([
        date('departure', 14),
        date('return', 13),
        Field.input(key: 'note', title: 'Note'),
      ]),
    ], validate: returnRule);
    form = press(form, ['tab', 'tab', 'enter']);
    expect(errorOf(form, 'return'), early);
    form = form.update(PasteMsg('bad')).$1 as Form;
    expect(errorOf(form, 'return'), contains('YYYY-MM-DD'));
    form = press(form, ['tab', 'shift+tab', 'shift+tab', 'end', 'down']);
    expect(errorOf(form, 'return'), isNull);
  });

  test('going back to an earlier page without editing keeps a rule error',
      () async {
    final answers = <Completer<String?>>[];
    final t = TuiTester(Form([
      Group([
        Field.input(
          key: 'a',
          title: 'A',
          initial: '1',
          validateAsync: AsyncCheck((_) {
            answers.add(Completer());
            return answers.last.future;
          }, debounce: const Duration(hours: 1)),
        ),
      ]),
      Group([Field.input(key: 'b', title: 'B', initial: '2')]),
    ],
        validate: (v) => {
              'b': v.get<String>('a') == '1' && v.get<String>('b') == '2'
                  ? 'Conflict.'
                  : null
            }));
    addTearDown(t.dispose);
    await t.press('enter');
    answers.last.complete(null);
    await t.waitFor((s) => s.contains('› B'));
    await t.press('enter');
    expect(t.screen, contains('✗ Conflict.'));
    await t.press('shift+tab');
    await t.press('enter');
    expect(t.screen, contains('› B'));
    expect(t.screen, contains('✗ Conflict.'));
  });

  test('cancelled and submitted forms with rules stay editable', () {
    var form = Form([
      Group([Field.input(key: 'a', title: 'A', initial: 'bad')]),
    ], validate: (v) => {'a': v.get<String>('a') == 'bad' ? 'Bad.' : null});
    form = press(form, ['enter', 'esc']);
    expect(form.cancelled, isTrue);
    expect(errorOf(form, 'a'), 'Bad.');
    form = press(form, ['x']);
    expect(form.values.get<String>('a'), 'badx');
    expect(errorOf(form, 'a'), isNull);
    form = press(form, ['enter']);
    expect(form.submitted, isTrue);
    form = press(form, ['backspace', 'enter']);
    expect(form.values.get<String>('a'), 'bad');
    expect(errorOf(form, 'a'), 'Bad.');
  });
}
