import 'dart:io' show Directory, File;
import 'dart:math' as math;

import 'package:characters/characters.dart';
import 'package:path/path.dart' as p;

import '../bubbles/file_picker.dart';
import '../bubbles/nested_style.dart';
import '../bubbles/style.dart';
import '../bubbles/text_area.dart';
import '../bubbles/text_input.dart';
import '../cmd.dart';
import '../grapheme_width.dart';
import '../msg.dart';
import '../program.dart';
import '../prompts.dart' show withSpace;
import '../typed_text.dart';
import '../view.dart';
import 'async_check.dart';
import 'date_time.dart';
import 'form_styles.dart';
import 'values.dart';

part 'date_time_field.dart';

/// A single field in a [Form]. It is immutable: editing returns a new field.
sealed class FormField {
  const FormField();

  /// The result key, or `null` for a [Field.note].
  String? get key;

  /// Whether the field takes keyboard focus (false for notes).
  bool get acceptsInput;

  /// The current typed value, or null for notes and unset fields.
  Object? get value;

  /// The last validation error, or null.
  String? get error;

  /// Whether Enter inserts a newline (true only for multiline text fields).
  bool get isMultiline => false;

  /// Optional command to run when the form starts (e.g. a file field loads a
  /// directory listing).
  Cmd? init() => null;

  /// Whether the field is hidden for [values]. A hidden field takes no focus,
  /// is not validated and is omitted from [Form.values].
  bool isHidden(FormValues values);

  /// The title for [values]: the dynamic title when the field has one, else
  /// the static title, else `''`.
  String titleText(FormValues values);

  /// The description, which is drawn below the field, or null when it has none.
  String? descriptionText(FormValues values);

  /// Validate the current value; returns an error message or null.
  String? validate();

  /// The check that runs once [validate] passes, or null.
  AsyncCheck<Object?>? get asyncCheck => null;

  /// Deliver [msg] (such as a key or paste) to the field's editor, returning
  /// the updated field.
  FormField updateEditor(Msg msg);

  /// Refresh dynamic options and clamp selection against [values].
  FormField recompute(FormValues values);

  /// Return a copy carrying [error] (no-op for notes).
  FormField withError(String? error);

  /// The field as text, with no width limit. [active] says whether the field
  /// has the focus, which shows its cursor marker.
  String render(bool active, FormStyles styles, FormValues values);
}

/// Factory for [FormField]s.
///
/// ```dart
/// Field.select(key: 'size', title: 'Size', options: ['S', 'M', 'L'])
/// ```
abstract final class Field {
  /// A single-line text field. The value is a `String`, [initial] (default
  /// `''`) at the start.
  ///
  /// [placeholder] shows while the field is empty. [description] is drawn below
  /// the field. [titleFor] makes the title from the values of the form and wins
  /// over [title]. The field is left out while [hidden] returns true.
  ///
  /// [validate] gets the text, which can be empty, when the user goes on to the
  /// next field; it returns an error message, or null when the text is good.
  /// [validateAsync] runs after it, see [AsyncCheck].
  ///
  /// In plain mode an empty answer keeps [initial]; when [initial] is empty,
  /// [placeholder] is shown in parentheses in the question.
  static FormField input({
    required String key,
    String? title,
    String Function(FormValues)? titleFor,
    String? description,
    String initial = '',
    String placeholder = '',
    String? Function(String value)? validate,
    AsyncCheck<String>? validateAsync,
    bool Function(FormValues)? hidden,
  }) =>
      _InputField(
        key: key,
        input: TextInputModel(
            value: initial,
            cursorPos: initial.characters.length,
            placeholder: placeholder,
            focused: true),
        titleSpec: _Title(title, titleFor),
        description: description,
        validator: validate,
        asyncCheck: validateAsync,
        hiddenFn: hidden,
      );

  /// A single-line text field that hides what is typed: each character shows as
  /// `•`. The value is the `String` as typed, [initial] (default `''`) at the
  /// start.
  ///
  /// The other parameters work as in [input]. In plain mode nothing is echoed,
  /// and an empty answer keeps [initial].
  static FormField password({
    required String key,
    String? title,
    String Function(FormValues)? titleFor,
    String? description,
    String initial = '',
    String? Function(String value)? validate,
    AsyncCheck<String>? validateAsync,
    bool Function(FormValues)? hidden,
  }) =>
      _InputField(
        key: key,
        input: TextInputModel(
            value: initial,
            cursorPos: initial.characters.length,
            echoMode: EchoMode.password,
            focused: true),
        titleSpec: _Title(title, titleFor),
        description: description,
        validator: validate,
        asyncCheck: validateAsync,
        hiddenFn: hidden,
      );

  /// A multi-line text field. The value is a `String` with `\n` between the
  /// lines, and [initial] is the text at the start, with the cursor at its end.
  ///
  /// [maxHeight] (default 6) is the most rows shown at once; a longer text
  /// scrolls. Enter adds a line, and Tab or ctrl+d goes on to the next field.
  /// In plain mode the answer is one line. The other parameters work as in
  /// [input].
  static FormField text({
    required String key,
    String? title,
    String Function(FormValues)? titleFor,
    String? description,
    String initial = '',
    int maxHeight = 6,
    String? Function(String value)? validate,
    AsyncCheck<String>? validateAsync,
    bool Function(FormValues)? hidden,
  }) {
    final initialLines = initial.split('\n');
    return _TextField(
      key: key,
      area: TextAreaModel(
        value: initial,
        cursorRow: initialLines.length - 1,
        cursorCol: initialLines.last.characters.length,
        maxHeight: maxHeight,
        focused: true,
      ),
      titleSpec: _Title(title, titleFor),
      description: description,
      validator: validate,
      asyncCheck: validateAsync,
      hiddenFn: hidden,
    );
  }

