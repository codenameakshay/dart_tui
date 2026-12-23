import 'dart:async';

import 'package:characters/characters.dart';

import 'bubbles/multi_select.dart';
import 'bubbles/nested_style.dart';
import 'bubbles/style.dart';
import 'cmd.dart';
import 'model.dart';
import 'msg.dart';
import 'program.dart';
import 'typed_text.dart';
import 'view.dart';

/// Prompt helpers built on [Program] + [OutcomeModel] (optional sugar).
///
/// Each one works without a terminal too: in plain mode (see [withPlainMode])
/// it asks a plain line question and writes no escape codes. In both modes,
/// the end of the input cancels, like Esc.

/// Internal Logger zone key. `true` enables compact answered frames (and
/// cursor wrap in [promptSelect]) for interactive async prompts; a
/// `void Function(List<int>)` also receives 0-based selected indexes for
/// select and multi-select prompts.
final Object promptSummaryKey = Object();

Object? get _summaryValue => Zone.current[promptSummaryKey];

bool get _summary =>
    _summaryValue == true || _summaryValue is void Function(List<int>);

void _reportSelection(List<int> indexes) {
  final value = _summaryValue;
  if (value is void Function(List<int>)) value(indexes);
}

String _answered(String title, String answer) {
  final lineBreaks = RegExp(r'\r\n|[\r\n]');
  String oneLine(String text) => text.replaceAll(lineBreaks, ' ');
  final oneLineTitle = oneLine(title);
  final shown = faintWithoutColour(const Style(foreground256: 14))
      .render(oneLine(answer));
  return oneLineTitle.isEmpty ? shown : '$oneLineTitle $shown';
}

/// Single-choice list; returns the selected string, or `null` if cancelled.
/// Esc, Ctrl+C and the end of the input cancel. Empty [choices] returns `null`
/// without asking.
///
/// ```dart
/// final color = await promptSelect(['red', 'green'], title: 'Color?');
/// if (color == null) return; // Esc
/// ```
///
/// The cursor starts on the 0-based [initial] (default the first choice),
/// clamped to the list.
///
/// In plain mode it writes [title] (when non-empty) and the numbered choices,
/// then reads a number from 1 to N, asking again until the answer is valid.
/// With [initial], empty input picks it.
Future<String?> promptSelect(
  List<String> choices, {
  List<ProgramOption> options = const [],
  String title = 'Choose one',
  int? initial,
}) async {
  if (choices.isEmpty) return null;
  final start = initial?.clamp(0, choices.length - 1);
  final program = Program(options: [endsWithInput(), ...options]);
  final plain = PlainSession.open(program);
  if (plain != null) {
    return plain.run((io) async {
      final i = await io.askChoice([title], choices, defaultIndex: start);
      if (i == null) return null;
      _reportSelection([i]);
      return choices[i];
    });
  }
  final model = _SelectPromptModel(
    choices: choices,
    title: title,
    cursor: start ?? 0,
    summary: _summary,
  );
  final done = await program.run(model);
  final index = done is _SelectPromptModel ? done.result : null;
  if (index == null) return null;
  _reportSelection([index]);
  return choices[index];
}

/// Several choices; returns the checked ones in list order, or `null` if
/// cancelled. Empty [choices] returns an empty list without asking.
///
/// ```dart
/// final checks = await promptMultiSelect(
///   ['format', 'analyze', 'test'],
///   title: 'Run which checks?',
///   initial: {0, 1},
/// );
/// ```
///
/// In interactive mode, `Space` (or `x`) toggles the cursor's choice, `a`
/// checks all of them (or clears them when all are checked), `Enter`
/// confirms, and Esc, Ctrl+C or the end of the input returns `null`. The
/// 0-based indexes in [initial] start checked; out-of-range indexes are
/// ignored.
///
/// In plain mode it writes [title] (when non-empty) and the numbered choices,
/// then reads comma-separated numbers; empty input keeps [initial], and the
/// end of the input returns `null`.
Future<List<String>?> promptMultiSelect(
  List<String> choices, {
  List<ProgramOption> options = const [],
  String title = 'Choose any',
  Set<int> initial = const {},
}) async {
  if (choices.isEmpty) return const [];
  List<String> pick(Iterable<int> picks) =>
      [for (final i in picks.toList()..sort()) choices[i]];
  final program = Program(options: [endsWithInput(), ...options]);
  final plain = PlainSession.open(program);
  if (plain != null) {
    return plain.run((io) async {
      final picks = await io.askMany([title], choices,
          defaults: {
            for (final i in initial)
              if (i >= 0 && i < choices.length) i
          });
      if (picks != null) _reportSelection(picks.toList()..sort());
      return picks == null ? null : pick(picks);
    });
  }
  final model = _MultiPromptModel(
    MultiSelectModel(
      title: title,
      items: [
        for (final (i, c) in choices.indexed)
          MultiSelectItem(label: c, selected: initial.contains(i)),
      ],
    ),
    summary: _summary,
  );
  final picks = await program.runForResult(model);
  if (picks != null) _reportSelection(picks);
  return picks == null ? null : pick(picks);
}

