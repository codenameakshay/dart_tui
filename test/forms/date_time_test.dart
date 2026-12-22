import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/testing.dart';
import 'package:test/test.dart';

CalendarDate d(int y, int m, int day) => CalendarDate(y, m, day);

/// Presses [keys] in a form with only [field], and returns the form.
Form drive(FormField field, List<Object> keys) {
  var form = Form([
    Group([field])
  ]);
  for (final key in keys) {
    final msgs = key is String && key.startsWith('type:')
        ? [for (final c in key.substring(5).split('')) keyPressFor(c)]
        : [key is Msg ? key : keyPressFor(key as String)];
    for (final msg in msgs) {
      form = form.update(msg).$1 as Form;
    }
  }
  return form;
}

Object? value(Form form) => form.values.toMap()['x'];
String? error(Form form) => form.groups.single.fields.single.error;

/// The field's row, without the title.
String row(Form form) => plainScreen(form.view().content).split('\n')[1].trim();

void main() {
  group('CalendarDate', () {
    test('adds months without skipping one', () {
      expect(d(2026, 3, 31).addMonths(1), d(2026, 4, 30));
      expect(d(2026, 1, 31).addMonths(1), d(2026, 2, 28));
      expect(d(2024, 1, 31).addMonths(1), d(2024, 2, 29));
      expect(d(2024, 2, 29).addMonths(12), d(2025, 2, 28));
      expect(d(2026, 1, 15).addMonths(-1), d(2025, 12, 15));
      expect(d(2026, 12, 1).addMonths(1), d(2027, 1, 1));
    });

    test('adds days one by one through leap days and clock changes', () {
      // Every zone's clock changes are in here, whatever zone this runs in.
      var date = d(2023, 12, 31);
      var weekday = date.weekday;
      for (var i = 0; i < 1100; i++) {
        final next = date.addDays(1);
        expect(next.compareTo(date), greaterThan(0));
        expect(next.addDays(-1), date);
        expect(next.weekday, weekday % 7 + 1, reason: '$next');
        (date, weekday) = (next, next.weekday);
      }
      expect(date, d(2027, 1, 4));
      expect(d(2024, 2, 28).addDays(1), d(2024, 2, 29));
      expect(d(2100, 2, 28).addDays(1), d(2100, 3, 1));
    });

    test('takes the day a DateTime shows, local or UTC', () {
      expect(CalendarDate.fromDateTime(DateTime(2026, 3, 14, 23, 59)),
          d(2026, 3, 14));
      expect(
          CalendarDate.fromDateTime(DateTime.utc(2026, 3, 14)), d(2026, 3, 14));
      expect(
          d(2026, 3, 14).at(ClockTime(14, 30)), DateTime(2026, 3, 14, 14, 30));
      expect(d(2026, 3, 14).at().isUtc, isFalse);
    });

    test('refuses days that do not exist', () {
      for (final bad in [
        () => d(2026, 2, 29),
        () => d(2026, 13, 1),
        () => d(2026, 0, 1),
        () => d(0, 1, 1),
        () => d(9999, 12, 31).addDays(1),
        () => d(1, 1, 1).addMonths(-1),
      ]) {
        expect(bad, throwsArgumentError);
      }
      expect(CalendarDate.tryParse('2026-02-30'), isNull);
      expect(CalendarDate.tryParse('26-02-03'), isNull);
      expect(CalendarDate.tryParse('0099-02-03').toString(), '0099-02-03');
    });
  });

  test('ClockTime reads, compares and refuses', () {
    expect(ClockTime.tryParse('9:05').toString(), '09:05');
    expect(ClockTime.tryParse('24:00'), isNull);
    expect(ClockTime.tryParse('9:5'), isNull);
    expect(() => ClockTime(23, 60), throwsArgumentError);
    expect(ClockTime(9, 5).compareTo(ClockTime(10, 0)), lessThan(0));
    expect({ClockTime(9, 5)}, contains(ClockTime(9, 5)));
  });

  group('Field.date', () {
    FormField field({
      CalendarDate? initial,
      CalendarDate? min,
      CalendarDate? max,
      bool optional = false,
      DateLocale locale = const DateLocale(),
      String? Function(CalendarDate)? validate,
    }) =>
        Field.date(
          key: 'x',
          title: 'Day',
          initial: initial,
          min: min,
          max: max,
          optional: optional,
          locale: locale,
          validate: validate,
        );

    test('takes digits with or without separators', () {
      for (final typed in [
        '2026-03-14',
        '20260314',
        '2026-3-14',
        '2026/3.14'
      ]) {
        final form = drive(field(), ['type:$typed']);
        expect(value(form), d(2026, 3, 14), reason: typed);
        expect(row(form), '2026-03-14  Sat 14 Mar', reason: typed);
      }
      // A day with one digit is good without a second one.
      expect(value(drive(field(), ['type:2026-03-1'])), d(2026, 3, 1));
      expect(value(drive(field(), ['type:2026-03-145'])), d(2026, 3, 14));
      expect(value(drive(field(), ['type:2026-1-2'])), d(2026, 1, 2));
    });

    test('shows what is missing while typing', () {
      expect(row(drive(field(), [])), 'YYYY-MM-DD');
      expect(row(drive(field(), ['type:20'])), '20YY-MM-DD');
      expect(row(drive(field(), ['type:20261'])), '2026-1M-DD');
      expect(value(drive(field(), ['type:20261'])), isNull);
    });

    test('arrows change each part and keep the date real', () {
      final march31 = field(initial: d(2026, 3, 31));
      expect(value(drive(march31, ['right', 'up'])), d(2026, 4, 30));
      expect(value(drive(march31, ['right', 'right', 'up'])), d(2026, 4, 1));
      expect(value(drive(march31, ['right', 'down'])), d(2026, 2, 28));
      expect(
          value(drive(field(initial: d(2024, 2, 29)), ['up'])), d(2025, 2, 28));
      expect(value(drive(field(initial: d(9999, 12, 31)), ['end', 'up'])),
          d(9999, 12, 31));
    });

    test('arrows start at today, inside the limits', () {
      final before = CalendarDate.today();
      final today = value(drive(field(), ['up'])) as CalendarDate;
      expect([before, CalendarDate.today()], contains(today));
      final max = d(2020, 5, 1);
      expect(value(drive(field(max: max), ['down'])), max);
      expect(value(drive(field(max: max), ['down', 'end', 'up'])), max);
      // Parts that are there already stay.
      expect(
          value(drive(field(max: max), ['type:201902', 'up'])), d(2019, 2, 1));
    });

    test('a digit replaces a part, backspace goes back, ctrl+u clears', () {
      final old = field(initial: d(2026, 3, 14));
      expect(value(drive(old, ['right', 'type:12'])), d(2026, 12, 14));
      expect(row(drive(old, ['end', 'backspace'])), '2026-03-1D  Sun 1 Mar');
      expect(row(drive(old, ['end', 'backspace', 'backspace', 'backspace'])),
          '2026-0M-DD');
      expect(row(drive(old, ['right', 'delete'])), '2026-MM-14');
      expect(row(drive(old, ['ctrl+u'])), 'YYYY-MM-DD');
    });

    test('pastes a whole date and refuses other text', () {
      expect(
          value(drive(field(), [PasteMsg(' 2026-03-14\n')])), d(2026, 3, 14));
      final bad = drive(field(initial: d(2026, 1, 1)), [PasteMsg('soon')]);
      expect(value(bad), d(2026, 1, 1));
      expect(error(bad), contains('YYYY-MM-DD'));
    });

    test('says what is wrong, and submits only a good date', () {
      final min = d(2026, 3, 1);
      final max = d(2026, 3, 31);
      String? submit(FormField f, [String typed = '']) {
        final form = drive(f, ['type:$typed', 'enter']);
        expect(form.submitted, error(form) == null);
        return error(form);
      }

      expect(submit(field()), 'Enter a date.');
      expect(submit(field(optional: true)), isNull);
      expect(submit(field(optional: true), '2026-03'),
          'Enter a date as YYYY-MM-DD, for example 2026-03-14.');
      expect(submit(field(), '2026-02-30'), 'There is no 2026-02-30.');
      expect(
          submit(field(min: min), '2026-02-28'), 'Choose 2026-03-01 or later.');
      expect(submit(field(max: max), '2026-04-01'),
          'Choose 2026-03-31 or earlier.');
      expect(submit(field(min: min, max: max), '2026-04-01'),
          'Choose a date from 2026-03-01 to 2026-03-31.');
      expect(submit(field(min: min, max: max), '2026-03-31'), isNull);
      String? noSunday(CalendarDate v) =>
          v.weekday == DateTime.sunday ? 'Closed on Sundays.' : null;
      expect(submit(field(validate: noSunday), '2026-03-15'),
          'Closed on Sundays.');
      expect(submit(field(validate: noSunday, optional: true)), isNull);
    });

    test('follows the order, separator and names of the locale', () {
      const german = DateLocale(
        order: DateOrder.dmy,
        separator: '.',
        weekdays: ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'],
      );
      final typed = drive(field(locale: german), ['type:14.3.2026']);
      expect(value(typed), d(2026, 3, 14));
      expect(row(typed), '14.03.2026  Sa 14 Mar');
      expect(row(drive(field(locale: german), [])), 'DD.MM.YYYY');
      const american = DateLocale(order: DateOrder.mdy, separator: '/');
      final us = drive(field(locale: american), ['type:3/14/2026']);
      expect(value(us), d(2026, 3, 14));
      expect(row(us), '03/14/2026  Sat Mar 14');
      expect(value(drive(field(locale: american), [PasteMsg('2026-03-14')])),
          d(2026, 3, 14));
      const wide = DateLocale(
          separator: '年', weekdays: ['月', '火', '水', '木', '金', '土', '日']);
      final form = drive(field(locale: wide, initial: d(2026, 3, 14)), ['end']);
      expect(row(form), '2026年03年14  土 14 Mar');
      expect(form.view().cursor!.x, 4 + 4 + 2 + 2 + 2);
    });

    test('refuses limits and names that cannot work', () {
      expect(() => field(min: d(2026, 2, 1), max: d(2026, 1, 1)),
          throwsArgumentError);
      expect(() => field(locale: const DateLocale(weekdays: ['Mon'])),
          throwsArgumentError);
    });

    test('puts the cursor on the part the keys change', () {
      int x(List<Object> keys) =>
          drive(field(initial: d(2026, 3, 14)), keys).view().cursor!.x - 4;
      expect(x([]), 0);
      expect(x(['right']), 5);
      expect(x(['end']), 8);
      expect(x(['end', 'type:1']), 9);
    });

    test('parses long, word, emoji and empty locale separators and Kitty space',
        () {
      for (final (locale, text) in [
        (const DateLocale(separator: ' - - '), '2026 - - 03 - - 14'),
        (
          const DateLocale(order: DateOrder.dmy, separator: ' de '),
          '14 de 03 de 2026'
        ),
        (
          const DateLocale(order: DateOrder.mdy, separator: ' / '),
          '3 / 14 / 2026'
        ),
        (const DateLocale(separator: '📅📅'), '2026📅📅03📅📅14'),
        (const DateLocale(separator: ''), '20260314'),
        (const DateLocale(order: DateOrder.dmy, separator: ''), '14032026'),
      ]) {
        final pasted = drive(field(locale: locale), [PasteMsg(text)]);
        expect(value(pasted), d(2026, 3, 14), reason: text);
        // ISO still works in every locale.
        final iso = drive(field(locale: locale), [PasteMsg('2026-03-14')]);
        expect(value(iso), d(2026, 3, 14),
            reason: 'ISO with ${locale.separator}');
      }
      // Kitty keyboard protocol sends KeyCode.space for spacebar.
      final space = KeyPressMsg(const TeaKey(code: KeyCode.space));
      final typed = drive(field(), ['type:2026', 'type:1', space, 'type:2']);
      expect(value(typed), d(2026, 1, 2));
    });

    test('keeps the error when arrows, paste or ctrl+u do not change the value',
        () {
      final atMax = drive(
        field(
          initial: d(2026, 3, 31),
          max: d(2026, 3, 31),
          validate: (_) => 'Closed.',
        ),
        ['end', 'enter', 'up'],
      );
      expect(error(atMax), 'Closed.');
      final samePaste = atMax.update(PasteMsg('2026-03-31')).$1 as Form;
      expect(error(samePaste), 'Closed.');
      final emptyClear = drive(field(), ['enter', 'ctrl+u']);
      expect(error(emptyClear), 'Enter a date.');
    });
  });

  group('Field.time', () {
    FormField field({ClockTime? initial, ClockTime? min, ClockTime? max}) =>
        Field.time(key: 'x', title: 'At', initial: initial, min: min, max: max);

    test('takes digits, arrows and a paste', () {
      expect(value(drive(field(), ['type:14:30'])), ClockTime(14, 30));
      expect(value(drive(field(), ['type:9:05'])), ClockTime(9, 5));
      expect(value(drive(field(), ['type:905'])), ClockTime(9, 5));
      expect(value(drive(field(), [PasteMsg('9:05')])), ClockTime(9, 5));
      expect(row(drive(field(), ['type:1'])), '1H:MM');
      final late = field(initial: ClockTime(22, 59));
      expect(value(drive(late, ['right', 'up'])), ClockTime(23, 0));
      expect(value(drive(late, ['up', 'up'])), ClockTime(23, 59));
      expect(value(drive(field(initial: ClockTime(0, 0)), ['down'])),
          ClockTime(0, 0));
    });

    test('says what is wrong', () {
      expect(
          error(drive(field(), ['type:25:10', 'enter'])), 'There is no 25:10.');
      expect(
          error(drive(field(min: ClockTime(9, 0), max: ClockTime(17, 0)),
              ['type:18:00', 'enter'])),
          'Choose a time from 09:00 to 17:00.');
    });
  });
}