  /// A file picker. The value is the path of the chosen file, or null.
  ///
  /// Enter opens the directory under the cursor, or chooses the file there and
  /// goes to the next field. Right does the same but stays in the field. Tab
  /// leaves the field without a (new) choice.
  ///
  /// [validate] gets that path; [validateAsync] runs only when there is one.
  static FormField file({
    required String key,
    String? title,
    String Function(FormValues)? titleFor,
    String? description,
    String? initialDir,
    Set<String> extensions = const {},
    String? Function(String? path)? validate,
    AsyncCheck<String>? validateAsync,
    bool Function(FormValues)? hidden,
  }) =>
      _FileField(
        key: key,
        picker: FilePickerModel(
          currentDir: initialDir ?? '.',
          allowedExtensions: extensions.toList(),
        ),
        titleSpec: _Title(title, titleFor),
        description: description,
        validator: validate,
        asyncCheck: validateAsync,
        hiddenFn: hidden,
      );

  /// Text in a form that is not a field: a title and a description, with no
  /// key, no value and no focus. In plain mode it is written as text, and a
  /// hidden note is skipped.
  static FormField note({
    String? title,
    String Function(FormValues)? titleFor,
    String? description,
    bool Function(FormValues)? hidden,
  }) =>
      _NoteField(
        titleSpec: _Title(title, titleFor),
        description: description,
        hiddenFn: hidden,
      );

  /// A choice from [options]. The value is the chosen `String`, and each option
  /// is also its label.
  ///
  /// [initial] is chosen at the start. When it is not in [options], or is
  /// null, the first option is chosen. Up and left go back, down and right go
  /// on, and both wrap at the ends. With no options, the value is null. In
  /// plain mode it is a numbered list, and empty input takes the chosen option.
  static FormField select({
    required String key,
    String? title,
    String Function(FormValues)? titleFor,
    String? description,
    required List<String> options,
    String? initial,
    String? Function(String value)? validate,
    AsyncCheck<String>? validateAsync,
    bool Function(FormValues)? hidden,
  }) {
    final i = initial == null ? -1 : options.indexOf(initial);
    return _SelectField<String>(
      key: key,
      options: [for (final o in options) Option(o, o)],
      optionsForFn: null,
      index: i < 0 ? 0 : i,
      selectedValue:
          i < 0 ? (options.isEmpty ? null : options.first) : options[i],
      titleSpec: _Title(title, titleFor),
      description: description,
      validator: validate,
      asyncCheck: validateAsync,
      hiddenFn: hidden,
    );
  }

  /// A choice of typed values. The value is the [Option.value] of the chosen
  /// option, and works as [select] otherwise.
  ///
  /// Give exactly one of [options] and [optionsFor], or it throws an
  /// [ArgumentError]. [optionsFor] gets the values of the form, and runs again
  /// when they change. The choice stays while its option is still there. If
  /// it is gone, the choice keeps its index, or moves to the last option.
  /// [initial] is chosen at the start when it is an option value, else the
  /// first option is.
  static FormField selectOf<T>({
    required String key,
    String? title,
    String Function(FormValues)? titleFor,
    String? description,
    List<Option<T>>? options,
    List<Option<T>> Function(FormValues)? optionsFor,
    T? initial,
    String? Function(T value)? validate,
    AsyncCheck<T>? validateAsync,
    bool Function(FormValues)? hidden,
  }) {
    if ((options == null) == (optionsFor == null)) {
      throw ArgumentError('provide exactly one of options / optionsFor');
    }
    final initialOpts = options ?? const [];
    var idx = 0;
    for (var i = 0; i < initialOpts.length; i++) {
      if (initialOpts[i].value == initial) {
        idx = i;
        break;
      }
    }
    return _SelectField<T>(
      key: key,
      options: initialOpts,
      optionsForFn: optionsFor,
      index: idx,
      selectedValue:
          idx < initialOpts.length ? initialOpts[idx].value : initial,
      titleSpec: _Title(title, titleFor),
      description: description,
      validator: validate,
      asyncCheck: validateAsync,
      hiddenFn: hidden,
    );
  }

  /// A set of choices from [options]. The value is a `List<String>` of the
  /// chosen options, in the order of [options].
  ///
  /// [initial] lists the options chosen at the start. A value that is not an
  /// option is dropped. [limit] caps how many can be chosen; at the cap you can
  /// uncheck options, but Space and x cannot check more. Up and down move, and
  /// Space or x toggles. In plain mode the answer is numbers separated by
  /// commas. Throws an [ArgumentError] when two options are the same.
  static FormField multiSelect({
    required String key,
    String? title,
    String Function(FormValues)? titleFor,
    String? description,
    required List<String> options,
    Set<String> initial = const {},
    int? limit,
    bool Function(FormValues)? hidden,
  }) {
    final optionValues = [for (final o in options) Option(o, o)];
    _requireUniqueOptionValues(optionValues);
    return _MultiSelectField<String>(
      key: key,
      options: optionValues,
      optionsForFn: null,
      selected: initial.intersection(
        optionValues.map((option) => option.value).toSet(),
      ),
      cursor: 0,
      limit: limit,
      titleSpec: _Title(title, titleFor),
      description: description,
      hiddenFn: hidden,
    );
  }

