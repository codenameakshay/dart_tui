import 'dart:async';

import 'msg.dart';
import 'printf_format.dart';

/// Work that `update` hands to the program: a function that runs later and can
/// send one message back.
///
/// Return it as the second value of `update`, or from `Model.init`. The program
/// calls it without waiting, so the view stays alive while it runs, and gives
/// the [Msg] it returns to `update`. Return null to send nothing.
///
/// ```dart
/// Cmd load(String path) => () async {
///       return LoadedMsg(await File(path).readAsString());
///     };
/// ```
///
/// A command that throws ends the program: the error goes to stderr and the
/// program stops as with [interrupt]. Catch what can fail, and return a message
/// about it. Timers that a command starts are cancelled when the program ends.
typedef Cmd = FutureOr<Msg?> Function();

/// Runs [cmds] at the same time. Their messages arrive in the order in which
/// they finish.
///
/// Null entries are left out. Returns null when nothing is left, and the
/// command itself when it is the only one.
Cmd? batch(List<Cmd?> cmds) => _compactCmds(cmds, (v) => BatchMsg(v));

/// Runs [cmds] one after the other: each starts when the one before it has
/// finished.
///
/// Null entries are left out, as in [batch]. The rest is skipped when a command
/// throws, or returns the message of [quit] or [interrupt]. A [batch] or
/// [sequence] inside it counts as finished at once: its own commands are not
/// waited for.
Cmd? sequence(List<Cmd?> cmds) => _compactCmds(cmds, (v) => SequenceMsg(v));

Cmd? _compactCmds(List<Cmd?> cmds, Msg Function(List<Cmd>) wrap) {
  final valid = cmds.whereType<Cmd>().toList();
  if (valid.isEmpty) return null;
  if (valid.length == 1) return valid.single;
  return () => wrap(valid);
}

/// Waits for [d], then sends what [fn] makes from the current time.
///
/// It sends one message. For a clock that goes on, return a new [tick] each
/// time the message arrives in `update`.
///
/// Throws an [ArgumentError] when [d] is negative.
Cmd tick(Duration d, Msg Function(DateTime t) fn) {
  _requireNonNegative(d, 'd');
  return () async {
    await Future<void>.delayed(d);
    return fn(DateTime.now());
  };
}

/// Like [tick], but waits for the next multiple of [d] on the clock: with one
/// minute, for the next full minute.
///
/// It sends one message, not one for every [d]: return it again when the
/// message arrives in `update`. Several clocks with the same [d] tick together.
/// Multiples count from 1970 in UTC, so a day ends at midnight UTC.
///
/// Throws an [ArgumentError] when [d] is not more than zero.
Cmd every(Duration d, Msg Function(DateTime t) fn) {
  if (d <= Duration.zero) {
    throw ArgumentError('Must be greater than zero, was $d', 'd');
  }
  return () async {
    final now = DateTime.now();
    final micros = d.inMicroseconds;
    final nowMicros = now.microsecondsSinceEpoch;
    final nextMicros = ((nowMicros ~/ micros) + 1) * micros;
    final wait = Duration(microseconds: nextMicros - nowMicros);
    await Future<void>.delayed(wait);
    return fn(DateTime.now());
  };
}

/// Ends the program normally. `Program.run` returns the model.
///
/// It is a command itself, so return it without calling it:
///
/// ```dart
/// case KeyPressMsg(key: 'q'):
///   return (this, quit);
/// ```
Msg quit() => QuitMsg();

/// Ends the program as [quit] does, with an [InterruptMsg]. Only a `withFilter`
/// filter can tell the two apart.
Msg interrupt() => InterruptMsg();

/// Gives the terminal back and stops the process until the shell continues it
/// (`fg`), as Ctrl+Z does.
///
/// The view comes back then, and `update` gets a [ResumeMsg]. On Windows the
/// process does not stop. In raw mode Ctrl+Z is the key `ctrl+z`, so return
/// this command for it.
Msg suspend() => SuspendMsg();

/// Clears the screen and draws the view again, for example after another
/// process has written on it.
///
/// Outside the alternate screen it erases only the view.
Msg clearScreen() => ClearScreenMsg();

/// Sends the size of the terminal again, as a [WindowSizeMsg]. Rarely needed:
/// the program sends it at the start and after each resize.
Msg requestWindowSize() => RequestWindowSizeMsg();

/// Asks the terminal for its type and version numbers. The answer is a
/// [TerminalVersionMsg].
Msg requestTerminalVersion() => RequestTerminalVersionMsg();

/// Asks the terminal for its text colour. The answer is a [ForegroundColorMsg];
/// some terminals never answer.
Msg requestForegroundColor() => RequestForegroundColorMsg();

