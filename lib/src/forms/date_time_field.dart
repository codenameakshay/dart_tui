part of 'field.dart';

/// What a [_PartsField] needs to know about its value: the parts, their
/// order, and how to count.
abstract base class _PartsKind<T extends Comparable<T>> {
  const _PartsKind();

  /// What each empty part shows. Its length is the most digits of that part.
  List<String> get blanks;
  String get separator;
  String get name;
  T get example;

  /// The highest first digit that can have a second one after it: a month
  /// that starts with 2 is complete.
  int topDigit(int part);

  /// The numbers of [value], one per part.
  List<int> numbers(T value);

  /// The value of [numbers], or null when there is none.
  T? value(List<int> numbers);

  /// Like [value], with each number moved to the closest one that exists.
  T closest(List<int> numbers);

  /// [value] with [part] moved by [delta], or null past the first or last one.
  T? step(T value, int part, int delta);

  T now();

  /// Reads typed text, or returns null.
  T? parse(String text);

  /// More about [value], shown after it.
  String note(T value) => '';

  String get format => blanks.join(separator);
  String get help => 'Enter a $name as $format, for example ${text(example)}.';

  List<String> digits(T value) => [
        for (final (i, n) in numbers(value).indexed)
          '$n'.padLeft(blanks[i].length, '0'),
      ];
  String text(T value) => digits(value).join(separator);
}

final class _DateKind extends _PartsKind<CalendarDate> {
  const _DateKind(this.locale);
  final DateLocale locale;

  /// 0 is the year, 1 the month and 2 the day.
  List<int> get _order => switch (locale.order) {
        DateOrder.ymd => const [0, 1, 2],
        DateOrder.dmy => const [2, 1, 0],
        DateOrder.mdy => const [1, 2, 0],
      };

  @override
  List<String> get blanks => [
        for (final unit in _order) const ['YYYY', 'MM', 'DD'][unit]
      ];
  @override
  String get separator => locale.separator;
  @override
  String get name => 'date';
  @override
  CalendarDate get example => CalendarDate(2026, 3, 14);
  @override
  int topDigit(int part) => const [9, 1, 3][_order[part]];

  @override
  List<int> numbers(CalendarDate value) => [
        for (final unit in _order) [value.year, value.month, value.day][unit]
      ];

  /// Year, month and day of [numbers].
  List<int> _units(List<int> numbers) =>
      [for (var unit = 0; unit < 3; unit++) numbers[_order.indexOf(unit)]];

  @override
  CalendarDate? value(List<int> numbers) {
    final [y, m, d] = _units(numbers);
    return y >= 1 && m >= 1 && m <= 12 && d >= 1 && d <= _lastDay(y, m)
        ? CalendarDate(y, m, d)
        : null;
  }

  static int _lastDay(int y, int m) => CalendarDate.daysInMonth(y, m);

  @override
  CalendarDate closest(List<int> numbers) {
    final [y, m, d] = _units(numbers);
    final (year, month) = (y.clamp(1, 9999), m.clamp(1, 12));
    return CalendarDate(year, month, d.clamp(1, _lastDay(year, month)));
  }

  @override
  CalendarDate? step(CalendarDate value, int part, int delta) {
    try {
      return switch (_order[part]) {
        0 => value.addMonths(12 * delta),
        1 => value.addMonths(delta),
        _ => value.addDays(delta),
      };
    } on ArgumentError {
      return null; // Before year 1 or after 9999.
    }
  }

  @override
  CalendarDate now() => CalendarDate.today();

  static final _typed = RegExp(
    r'^(\d{1,4})[^\da-zA-Z]{1,3}(\d{1,2})[^\da-zA-Z]{1,3}(\d{1,4})'
    r'[^\da-zA-Z]{0,2}$',
  );

