import 'dart:async';
import 'dart:io';

import 'bubbles/list.dart';
import 'bubbles/spinner.dart';
import 'bubbles/style.dart';
import 'bubbles/viewport.dart';
import 'cmd.dart';
import 'color_detect.dart';
import 'markdown.dart';
import 'model.dart';
import 'msg.dart';
import 'program.dart';
import 'view.dart';

/// One-shot convenience helpers inspired by
/// [gum](https://github.com/charmbracelet/gum). [filter], [spin] and [pager]
/// run on [Program] and accept `options` for headless tests (such as
/// `withInput` and `withoutRenderer`); [format] prints markdown directly.

/// Interactive fuzzy filter over [choices]. Type to narrow and press `Enter`
/// to pick the highlighted entry; `Esc`, `Ctrl+C` and the end of the input
/// cancel. Returns the chosen string, or `null` if cancelled, if [choices] is
/// empty, or if `Enter` is pressed when no entry matches the typed text.
///
/// ```dart
/// final branch = await filter(['main', 'dev', 'docs'], title: 'Branch');
/// ```
///
/// In plain mode (see [withPlainMode]) it writes [title] (when non-empty) and
/// the numbered choices, then accepts a number, a case-insensitive exact
/// match (first if repeated), or a substring that matches one choice. End of
/// input returns `null`.
Future<String?> filter(
  List<String> choices, {
  List<ProgramOption> options = const [],
  String title = '',
}) async {
  if (choices.isEmpty) return null;
  final program = Program(options: [endsWithInput(), ...options]);
  final plain = PlainSession.open(program);
  if (plain != null) {
    return plain.run((io) async {
      final i = await io.askChoice([title], choices, matchText: true);
      return i == null ? null : choices[i];
    });
  }
  final model = _FilterModel(
    ListModel(
      items: choices.map((o) => ListItem(title: o)).toList(),
      title: title,
      filterMode: true,
    ),
  );
  return program.runForResult(model);
}

/// Render an animated spinner labelled [label] while awaiting [task], returning
/// its result (or rethrowing its error). The spinner is torn down as soon as
/// [task] settles.
///
/// Ctrl+C restores the terminal and then stops the process, as it does without
/// a spinner. When the app handles SIGINT itself, or the run ends early for
/// another reason such as `withContext`, the spinner goes and [spin] still
/// waits for [task]. On Windows, Ctrl+C always stops the process, also when the
/// app handles SIGINT, except in plain mode.
///
/// ```dart
/// final data = await spin(fetchData(), label: 'Loading…');
/// ```
///
/// Pass a preset such as [Spinner.moon] as [spinner] to change the frames and
/// speed. The default is the [Spinner.miniDot] frames, redrawn every 80 ms.
///
/// In plain mode (see [withPlainMode]) it trims any trailing `…` or `...`
/// from [label], writes that text with `…` when it starts, and writes
/// `✓ <text>` or `✗ <text>: <error>` when [task] settles.
Future<T> spin<T>(
  Future<T> task, {
  String label = 'Loading…',
  Spinner? spinner,
  List<ProgramOption> options = const [],
}) async {
  final program = Program(
    options: [
      withTickInterval(
        spinner?.interval ?? const Duration(milliseconds: 80),
      ),
      ...options,
    ],
  );
  final plain = PlainSession.open(program);
  if (plain != null) {
    final name = label.replaceFirst(RegExp(r'(…|\.\.\.)$'), '');
    plain.writeln('$name…');
    try {
      final value = await task;
      plain.writeln('✓ $name');
      return value;
    } catch (error) {
      plain.writeln('✗ $name: $error');
      rethrow;
    }
  }
  final run = program.run(_SpinModel(SpinnerModel(spinner: spinner), label));
  unawaited(task.then((_) {}, onError: (_) {}).whenComplete(program.quit));
  final last = await run;
  passSignalOn(program, ctrlC: last is _SpinModel && last.interrupted);
  return await task;
}

/// Show [content] in a scrollable pager. Scroll with the usual viewport keys;
/// press `q`, `Esc` or `Ctrl+C` to exit. Completes when the user quits or at
/// the end of the input. [width] and [height] are the viewport's size in
/// terminal cells (default 80 by 20).
///
/// ```dart
/// await pager(File('CHANGELOG.md').readAsStringSync(), height: 30);
/// ```
///
/// In plain mode (see [withPlainMode]) it writes [content] without escape
/// codes, and adds a final newline when [content] has none.
Future<void> pager(
  String content, {
  int width = 80,
  int height = 20,
  List<ProgramOption> options = const [],
}) async {
  final program = Program(options: [endsWithInput(), ...options]);
  final plain = PlainSession.open(program);
  if (plain != null) {
    plain.write(content.endsWith('\n') ? content : '$content\n');
    return;
  }
  final model = _PagerModel(
    ViewportModel(content: content, width: width, height: height),
  );
  await program.run(model);
}