/// Yes / no; returns `null` on cancel (Esc, Ctrl+C or the end of the input).
/// Enter returns [defaultValue] (false by default).
///
/// ```dart
/// if (await promptConfirm('Publish now?') ?? false) {
///   // ...
/// }
/// ```
///
/// In plain mode it asks `question (y/N)`, or `(Y/n)` when [defaultValue] is
/// true; empty input takes the default.
Future<bool?> promptConfirm(
  String question, {
  List<ProgramOption> options = const [],
  bool defaultValue = false,
}) async {
  final program = Program(options: [endsWithInput(), ...options]);
  final plain = PlainSession.open(program);
  if (plain != null) {
    return plain.run((io) => io.askConfirm(question, defaultValue));
  }
  final model = _ConfirmPromptModel(
    question: question,
    defaultValue: defaultValue,
    summary: _summary,
  );
  return program.runForResult(model);
}

/// Single-line text; returns `null` on cancel (Esc, Ctrl+C or the end of the
/// input). Empty input returns [defaultValue]
/// (default `''`). The prompt does not show that value, so name it in the
/// [label].
///
/// ```dart
/// final name = await promptInput('Name (default: app)?', defaultValue: 'app');
/// final token = await promptInput('Token?', hidden: true);
/// ```
///
/// With [hidden], the answer is shown as `•` while typing (like a password
/// text input) and is not echoed in plain mode.
///
/// In plain mode it writes [label] and reads one line.
Future<String?> promptInput(
  String label, {
  List<ProgramOption> options = const [],
  bool hidden = false,
  String defaultValue = '',
}) async {
  final program = Program(options: [endsWithInput(), ...options]);
  final plain = PlainSession.open(program);
  if (plain != null) {
    final prompt = label.isEmpty || label.endsWith(' ') ? label : '$label ';
    return plain.run(
      (io) => io.askText(prompt, initial: defaultValue, secret: hidden),
    );
  }
  final model = _InputPromptModel(
    label: label,
    hidden: hidden,
    defaultValue: defaultValue,
    summary: _summary,
  );
  return program.runForResult(model);
}

// Sync prompts.
//
// Each uses its async twin's model and view, but blocks on process stdin in
// raw mode. These are for synchronous wrappers; new code should use async
// prompts.