  @override
  CalendarDate? parse(String text) {
    final parts = _splitParts(text.trim());
    if (parts == null) return null;
    // A year has 4 digits, so a year in front is ISO order in every locale.
    final isIso = parts.first.length == 4;
    final year = isIso ? 0 : _order.indexOf(0);
    for (final (i, part) in parts.indexed) {
      if (i == year ? part.length != 4 : part.length > 2) return null;
    }
    final numbers = [for (final part in parts) int.parse(part)];
    return isIso
        ? const _DateKind(DateLocale()).value(numbers)
        : value(numbers);
  }

  List<String>? _splitParts(String text) {
    if (separator.isEmpty) {
      if (RegExp(r'^\d{8}$').hasMatch(text)) {
        return locale.order == DateOrder.ymd
            ? [text.substring(0, 4), text.substring(4, 6), text.substring(6, 8)]
            : [
                text.substring(0, 2),
                text.substring(2, 4),
                text.substring(4, 8)
              ];
      }
    } else {
      final sep = RegExp.escape(separator);
      final exact =
          RegExp('^(\\d{1,4})$sep(\\d{1,2})$sep(\\d{1,4})\$').firstMatch(text);
      if (exact != null) return [exact[1]!, exact[2]!, exact[3]!];
    }
    final match = _typed.firstMatch(text);
    return match == null ? null : [match[1]!, match[2]!, match[3]!];
  }

  @override
  String note(CalendarDate value) {
    final month = locale.months[value.month - 1];
    return '${locale.weekdays[value.weekday - 1]} '
        '${locale.order == DateOrder.mdy ? '$month ${value.day}' : '${value.day} $month'}';
  }
}

final class _TimeKind extends _PartsKind<ClockTime> {
  const _TimeKind();
  @override
  List<String> get blanks => const ['HH', 'MM'];
  @override
  String get separator => ':';
  @override
  String get name => 'time';
  @override
  ClockTime get example => ClockTime(14, 30);
  @override
  int topDigit(int part) => const [2, 5][part];
  @override
  List<int> numbers(ClockTime value) => [value.hour, value.minute];
  @override
  ClockTime? value(List<int> numbers) =>
      numbers[0] < 24 && numbers[1] < 60 ? closest(numbers) : null;
  @override
  ClockTime closest(List<int> numbers) =>
      ClockTime(numbers[0].clamp(0, 23), numbers[1].clamp(0, 59));
  @override
  ClockTime? step(ClockTime value, int part, int delta) {
    final minutes = value.inMinutes + (part == 0 ? 60 : 1) * delta;
    return minutes < 0 || minutes >= 24 * 60
        ? null
        : ClockTime(minutes ~/ 60, minutes % 60);
  }

  @override
  ClockTime now() => ClockTime.fromDateTime(DateTime.now());
  @override
  ClockTime? parse(String text) =>
      ClockTime.tryParse(text.trim().replaceFirst('.', ':'));
}