  /// Creates a typed multi-select. Option values are selection identities and
  /// must be unique in each option list.
  static FormField multiSelectOf<T>({
    required String key,
    String? title,
    String Function(FormValues)? titleFor,
    String? description,
    List<Option<T>>? options,
    List<Option<T>> Function(FormValues)? optionsFor,
    Set<T> initial = const {},
    int? limit,
    bool Function(FormValues)? hidden,
  }) {
    if ((options == null) == (optionsFor == null)) {
      throw ArgumentError('provide exactly one of options / optionsFor');
    }
    final opts = options ?? const [];
    if (options != null) _requireUniqueOptionValues(opts);
    return _MultiSelectField<T>(
      key: key,
      options: opts,
      optionsForFn: optionsFor,
      selected: options == null
          ? {...initial}
          : initial.intersection(opts.map((option) => option.value).toSet()),
      cursor: 0,
      limit: limit,
      titleSpec: _Title(title, titleFor),
      description: description,
      hiddenFn: hidden,
    );
  }

  /// A yes or no question. The value is a bool, [initial] (default false) at
  /// the start.
  static FormField confirm({
    required String key,
    String? title,
    String Function(FormValues)? titleFor,
    String? description,
    bool initial = false,
    String affirmative = 'Yes',
    String negative = 'No',
    String? Function(bool value)? validate,
    bool Function(FormValues)? hidden,
  }) =>
      _ConfirmField(
        key: key,
        state: initial,
        affirmative: affirmative,
        negative: negative,
        titleSpec: _Title(title, titleFor),
        description: description,
        validator: validate,
        hiddenFn: hidden,
      );

  /// A date. The value is a [CalendarDate], or null while there is none.
  ///
  /// Type the digits, with or without the separators, or use the arrow keys:
  /// left and right pick the year, month or day, up and down change it, and
  /// start at today (clamped to [min] and [max]) in an empty field. Backspace
  /// deletes a digit, delete clears the part, and ctrl+u clears the field. A
  /// pasted date replaces the value.
  ///
  /// The field needs a date from [min] to [max] (default: no limits) unless it
  /// is [optional] (default false) and empty. [validate] and [validateAsync]
  /// run only when there is such a date. [locale] (default ISO 8601,
  /// `2026-03-14`) sets the order, the separator and the names.
  ///
  /// In plain mode the question shows the format, and an ISO date is accepted
  /// in every [locale].
  ///
  /// Throws [ArgumentError] when [min] is after [max], or when [locale] does
  /// not have 7 weekdays and 12 months.
  static FormField date({
    required String key,
    String? title,
    String Function(FormValues)? titleFor,
    String? description,
    CalendarDate? initial,
    CalendarDate? min,
    CalendarDate? max,
    bool optional = false,
    DateLocale locale = const DateLocale(),
    String? Function(CalendarDate value)? validate,
    AsyncCheck<CalendarDate>? validateAsync,
    bool Function(FormValues)? hidden,
  }) {
    if (locale.weekdays.length != 7 || locale.months.length != 12) {
      throw ArgumentError.value(
          locale, 'locale', 'needs 7 weekdays and 12 months');
    }
    return _PartsField<CalendarDate>.create(
      key: key,
      kind: _DateKind(locale),
      initial: initial,
      min: min,
      max: max,
      optional: optional,
      titleSpec: _Title(title, titleFor),
      description: description,
      validator: validate,
      asyncCheck: validateAsync,
      hiddenFn: hidden,
    );
  }

  /// A time of day on a 24-hour clock. The value is a [ClockTime], or null
  /// while there is none.
  ///
  /// The keys, [min], [max], [optional], [validate] and [validateAsync] work
  /// as in [date], except up and down start at the current time (clamped to
  /// [min] and [max]) in an empty field. Up and down on the minutes go on into
  /// the next hour, and stop at 00:00 and 23:59.
  ///
  /// In plain mode the question shows the format (`HH:MM`).
  ///
  /// Throws [ArgumentError] when [min] is after [max].
  static FormField time({
    required String key,
    String? title,
    String Function(FormValues)? titleFor,
    String? description,
    ClockTime? initial,
    ClockTime? min,
    ClockTime? max,
    bool optional = false,
    String? Function(ClockTime value)? validate,
    AsyncCheck<ClockTime>? validateAsync,
    bool Function(FormValues)? hidden,
  }) =>
      _PartsField<ClockTime>.create(
        key: key,
        kind: const _TimeKind(),
        initial: initial,
        min: min,
        max: max,
        optional: optional,
        titleSpec: _Title(title, titleFor),
        description: description,
        validator: validate,
        asyncCheck: validateAsync,
        hiddenFn: hidden,
      );
}

/// Resolves a static or dynamic title.
final class _Title {
  const _Title(this.static, this.fn);
  final String? static;
  final String Function(FormValues)? fn;
  String resolve(FormValues v) => fn?.call(v) ?? static ?? '';
}

void _requireUniqueOptionValues<T>(List<Option<T>> options) {
  final values = <T>{};
  for (final option in options) {
    if (!values.add(option.value)) {
      throw ArgumentError.value(
        option.value,
        'options',
        'multi-select option values must be unique',
      );
    }
  }
}

/// Asks [field] as a plain line question (plain mode, see [withPlainMode]).
/// Validators ask again with their message. Returns the answered field, or
/// null at the end of input. Internal: the barrel hides it.
Future<FormField?> askPlainField(
  FormField field,
  PlainSession io,
  FormValues values,
) async {
  var asked = field;
  for (var isFirst = true;; isFirst = false) {
    final answer = await _askOnce(asked, io, values, describe: isFirst);
    if (answer == null) return null;
    var error = answer.validate();
    asked = field;
    if (error == null) {
      final result = await checkPlainField(answer, io, values);
      error = result.error;
      if (error == null) return answer.withError(null);
      // The value may be good, so an empty line tries it again.
      if (!result.ran) asked = answer;
    }
    io.writeln('✗ $error');
  }
}

