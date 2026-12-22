import 'dart:async';
import 'dart:convert';

import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/testing.dart';
import 'package:test/test.dart';

/// Runs [form] in plain mode with [answers], and returns what it printed.
Future<(Map<String, Object?>?, String)> ask(Form form, String answers) async {
  final out = CaptureSink();
  final values = await form.run(options: [
    withPlainMode(),
    withEnvironment(const {}),
    withInput(Stream.value(utf8.encode(answers))),
    withOutput(out),
  ]);
  return (values?.toMap(), out.text);
}

void main() {
  test('dates and times: format, default, bad ones, then the values', () async {
    final (values, out) = await ask(
      Form([
        Group.rows([
          [
            Field.date(
              key: 'day',
              title: 'Day',
              description: 'We open in March.',
              min: CalendarDate(2026, 3, 1),
            ),
            Field.time(key: 'at', title: 'At', initial: ClockTime(9, 30)),
          ],
          [
            Field.date(
              key: 'back',
              title: 'Back',
              optional: true,
              locale: const DateLocale(order: DateOrder.dmy, separator: '/'),
            ),
          ],
        ]),
      ]),
      'soon\n\n2026-02-30\n2026-02-28\n2026-03-14\n\n\n',
    );
    expect(values, {
      'day': CalendarDate(2026, 3, 14),
      'at': ClockTime(9, 30),
      'back': null,
    });
    const help = '✗ Enter a date as YYYY-MM-DD, for example 2026-03-14.\n';
    expect(
      out,
      'We open in March.\n'
      'Day (YYYY-MM-DD): soon\n$help'
      'Day (YYYY-MM-DD): \n✗ Enter a date.\n'
      'Day (YYYY-MM-DD): 2026-02-30\n$help'
      'Day (YYYY-MM-DD): 2026-02-28\n✗ Choose 2026-03-01 or later.\n'
      'Day (YYYY-MM-DD): 2026-03-14\n'
      'At (HH:MM) [09:30]: \n'
      'Back (DD/MM/YYYY, optional): \n',
    );
  });

  test('a locale reads its own order and ISO', () async {
    Form form() => Form([
          Group([
            Field.date(
                key: 'd',
                locale: const DateLocale(order: DateOrder.mdy, separator: '/')),
          ]),
        ]);
    for (final typed in ['3/14/2026', '03/14/2026', '2026-03-14']) {
      final (values, _) = await ask(form(), '$typed\n');
      expect(values, {'d': CalendarDate(2026, 3, 14)}, reason: typed);
    }
    expect((await ask(form(), '14/3/2026\n')).$1, isNull);
  });

  test('checks are awaited after the sync validator, and say so', () async {
    final asked = <String>[];
    final (values, out) = await ask(
      Form([
        Group([
          Field.input(
            key: 'name',
            title: 'Name?',
            validate: (v) => v.length < 2 ? 'Too short.' : null,
            validateAsync: AsyncCheck((v) async {
              asked.add(v);
              await Future<void>.delayed(Duration.zero);
              return v == 'ada' ? 'Taken.' : null;
            }),
          ),
          Field.confirm(
            key: 'ok',
            title: 'OK?',
            validate: (v) => v ? null : 'You have to agree.',
          ),
        ]),
      ]),
      'a\nada\nbob\nn\ny\n',
    );
    expect(values, {'name': 'bob', 'ok': true});
    expect(asked, ['ada', 'bob'], reason: 'once each, also on submit');
    expect(
      out,
      'Name?: a\n✗ Too short.\n'
      'Name?: ada\nChecking Name…\n✗ Taken.\n'
      'Name?: bob\nChecking Name…\n'
      'OK? (y/N) n\n✗ You have to agree.\n'
      'OK? (y/N) y\n',
    );
  });

  test('an empty line tries a check that could not run again', () async {
    var calls = 0;
    final (values, out) = await ask(
      Form([
        Group([
          Field.password(
            key: 'token',
            title: 'Token',
            validateAsync: AsyncCheck(
                (_) => ++calls == 1 ? throw StateError('offline') : null),
          ),
        ]),
      ]),
      's3cret\n\n',
    );
    expect(values, {'token': 's3cret'});
    expect(out, contains('✗ The check failed: Bad state: offline. Press'));
    expect(out, isNot(contains('s3cret')));
  });

  test('checks a field that was hidden when its turn came', () async {
    final (values, out) = await ask(
      Form([
        Group([
          Field.input(
            key: 'code',
            title: 'Code',
            initial: 'old',
            hidden: (v) => v.get<bool>('has') != true,
            validateAsync: AsyncCheck((v) => v == 'old' ? 'Expired.' : null),
          ),
          Field.confirm(key: 'has', title: 'Have a code?'),
        ]),
      ]),
      'y\nnew\n',
    );
    expect(values, {'code': 'new', 'has': true});
    expect(
      out,
      'Have a code? (y/N) y\n'
      'Checking Code…\n✗ Expired.\nCode [old]: new\nChecking Code…\n',
    );
  });

  test('the end of input cancels, also after a check', () async {
    Form form(AsyncCheck<String>? check) => Form([
          Group([
            Field.input(key: 'a', title: 'A', validateAsync: check),
            Field.date(key: 'd', title: 'D'),
          ]),
        ]);
    expect((await ask(form(null), 'x\n')).$1, isNull);
    expect((await ask(form(null), 'x\nsoon\n')).$1, isNull);
    expect((await ask(form(AsyncCheck((_) => 'No.')), 'x\n')).$1, isNull);
  });

  test('plain mode accepts long, word and empty date separators', () async {
    final (values, _) = await ask(
      Form([
        Group([
          Field.date(key: 'a', locale: const DateLocale(separator: ' - - ')),
          Field.date(
              key: 'b',
              locale:
                  const DateLocale(order: DateOrder.dmy, separator: ' de ')),
          Field.date(key: 'c', locale: const DateLocale(separator: '')),
        ]),
      ]),
      '2026 - - 03 - - 14\n14 de 03 de 2026\n20260314\n',
    );
    expect(values, {
      'a': CalendarDate(2026, 3, 14),
      'b': CalendarDate(2026, 3, 14),
      'c': CalendarDate(2026, 3, 14),
    });
  });
}