// ── date / time ───────────────────────────────────────────────────────────
final class _PartsField<T extends Comparable<T>> extends FormField
    with _FieldCommon {
  const _PartsField({
    required this.key,
    required this.kind,
    required this.digits,
    required this.part,
    required this.isFresh,
    required this.min,
    required this.max,
    required this.optional,
    required this.titleSpec,
    required this.description,
    required this.validator,
    required this.asyncCheck,
    required this.hiddenFn,
    this.error,
  });

  factory _PartsField.create({
    required String key,
    required _PartsKind<T> kind,
    required T? initial,
    required T? min,
    required T? max,
    required bool optional,
    required _Title titleSpec,
    required String? description,
    required String? Function(T)? validator,
    required AsyncCheck<T>? asyncCheck,
    required bool Function(FormValues)? hiddenFn,
  }) {
    if (min != null && max != null && min.compareTo(max) > 0) {
      throw ArgumentError('min ($min) is after max ($max)');
    }
    return _PartsField<T>(
      key: key,
      kind: kind,
      digits: initial == null
          ? List.filled(kind.blanks.length, '')
          : kind.digits(initial),
      part: 0,
      isFresh: true,
      min: min,
      max: max,
      optional: optional,
      titleSpec: titleSpec,
      description: description,
      validator: validator,
      asyncCheck: asyncCheck,
      hiddenFn: hiddenFn,
    );
  }

  @override
  final String? key;
  final _PartsKind<T> kind;

  /// The digits of each part so far; an empty one is not set.
  final List<String> digits;

  /// The part the keys change.
  final int part;

  /// Whether the next digit replaces the part instead of adding to it.
  final bool isFresh;
  final T? min;
  final T? max;
  final bool optional;
  @override
  final _Title titleSpec;
  @override
  final String? description;
  final String? Function(T)? validator;
  @override
  final AsyncCheck<T>? asyncCheck;
  @override
  final bool Function(FormValues)? hiddenFn;
  @override
  final String? error;

  @override
  bool get acceptsInput => true;

  /// Whether every part has its digits (a year needs all 4).
  bool get _isComplete => [
        for (final (i, d) in digits.indexed)
          d.isNotEmpty && (kind.blanks[i].length <= 2 || d.length == 4),
      ].every((isSet) => isSet);

  @override
  T? get value =>
      _isComplete ? kind.value([for (final d in digits) int.parse(d)]) : null;

  /// The value as the user types it, or an empty string.
  String get shownValue => switch (value) {
        final T value => kind.text(value),
        _ => '',
      };

  @override
  String? validate() {
    final value = this.value;
    if (value == null) {
      if (digits.every((d) => d.isEmpty)) {
        return optional ? null : 'Enter a ${kind.name}.';
      }
      return _isComplete
          ? 'There is no ${digits.join(kind.separator)}.'
          : kind.help;
    }
    final (min, max) = (this.min, this.max);
    if (min != null && value.compareTo(min) < 0 ||
        max != null && value.compareTo(max) > 0) {
      final low = min == null ? '' : kind.text(min);
      final high = max == null ? '' : kind.text(max);
      if (max == null) return 'Choose $low or later.';
      if (min == null) return 'Choose $high or earlier.';
      return 'Choose a ${kind.name} from $low to $high.';
    }
    return validator?.call(value);
  }

  _PartsField<T> _copy({
    List<String>? digits,
    int? part,
    bool? isFresh,
    String? error,
  }) =>
      _PartsField<T>(
        key: key,
        kind: kind,
        digits: digits ?? this.digits,
        part: part ?? this.part,
        isFresh: isFresh ?? this.isFresh,
        min: min,
        max: max,
        optional: optional,
        titleSpec: titleSpec,
        description: description,
        validator: validator,
        asyncCheck: asyncCheck,
        hiddenFn: hiddenFn,
        error: error,
      );

  @override
  FormField withError(String? error) => _copy(error: error);

  @override
  FormField updateEditor(Msg msg) {
    if (msg is PasteMsg) {
      final pasted = kind.parse(msg.content);
      return pasted == null ? _copy(error: kind.help) : _set(pasted);
    }
    if (msg is! KeyMsg || msg is KeyReleaseMsg) return this;
    switch (msg.key) {
      case 'left':
        return _goTo(part - 1);
      case 'right':
        return _goTo(part + 1);
      case 'home':
        return _goTo(0);
      case 'end':
        return _goTo(digits.length - 1);
      case 'up':
        return _step(1);
      case 'down':
        return _step(-1);
      case 'backspace':
        final at = digits[part].isEmpty && part > 0 ? part - 1 : part;
        final old = digits[at];
        if (old.isEmpty) return this;
        return _withPart(at, old.substring(0, old.length - 1));
      case 'delete':
        return digits[part].isEmpty ? this : _withPart(part, '');
      case 'ctrl+u':
        return digits.every((d) => d.isEmpty)
            ? this
            : _copy(
                digits: List.filled(digits.length, ''),
                part: 0,
                isFresh: true,
              );
      default:
        final key = msg.keyEvent;
        final text = typedText(
              key.code == KeyCode.space
                  ? TeaKey(
                      code: KeyCode.rune,
                      text: ' ',
                      modifiers: key.modifiers,
                    )
                  : key,
            ) ??
            '';
        if (RegExp(r'^\d$').hasMatch(text)) return _type(text);
        // The digits before it can have moved on to the next part already.
        final isSeparator =
            text.isNotEmpty && '-/.: ${kind.separator}'.contains(text);
        return isSeparator && !isFresh && digits[part].isNotEmpty
            ? _goTo(part + 1)
            : this;
    }
  }

  _PartsField<T> _withPart(int at, String text) => _copy(
        digits: [...digits]..[at] = text,
        part: at,
        isFresh: text.isEmpty,
      );

  /// Moves to part [to], if there is one, and completes `3` to `03`.
  _PartsField<T> _goTo(int to) {
    final old = digits[part];
    final isShort = old.isNotEmpty && kind.blanks[part].length == 2;
    return _copy(
      digits: isShort ? ([...digits]..[part] = old.padLeft(2, '0')) : null,
      part: to.clamp(0, digits.length - 1),
      isFresh: true,
      error: error,
    );
  }

  _PartsField<T> _type(String digit) {
    final size = kind.blanks[part].length;
    final old = isFresh ? '' : digits[part];
    if (old.length == size) return this;
    var text = '$old$digit';
    if (old.isEmpty && size == 2 && int.parse(digit) > kind.topDigit(part)) {
      text = '0$digit';
    }
    final next = _withPart(part, text);
    return text.length == size && part < digits.length - 1
        ? next._copy(part: part + 1, isFresh: true)
        : next;
  }

  _PartsField<T> _set(T value) => _copy(
        digits: kind.digits(value),
        isFresh: true,
        error: value == this.value ? error : null,
      );

  /// Up or down on the current part. One that is not set starts at today.
  _PartsField<T> _step(int delta) {
    final old = value;
    final T? next;
    if (old != null) {
      next = kind.step(old, part, delta);
    } else {
      final base = kind.numbers(_inRange(kind.now()));
      next = kind.closest([
        for (final (i, d) in digits.indexed)
          // Half a year is not one yet.
          d.isEmpty || kind.blanks[i].length > 2 && d.length < 4
              ? base[i]
              : int.parse(d),
      ]);
    }
    return next == null ? this : _set(_inRange(next));
  }

  T _inRange(T value) {
    final (min, max) = (this.min, this.max);
    if (min != null && value.compareTo(min) < 0) return min;
    if (max != null && value.compareTo(max) > 0) return max;
    return value;
  }

  /// This field with a plain-mode [answer], or null when it cannot be read.
  /// An empty one keeps the value.
  _PartsField<T>? answered(String answer) {
    if (answer.trim().isEmpty) return _copy();
    final value = kind.parse(answer);
    return value == null ? null : _set(value);
  }

  @override
  _Body _body(bool active, FormStyles styles, int room) {
    final look = styles.input ?? InputStyles.defaults;
    final blank = faintWithoutColour(look.placeholder);
    final value = this.value;
    final shown = active || value == null ? digits : kind.digits(value);
    final line = StringBuffer();
    var width = 0;
    var cursor = 0;
    void write(String text, Style style) {
      if (text.isEmpty) return;
      final styled = _inline(style).render(text);
      line.write(styled);
      width += getWidth(styled);
    }

    for (final (i, typed) in shown.indexed) {
      if (i > 0) {
        write(kind.separator, digits[i].isEmpty ? blank : look.text);
      }
      final isHere = active && i == part;
      if (isHere) {
        final first = typed.isEmpty ? blank : styles.selectedOption;
        cursor = width + _leftOf(first) + (isFresh ? 0 : typed.length);
      }
      write(typed, isHere ? styles.selectedOption : look.text);
      write(kind.blanks[i].substring(typed.length), blank);
    }
    final note = value == null ? '' : kind.note(value);
    if (note.isNotEmpty && (room <= 0 || width + 2 + getWidth(note) <= room)) {
      line.write(
          '  ${_inline(faintWithoutColour(styles.description)).render(note)}');
    }
    return _Body([line.toString()], cursor: Cursor(x: cursor, y: 0));
  }
}