/// Runs the [FormField.asyncCheck] of [field], if it has one and a value, and
/// says so. Internal: the barrel hides it.
Future<({String? error, bool ran})> checkPlainField(
  FormField field,
  PlainSession io,
  FormValues values,
) async {
  final check = field.asyncCheck;
  final value = field.value;
  if (check == null || value == null) return (error: null, ran: true);
  final title = field.titleText(values).replaceFirst(RegExp(r'[\s:?]+$'), '');
  io.writeln(title.isEmpty ? 'Checking…' : 'Checking $title…');
  return check.run(value);
}

/// Whether plain mode can ask [field]: a list without options has no question.
/// Internal: the barrel hides it.
bool canAskPlain(FormField field) => switch (field) {
      _SelectField(:final options) => options.isNotEmpty,
      _MultiSelectField(:final options) => options.isNotEmpty,
      _ => true,
    };

/// Asks [field] until the answer can be read. Does not run its validators.
Future<FormField?> _askOnce(
  FormField field,
  PlainSession io,
  FormValues values, {
  required bool describe,
}) async {
  final title = field.titleText(values);
  final description = field.descriptionText(values) ?? '';
  final heading = [title, description];
  // The questions with a number to enter repeat their heading with the list.
  final isList = field is _SelectField || field is _MultiSelectField;
  if (describe && !isList && field.acceptsInput && description.isNotEmpty) {
    io.writeln(description);
  }

  String inline(String shown, [String hint = '']) {
    final head = title.isEmpty ? '>' : title;
    final tail = [
      if (hint.isNotEmpty) '($hint)',
      if (shown.isNotEmpty) '[$shown]',
    ].join(' ');
    return '${tail.isEmpty ? head : withSpace(head)}$tail: ';
  }

  switch (field) {
    case _NoteField():
      for (final line in heading) {
        if (line.isNotEmpty) io.writeln(line);
      }
      return field;
    case _InputField(:final input):
      final secret = input.echoMode == EchoMode.password;
      final shown = secret ? '' : input.value;
      final answer = await io.askText(
        inline(shown, shown.isEmpty ? input.placeholder : ''),
        initial: input.value,
        secret: secret,
      );
      return answer == null
          ? null
          : field._copy(
              input: input.copyWith(
                  value: answer, cursorPos: answer.characters.length),
            );
    case _TextField(:final area):
      final answer = await io.askText(
        inline(area.value.contains('\n') ? '' : area.value),
        initial: area.value,
      );
      if (answer == null) return null;
      final lines = answer.split('\n');
      return field._copy(
        area: area.copyWith(
          value: answer,
          cursorRow: lines.length - 1,
          cursorCol: lines.last.characters.length,
        ),
      );
    case _PartsField():
      while (true) {
        final answer = await io.askText(inline(
          field.shownValue,
          field.optional ? '${field.kind.format}, optional' : field.kind.format,
        ));
        if (answer == null) return null;
        final next = field.answered(answer);
        if (next != null) return next;
        io.writeln('✗ ${field.kind.help}');
      }
    case _FileField(:final picker):
      final allowed = picker.allowedExtensions;
      while (true) {
        final selected = picker.selected ?? '';
        final answer = await io.askText(
          inline(selected, selected.isEmpty ? 'file path' : ''),
          initial: selected,
        );
        if (answer == null) return null;
        if (answer.isEmpty) return field;
        if (!File(answer).existsSync()) {
          io.writeln('✗ No file at $answer.');
        } else if (allowed.isNotEmpty &&
            !allowed.any(
                (e) => e.toLowerCase() == p.extension(answer).toLowerCase())) {
          io.writeln('✗ Choose a ${allowed.join(', ')} file.');
        } else {
          return field._copy(picker: picker.copyWith(selected: answer));
        }
      }
    case _SelectField():
      if (field.options.isEmpty) return field;
      final i = await io.askChoice(
        heading,
        [for (final o in field.options) o.label],
        defaultIndex: field.index,
      );
      return i == null ? null : field._pick(i);
    case _MultiSelectField():
      if (field.options.isEmpty) return field;
      final picks = await io.askMany(
        heading,
        [for (final o in field.options) o.label],
        defaults: {
          for (var i = 0; i < field.options.length; i++)
            if (field.selected.contains(field.options[i].value)) i,
        },
        limit: field.limit,
      );
      return picks == null ? null : field._pickAll(picks);
    case _ConfirmField():
      final answer = await io.askConfirm(
        title,
        field.state,
        yes: field.affirmative,
        no: field.negative,
      );
      return answer == null ? null : field._copy(state: answer);
    default:
      return field;
  }
}

/// Shared helpers for the concrete field types.
mixin _FieldCommon on FormField {
  _Title get titleSpec;
  String? get description;
  bool Function(FormValues)? get hiddenFn;

  @override
  bool isHidden(FormValues values) => hiddenFn?.call(values) ?? false;
  @override
  String titleText(FormValues values) => titleSpec.resolve(values);
  @override
  String? descriptionText(FormValues values) => description;
  @override
  FormField recompute(FormValues values) => this; // overridden by select/multi

  /// What goes under the title, for [room] cells (0: as wide as it needs).
  _Body _body(bool active, FormStyles styles, int room);

  @override
  String render(bool active, FormStyles styles, FormValues values) =>
      drawField(this, active, styles, values).lines.join('\n');
}

/// The part of a field between its title and its description.
final class _Body {
  const _Body(this.lines, {this.cursor, this.focusRow = 0});
  final List<String> lines;

  /// Where typed text goes, for a field that takes text.
  final Cursor? cursor;