/// Like [promptSelect], but blocks until the user answers and returns the
/// value, not a [Future].
///
/// ```dart
/// final color = promptSelectSync(['red', 'green'], title: 'Color?');
/// ```
///
/// In interactive mode, once answered, the prompt collapses to one line with
/// the answer. Arrow keys and `k`/`j` wrap from either end of the list. Esc
/// or end of input cancels, keeps the full prompt frame, and returns `null`.
/// Ctrl+C restores the terminal, then exits the process with code 130.
///
/// In plain mode it asks the same numbered question as [promptSelect] and
/// reads lines synchronously from stdin; end of input cancels.
///
/// Sync prompts use only process stdin: a custom `withInput(stream)` (other
/// than `stdin`) in [options] throws an [ArgumentError], and
/// `withInput(null)` makes them return `null` without blocking. They work in
/// any isolate; keep chained reads in one isolate, because read-ahead and
/// EOF state stay there.
///
/// Sync prompts throw a [StateError] if a [Program] or async prompt in the
/// same isolate owns stdin, and under `TuiTester`. Do not let another isolate
/// read stdin or change terminal mode at the same time, or the prompt can
/// lose input or leave the terminal in the wrong mode.
///
/// In interactive mode they run no commands and do not redraw on resize. A
/// signal from outside (`kill`) during an interactive prompt ends the process
/// without restoring the terminal: there is no event loop to handle it.
String? promptSelectSync(
  List<String> choices, {
  List<ProgramOption> options = const [],
  String title = 'Choose one',
  int? initial,
}) {
  if (choices.isEmpty) return null;
  final start = initial?.clamp(0, choices.length - 1);
  final program = Program(options: options);
  final plain = SyncPlainSession.open(program, 'promptSelectSync');
  if (plain != null) {
    return plain.run((io) {
      final i = io.askChoice([title], choices, defaultIndex: start);
      if (i == null) return null;
      _reportSelection([i]);
      return choices[i];
    });
  }
  final done = runModelSync(
    program,
    _SelectPromptModel(
      choices: choices,
      title: title,
      cursor: start ?? 0,
      summary: true,
    ),
    name: 'promptSelectSync',
  );
  final index = done is _SelectPromptModel ? done.result : null;
  if (index == null) return null;
  _reportSelection([index]);
  return choices[index];
}

/// Like [promptMultiSelect], but blocks until the user answers and returns
/// the value, not a [Future]. Once answered, the interactive prompt collapses
/// to one line, like [promptSelectSync].
///
/// ```dart
/// final checks = promptMultiSelectSync(['format', 'test'], initial: {0});
/// ```
///
/// In interactive mode, Esc or end of input cancels, keeps the full prompt
/// frame, and returns `null`; Ctrl+C restores the terminal and exits with
/// code 130. See [promptSelectSync] for plain mode and the limits.
List<String>? promptMultiSelectSync(
  List<String> choices, {
  List<ProgramOption> options = const [],
  String title = 'Choose any',
  Set<int> initial = const {},
}) {
  if (choices.isEmpty) return const [];
  List<String> pick(Iterable<int> picks) =>
      [for (final i in picks.toList()..sort()) choices[i]];
  final program = Program(options: options);
  final plain = SyncPlainSession.open(program, 'promptMultiSelectSync');
  if (plain != null) {
    return plain.run((io) {
      final picks = io.askMany([title], choices,
          defaults: {
            for (final i in initial)
              if (i >= 0 && i < choices.length) i
          });
      if (picks != null) _reportSelection(picks.toList()..sort());
      return picks == null ? null : pick(picks);
    });
  }
  final done = runModelSync(
    program,
    _MultiPromptModel(
      MultiSelectModel(
        title: title,
        items: [
          for (final (i, c) in choices.indexed)
            MultiSelectItem(label: c, selected: initial.contains(i)),
        ],
      ),
      summary: true,
    ),
    name: 'promptMultiSelectSync',
  );
  final picks = done is _MultiPromptModel ? done.result : null;
  if (picks != null) _reportSelection(picks);
  return picks == null ? null : pick(picks);
}

/// Like [promptConfirm], but blocks until the user answers and returns the
/// value, not a [Future]. Once answered, the interactive prompt collapses to
/// one line, like [promptSelectSync].
///
/// ```dart
/// final publish = promptConfirmSync('Publish now?') ?? false;
/// ```
///
/// In interactive mode, Esc or end of input cancels, keeps the full prompt
/// frame, and returns `null`; Ctrl+C restores the terminal and exits with
/// code 130. See [promptSelectSync] for plain mode and the limits.
bool? promptConfirmSync(
  String question, {
  List<ProgramOption> options = const [],
  bool defaultValue = false,
}) {
  final program = Program(options: options);
  final plain = SyncPlainSession.open(program, 'promptConfirmSync');
  if (plain != null) {
    return plain.run((io) => io.askConfirm(question, defaultValue));
  }
  final done = runModelSync(
    program,
    _ConfirmPromptModel(
      question: question,
      defaultValue: defaultValue,
      summary: true,
    ),
    name: 'promptConfirmSync',
  );
  return done is _ConfirmPromptModel ? done.result : null;
}

