// A booking form for a restaurant table: columns, a date, a time, and a code
// that a (pretend) server checks while you go on with the next field.
// Run: dart run example/booking.dart

import 'dart:io';

import 'package:dart_tui/dart_tui.dart';

Future<void> main() async {
  final today = CalendarDate.today();
  final form = Form([
    Group.rows([
      [
        Field.input(
          key: 'name',
          title: 'Name',
          validate: (v) => v.trim().isEmpty ? 'Enter a name.' : null,
        ),
        Field.input(
          key: 'code',
          title: 'Gift code',
          placeholder: 'optional',
          validateAsync: const AsyncCheck(checkGiftCode),
        ),
      ],
      [
        Field.date(
          key: 'day',
          title: 'Day',
          min: today,
          max: today.addMonths(6),
          validate: (day) => day.weekday == DateTime.monday
              ? 'We are closed on Mondays.'
              : null,
        ),
        Field.time(
          key: 'time',
          title: 'Time',
          initial: ClockTime(19, 0),
          min: ClockTime(17, 0),
          max: ClockTime(22, 0),
        ),
      ],
      [
        Field.select(key: 'guests', title: 'Guests', options: ['2', '4', '6']),
        Field.confirm(
          key: 'terms',
          title: 'Keep the table for 15 minutes?',
          validate: (v) => v ? null : 'We cannot hold it for longer.',
        ),
      ],
    ], title: 'Book a table'),
  ], validate: (v) {
    // A rule between two fields: the error goes to the field with that key.
    final isSunday = v.get<CalendarDate>('day')!.weekday == DateTime.sunday;
    final isLate = v.get<ClockTime>('time')!.hour >= 21;
    return {
      'time': isSunday && isLate ? 'We close at 21:00 on Sundays.' : null
    };
  });

  final booking = await form.run();
  if (booking == null) {
    stdout.writeln('No table booked.');
    exitCode = 1;
    return;
  }
  final day = booking.get<CalendarDate>('day')!;
  final time = booking.get<ClockTime>('time')!;
  stdout.writeln('Booked: ${booking.get<String>('name')}, '
      '${booking.get<String>('guests')} guests, $day at $time.');
}

/// Stands in for a request to your server.
Future<String?> checkGiftCode(String code) async {
  if (code.isEmpty) return null;
  await Future<void>.delayed(const Duration(milliseconds: 900));
  return code.toUpperCase() == 'DART26' ? null : 'There is no code $code.';
}