  /// The row with the chosen option. [cursor] goes first.
  final int focusRow;
}

/// A drawn field: its [lines], each up to the width it was drawn for.
/// Internal: the barrel hides it.
final class FieldDrawing {
  /// A drawing of a field: its [lines], the [cursor] of the text, the row to
  /// keep visible, the error row and the key hint.
  const FieldDrawing(
      this.lines, this.cursor, this.focusRow, this.errorRow, this.keyHint);

  /// The rows of the field, each cut to the width it was drawn for.
  final List<String> lines;

  /// Where the text cursor is, relative to the top left of the field, or null.
  final Cursor? cursor;

  /// The row that must stay visible while the user edits the field.
  final int focusRow;

  /// The first row of the error, or null.
  final int? errorRow;

  /// Keys that only this kind of field has, for the help line, or null.
  final String? keyHint;
}

/// Whether [s] can turn one line into more.
bool _addsRows(Style s) =>
    s.border.enabled ||
    s.wordWrap ||
    (s.height ?? 1) > 1 ||
    s.padding.top > 0 ||
    s.padding.bottom > 0 ||
    s.margin.top > 0 ||
    s.margin.bottom > 0;

/// [s] for a text inside a row, which has to stay on that row. A width and
/// horizontal padding stay.
Style _inline(Style s) => _addsRows(s) ? s.copyWith(inline: true) : s;

/// The cells [s] puts before a text inside a row.
int _leftOf(Style s) => s.inline || _addsRows(s)
    ? 0
    : math.max<int>(0, s.padding.left) + math.max<int>(0, s.margin.left);

int _frameWidth(Style s) =>
    (s.border.enabled
        ? (s.border.showLeft ? 1 : 0) + (s.border.showRight ? 1 : 0)
        : 0) +
    math.max<int>(0, s.padding.left) +
    math.max<int>(0, s.padding.right) +
    math.max<int>(0, s.margin.left) +
    math.max<int>(0, s.margin.right);

/// Draws [field] with its title, description and error in [width] cells (0:
/// as wide as it needs). Internal: the barrel hides it.
FieldDrawing drawField(
  FormField field,
  bool active,
  FormStyles styles,
  FormValues values, {
  int width = 0,
  bool checking = false,
}) {
  List<String> block(String text, Style style, String indent) {
    final room = math.max(1, width - indent.length - _frameWidth(style));
    final wrapped =
        width > 0 ? Style(wordWrap: true, maxWidth: room).render(text) : text;
    if (_addsRows(style)) {
      return [
        for (final styled in style.render(wrapped).split('\n'))
          '$indent$styled',
      ];
    }
    return [
      for (final line in wrapped.split('\n'))
        for (final styled in style.render(line).split('\n')) '$indent$styled',
    ];
  }

  final isNote = !field.acceptsInput;
  final title = block(
    field.titleText(values),
    active || isNote ? styles.activeTitle : styles.title,
    '  ',
  );
  if (active) {
    title.first =
        '${_inline(styles.cursor).render('›')} ${title.first.substring(2)}';
  }
  if (checking) {
    final note =
        _inline(faintWithoutColour(styles.description)).render('checking…');
    final fits = width <= 0 || getWidth('${title.last}  $note') <= width;
    fits ? title.last += '  $note' : title.add('    $note');
  }
  final body = (field as _FieldCommon)
      ._body(active, styles, width > 0 ? math.max(1, width - 4) : 0);
  final description = field.descriptionText(values);
  final lines = [
    ...title,
    for (final line in body.lines) '    $line',
    if (description != null)
      ...block(description, faintWithoutColour(styles.description), '    '),
  ];
  final error = field.error;
  final errorLines = error == null
      ? const <String>[]
      : block('✗ $error', styles.error, '    ');
  final errorRow = error == null
      ? null
      : lines.length +
          math.max<int>(0, errorLines.indexWhere((l) => l.contains('✗')));
  lines.addAll(errorLines);

  final cursor = active ? body.cursor : null;
  return FieldDrawing(
    width > 0 ? [for (final line in lines) truncate(line, width)] : lines,
    cursor == null
        ? null
        : Cursor(
            x: width > 0 ? math.min(cursor.x + 4, width - 1) : cursor.x + 4,
            y: cursor.y + title.length,
            shape: cursor.shape,
          ),
    math.min(
      lines.length - 1,
      body.lines.isEmpty
          ? title.length - 1
          : title.length + (cursor?.y ?? body.focusRow),
    ),
    errorRow,
    field is _PartsField ? '←→↑↓ change' : null,
  );
}

/// What enter does in a field. Internal: the barrel hides it.
enum EnterKey {
  /// Goes to the next field, or submits.
  submit('enter submit'),

  /// Adds a line, in a multi-line text field.
  newLine('enter new line'),

  /// Opens the directory under the cursor, in a file field.
  open('enter open'),

  /// Takes the choice, then does what [submit] does.
  choose('enter choose');

  const EnterKey(this.help);

  /// The text of this key in the help line.
  final String help;
}

/// What enter does in [field] now. Internal: the barrel hides it.
EnterKey enterKeyOf(FormField field) => switch (field) {
      _FileField(:final picker) => picker.loading ||
              picker.entries.isEmpty ||
              picker.entries[picker.cursor.clamp(0, picker.entries.length - 1)]
                  is Directory
          ? EnterKey.open
          : EnterKey.choose,
      _ => field.isMultiline ? EnterKey.newLine : EnterKey.submit,
    };