/// Like [promptInput], but blocks until the user answers and returns the
/// value, not a [Future]. Once answered, the interactive prompt collapses to
/// one line, like [promptSelectSync]. With [hidden], it shows `•` for each
/// character while typing and `******` on completion; plain mode does not
/// echo the answer.
///
/// ```dart
/// final name = promptInputSync('Name (default: app)?', defaultValue: 'app');
/// ```
///
/// In interactive mode, Esc or end of input cancels, keeps the full prompt
/// frame, and returns `null`; Ctrl+C restores the terminal and exits with
/// code 130. See [promptSelectSync] for plain mode and the limits.
String? promptInputSync(
  String label, {
  List<ProgramOption> options = const [],
  bool hidden = false,
  String defaultValue = '',
}) {
  final program = Program(options: options);
  final plain = SyncPlainSession.open(program, 'promptInputSync');
  if (plain != null) {
    final prompt = label.isEmpty || label.endsWith(' ') ? label : '$label ';
    return plain.run(
      (io) => io.askText(prompt, initial: defaultValue, secret: hidden),
    );
  }
  final done = runModelSync(
    program,
    _InputPromptModel(
      label: label,
      hidden: hidden,
      defaultValue: defaultValue,
      summary: true,
    ),
    name: 'promptInputSync',
  );
  return done is _InputPromptModel ? done.result : null;
}

final class _SelectPromptModel extends Model implements OutcomeModel<String> {
  _SelectPromptModel({
    required this.choices,
    required this.title,
    this.cursor = 0,
    this.result,
    this.summary = false,
  });

  final List<String> choices;
  final String title;
  final int cursor;
  final int? result;

  /// The compact `Logger` style: the answered prompt collapses to one line,
  /// and the cursor wraps at the ends of the list.
  final bool summary;

  /// The picked index; [outcome] is its label.
  @override
  String? get outcome => result == null ? null : choices[result!];

  int get _c => cursor.clamp(0, choices.length - 1);

  _SelectPromptModel _copy({required int cursor, int? result}) =>
      _SelectPromptModel(
        choices: choices,
        title: title,
        cursor: cursor,
        result: result,
        summary: summary,
      );

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is WindowSizeMsg || msg is TickMsg) return (this, null);
    if (msg is! KeyMsg || msg is KeyReleaseMsg) return (this, null);
    final last = choices.length - 1;
    switch (msg.key) {
      case 'up':
      case 'k':
        final up = _c > 0 ? _c - 1 : (summary ? last : 0);
        return (_copy(cursor: up, result: result), null);
      case 'down':
      case 'j':
        final down = _c < last ? _c + 1 : (summary ? 0 : last);
        return (_copy(cursor: down, result: result), null);
      case 'enter':
      // LF (0x0a) maps to ctrl+j; CR (0x0d) maps to enter — terminals differ.
      case 'ctrl+j':
        return (_copy(cursor: cursor, result: _c), null);
      case 'esc':
      case 'ctrl+c':
        return (_copy(cursor: cursor), () => QuitMsg());
      default:
        return (this, null);
    }
  }

  @override
  View view() {
    if (summary && result != null) {
      return newView(_answered(title, choices[result!]));
    }
    final b = StringBuffer(title)
      ..writeln()
      ..writeln();
    final cur = _c;
    for (var i = 0; i < choices.length; i++) {
      final mark = i == cur ? '>' : ' ';
      b.writeln('$mark ${choices[i]}');
    }
    b.writeln();
    b.write('↑/↓ navigate, Enter confirm, Esc cancel');
    return newView(b.toString());
  }
}

final class _MultiPromptModel extends Model implements OutcomeModel<List<int>> {
  _MultiPromptModel(this.list, {this.result, this.summary = false});

  final MultiSelectModel list;
  final List<int>? result;
  final bool summary;

