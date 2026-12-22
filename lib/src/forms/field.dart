import 'dart:io' show File;

import 'package:characters/characters.dart';
import 'package:path/path.dart' as p;

import '../bubbles/file_picker.dart';
import '../bubbles/text_area.dart';
import '../bubbles/text_input.dart';
import '../cmd.dart';
import '../msg.dart';
import '../program.dart';
import 'form_styles.dart';
import 'values.dart';

/// A single field in a [Form]. Immutable — editing returns a new field.
sealed class FormField {
  const FormField();

  /// The result key, or `null` for a [Field.note].
  String? get key;

  /// Whether the field takes keyboard focus (false for notes).
  bool get acceptsInput;

  /// The current typed value (null for notes).
  Object? get value;

  /// The last validation error, or null.
  String? get error;

  /// Whether Enter inserts a newline (true only for multiline text fields).
  bool get isMultiline => false;

  /// Optional command to run when the form starts (e.g. a file field loads a
  /// directory listing).
  Cmd? init() => null;

  bool isHidden(FormValues values);
  String titleText(FormValues values);
  String? descriptionText(FormValues values);

  /// Validate the current value; returns an error message or null.
  String? validate();

  /// Deliver a key to the field's editor, returning the updated field.
  FormField updateEditor(Msg msg);

  /// Refresh dynamic options and clamp selection against [values].
  FormField recompute(FormValues values);

  /// Return a copy carrying [error].
  FormField withError(String? error);

  String render(bool active, FormStyles styles, FormValues values);
}