/// Asks the terminal for its background colour. The answer is a
/// [BackgroundColorMsg]; some terminals never answer.
///
/// The program asks once at the start, so this is only for a terminal whose
/// theme changes while the program runs.
Msg requestBackgroundColor() => RequestBackgroundColorMsg();

/// Asks the terminal for the colour of its cursor. The answer is a
/// [CursorColorMsg]; some terminals never answer.
Msg requestCursorColor() => RequestCursorColorMsg();

/// Asks the terminal where its cursor is. The answer is a [CursorPositionMsg].
Msg requestCursorPosition() => RequestCursorPositionMsg();

/// Asks the terminal for the terminfo capability [name], such as `TN` (its
/// name) or `RGB` (XTGETTCAP). The answer is a [CapabilityMsg]; many terminals
/// never answer.
Cmd requestCapability(String name) => () => RequestCapabilityMsg(name);

/// Puts [s] on the system clipboard (OSC 52).
///
/// The terminal does it, so it also works over SSH. Nothing tells the program
/// when a terminal does not allow it.
Cmd setClipboard(String s) => () => SetClipboardMsg(s);

/// Asks for the text of the system clipboard. The answer is a [ClipboardMsg];
/// many terminals refuse and never answer.
Msg readClipboard() => ReadClipboardMsg();

/// Puts [s] in the primary selection, which a middle click pastes on X11 and
/// Wayland. See [setClipboard].
Cmd setPrimaryClipboard(String s) => () => SetPrimaryClipboardMsg(s);

/// Asks for the text of the primary selection. The answer is a [ClipboardMsg];
/// many terminals refuse and never answer.
Msg readPrimaryClipboard() => ReadPrimaryClipboardMsg();

/// Writes [value] to the terminal as it is, between two frames. Plain output
/// drops it. Never pass text from outside: it can hold any escape sequence.
Cmd raw(Object value) => () => RawMsg(value);

/// Runs [executable] with [arguments] and gives it the terminal until it ends,
/// for example to open an editor.
///
/// The program leaves its screen, waits, and then draws the view again.
/// Messages wait too: `update` gets nothing while the process runs.
///
/// [environment] is added to the environment of this process. [onExit] gets the
/// exit code, and `update` gets the message it returns, if any.
///
/// With [inheritStdio] false the process does not get the terminal, and its
/// output is thrown away. To read the output, call `Process.run` in a [Cmd] of
/// your own instead.
///
/// When the process cannot be started, [onExit] gets the code that a shell
/// gives: 127, for example because [executable] does not exist, or 126 when
/// running it is not allowed. `Program.run` throws whatever [onExit] throws.
Cmd execProcess(
  String executable,
  List<String> arguments, {
  Map<String, String>? environment,
  bool inheritStdio = true,
  Msg? Function(int exitCode)? onExit,
}) =>
    () => ExecMsg(
          cmd: executable,
          args: arguments,
          env: environment,
          inheritStdio: inheritStdio,
          onExit: onExit,
        );

/// Waits for [d], then sends one [TickMsg] with [id], for a timer, stopwatch or
/// spinner that has the same id.
///
/// Throws an [ArgumentError] when [d] is negative.
Cmd tickWithId(Duration d, Object id) {
  _requireNonNegative(d, 'd');
  return () async {
    await Future<void>.delayed(d);
    return TickMsg(DateTime.now(), id: id);
  };
}

/// Prints [value] on a line above the view, where it stays in the shell
/// history. Without a value it prints an empty line.
///
/// Use it instead of `print`, which writes into the view. In the alternate
/// screen there is nothing above the view, and the next frame covers the line.
Cmd println([Object? value]) => () => PrintLineMsg('${value ?? ''}');

/// Like [println], with each `%s` in [template] replaced by the next of [args].
///
/// `%s` is the only placeholder. Without enough [args], the rest stay as they
/// are.
Cmd printf(String template, [List<Object?> args = const []]) =>
    () => PrintLineMsg(formatPrintf(template, args));

// ── Terminal mode commands ─────────────────────────────────────────────────────

/// Switches to the alternate screen: an empty screen of its own that leaves the
/// shell history alone.
///
/// The next frame switches back unless its view also has [View.altScreen], or
/// the program has `withAltScreen`. So set [View.altScreen] to change the
/// screen for longer.
Msg enterAltScreen() => EnterAltScreenMsg();

/// Goes back from the alternate screen to the normal one.
///
/// The next frame switches again when its view has [View.altScreen], or the
/// program has `withAltScreen`.
Msg exitAltScreen() => ExitAltScreenMsg();