/// Gives [msg] to [field], drawn in [width] cells (0: unknown), and returns
/// the field and the command it needs. Internal: the barrel hides it.
(FormField, Cmd?) editField(FormField field, Msg msg, int width) =>
    switch (field) {
      _FileField() => field._edit(msg),
      // Up and down move by the rows on screen.
      _TextField() when width > 0 && msg is KeyMsg => (
          field
              ._copy(
                  area: field._sized(math.max(1, width - 4)),
                  error: field.error)
              .updateEditor(msg),
          null
        ),
      _ => (field.updateEditor(msg), null),
    };

// ── input / password ──────────────────────────────────────────────────────
final class _InputField extends FormField with _FieldCommon {
  const _InputField({
    required this.key,
    required this.input,
    required this.titleSpec,
    required this.description,
    required this.validator,
    required this.asyncCheck,
    required this.hiddenFn,
    this.error,
  });

  @override
  final String? key;
  final TextInputModel input;
  @override
  final _Title titleSpec;
  @override
  final String? description;
  final String? Function(String)? validator;
  @override
  final AsyncCheck<String>? asyncCheck;
  @override
  final bool Function(FormValues)? hiddenFn;
  @override
  final String? error;

  @override
  bool get acceptsInput => true;
  @override
  Object? get value => input.value;
  @override
  String? validate() => validator?.call(input.value);

  _InputField _copy({TextInputModel? input, String? error}) => _InputField(
        key: key,
        input: input ?? this.input,
        titleSpec: titleSpec,
        description: description,
        validator: validator,
        asyncCheck: asyncCheck,
        hiddenFn: hiddenFn,
        error: error,
      );

  @override
  FormField updateEditor(Msg msg) {
    final next = input.update(msg).$1 as TextInputModel;
    return _copy(input: next, error: next.value == input.value ? error : null);
  }

  @override
  FormField withError(String? error) => _copy(error: error);

  @override
  _Body _body(bool active, FormStyles styles, int room) {
    final look = styles.input ?? InputStyles.defaults;
    if (input.value.isEmpty) {
      return _Body(
        [
          _inline(faintWithoutColour(look.placeholder))
              .render(input.placeholder)
        ],
        cursor:
            Cursor(x: _leftOf(look.placeholder), y: 0, shape: CursorShape.bar),
      );
    }
    final chars = input.echoMode == EchoMode.password
        ? List.filled(input.value.characters.length, '•')
        : input.value.characters.toList();
    final at = active ? input.cursorColumn : 0;
    // As much as fits before the cursor, which needs a cell of its own.
    var start = at;
    var cells = 0;
    while (start > 0) {
      final next = cells + graphemeWidth(chars[start - 1]);
      if (room > 0 && next >= room) break;
      cells = next;
      start--;
    }
    var text = chars.sublist(start).join();
    if (room > 0 && getWidth(text) > room) {
      text = active ? truncate(text, room) : '${truncate(text, room - 1)}…';
    }
    return _Body(
      [_inline(look.text).render(text)],
      cursor:
          Cursor(x: _leftOf(look.text) + cells, y: 0, shape: CursorShape.bar),
    );
  }
}

// ── text (multiline) ──────────────────────────────────────────────────────
final class _TextField extends FormField with _FieldCommon {
  const _TextField({
    required this.key,
    required this.area,
    required this.titleSpec,
    required this.description,
    required this.validator,
    required this.asyncCheck,
    required this.hiddenFn,
    this.error,
  });

  @override
  final String? key;
  final TextAreaModel area;
  @override
  final _Title titleSpec;
  @override
  final String? description;
  final String? Function(String)? validator;
  @override
  final AsyncCheck<String>? asyncCheck;
  @override
  final bool Function(FormValues)? hiddenFn;
  @override
  final String? error;

  @override
  bool get acceptsInput => true;
  @override
  bool get isMultiline => true;
  @override
  Object? get value => area.value;
  @override
  String? validate() => validator?.call(area.value);

  _TextField _copy({TextAreaModel? area, String? error}) => _TextField(
        key: key,
        area: area ?? this.area,
        titleSpec: titleSpec,
        description: description,
        validator: validator,
        asyncCheck: asyncCheck,
        hiddenFn: hiddenFn,
        error: error,
      );

  @override
  FormField updateEditor(Msg msg) {
    final next = area.update(msg).$1 as TextAreaModel;
    return _copy(area: next, error: next.value == area.value ? error : null);
  }

  @override
  FormField withError(String? error) => _copy(error: error);

  /// [area] wrapped to [room] cells, less one for the cursor, and scrolled to
  /// show the cursor.
  TextAreaModel _sized(int room) {
    final sized = area.copyWith(width: room > 0 ? math.max(1, room - 1) : 0);
    final row = sized.cursorVisualRow;
    final low = math.max(0, row - sized.visibleHeight + 1);
    return sized.copyWith(
        scrollOffset: sized.visibleScrollOffset.clamp(low, row));
  }

  @override
  _Body _body(bool active, FormStyles styles, int room) {
    final textAreaStyles = switch (styles.textArea) {
      final s? => TextAreaStyles(
          text: _inline(s.text),
          placeholder: _inline(s.placeholder),
        ),
      null => null,
    };
    final view = _sized(room).copyWith(styles: textAreaStyles).view();
    final cursor = view.cursor;
    return _Body(
      view.content.split('\n'),
      cursor: cursor == null
          ? null
          : Cursor(
              x: cursor.x +
                  _leftOf((textAreaStyles ?? TextAreaStyles.defaults).text),
              y: cursor.y,
              shape: cursor.shape,
            ),
    );
  }
}

// ── file ──────────────────────────────────────────────────────────────────
final class _FileField extends FormField with _FieldCommon {
  const _FileField({
    required this.key,
    required this.picker,
    required this.titleSpec,
    required this.description,
    required this.validator,
    required this.asyncCheck,
    required this.hiddenFn,
    this.error,
  });