  @override
  List<int>? get outcome => result;

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is KeyMsg && msg is! KeyReleaseMsg) {
      switch (msg.key) {
        case 'enter':
        case 'ctrl+j':
          final picks = [
            for (final (i, item) in list.items.indexed)
              if (item.selected) i,
          ];
          return (
            _MultiPromptModel(list, result: picks, summary: summary),
            null
          );
        case 'esc':
        case 'ctrl+c':
          return (this, () => QuitMsg());
      }
    }
    final (next, cmd) = list.update(msg);
    return (_MultiPromptModel(next as MultiSelectModel, summary: summary), cmd);
  }

  @override
  View view() {
    final picks = result;
    if (summary && picks != null) {
      final labels = [for (final i in picks) list.items[i].label];
      return newView(_answered(list.title, '$labels'));
    }
    return newView('${list.view().content}\n\n'
        '↑/↓ navigate, Space toggle, Enter confirm, Esc cancel');
  }
}

final class _ConfirmPromptModel extends Model implements OutcomeModel<bool> {
  _ConfirmPromptModel({
    required this.question,
    this.defaultValue = false,
    this.result,
    this.summary = false,
  });

  final String question;
  final bool defaultValue;
  final bool? result;
  final bool summary;

  @override
  bool? get outcome => result;

  _ConfirmPromptModel _with(bool? result) => _ConfirmPromptModel(
        question: question,
        defaultValue: defaultValue,
        result: result,
        summary: summary,
      );

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is WindowSizeMsg || msg is TickMsg) return (this, null);
    if (msg is! KeyMsg || msg is KeyReleaseMsg) return (this, null);
    switch (msg.key) {
      case 'y':
      case 'Y':
      case 'shift+Y':
        return (_with(true), null);
      case 'n':
      case 'N':
      case 'shift+N':
        return (_with(false), null);
      case 'enter':
      case 'ctrl+j':
        return (_with(defaultValue), null);
      case 'esc':
      case 'ctrl+c':
        return (_with(null), () => QuitMsg());
      default:
        return (this, null);
    }
  }

  @override
  View view() {
    if (summary && result != null) {
      return newView(_answered(question, result! ? 'Yes' : 'No'));
    }
    return newView(defaultValue
        ? '$question [Y/n]\nY or Enter = yes, N = no, Esc = cancel'
        : '$question [y/N]\nY = yes, N or Enter = no, Esc = cancel');
  }
}

final class _InputPromptModel extends Model implements OutcomeModel<String> {
  _InputPromptModel({
    required this.label,
    this.value = '',
    this.result,
    this.hidden = false,
    this.defaultValue = '',
    this.summary = false,
  });

  final String label;
  final String value;
  final String? result;
  final bool hidden;
  final String defaultValue;
  final bool summary;

  @override
  String? get outcome => result;

  _InputPromptModel _with(String value, {String? result}) => _InputPromptModel(
        label: label,
        value: value,
        result: result,
        hidden: hidden,
        defaultValue: defaultValue,
        summary: summary,
      );

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is WindowSizeMsg || msg is TickMsg) return (this, null);
    if (msg is PasteMsg) {
      final text = msg.content
          .replaceAll(RegExp(r'\r\n|[\r\n\t]'), ' ')
          .replaceAll(RegExp(r'[\x00-\x1f\x7f-\x9f]'), '');
      return text.isEmpty ? (this, null) : (_with(value + text), null);
    }
    if (msg is! KeyMsg || msg is KeyReleaseMsg) return (this, null);
    switch (msg.key) {
      case 'enter':
      case 'ctrl+j':
        return (
          _with(value, result: value.isEmpty ? defaultValue : value),
          null
        );
      case 'esc':
      case 'ctrl+c':
        return (_with(value), () => QuitMsg());
      case 'backspace':
        if (value.isEmpty) return (this, null);
        return (_with(value.characters.skipLast(1).toString()), null);
      default:
        // Insert the rune text: msg.key is 'space' for the space key.
        final text = typedText(msg.keyEvent);
        return (text == null ? this : _with(value + text), null);
    }
  }

  @override
  View view() {
    if (summary && result != null) {
      return newView(_answered(label, hidden ? '******' : result!));
    }
    final shown = hidden ? '•' * value.characters.length : value;
    return newView('$label $shown█');
  }
}
