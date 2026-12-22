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
}