  @override
  final String? key;
  final FilePickerModel picker;
  @override
  final _Title titleSpec;
  @override
  final String? description;
  final String? Function(String?)? validator;
  @override
  final AsyncCheck<String>? asyncCheck;
  @override
  final bool Function(FormValues)? hiddenFn;
  @override
  final String? error;

  @override
  bool get acceptsInput => true;
  @override
  Object? get value => picker.selected;
  @override
  String? validate() => validator?.call(picker.selected);
  @override
  Cmd? init() => picker.init();

  _FileField _copy({FilePickerModel? picker, String? error}) => _FileField(
        key: key,
        picker: picker ?? this.picker,
        titleSpec: titleSpec,
        description: description,
        validator: validator,
        asyncCheck: asyncCheck,
        hiddenFn: hiddenFn,
        error: error,
      );

  @override
  FormField updateEditor(Msg msg) => _edit(msg).$1;

  (_FileField, Cmd?) _edit(Msg msg) {
    final (next, cmd) = picker.update(msg);
    next as FilePickerModel;
    return (
      _copy(
        picker: next,
        error: next.selected == picker.selected ? error : null,
      ),
      cmd,
    );
  }

  @override
  FormField withError(String? error) => _copy(error: error);

  @override
  _Body _body(bool active, FormStyles styles, int room) => _Body(
        [
          ...picker.view().content.split('\n'),
          if (picker.selected case final path?)
            _inline(styles.selectedOption).render('(•) ${p.basename(path)}'),
        ],
        // Under the directory and the line below it.
        focusRow: 2 + picker.cursor - picker.scrollOffset,
      );
}

// ── note ──────────────────────────────────────────────────────────────────
final class _NoteField extends FormField with _FieldCommon {
  const _NoteField({
    required this.titleSpec,
    required this.description,
    required this.hiddenFn,
  });

  @override
  final _Title titleSpec;
  @override
  final String? description;
  @override
  final bool Function(FormValues)? hiddenFn;

  @override
  String? get key => null;
  @override
  bool get acceptsInput => false;
  @override
  Object? get value => null;
  @override
  String? get error => null;
  @override
  String? validate() => null;
  @override
  FormField updateEditor(Msg msg) => this;
  @override
  FormField withError(String? error) => this;

  @override
  _Body _body(bool active, FormStyles styles, int room) => const _Body([]);
}

// ── select ────────────────────────────────────────────────────────────────
final class _SelectField<T> extends FormField with _FieldCommon {
  const _SelectField({
    required this.key,
    required this.options,
    required this.optionsForFn,
    required this.index,
    required this.selectedValue,
    required this.titleSpec,
    required this.description,
    required this.validator,
    required this.asyncCheck,
    required this.hiddenFn,
    this.error,
  });

  @override
  final String? key;
  final List<Option<T>> options;
  final List<Option<T>> Function(FormValues)? optionsForFn;
  final int index;
  final T? selectedValue;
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
  @override
  Object? get value => options.isEmpty ? null : options[index].value;
  @override
  String? validate() => (validator == null || options.isEmpty)
      ? null
      : validator!(options[index].value);

  _SelectField<T> _copy(
          {List<Option<T>>? options,
          int? index,
          required T? selectedValue,
          String? error}) =>
      _SelectField<T>(
        key: key,
        options: options ?? this.options,
        optionsForFn: optionsForFn,
        index: index ?? this.index,
        selectedValue: selectedValue,
        titleSpec: titleSpec,
        description: description,
        validator: validator,
        asyncCheck: asyncCheck,
        hiddenFn: hiddenFn,
        error: error,
      );

  @override
  FormField updateEditor(Msg msg) {
    if (msg is! KeyMsg || msg is KeyReleaseMsg || options.isEmpty) return this;
    final int nextIndex;
    switch (msg.key) {
      case 'up':
      case 'left':
      case 'k':
        nextIndex = index > 0 ? index - 1 : options.length - 1;
      case 'down':
      case 'right':
      case 'j':
        nextIndex = index < options.length - 1 ? index + 1 : 0;
      default:
        return this;
    }
    if (nextIndex == index) return this;
    final nextValue = options[nextIndex].value;
    return _copy(
      index: nextIndex,
      selectedValue: nextValue,
      error: nextValue == value ? error : null,
    );
  }

  _SelectField<T> _pick(int i) =>
      _copy(index: i, selectedValue: options[i].value);

  @override
  FormField recompute(FormValues values) {
    if (optionsForFn == null) return this;
    final next = optionsForFn!(values);
    if (next.isEmpty) {
      return _copy(options: next, index: 0, selectedValue: selectedValue);
    }
    final matchingIndex =
        next.indexWhere((option) => option.value == selectedValue);
    final nextIndex =
        matchingIndex >= 0 ? matchingIndex : index.clamp(0, next.length - 1);
    return _copy(
      options: next,
      index: nextIndex,
      selectedValue: next[nextIndex].value,
      error: matchingIndex >= 0 ? error : null,
    );
  }

  @override
  FormField withError(String? error) =>
      _copy(error: error, selectedValue: selectedValue);

  @override
  _Body _body(bool active, FormStyles styles, int room) {
    final selectedStyle = _inline(styles.selectedOption);
    final optionStyle = _inline(styles.option);
    return _Body(
      [
        for (final (i, option) in options.indexed)
          i == index
              ? selectedStyle.render('(•) ${option.label}')
              : optionStyle.render('( ) ${option.label}'),
      ],
      focusRow: index,
    );
  }
}

