import 'values.dart';

/// A day in the calendar: a year, a month and a day, without a time or a time
/// zone. It is what a `Field.date` puts in [FormValues].
///
/// A `DateTime` is a moment, so the day it shows depends on the time zone, and
/// some days have no midnight where the clocks change. A calendar date has
/// neither problem: adding a day or a month never moves it by an hour, and it
/// reads the same everywhere. Use [at] to get a `DateTime`.
///
/// ```dart
/// final due = CalendarDate.tryParse('2026-03-31')!;
/// print(due.addMonths(1)); // 2026-04-30
/// ```
final class CalendarDate implements Comparable<CalendarDate> {
  /// Throws [ArgumentError] when there is no such day, for example 30
  /// February, or when [year] is not from 1 to 9999.
  CalendarDate(this.year, this.month, this.day) {
    if (!_exists(year, month, day)) {
      throw ArgumentError('there is no $this');
    }
  }

  const CalendarDate._(this.year, this.month, this.day);

  /// The day [time] shows, in the zone it is in (local or UTC).
  factory CalendarDate.fromDateTime(DateTime time) =>
      CalendarDate(time.year, time.month, time.day);

  /// Today, in the local time zone.
  factory CalendarDate.today() => CalendarDate.fromDateTime(DateTime.now());

  /// Reads `2026-03-14`, or returns null for anything else, including a day
  /// that does not exist.
  static CalendarDate? tryParse(String text) {
    final match = RegExp(r'^(\d{4})-(\d\d)-(\d\d)$').firstMatch(text);
    if (match == null) return null;
    final [y, m, d] = [for (var i = 1; i <= 3; i++) int.parse(match[i]!)];
    return _exists(y, m, d) ? CalendarDate._(y, m, d) : null;
  }

  static bool _exists(int year, int month, int day) =>
      year >= 1 &&
      year <= 9999 &&
      month >= 1 &&
      month <= 12 &&
      day >= 1 &&
      day <= daysInMonth(year, month);

  /// How many days [month] (1 to 12) has in [year].
  static int daysInMonth(int year, int month) =>
      DateTime.utc(year, month + 1, 0).day;

  /// The year, from 1 to 9999.
  final int year;

  /// From 1 (January) to 12.
  final int month;

  /// From 1.
  final int day;

  /// From [DateTime.monday] (1) to [DateTime.sunday] (7).
  int get weekday => DateTime.utc(year, month, day).weekday;

  /// The date [days] later, or earlier when negative.
  ///
  /// Throws [ArgumentError] when that is outside the years 1 to 9999.
  // UTC has no clock changes, so a day is always 24 hours here.
  CalendarDate addDays(int days) =>
      CalendarDate.fromDateTime(DateTime.utc(year, month, day + days));

  /// The same day [months] later, or earlier when negative. When that month is
  /// too short it is the last day of the month: 31 March plus one month is
  /// 30 April.
  ///
  /// Throws [ArgumentError] when that is outside the years 1 to 9999.
  CalendarDate addMonths(int months) {
    final count = year * 12 + month - 1 + months;
    final (y, m) = (count ~/ 12, count % 12 + 1);
    final last = daysInMonth(y, m);
    return CalendarDate(y, m, day < last ? day : last);
  }

  /// This day at [time] (default 00:00) as a local `DateTime`.
  ///
  /// When the clocks skip that time, `DateTime` moves it to one that exists.
  DateTime at([ClockTime time = const ClockTime._(0, 0)]) =>
      DateTime(year, month, day, time.hour, time.minute);

  @override
  int compareTo(CalendarDate other) => (year * 10000 + month * 100 + day)
      .compareTo(other.year * 10000 + other.month * 100 + other.day);

  @override
  bool operator ==(Object other) =>
      other is CalendarDate && compareTo(other) == 0;

  @override
  int get hashCode => Object.hash(year, month, day);

  /// ISO 8601, for example `2026-03-14`.
  @override
  String toString() => '${_pad(year, 4)}-${_pad(month)}-${_pad(day)}';
}

/// A time of day in hours and minutes on a 24-hour clock, without a date or a
/// time zone. It is what a `Field.time` puts in [FormValues].
final class ClockTime implements Comparable<ClockTime> {
  /// Throws [ArgumentError] when [hour] is not from 0 to 23, or [minute] not
  /// from 0 to 59.
  ClockTime(this.hour, this.minute) {
    if (!_exists(hour, minute)) throw ArgumentError('there is no $this');
  }

  const ClockTime._(this.hour, this.minute);

  /// The hour and minute [time] shows, in the zone it is in (local or UTC).
  factory ClockTime.fromDateTime(DateTime time) =>
      ClockTime(time.hour, time.minute);

  /// Reads `14:30` or `9:05`, or returns null for anything else.
  static ClockTime? tryParse(String text) {
    final match = RegExp(r'^(\d{1,2}):(\d\d)$').firstMatch(text);
    if (match == null) return null;
    final (h, m) = (int.parse(match[1]!), int.parse(match[2]!));
    return _exists(h, m) ? ClockTime._(h, m) : null;
  }

  static bool _exists(int hour, int minute) =>
      hour >= 0 && hour < 24 && minute >= 0 && minute < 60;

  /// From 0 to 23.
  final int hour;

  /// From 0 to 59.
  final int minute;

  /// Minutes since 00:00, from 0 to 1439.
  int get inMinutes => hour * 60 + minute;

  @override
  int compareTo(ClockTime other) => inMinutes.compareTo(other.inMinutes);

  @override
  bool operator ==(Object other) =>
      other is ClockTime && inMinutes == other.inMinutes;

  @override
  int get hashCode => inMinutes.hashCode;

  /// For example `09:05`.
  @override
  String toString() => '${_pad(hour)}:${_pad(minute)}';
}

String _pad(int n, [int width = 2]) => '$n'.padLeft(width, '0');

/// The order of the parts of a date in a `Field.date`.
enum DateOrder {
  /// Year, month, day, as in ISO 8601.
  ymd,

  /// Day, month, year.
  dmy,

  /// Month, day, year.
  mdy,
}

/// How a `Field.date` writes and reads dates. The default is ISO 8601 with
/// English names: `2026-03-14  Sat 14 Mar`.
///
/// ```dart
/// const german = DateLocale(
///   order: DateOrder.dmy,
///   separator: '.',
///   weekdays: ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'],
///   months: [
///     'Jan', 'Feb', 'März', 'Apr', 'Mai', 'Juni', //
///     'Juli', 'Aug', 'Sept', 'Okt', 'Nov', 'Dez',
///   ],
/// );
/// ```
///
/// The value of the field is a [CalendarDate] in every locale.
final class DateLocale {
  /// The ISO 8601 order with English names, unless the arguments say otherwise.
  /// [weekdays] starts on Monday and [months] on January.
  const DateLocale({
    this.order = DateOrder.ymd,
    this.separator = '-',
    this.weekdays = const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'],
    this.months = const [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ],
  });

  /// The order of year, month and day (default [DateOrder.ymd]).
  final DateOrder order;

  /// The text between the parts (default `-`).
  final String separator;

  /// Seven names, from Monday to Sunday.
  final List<String> weekdays;

  /// Twelve names, from January to December.
  final List<String> months;
}