/// Prints [markdown] as styled text, and completes at once: it reads no input
/// and starts no [Program].
///
/// ```dart
/// format('# Done\n\nRead the **notes** first.');
/// ```
///
/// It wraps to [width], by default the width of the terminal up to 120 cells,
/// or 80 when there is none. See [renderMarkdown] for what it supports and for
/// [styles] and [hyperlinks].
///
/// It writes to [output], by default stdout. [plain] picks text without escape
/// codes. By default stdout gets that when it is not a terminal, such as a
/// pipe or a file, when `TERM=dumb`, and when `ACCESSIBLE` or
/// `DART_TUI_ACCESSIBLE` is set to a value other than empty, `0` or `false`
/// (ignoring outer spaces and case); another [output] gets styled text.
/// Colours on stdout follow [detectColorProfile], and never go above
/// [Style.defaultProfile].
void format(
  String markdown, {
  int? width,
  MarkdownStyles styles = MarkdownStyles.defaults,
  bool? hyperlinks,
  bool? plain,
  StringSink? output,
}) {
  final toStdout = output == null || identical(output, stdout);
  final env = Platform.environment;
  bool on(String? value) =>
      !const {'', '0', 'false'}.contains((value ?? '').trim().toLowerCase());
  var resolvedWidth = width;
  if (resolvedWidth == null) {
    var columns = 0;
    try {
      if (stdout.hasTerminal) columns = stdout.terminalColumns;
    } on StdoutException {
      columns = 0;
    }
    resolvedWidth = columns > 0 ? columns.clamp(1, 120) : 80;
  }
  final profile = Style.defaultProfile;
  try {
    if (toStdout) {
      // Never more colour than the app asked for.
      final detected = detectColorProfile();
      if (detected.index < profile.index) Style.defaultProfile = detected;
    }
    (output ?? stdout).writeln(renderMarkdown(
      markdown,
      width: resolvedWidth,
      styles: styles,
      hyperlinks: hyperlinks,
      plain: plain ??
          toStdout &&
              (isPlainOutput(env, stdoutIsTerminal()) ||
                  on(env['DART_TUI_ACCESSIBLE']) ||
                  on(env['ACCESSIBLE'])),
    ));
  } finally {
    Style.defaultProfile = profile;
  }
}

// ── Models ───────────────────────────────────────────────────────────────────

final class _FilterModel extends Model implements OutcomeModel<String> {
  _FilterModel(this.list, {this.result});

  final ListModel list;
  final String? result;

  @override
  String? get outcome => result;

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is KeyMsg && msg is! KeyReleaseMsg) {
      switch (msg.key) {
        case 'enter':
        case 'ctrl+j':
          return (
            _FilterModel(list, result: list.selected?.title),
            () => QuitMsg(),
          );
        case 'esc':
        case 'ctrl+c':
          return (_FilterModel(list, result: null), () => QuitMsg());
        case 'backspace' when list.filter.isEmpty:
          // The list would leave its filter mode, and typing would do nothing.
          return (this, null);
      }
    }
    final (next, cmd) = list.update(msg);
    return (_FilterModel(next as ListModel, result: result), cmd);
  }

  @override
  View view() => list.view();
}

final class _SpinModel extends Model {
  _SpinModel(this.spinner, this.label, {this.interrupted = false});

  final SpinnerModel spinner;
  final String label;

  /// Whether the user pressed Ctrl+C.
  final bool interrupted;

  @override
  (Model, Cmd?) update(Msg msg) {
    if (interrupted) return (this, null);
    if (msg is TickMsg) {
      return (_SpinModel(spinner.update(msg).$1 as SpinnerModel, label), null);
    }
    if (msg case KeyPressMsg(key: 'ctrl+c')) {
      return (_SpinModel(spinner, label, interrupted: true), quit);
    }
    return (this, null);
  }

  @override
  View view() => newView('${spinner.view().content} $label');
}

final class _PagerModel extends Model {
  _PagerModel(this.vp);

  final ViewportModel vp;

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is KeyMsg &&
        msg is! KeyReleaseMsg &&
        (msg.key == 'q' || msg.key == 'esc' || msg.key == 'ctrl+c')) {
      return (this, () => QuitMsg());
    }
    final (next, cmd) = vp.update(msg);
    return (_PagerModel(next as ViewportModel), cmd);
  }

  @override
  View view() => vp.view();
}