// ── multiSelect ───────────────────────────────────────────────────────────
final class _MultiSelectField<T> extends FormField with _FieldCommon {
  const _MultiSelectField({
    required this.key,
    required this.options,
    required this.optionsForFn,
    required this.selected,
    required this.cursor,
    required this.limit,
    required this.titleSpec,
    required this.description,
    required this.hiddenFn,
    this.error,
  });

  @override
  final String? key;
  final List<Option<T>> options;
  final List<Option<T>> Function(FormValues)? optionsForFn;
  final Set<T> selected;
  final int cursor;
  final int? limit;
  @override
  final _Title titleSpec;
  @override
  final String? description;
  @override
  final bool Function(FormValues)? hiddenFn;
  @override
  final String? error;

  @override
  bool get acceptsInput => true;
  @override
  Object? get value => [
        for (var i = 0; i < options.length; i++)
          if (selected.contains(options[i].value)) options[i].value
      ];
  @override
  String? validate() => null;

  _MultiSelectField<T> _copy({
    List<Option<T>>? options,
    Set<T>? selected,
    int? cursor,
    String? error,
  }) =>
      _MultiSelectField<T>(
        key: key,
        options: options ?? this.options,
        optionsForFn: optionsForFn,
        selected: selected ?? this.selected,
        cursor: cursor ?? this.cursor,
        limit: limit,
        titleSpec: titleSpec,
        description: description,
        hiddenFn: hiddenFn,
        error: error,
      );

  @override
  FormField updateEditor(Msg msg) {
    if (msg is! KeyMsg || msg is KeyReleaseMsg || options.isEmpty) return this;
    switch (msg.key) {
      case 'up':
      case 'k':
        return _copy(
          cursor: cursor > 0 ? cursor - 1 : options.length - 1,
          error: error,
        );
      case 'down':
      case 'j':
        return _copy(
          cursor: cursor < options.length - 1 ? cursor + 1 : 0,
          error: error,
        );
      case 'space':
      case 'x':
        final next = {...selected};
        final value = options[cursor].value;
        if (next.contains(value)) {
          next.remove(value);
        } else if (limit == null || next.length < limit!) {
          next.add(value);
        } else {
          return this;
        }
        return _copy(selected: next);
      default:
        return this;
    }
  }

  _MultiSelectField<T> _pickAll(Set<int> picks) =>
      _copy(selected: {for (final i in picks) options[i].value});

  @override
  FormField recompute(FormValues values) {
    if (optionsForFn == null) return this;
    final next = optionsForFn!(values);
    _requireUniqueOptionValues(next);
    final available = next.map((option) => option.value).toSet();
    final kept = selected.intersection(available);
    return _copy(
        options: next,
        selected: kept,
        cursor: next.isEmpty ? 0 : cursor.clamp(0, next.length - 1),
        error: kept.length == selected.length ? error : null);
  }

  @override
  FormField withError(String? error) => _copy(error: error);

  @override
  _Body _body(bool active, FormStyles styles, int room) {
    final checkedStyle = _inline(styles.checkedBox);
    final uncheckedStyle = _inline(styles.uncheckedBox);
    final optionStyle = _inline(styles.option);
    return _Body(
      [
        for (final (i, option) in options.indexed)
          '${active && i == cursor ? '› ' : '  '}'
              '${selected.contains(option.value) ? checkedStyle.render('[x]') : uncheckedStyle.render('[ ]')}'
              ' ${optionStyle.render(option.label)}',
      ],
      focusRow: cursor,
    );
  }
}

// ── confirm ───────────────────────────────────────────────────────────────
final class _ConfirmField extends FormField with _FieldCommon {
  const _ConfirmField({
    required this.key,
    required this.state,
    required this.affirmative,
    required this.negative,
    required this.titleSpec,
    required this.description,
    required this.validator,
    required this.hiddenFn,
    this.error,
  });

  @override
  final String? key;
  final bool state;
  final String affirmative;
  final String negative;
  @override
  final _Title titleSpec;
  @override
  final String? description;
  final String? Function(bool)? validator;
  @override
  final bool Function(FormValues)? hiddenFn;
  @override
  final String? error;

  @override
  bool get acceptsInput => true;
  @override
  Object? get value => state;
  @override
  String? validate() => validator?.call(state);

  _ConfirmField _copy({bool? state, String? error}) => _ConfirmField(
        key: key,
        state: state ?? this.state,
        affirmative: affirmative,
        negative: negative,
        titleSpec: titleSpec,
        description: description,
        validator: validator,
        hiddenFn: hiddenFn,
        error: error,
      );

  @override
  FormField updateEditor(Msg msg) {
    if (msg is! KeyMsg || msg is KeyReleaseMsg) return this;
    switch (msg.key) {
      case 'y':
      case 'Y':
      case 'shift+Y':
        return state ? this : _copy(state: true);
      case 'n':
      case 'N':
      case 'shift+N':
        return !state ? this : _copy(state: false);
      case 'left':
      case 'right':
      case 'h':
      case 'l':
        return _copy(state: !state);
      default:
        return this;
    }
  }

  @override
  FormField withError(String? error) => _copy(error: error);

  @override
  _Body _body(bool active, FormStyles styles, int room) {
    final selectedStyle = _inline(styles.selectedOption);
    final optionStyle = _inline(styles.option);
    final yes = state
        ? selectedStyle.render('‹$affirmative›')
        : optionStyle.render(' $affirmative ');
    final no = state
        ? optionStyle.render(' $negative ')
        : selectedStyle.render('‹$negative›');
    final row = '$yes  $no';
    return room > 0 && getWidth(row) > room
        ? _Body([yes, no], focusRow: state ? 0 : 1)
        : _Body([row]);
  }
}