/// Hides the terminal's cursor until the next frame, which decides again: see
/// [View.cursor] and `withHideCursor`.
Msg hideCursor() => HideCursorMsg();

/// Shows the terminal's cursor until the next frame, which decides again: see
/// [View.cursor] and `withHideCursor`.
Msg showCursor() => ShowCursorMsg();

/// Sets the title of the terminal window or tab. Control characters in [title]
/// are removed.
///
/// The old title does not come back when the program ends. A view can also set
/// it with [View.windowTitle].
Cmd setWindowTitle(String title) => () => SetWindowTitleMsg(title);

/// Does the same as [clearScreen].
Msg clearScrollArea() => ClearScrollAreaMsg();

/// Moves what is on the screen up by [n] lines. A frame that follows is drawn
/// completely.
///
/// It works only in the alternate screen: an inline program ignores it, so the
/// shell history above the view stays put. It does nothing when [n] is not
/// positive. To scroll text in a view, use a `ViewportModel`.
Cmd scrollUp([int n = 1]) => () => ScrollMsg(n, up: true);

/// Moves what is on the screen down by [n] lines. See [scrollUp].
Cmd scrollDown([int n = 1]) => () => ScrollMsg(n, up: false);

/// Sent by [requestWindowSize]. The program handles it; `update` never gets it.
final class RequestWindowSizeMsg extends Msg {}

/// Sent by [requestTerminalVersion]. The program handles it; `update` never
/// gets it.
final class RequestTerminalVersionMsg extends Msg {}

/// Sent by [requestForegroundColor]. The program handles it; `update` never
/// gets it.
final class RequestForegroundColorMsg extends Msg {}

/// Sent by [requestBackgroundColor]. The program handles it; `update` never
/// gets it.
final class RequestBackgroundColorMsg extends Msg {}

/// Sent by [requestCursorColor]. The program handles it; `update` never gets
/// it.
final class RequestCursorColorMsg extends Msg {}

/// Sent by [requestCursorPosition]. The program handles it; `update` never gets
/// it.
final class RequestCursorPositionMsg extends Msg {}

/// Sent by [requestCapability]. The program handles it; `update` never gets it.
final class RequestCapabilityMsg extends Msg {
  /// Makes a request for [name].
  RequestCapabilityMsg(this.name);

  /// The terminfo name of the capability.
  final String name;
}

/// Sent by [setClipboard]. The program handles it; `update` never gets it.
final class SetClipboardMsg extends Msg {
  /// Makes a request to copy [value].
  SetClipboardMsg(this.value);

  /// The text for the clipboard.
  final String value;
}

/// Sent by [readClipboard]. The program handles it; `update` never gets it.
final class ReadClipboardMsg extends Msg {}

/// Sent by [setPrimaryClipboard]. The program handles it; `update` never gets
/// it.
final class SetPrimaryClipboardMsg extends Msg {
  /// Makes a request to copy [value].
  SetPrimaryClipboardMsg(this.value);

  /// The text for the primary selection.
  final String value;
}

/// Sent by [readPrimaryClipboard]. The program handles it; `update` never gets
/// it.
final class ReadPrimaryClipboardMsg extends Msg {}

/// Sent by [enterAltScreen]. The program handles it; `update` never gets it.
final class EnterAltScreenMsg extends Msg {}

/// Sent by [exitAltScreen]. The program handles it; `update` never gets it.
final class ExitAltScreenMsg extends Msg {}

/// Sent by [hideCursor]. The program handles it; `update` never gets it.
final class HideCursorMsg extends Msg {}

/// Sent by [showCursor]. The program handles it; `update` never gets it.
final class ShowCursorMsg extends Msg {}

/// Sent by [setWindowTitle]. The program handles it; `update` never gets it.
final class SetWindowTitleMsg extends Msg {
  /// Makes a request for [title].
  SetWindowTitleMsg(this.title);

  /// The new title.
  final String title;
}

/// Sent by [clearScrollArea]. The program handles it; `update` never gets it.
final class ClearScrollAreaMsg extends Msg {}

/// Sent by [scrollUp] and [scrollDown]. The program handles it; `update` never
/// gets it.
final class ScrollMsg extends Msg {
  /// Makes a request to scroll by [lines].
  ScrollMsg(this.lines, {required this.up});

  /// How many lines to scroll. Nothing happens when it is not positive.
  final int lines;

  /// Whether the text moves up; otherwise it moves down.
  final bool up;
}

void _requireNonNegative(Duration duration, String name) {
  if (duration.isNegative) {
    throw ArgumentError('Must not be negative, was $duration', name);
  }
}