/// Factory for [FormField]s.
abstract final class Field {
  static FormField input({
    required String key,
    String? title,
    String Function(FormValues)? titleFor,
    String? description,
    String initial = '',
    String placeholder = '',
    String? Function(String value)? validate,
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
        hiddenFn: hidden,
      );

  static FormField password({
    required String key,
    String? title,
    String Function(FormValues)? titleFor,
    String? description,
    String initial = '',
    String? Function(String value)? validate,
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
        hiddenFn: hidden,
      );

  static FormField text({
    required String key,
    String? title,
    String Function(FormValues)? titleFor,
    String? description,
    String initial = '',
    int maxHeight = 6,
    String? Function(String value)? validate,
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
      hiddenFn: hidden,
    );
  }

  static FormField file({
    required String key,
    String? title,
    String Function(FormValues)? titleFor,
    String? description,
    String? initialDir,
    Set<String> extensions = const {},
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
        hiddenFn: hidden,
      );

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

  static FormField select({
    required String key,
    String? title,
    String Function(FormValues)? titleFor,
    String? description,
    required List<String> options,
    String? initial,
    String? Function(String value)? validate,
    bool Function(FormValues)? hidden,
  }) {
    final i = options.indexOf(initial ?? '');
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
      hiddenFn: hidden,
    );
  }

  static FormField selectOf<T>({
    required String key,
    String? title,
    String Function(FormValues)? titleFor,
    String? description,
    List<Option<T>>? options,
    List<Option<T>> Function(FormValues)? optionsFor,
    T? initial,
    String? Function(T value)? validate,
    bool Function(FormValues)? hidden,
  }) {
    if ((options == null) == (optionsFor == null)) {
      throw ArgumentError('provide exactly one of options / optionsFor');
    }
    final initialOpts = options ?? const [];
    var idx = 0;
    for (var i = 0; i < initialOpts.length; i++) {
      if (initialOpts[i].value == initial) idx = i;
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
      hiddenFn: hidden,
    );
  }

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

  static FormField confirm({
    required String key,
    String? title,
    String Function(FormValues)? titleFor,
    String? description,
    bool initial = false,
    String affirmative = 'Yes',
    String negative = 'No',
    bool Function(FormValues)? hidden,
  }) =>
      _ConfirmField(
        key: key,
        state: initial,
        affirmative: affirmative,
        negative: negative,
        titleSpec: _Title(title, titleFor),
        description: description,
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
  final title = field.titleText(values);
  final description = field.descriptionText(values);
  final heading = [title, if (description != null) description];
  void describe() {
    if (description != null && description.isNotEmpty) io.writeln(description);
  }

  String inline(String shown, [String placeholder = '']) {
    final hint = shown.isNotEmpty
        ? ' [$shown]'
        : placeholder.isNotEmpty
            ? ' ($placeholder)'
            : '';
    return '${title.isEmpty ? '>' : title}$hint: ';
  }

  FormField? checked(FormField next) {
    final error = next.validate();
    if (error == null) return next;
    io.writeln('✗ $error');
    return null;
  }

  switch (field) {
    case _NoteField():
      for (final line in heading) {
        if (line.isNotEmpty) io.writeln(line);
      }
      return field;
    case _InputField(:final input):
      describe();
      final secret = input.echoMode == EchoMode.password;
      while (true) {
        final answer = await io.askText(
          inline(secret ? '' : input.value, input.placeholder),
          initial: input.value,
          secret: secret,
        );
        if (answer == null) return null;
        final next = checked(field._copy(
          input: input.copyWith(
              value: answer, cursorPos: answer.characters.length),
        ));
        if (next != null) return next;
      }
    case _TextField(:final area):
      describe();
      while (true) {
        final answer = await io.askText(
          inline(area.value.contains('\n') ? '' : area.value),
          initial: area.value,
        );
        if (answer == null) return null;
        final lines = answer.split('\n');
        final next = checked(field._copy(
          area: area.copyWith(
            value: answer,
            cursorRow: lines.length - 1,
            cursorCol: lines.last.characters.length,
          ),
        ));
        if (next != null) return next;
      }
    case _FileField(:final picker):
      describe();
      final allowed = picker.allowedExtensions;
      while (true) {
        final answer = await io.askText(
          inline(picker.selected ?? '', 'file path'),
          initial: picker.selected ?? '',
        );
        if (answer == null) return null;
        if (answer.isEmpty) return field;
        if (!File(answer).existsSync()) {
          io.writeln('✗ No file at $answer.');
        } else if (allowed.isNotEmpty &&
            !allowed.contains(p.extension(answer).toLowerCase())) {
          io.writeln('✗ Choose a ${allowed.join(', ')} file.');
        } else {
          return field._copy(picker: picker.copyWith(selected: answer));
        }
      }
    case _SelectField():
      if (field.options.isEmpty) return field;
      while (true) {
        final i = await io.askChoice(
          heading,
          [for (final o in field.options) o.label],
          defaultIndex: field.index,
        );
        if (i == null) return null;
        final next = checked(field._pick(i));
        if (next != null) return next;
      }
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
      describe();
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
}

// ── input / password ──────────────────────────────────────────────────────
final class _InputField extends FormField with _FieldCommon {
  const _InputField({
    required this.key,
    required this.input,
    required this.titleSpec,
    required this.description,
    required this.validator,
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
        hiddenFn: hiddenFn,
        error: error,
      );

  @override
  FormField updateEditor(Msg msg) =>
      _copy(input: input.update(msg).$1 as TextInputModel);
  @override
  FormField withError(String? error) => _copy(error: error);

  @override
  String render(bool active, FormStyles styles, FormValues values) {
    final titleStyle = active ? styles.activeTitle : styles.title;
    final marker = active ? '${styles.cursor.render('›')} ' : '  ';
    final b = StringBuffer('$marker${titleStyle.render(titleText(values))}\n');
    // TextInputModel only shows its placeholder when unfocused, but the form
    // keeps it focused; render it unfocused while empty so the placeholder shows.
    final shown = input.copyWith(
      focused: input.value.isEmpty ? false : null,
      styles: styles.input,
    );
    b.write('    ${shown.view().content}');
    final d = descriptionText(values);
    if (d != null) b.write('\n    ${styles.description.render(d)}');
    if (error != null) b.write('\n    ${styles.error.render('✗ $error')}');
    return b.toString();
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
        hiddenFn: hiddenFn,
        error: error,
      );

  @override
  FormField updateEditor(Msg msg) =>
      _copy(area: area.update(msg).$1 as TextAreaModel);
  @override
  FormField withError(String? error) => _copy(error: error);

  @override
  String render(bool active, FormStyles styles, FormValues values) {
    final titleStyle = active ? styles.activeTitle : styles.title;
    final marker = active ? '${styles.cursor.render('›')} ' : '  ';
    final body = area
        .copyWith(styles: styles.textArea)
        .view()
        .content
        .split('\n')
        .map((l) => '    $l')
        .join('\n');
    final b =
        StringBuffer('$marker${titleStyle.render(titleText(values))}\n$body');
    if (error != null) b.write('\n    ${styles.error.render('✗ $error')}');
    return b.toString();
  }
}

// ── file ──────────────────────────────────────────────────────────────────
final class _FileField extends FormField with _FieldCommon {
  const _FileField({
    required this.key,
    required this.picker,
    required this.titleSpec,
    required this.description,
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
  @override
  final bool Function(FormValues)? hiddenFn;
  @override
  final String? error;

  @override
  bool get acceptsInput => true;
  @override
  Object? get value => picker.selected;
  @override
  String? validate() => null;
  @override
  Cmd? init() => picker.init();

  _FileField _copy({FilePickerModel? picker, String? error}) => _FileField(
        key: key,
        picker: picker ?? this.picker,
        titleSpec: titleSpec,
        description: description,
        hiddenFn: hiddenFn,
        error: error,
      );

  @override
  FormField updateEditor(Msg msg) =>
      _copy(picker: picker.update(msg).$1 as FilePickerModel);
  @override
  FormField withError(String? error) => _copy(error: error);

  @override
  String render(bool active, FormStyles styles, FormValues values) {
    final titleStyle = active ? styles.activeTitle : styles.title;
    final marker = active ? '${styles.cursor.render('›')} ' : '  ';
    final b = StringBuffer('$marker${titleStyle.render(titleText(values))}\n');
    b.write(picker.view().content.split('\n').map((l) => '    $l').join('\n'));
    return b.toString();
  }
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
  String render(bool active, FormStyles styles, FormValues values) {
    final b = StringBuffer('  ${styles.activeTitle.render(titleText(values))}');
    final d = descriptionText(values);
    if (d != null) b.write('\n    ${styles.description.render(d)}');
    return b.toString();
  }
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
        hiddenFn: hiddenFn,
        error: error,
      );

  @override
  FormField updateEditor(Msg msg) {
    if (msg is! KeyMsg || options.isEmpty) return this;
    switch (msg.key) {
      case 'up':
      case 'left':
      case 'k':
        final nextIndex = index > 0 ? index - 1 : options.length - 1;
        return _copy(index: nextIndex, selectedValue: options[nextIndex].value);
      case 'down':
      case 'right':
      case 'j':
        final nextIndex = index < options.length - 1 ? index + 1 : 0;
        return _copy(index: nextIndex, selectedValue: options[nextIndex].value);
      default:
        return this;
    }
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
    );
  }

  @override
  FormField withError(String? error) =>
      _copy(error: error, selectedValue: selectedValue);

  @override
  String render(bool active, FormStyles styles, FormValues values) {
    final titleStyle = active ? styles.activeTitle : styles.title;
    final marker = active ? '${styles.cursor.render('›')} ' : '  ';
    final b = StringBuffer('$marker${titleStyle.render(titleText(values))}\n');
    for (var i = 0; i < options.length; i++) {
      final chosen = i == index;
      final label = options[i].label;
      b.write(
          '    ${chosen ? styles.selectedOption.render('(•) $label') : styles.option.render('( ) $label')}');
      if (i < options.length - 1) b.write('\n');
    }
    if (error != null) b.write('\n    ${styles.error.render('✗ $error')}');
    return b.toString();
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
    if (msg is! KeyMsg || options.isEmpty) return this;
    switch (msg.key) {
      case 'up':
      case 'k':
        return _copy(cursor: cursor > 0 ? cursor - 1 : options.length - 1);
      case 'down':
      case 'j':
        return _copy(cursor: cursor < options.length - 1 ? cursor + 1 : 0);
      case 'space':
      case 'x':
        final next = {...selected};
        final value = options[cursor].value;
        if (next.contains(value)) {
          next.remove(value);
        } else if (limit == null || next.length < limit!) {
          next.add(value);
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
        cursor: next.isEmpty ? 0 : cursor.clamp(0, next.length - 1));
  }

  @override
  FormField withError(String? error) => _copy(error: error);

  @override
  String render(bool active, FormStyles styles, FormValues values) {
    final titleStyle = active ? styles.activeTitle : styles.title;
    final marker = active ? '${styles.cursor.render('›')} ' : '  ';
    final b = StringBuffer('$marker${titleStyle.render(titleText(values))}\n');
    for (var i = 0; i < options.length; i++) {
      final box = selected.contains(options[i].value)
          ? styles.checkedBox.render('[x]')
          : styles.uncheckedBox.render('[ ]');
      final pointer = (active && i == cursor) ? '› ' : '  ';
      b.write('    $pointer$box ${styles.option.render(options[i].label)}');
      if (i < options.length - 1) b.write('\n');
    }
    return b.toString();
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
  @override
  final bool Function(FormValues)? hiddenFn;
  @override
  final String? error;

  @override
  bool get acceptsInput => true;
  @override
  Object? get value => state;
  @override
  String? validate() => null;

  _ConfirmField _copy({bool? state, String? error}) => _ConfirmField(
        key: key,
        state: state ?? this.state,
        affirmative: affirmative,
        negative: negative,
        titleSpec: titleSpec,
        description: description,
        hiddenFn: hiddenFn,
        error: error,
      );

  @override
  FormField updateEditor(Msg msg) {
    if (msg is! KeyMsg) return this;
    switch (msg.key) {
      case 'y':
      case 'Y':
        return _copy(state: true);
      case 'n':
      case 'N':
        return _copy(state: false);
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
  String render(bool active, FormStyles styles, FormValues values) {
    final titleStyle = active ? styles.activeTitle : styles.title;
    final marker = active ? '${styles.cursor.render('›')} ' : '  ';
    final yes = state
        ? styles.selectedOption.render('‹$affirmative›')
        : styles.option.render(' $affirmative ');
    final no = state
        ? styles.option.render(' $negative ')
        : styles.selectedOption.render('‹$negative›');
    return '$marker${titleStyle.render(titleText(values))}\n    $yes  $no';
  }
}
