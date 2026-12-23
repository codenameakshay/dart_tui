import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:developer';
import 'dart:io';
import 'dart:isolate';

import 'ansi_state.dart' show stripAnsiSequences;
import 'bubbles/style.dart';
import 'cmd.dart';
import 'color_detect.dart';
import 'dev/describe.dart';
import 'image.dart' show KittyImageMsg, kittyDelete;
import 'input_splitter.dart';
import 'log.dart' show openLogFile;
import 'model.dart';
import 'msg.dart';
import 'posix_terminal.dart';
import 'printf_format.dart';
import 'renderer.dart';
import 'terminal_control.dart';
import 'view.dart';
import 'windows_terminal.dart';

part 'dev_extensions.dart';
part 'plain.dart';
part 'sync_prompt.dart';

/// A setting of a [Program], made by one of the `with...` functions. When two
/// set the same thing, the later one in the list wins.
typedef ProgramOption = void Function(Program program);

final _SharedStdin _sharedStdin = _SharedStdin();
final Object _commandZoneOwnerKey = Object();

/// The longest a run waits for the stdin helper to stop. It answers in well
/// under a millisecond; the limit is for a helper that has died.
const Duration _settleTimeout = Duration(seconds: 2);

/// Tests delay the stdin helper's control messages with
/// `-Ddart_tui.test.stdin_delay_ms=400`, as a loaded machine does.
const int _testStdinDelayMs =
    int.fromEnvironment('dart_tui.test.stdin_delay_ms');

/// Whether stdin is a terminal; false once fd 0 is closed: `dart:io` opens
/// `stdin` on first use, and the reader closes fd 0 at the end of input.
///
/// [Stdin.hasTerminal] is true for every character device, so also for
/// `/dev/null` and `NUL`, which end at once. The real stdin is asked itself.
bool _stdinHasTerminal() {
  try {
    if (!stdin.hasTerminal) return false;
    if (Platform.isWindows) return windowsStdinIsConsole() ?? true;
    return posixStdinIsTerminal() ?? true;
  } on FileSystemException {
    return false;
  } on StdinException {
    return false;
  }
}

/// Process stdin shared by every [Program] in the main isolate that does not
/// pass [withInput].
///
/// A helper isolate owns the stdin subscription and forwards bytes here. The
/// receiving port keeps this isolate alive only while a program is reading, so
/// `main` can return after the last program instead of hanging on stdin
/// (issue #15). Between programs the reader is paused, so input stays in the
/// terminal for the next program or for a child process. On macOS a paused
/// reader can close fd 0 once an inherited child has used the terminal, so
/// before such a child starts the helper is cancelled and fd 0 restored.
final class _SharedStdin {
  final Set<StreamController<List<int>>> _readers = {};
  RawReceivePort? _port;
  SendPort? _control;
  bool _reading = false;
  bool _closed = false;
  final Map<int, Completer<void>> _settling = {};
  int _settleId = 0;
  Completer<void>? _controlReady;
  Completer<void>? _readingStarted;
  Completer<void>? _execCancelAck;
  Completer<void>? _execReset;
  int _execCancelToken = 0;
  int _execUsers = 0;
  Completer<void>? _execSetup;
  bool _pinHelperAlive = false;
  bool _stdinExecResetting = false;

  /// Bytes the last reader took but did not use, plus bytes that arrived
  /// after it stopped. The next reader gets them first.
  final List<int> _pending = [];

  /// Gives [bytes] back so the next reader, plain or not, gets them first.
  /// Another reader that still listens has had them already.
  ///
  /// ponytail: unless it started to listen after they arrived. That takes two
  /// Programs that overlap; record who got which bytes if it ever matters.
  void unread(List<int> bytes) {
    if (_readers.isEmpty) _pending.insertAll(0, bytes);
  }

  /// Whether a [Program], a plain prompt or an inherited exec is using
  /// stdin now. A sync prompt must not read it then.
  bool get busy => _readers.isNotEmpty || _execUsers > 0;

  /// The bytes held for the next reader. They are removed; [unread] returns
  /// the ones it did not use.
  List<int> takePending() {
    final bytes = List<int>.of(_pending);
    _pending.clear();
    return bytes;
  }

  Stream<List<int>> claim() {
    if (_closed) {
      // Still a reader while it drains what is left, so [busy] sees it.
      final rest = takePending();
      late final StreamController<List<int>> leftover;
      leftover = StreamController<List<int>>(
        onListen: () {
          _readers.add(leftover);
          if (rest.isNotEmpty) leftover.add(rest);
          unawaited(leftover.close());
        },
        onCancel: () => _readers.remove(leftover),
      );
      return leftover.stream;
    }
    late final StreamController<List<int>> reader;
    reader = StreamController<List<int>>(
      onListen: () {
        _readers.add(reader);
        final rest = takePending();
        if (rest.isNotEmpty) reader.add(rest);
        _sync();
      },
      onPause: _sync,
      onResume: _sync,
      onCancel: () {
        _readers.remove(reader);
        _sync();
      },
    );
    return reader.stream;
  }

  void _sync() {
    if (_closed) return;
    // An inherited exec owns the terminal, even if another program reads.
    final wanted =
        _execUsers == 0 && _readers.any((reader) => !reader.isPaused);
    var port = _port;
    if (port == null) {
      // During an inherited exec fd 0 belongs to the child: do not start a
      // new reader until the exec ends and fd 0 has been restored.
      if (_stdinExecResetting || _execUsers > 0 || !wanted) return;
      port = _port = _spawn();
    }
    port.keepIsolateAlive = wanted ||
        _settling.isNotEmpty ||
        _pinHelperAlive ||
        _execCancelAck != null;
    final control = _control;
    if (control != null && wanted != _reading) {
      _reading = wanted;
      holdWindowsConsoleInput(!wanted);
      control.send(wanted);
      if (wanted) {
        _readingStarted?.complete();
        _readingStarted = null;
      }
    }
  }

  /// Completes once the reader has been told to read (or stdin has closed).
  Future<void> get reading {
    if (_reading || _closed) return Future<void>.value();
    return (_readingStarted ??= Completer<void>()).future;
  }

  /// Completes once the helper has applied every earlier pause or resume, so
  /// while paused it reads nothing that a sync prompt or a child process
  /// should get. What it had read before that has arrived here by then.
  /// Gives up after [_settleTimeout].
  Future<void> settle() {
    final reset = _execReset;
    if (reset != null) {
      return reset.future.timeout(_settleTimeout, onTimeout: () {});
    }
    final control = _control;
    if (control == null || _closed) return Future<void>.value();
    final id = ++_settleId;
    final settled = _settling[id] = Completer<void>();
    _sync();
    control.send(('settle', id));
    return settled.future.timeout(_settleTimeout, onTimeout: () {
      _settling.remove(id);
      _sync();
    });
  }

  /// Ends every [settle]: the helper has ended, so it reads nothing more.
  void _settleAll() {
    for (final settled in _settling.values) {
      settled.complete();
    }
    _settling.clear();
  }

  /// Stops the stdin reader before a child inherits the terminal: on macOS by
  /// detaching it, elsewhere by pausing it. Pair every call with
  /// [endInheritedExec].
  Future<void> beginInheritedExec() async {
    // Count before the first await, so a concurrent program cannot start or
    // resume a reader while another program's child owns fd 0.
    _execUsers++;
    _sync();
    if (!Platform.isMacOS || !_stdinHasTerminal()) {
      return settle();
    }
    final setup = _execSetup;
    if (setup != null) return setup.future;
    final firstSetup = Completer<void>();
    _execSetup = firstSetup;
    try {
      await _prepareForInheritedExec();
      firstSetup.complete();
    } catch (error, stackTrace) {
      firstSetup.completeError(error, stackTrace);
    }
    return firstSetup.future;
  }

  void endInheritedExec() {
    _execUsers--;
    if (_execUsers == 0) {
      _execSetup = null;
      _sync();
    }
  }

  Future<void> _prepareForInheritedExec() async {
    if (!_stdinHasTerminal() || _closed) return;
    var control = _control;
    if (control == null) {
      final ready = _controlReady;
      if (ready == null) return; // no reader was ever started
      _pinHelperAlive = true;
      _port?.keepIsolateAlive = true;
      try {
        await ready.future.timeout(const Duration(seconds: 2));
      } on TimeoutException {
        _pinHelperAlive = false;
        _sync();
        throw StateError('stdin reader did not start before exec');
      }
      control = _control;
    }
    if (control == null) {
      _pinHelperAlive = false;
      _sync();
      return;
    }
    // Cancelling the reader closes fd 0, so keep a copy to restore.
    final backup = preserveStdin();
    if (backup == null) {
      _pinHelperAlive = false;
      _sync();
      throw StateError('could not preserve stdin before exec');
    }
    final token = ++_execCancelToken;
    final ack = Completer<void>();
    final reset = Completer<void>();
    _execCancelAck = ack;
    _execReset = reset;
    _pinHelperAlive = false;
    _stdinExecResetting = true;
    _port?.keepIsolateAlive = true;
    try {
      control.send(('cancel-for-exec', token));
      try {
        await ack.future.timeout(const Duration(seconds: 2));
      } on TimeoutException {
        throw StateError('stdin reader did not stop before exec');
      }
    } finally {
      if (identical(_execCancelAck, ack)) _execCancelAck = null;
      _port?.close();
      _port = null;
      _control = null;
      _controlReady = null;
      _reading = false;
      try {
        if (!await restoreStdin(backup)) {
          throw StateError('could not restore stdin before exec');
        }
      } finally {
        _stdinExecResetting = false;
        if (identical(_execReset, reset)) _execReset = null;
        if (!reset.isCompleted) reset.complete();
        _settleAll();
        _sync();
      }
    }
  }

  RawReceivePort _spawn() {
    _stdinHasTerminal(); // Opens `stdin` while fd 0 is still there.
    final port = RawReceivePort(_onMessage, 'dart_tui stdin');
    _controlReady = Completer<void>();
    unawaited(Isolate.spawn(_readStdin, port.sendPort));
    return port;
  }

  void _onMessage(Object? message) {
    switch (message) {
      case SendPort():
        _control = message;
        final ready = _controlReady;
        if (ready != null && !ready.isCompleted) ready.complete();
        _sync();
      case ('settled', final int id):
        _settling.remove(id)?.complete();
        _sync();
      case ('exec-cancelled', final int token):
        final ack = _execCancelAck;
        if (token == _execCancelToken && ack != null && !ack.isCompleted) {
          ack.complete();
        }
      case ('exec-cancel-failed', final int token, final String error):
        final ack = _execCancelAck;
        if (token == _execCancelToken && ack != null && !ack.isCompleted) {
          ack.completeError(StateError('stdin reader cancel failed: $error'));
        }
      case List<int>() when _readers.isEmpty:
        _pending.addAll(message);
      case List<int>():
        for (final reader in [..._readers]) {
          reader.add(message);
        }
      case String():
        for (final reader in [..._readers]) {
          reader.addError(StdinException(message));
        }
      case null:
        _closed = true;
        _pinHelperAlive = false;
        _readingStarted?.complete();
        _readingStarted = null;
        final ready = _controlReady;
        if (ready != null && !ready.isCompleted) ready.complete();
        final ack = _execCancelAck;
        if (ack != null && !ack.isCompleted) ack.complete();
        _settleAll();
        _port?.close();
        for (final reader in [..._readers]) {
          unawaited(reader.close());
        }
    }
  }
}

/// Helper-isolate entry point: reads stdin while told to (`true`), pauses on
/// `false`, and forwards bytes, errors (as text) and end of input (`null`).
void _readStdin(SendPort events) {
  final control = RawReceivePort();
  // Listening starts at the first message: a file is read ahead even while
  // the subscription is paused.
  late final subscription = (windowsConsoleInput() ?? stdin).listen(
    events.send,
    onError: (Object error) => events.send('$error'),
    onDone: () {
      events.send(null);
      control.close();
    },
  )..pause();
  void handle(Object? message) {
    if (message case ('cancel-for-exec', final int token)) {
      unawaited(subscription.cancel().then(
            (_) => Isolate.exit(events, ('exec-cancelled', token)),
            onError: (Object error) =>
                Isolate.exit(events, ('exec-cancel-failed', token, '$error')),
          ));
      return;
    }
    if (message == true && subscription.isPaused) subscription.resume();
    if (message == false && !subscription.isPaused) subscription.pause();
    if (message case ('settle', final int id)) events.send(('settled', id));
  }

  control.handler = _testStdinDelayMs == 0
      ? handle
      : (Object? message) => Timer(
            const Duration(milliseconds: _testStdinDelayMs),
            () => handle(message),
          );
  events.send(control.sendPort);
}

/// Internal: `TuiTester` (in `package:dart_tui/testing.dart`) drives every
/// [Program] created in a zone that holds this key.
final Object programTestHookKey = Object();

/// Internal: see [programTestHookKey].
abstract interface class ProgramTestHook {
  /// Applied after the program's own options.
  List<ProgramOption> get options;

  /// Called when [program] starts; returns the model to run instead.
  Model attach(Program program, Model model);

  /// Consumes internal harness messages before the application filter.
  bool handleMessage(Msg msg);

  /// Turns the model [attach] returned, after the run, back into the app's.
  Model unwrap(Model model);

  /// Called when [program]'s run ends, also when it throws.
  void detach(Program program);
}

/// Ends the program when the future of [cancellation] completes, as `interrupt`
/// does.
///
/// [cancellation] is called once for each run, after the first frame. The
/// future must not fail: its error is not caught.
///
/// ```dart
/// Program(options: [
///   withContext(() => Future.delayed(const Duration(minutes: 1))),
/// ]).run(MyModel());
/// ```
ProgramOption withContext(Future<void> Function() cancellation) {
  return (p) {
    p._externalCancellation = cancellation;
  };
}

/// Reads the keys from [input] instead of the terminal, or reads nothing when
/// it is null.
///
/// [input] gives the bytes that a terminal sends. In tests, `TuiTester` is
/// easier.
///
/// Without this option a [Program] reads the process stdin, which only the main
/// isolate may do: a program in another isolate must pass another stream or
/// null, or [Program.run] throws a [StateError]. With a custom stream or null
/// the program keeps drawing even when stdout is not a terminal.
ProgramOption withInput(Stream<List<int>>? input) {
  return (p) {
    p._input = input;
    p._disableInput = input == null;
  };
}

/// Writes to [output] instead of stdout.
///
/// The program then does not look at the terminal: it writes escape codes and
/// true colour, whatever [output] is. Add [withColorProfile] or [withPlainMode]
/// to change that. The size still comes from the terminal; set it with
/// [withWindowSize].
ProgramOption withOutput(IOSink output) {
  return (p) {
    p._output = output;
  };
}

/// Uses the variables in [env] instead of those of the process, to detect the
/// colours and plain mode and for [EnvMsg].
///
/// It replaces all of them, so an empty map means that no variable is set.
/// Processes that `execProcess` starts do not get it.
ProgramOption withEnvironment(Map<String, String> env) {
  return (p) {
    p._environment = Map<String, String>.unmodifiable(env);
  };
}

/// Forces plain mode on or off for this program.
///
/// In plain mode the one-shot helpers (such as [promptSelect],
/// [promptMultiSelect], [promptConfirm], [promptInput], [filter], [spin],
/// [pager] and `Form.run`) ask plain line questions and write no escape codes,
/// for pipes, CI, screen readers and AI agents. Without this option a helper
/// uses plain mode when `DART_TUI_ACCESSIBLE` or `ACCESSIBLE` is set to a value
/// other than empty, `0` or `false` (see [withEnvironment]), or when it uses
/// the real stdin and stdout and either is not a terminal, or `TERM=dumb`. A
/// forced `false` wins over all of these.
///
/// Without this option a custom [Program] uses plain mode only when it uses the
/// default stdin and real stdout and stdout is not a terminal (not for
/// `ACCESSIBLE`, `DART_TUI_ACCESSIBLE`, `TERM=dumb` or piped stdin). In plain
/// mode it renders nothing while it runs, writes [println] lines at once, and
/// writes its final frame as plain text once on exit.
ProgramOption withPlainMode([bool on = true]) => (p) => p._plain = on;

/// Does not listen to signals.
///
/// Without this option SIGINT ends the program as `interrupt` does, SIGTERM
/// ends it as `quit` does, and a change of the terminal size gives a
/// [WindowSizeMsg] (on Windows it is checked on a timer). With it a resize goes
/// unnoticed, and SIGINT or SIGTERM end the process at once, without restoring
/// the terminal.
ProgramOption withoutSignalHandler() => (p) => p._disableSignalHandler = true;

/// Does not write the errors of commands, mouse handlers and the input to
/// stderr.
///
/// Such an error still ends the program, as `interrupt` does. The option only
/// keeps it out of the output.
ProgramOption withoutCatchPanics() => (p) => p._disableCatchPanics = true;

/// Draws nothing and leaves the terminal in its normal input mode, for a
/// program without a screen.
///
/// `view()` is still called. Commands that write to the terminal, such as
/// `setClipboard`, still do.
ProgramOption withoutRenderer() => (p) => p._disableRenderer = true;

/// Draws only the cells that changed, instead of the lines that changed.
///
/// It writes less when small parts of wide lines change, and flickers less in
/// terminals without synchronized output. The result on the screen is the same.
ProgramOption withCellRenderer() => (p) => p._useCellRenderer = true;

/// Lets [filter] see each message before the program does, and change or drop
/// it.
///
/// It gets the current model and the message, also those that `update` never
/// gets, such as [QuitMsg]. Return the message to let it through, another one
/// to replace it, or null to drop it. An error thrown here ends the program,
/// and [Program.run] throws it after the terminal is restored.
///
/// ```dart
/// Program(options: [
///   withFilter((model, msg) => msg is SuspendMsg ? null : msg),
/// ]).run(MyModel());
/// ```
ProgramOption withFilter(Msg? Function(Model model, Msg msg) filter) =>
    (p) => p._filter = filter;

/// Draws at most [fps] frames in a second. Default 60; [fps] is clamped to 1 to
/// 120.
///
/// The program draws only after messages, so a higher number does not make it
/// draw more often on its own.
ProgramOption withFps(int fps) => (p) => p._fps = fps.clamp(1, 120);

/// Uses the colours of [profile] instead of detecting them.
///
/// Every [Style] without its own profile uses it while the program runs (see
/// [Style.defaultProfile]). Without this option, a program that writes to the
/// real stdout uses [detectColorProfile]; one with a custom [withOutput] sink
/// uses [ColorProfile.trueColor].
ProgramOption withColorProfile(ColorProfile profile) =>
    (p) => p._profile = profile;

/// Reports a size of [width] columns and [height] rows in [WindowSizeMsg],
/// whatever the terminal has.
///
/// A resize of the terminal then reports the same size again. It does not cut
/// the view.
ProgramOption withWindowSize(int width, int height) {
  return (p) {
    p._width = width;
    p._height = height;
  };
}

/// Uses the alternate screen: an empty screen of its own that leaves the shell
/// history alone and disappears at the end.
///
/// Without it, the program draws inline: the view starts on the cursor's row,
/// below the shell history, and every redraw moves relative to the view's top
/// row. A view taller than the terminal shows its last rows, and lines are cut
/// to the terminal width. On exit the last frame stays, with the cursor on the
/// line below it. Known limit: when the terminal is made narrower, terminals
/// that reflow wrapped lines can leave stale rows above the redrawn view.
ProgramOption withAltScreen() => (p) => p._altScreen = true;

/// Whether to hide the terminal's cursor while a view has no [View.cursor].
///
/// Hiding it is the default, so only `withHideCursor(false)` changes something.
/// The cursor comes back when the program ends.
ProgramOption withHideCursor([bool hide = true]) => (p) => p._hideCursor = hide;

/// Sends a [TickMsg] without an id every [interval], from before the first
/// frame until the end.
///
/// Components without an id, such as a `SpinnerModel`, move with it. The
/// program draws after each tick, so keep it as slow as the animation allows.
/// The first tick comes after one [interval]. Use an interval of more than
/// zero: it is not checked.
ProgramOption withTickInterval(Duration interval) =>
    (p) => p._tickInterval = interval;

/// Adds each frame to the end of [file]: a header line (`--- frame ...`, or
/// `--- cell frame ...` with [withCellRenderer]), then the content of the view
/// with its ANSI codes.
///
/// Frames that change nothing are left out. In plain mode and with
/// [withoutRenderer] nothing is written. When the file cannot be opened, a
/// message on stderr says so and the program runs without it. For lines of
/// your own, use a [FileLog].
ProgramOption withLogFile(File file) => (p) => p._logFile = file;

/// Turns on mouse clicks, the wheel, and motion while a button is held
/// ([MouseMode.cellMotion]).
///
/// The events are [MouseMsg]s in `update`. A view can ask for more with
/// [View.mouseMode], not for less.
ProgramOption withMouseCellMotion() =>
    (p) => p._defaultMouseMode = MouseMode.cellMotion;

/// Turns on all mouse events, also motion without a button, for hover effects
/// ([MouseMode.allMotion]).
///
/// It sends many messages: one for every cell that the pointer crosses.
ProgramOption withMouseAllMotion() =>
    (p) => p._defaultMouseMode = MouseMode.allMotion;

/// Sends a [FocusMsg] and a [BlurMsg] when the terminal window gets and loses
/// the focus, in terminals that report it.
ProgramOption withReportFocus() => (p) => p._defaultReportFocus = true;

/// Internal: the program ends, as with `interrupt`, when its input does. For
/// prompts, which nothing else can answer then.
ProgramOption endsWithInput() => (p) => p._endsWithInput = true;

/// Internal: passes the signal that ended [program] on to this process, now
/// that the terminal is restored. [ctrlC] stands for the key, which is no
/// signal in raw mode.
///
/// It comes back when the app handles the signal, and does nothing in tests.
void passSignalOn(Program program, {required bool ctrlC}) {
  if (ctrlC && program._usesSharedStdin && program._testHook == null) {
    if (Platform.isWindows) exit(130);
    if (_stdinHasTerminal()) {
      HiddenPosixInput.raise(ProcessSignal.sigint);
    } else {
      Process.killPid(pid, ProcessSignal.sigint);
    }
  } else if (program._endSignal case final signal?) {
    if (posixSignalIsDefault(signal)) Process.killPid(pid, signal);
  }
}

/// Runs a [Model]: reads input, sends messages to `update`, and draws `view` in
/// the terminal.
///
/// ```dart
/// Future<void> main() async {
///   final program = Program(options: [withAltScreen()]);
///   final model = await program.run(CounterModel());
///   print((model as CounterModel).count);
/// }
/// ```
///
/// The program ends with the `quit` command, not with a key of its own: handle
/// `ctrl+c` in `update`, or the user cannot leave. The terminal is restored in
/// every case, also when the model throws.
///
/// When the program uses the real stdin and stdout and stdout is not a terminal
/// (a pipe, a file, CI), or when [withPlainMode] forces it, it writes no
/// cursor, erase or query codes while it runs. On exit it writes its final
/// frame once, as plain text; lines from [println] go out at once. Input is
/// read as usual.
final class Program {
  /// Makes a program with [options]. It does nothing until [run].
  ///
  /// The same program can run again after it has ended, but not twice at the
  /// same time.
  Program({List<ProgramOption> options = const []}) {
    for (final opt in options) {
      opt(this);
    }
    final hook = Zone.current[programTestHookKey];
    if (hook is ProgramTestHook) {
      _testHook = hook;
      for (final opt in hook.options) {
        opt(this);
      }
    }
  }

  ProgramTestHook? _testHook;

  IOSink _output = stdout;
  Stream<List<int>>? _input;
  Map<String, String> _environment = Platform.environment;
  Msg? Function(Model model, Msg msg)? _filter;
  Future<void> Function()? _externalCancellation;
  ColorProfile? _profile;
  bool? _plain;
  int _fps = 60;
  int? _width;
  int? _height;
  bool _disableInput = false;
  bool _disableRenderer = false;
  bool _disableCatchPanics = false;
  bool _disableSignalHandler = false;
  bool _useCellRenderer = false;
  bool _endsWithInput = false;

  /// The signal that ended the last run, or null.
  ProcessSignal? _endSignal;

  bool _altScreen = false;
  bool _hideCursor = true;
  Duration? _tickInterval;
  MouseMode _defaultMouseMode = MouseMode.none;
  bool _defaultReportFocus = false;

  File? _logFile;
  IOSink? _logSink;
  Model? _runningModel;
  final _msgs = StreamController<Msg>.broadcast(sync: true);
  bool _running = false;
  bool _cleanedUp = false;
  void Function()? _unreadLeftover;
  void Function()? _restoreStyleDefaults;
  bool _killed = false;
  Completer<void>? _finished;
  Completer<void>? _activityWake;
  Timer? _tickTimer;
  Timer? _loneEscTimer;
  Timer? _resizeTimer;
  StreamSubscription<List<int>>? _inputSub;
  bool _unicodeCoreSupported = false;
  StreamSubscription<ProcessSignal>? _sigSub;
  StreamSubscription<ProcessSignal>? _sigintSub;
  StreamSubscription<ProcessSignal>? _sigtermSub;
  TeaRenderer? _renderer;
  bool _endedInAltScreen = false;

  /// The pictures this run sent to the terminal and did not remove.
  (int, Set<int>) _imageIds = (0, const {});
  bool _terminalReleased = false;
  int _runs = 0;
  late final int _inspectId = ++_lastProgramId;

  void _setRawMode(bool raw) {
    // On Windows, lineMode/echoMode alone leave the console in legacy input
    // mode, where arrow keys / Esc / Shift+Tab / mouse never reach the byte
    // stream. On macOS/Linux they leave ISIG/IEXTEN/IXON set, so Ctrl+C/Z/\
    // become signals. Finish raw mode here (and restore it when leaving raw
    // mode). Each helper is a no-op on the other platforms.
    //
    // The Windows helper owns the complete console input mode, including
    // echo and line input. Dart's setters would overwrite the restored mode on
    // repeated release/restore calls.
    if (Platform.isWindows) {
      if (raw) {
        enableWindowsVtInput();
      } else {
        restoreWindowsVtInput();
      }
      return;
    }
    try {
      stdin.echoMode = !raw;
      stdin.lineMode = !raw;
    } on StdinException {
      // stdin is not a TTY (e.g. in tests or piped input) — ignore.
    }
    if (raw) {
      enablePosixRawInput();
    } else {
      restorePosixRawInput();
    }
  }

  /// Runs [initial] until it ends, and returns the last model.
  ///
  /// The messages at the start are always a [WindowSizeMsg], a
  /// [ColorProfileMsg] and an [EnvMsg], and the first frame is drawn before
  /// them. Unless one of the errors below is thrown, the model comes back:
  /// after `quit`, `interrupt`, a signal, [kill] or a failing command, mouse
  /// handler or input. To know why it ended, keep that in the model.
  ///
  /// Throws what `init`, `update`, `view`, a [withFilter] filter or the
  /// `onExit` of [execProcess] throws, after the terminal is restored. Throws a
  /// [StateError] when the program is already running, or when it would read
  /// stdin outside the main isolate (see [withInput]).
  Future<Model> run(Model initial) async {
    final hook = _testHook;
    final runZone = Zone.current.fork(
      zoneValues: {_commandZoneOwnerKey: null},
    );
    try {
      final (_, model) = await runZone.run(
        () => _runCore(hook == null ? initial : hook.attach(this, initial)),
      );
      return hook == null ? model : hook.unwrap(model);
    } finally {
      hook?.detach(this);
    }
  }

  /// Runs [initial] and returns its [OutcomeModel.outcome], or null when the
  /// program ended without one, for example because the user cancelled.
  ///
  /// Throws as [run] does. Also returns null when `update` ends with a model
  /// that is not an [OutcomeModel] of [T].
  Future<T?> runForResult<T>(OutcomeModel<T> initial) async {
    final model = await run(initial);
    if (model is OutcomeModel<T>) {
      return model.outcome;
    }
    return null;
  }

  /// Gives [msg] to the running program, for events from outside such as a
  /// socket or a server.
  ///
  /// Does nothing before [run] and after the end. Inside a model, return a
  /// [Cmd] instead.
  void send(Msg msg) {
    if (!_running) return;
    if (_msgs.isClosed) return;
    _msgs.add(msg);
  }

  /// Ends the program from outside, as the `quit` command does. What was given
  /// to [send] before it is handled first.
  void quit() => send(QuitMsg());

  /// Ends the program at once: waiting messages are dropped and no last frame
  /// is drawn.
  ///
  /// The terminal is restored, and [run] returns the last model.
  void kill() {
    _killed = true;
    _shutdown();
  }

  /// Gives the terminal back for a while: normal input mode, cursor and screen.
  /// Nothing is drawn until [restoreTerminal].
  ///
  /// With [resetRenderer] the view is erased; without it an inline view stays.
  /// The program still gets messages. Does nothing when the program is not
  /// running, or with [withoutRenderer]. To run another program, use
  /// `execProcess`, which also stops reading the keys.
  Future<void> releaseTerminal({bool resetRenderer = false}) async {
    if (!_running) return;
    if (_disableRenderer) return;
    // The console is in line mode while released, where the reader would take
    // and echo whole lines. Not on macOS: a paused reader can close fd 0 there
    // once an inherited child has used the terminal (see [_SharedStdin]).
    if (Platform.isWindows && !_terminalReleased) _inputSub?.pause();
    _terminalReleased = true;
    // Cook the terminal before the release sequences reach it.
    _setRawMode(false);
    _renderer?.release(reset: resetRenderer);
  }

  /// Takes the terminal back after [releaseTerminal] and draws the view. Does
  /// nothing when the program is not running, or with [withoutRenderer].
  Future<void> restoreTerminal() async {
    if (!_running) return;
    if (_disableRenderer) return;
    _setRawMode(true);
    final m = _runningModel;
    if (m != null) {
      if (_unicodeCoreSupported) _renderer?.setUnicodeCore(true);
      _renderer?.restore(m.view());
    }
    if (Platform.isWindows && _terminalReleased) _inputSub?.resume();
    _terminalReleased = false;
  }

  /// Prints [value] on a line above the view, from outside the model. Does
  /// nothing when the program is not running. See the `println` command.
  void println([Object? value]) => send(PrintLineMsg('${value ?? ''}'));

  /// Like [println], with each `%s` in [template] replaced by the next of
  /// [args].
  void printf(String template, [List<Object?> args = const []]) =>
      send(PrintLineMsg(formatPrintf(template, args)));

  /// Completes when the current run has ended and the terminal is restored; at
  /// once when the program has not run yet.
  ///
  /// It never throws: errors come from the future of [run].
  Future<void> wait() => _finished?.future ?? Future<void>.value();

  bool get _usesSharedStdin =>
      !_disableInput && (_input == null || identical(_input, stdin));

  /// Whether the user can see this program but not type into it, as with
  /// `app < /dev/null` in a terminal. What the terminal sends then, such as the
  /// answer to a query, would reach the shell after the program.
  bool get _isDeaf =>
      _usesSharedStdin &&
      identical(_output, stdout) &&
      stdoutIsTerminal() &&
      !_stdinHasTerminal();

  void _checkStdinIsolate() {
    if (_usesSharedStdin && Isolate.current.debugName != 'main') {
      // Each isolate would start its own reader on fd 0, and readers in
      // different isolates race for input and for the descriptor itself.
      throw StateError(
        'Default stdin can only be read from the main isolate. Pass '
        'withInput(...) to a Program in another isolate, or withInput(null) '
        'for no input. In a test, start the code with TuiTester.run, or give a '
        'Logger its input: Logger(stdin: ...).',
      );
    }
  }

  Future<(Object?, Model)> _runCore(Model initial) async {
    if (_running) {
      throw StateError('Program is already running');
    }
    _checkStdinIsolate();
    _running = true;
    _cleanedUp = false;
    _unreadLeftover = null;
    _killed = false;
    _endedInAltScreen = false;
    _endSignal = null;
    _terminalReleased = false;
    final runId = ++_runs;
    final usesSharedStdin = _usesSharedStdin;
    final finished = Completer<void>();
    _finished = finished;
    _activityWake = null;
    _runningModel = initial;
    var runModel = initial;
    StreamSubscription<List<int>>? runInputSub;
    IOSink? runLogSink;

    // Opt-in startup phase timer: set DART_TUI_BENCH=1 to enable.
    final benchEnabled = Platform.environment['DART_TUI_BENCH'] == '1';
    final benchSw = benchEnabled ? (Stopwatch()..start()) : null;
    void bench(String label) {
      if (benchSw == null) return;
      stderr.writeln('[bench] +${benchSw.elapsedMilliseconds}ms\t$label');
    }

    bench('start');

    // Each message with the one whose command sent it, while
    // `dart_tui devtools` watches (else null).
    // Messages from input also carry the bytes they came from.
    final queue = Queue<(Msg, _Cause?, List<int>?)>();
    final splitter = InputSplitter();
    final syntheticBackgroundReplies = Set<BackgroundColorMsg>.identity();

    var unreadDone = false;
    void unreadLeftover() {
      if (unreadDone || !usesSharedStdin) return;
      unreadDone = true;
      _sharedStdin.unread(splitter.leftover([
        for (final (msg, _, input) in queue)
          if (input != null) (msg, input),
      ]));
    }

    _unreadLeftover = unreadLeftover;

    void enqueue(Msg msg, [_Cause? cause, List<int>? input]) {
      if (usesSharedStdin && (msg is QuitMsg || msg is InterruptMsg)) {
        // Keys typed after the one that quits are for the next reader. They
        // stay in the queue, behind the quit, in case a filter drops it.
        final typedAhead = [
          for (final entry in queue)
            if (entry.$3 != null) entry,
        ];
        queue
          ..removeWhere((entry) => entry.$3 != null)
          ..add((msg, cause, input))
          ..addAll(typedAhead);
      } else {
        queue.add((msg, cause, input));
      }
      _activityWake?.complete();
      _activityWake = null;
    }

    // [send] pushes to [_msgs]; bridge it into the same queue as stdin/ticks.
    // Without this listener, async side-effects (e.g. HTTP progress/completion)
    // never reach [applyMsg].
    final StreamSubscription<Msg> externalMsgSub = _msgs.stream.listen(
      (Msg msg) {
        if (_running && runId == _runs) {
          enqueue(msg);
        }
      },
    );

    Future<void> waitForActivity() async {
      while (_running && runId == _runs && queue.isEmpty) {
        _activityWake = Completer<void>();
        await _activityWake!.future;
      }
    }

    // Commands from an earlier run must not reach this one.
    bool current() => _running && runId == _runs;

    // Replies to the startup queries. An inherited exec started right away
    // waits for them, so the child does not read them as keystrokes.
    final pendingReplies = <int>{};
    final repliesReceived = Completer<void>();

    // Timers that commands start end with the run, so a pending tick or delay
    // cannot keep the process alive after the program has quit.
    final commandTimers = <Timer>{};
    final commandParentZone = Zone.current;
    final commandZone = commandParentZone.fork(
      zoneValues: {_commandZoneOwnerKey: commandTimers},
      specification: ZoneSpecification(
        createTimer: (self, parent, zone, duration, callback) {
          if (!identical(zone[_commandZoneOwnerKey], commandTimers)) {
            return parent.createTimer(zone, duration, callback);
          }
          late final Timer timer;
          timer = parent.createTimer(zone, duration, () {
            commandTimers.remove(timer);
            callback();
          });
          if (current()) {
            commandTimers.removeWhere((timer) => !timer.isActive);
            commandTimers.add(timer);
          } else {
            timer.cancel();
          }
          return timer;
        },
        createPeriodicTimer: (self, parent, zone, period, callback) {
          if (!identical(zone[_commandZoneOwnerKey], commandTimers)) {
            return parent.createPeriodicTimer(zone, period, callback);
          }
          final timer = parent.createPeriodicTimer(zone, period, callback);
          if (current()) {
            commandTimers.removeWhere((timer) => !timer.isActive);
            commandTimers.add(timer);
          } else {
            timer.cancel();
          }
          return timer;
        },
      ),
    );

    // Returns whether a sequence may run its next command.
    Future<bool> runCmd(Cmd? cmd, _Cause? cause) async {
      if (cmd == null) return current();
      if (!current()) return false;
      final inspected = _inspector?.startCmd();
      try {
        final msg = await commandZone.run(() => Future<Msg?>.value(cmd()));
        if (!current()) return false;
        if (inspected != null) {
          _inspector?.endCmd(this, inspected, cause, result: msg);
        }
        if (msg != null) enqueue(msg, cause);
        return msg is! QuitMsg && msg is! InterruptMsg;
      } catch (e, st) {
        if (inspected != null && current()) {
          _inspector?.endCmd(this, inspected, cause, error: e);
        }
        if (!_disableCatchPanics) {
          stderr.writeln('Caught command exception: $e');
          stderr.writeln(st);
        }
        if (current()) enqueue(InterruptMsg());
        return false;
      }
    }

    // Counts the bytes of a frame. Only the renderer writes through it, so
    // [_output] stays what the checks against stdout expect.
    final frameBytes = const bool.fromEnvironment('dart.vm.product')
        ? null
        : _FrameBytes(_output);
    final minFrameMicros = _fps > 0 ? (1000000 / _fps).round() : 0;
    final frameClock = Stopwatch()..start();
    var lastRenderMicros = -1;
    View? lastRenderedView;
    (int, int)? lastWindowSize;
    Future<void> render(Model model) async {
      // Time view() and the renderer for `dart_tui devtools`, but not the
      // frame-rate wait between them.
      final clock = _inspector == null ? null : (Stopwatch()..start());
      final v = model.view();
      final viewMicros = clock?.elapsedMicroseconds ?? 0;
      final nowMicros = frameClock.elapsedMicroseconds;
      if (lastRenderMicros >= 0 && minFrameMicros > 0) {
        final delta = nowMicros - lastRenderMicros;
        if (delta < minFrameMicros) {
          await Future<void>.delayed(
            Duration(microseconds: minFrameMicros - delta),
          );
        }
      }
      // A throttled frame must not land after a release or kill.
      var shown = v;
      if (runId == _runs && !_killed && !_terminalReleased) {
        if (clock != null) {
          frameBytes?.start();
          clock.reset();
        }
        var renderMicros = 0;
        var bytes = 0;
        try {
          if (_devBanner != null && _renderer is! PlainRenderer) {
            shown = _withDevBanner(
              v,
              width: lastWindowSize?.$1 ?? 80,
              // In the alternate screen the banner takes the bottom row.
              height: v.altScreen ||
                      _altScreen ||
                      (_renderer?.altScreenActive ?? false)
                  ? lastWindowSize?.$2
                  : null,
            );
          }
          _renderer?.render(shown);
          if (clock != null) renderMicros = clock.elapsedMicroseconds;
        } finally {
          if (clock != null) bytes = frameBytes?.stop() ?? 0;
        }
        if (clock != null) {
          _inspector?.frame(this, viewMicros, renderMicros, bytes);
        }
      }
      lastRenderedView = shown;
      lastRenderMicros = frameClock.elapsedMicroseconds;
    }

    void scheduleResizeMsg() {
      final width =
          _width ?? (stdout.hasTerminal ? stdout.terminalColumns : 80);
      final height =
          _height ?? (stdout.hasTerminal ? stdout.terminalLines : 24);
      enqueue(WindowSizeMsg(width, height));
    }

    // Plain output (real stdout that is not a terminal, or plain mode
    // forced) gets no control sequences: only the final frame, as text, on
    // exit. A custom input or output keeps the terminal behaviour.
    final plainOutput = (_plain ??
        (usesSharedStdin && identical(_output, stdout) && !stdoutIsTerminal()));
    // TuiTester has no terminal: a query must not reach the one of the tests.
    final muted =
        plainOutput || _testHook != null && identical(_output, stdout);
    void control(String sequence) {
      if (!muted) _output.write(sequence);
    }

    final isDeaf = _isDeaf;
    // Without input nothing reads the reply, so [unknown] stands in for it.
    void query(String sequence, [Msg Function()? unknown]) {
      if (!isDeaf) control(sequence);
      if ((isDeaf || _disableInput) && unknown != null) enqueue(unknown());
    }

    // Process one message: update model / fire side-effects.
    // Returns true when the view may have changed and a re-render is needed.
    // Does NOT call render() — the event loop renders once per drained batch.
    Future<bool> applyMsg(Msg rawMsg, _Cause? from) async {
      if (_testHook?.handleMessage(rawMsg) ?? false) return false;
      // `dart_tui dev` reloaded the code or changed the banner: redraw.
      if (rawMsg is _DevRedrawMsg) return true;
      final syntheticBackground = syntheticBackgroundReplies.remove(rawMsg);
      var msg = rawMsg;
      final model = runModel;
      if (_filter != null) {
        final filtered = _filter!(model, msg);
        if (!current()) return false;
        if (filtered == null) {
          _inspector?.message(this, rawMsg, null);
          return false;
        }
        msg = filtered;
      }
      final inspected = _inspector?.message(this, rawMsg, msg);
      final cause = inspected?.cause;

      switch (msg) {
        case QuitMsg():
          _running = false;
          return false;
        case InterruptMsg():
          _running = false;
          return false;
        case SuspendMsg():
          await releaseTerminal(resetRenderer: true);
          if (!current()) return false;
          if (!Platform.isWindows) {
            Process.killPid(pid, ProcessSignal.sigstop);
            // SIGSTOP cannot be caught or ignored. Execution continues here
            // only after an external SIGCONT resumes the process.
            await Future<void>.delayed(Duration.zero);
          }
          if (!current()) return false;
          await restoreTerminal();
          if (current()) enqueue(ResumeMsg());
          return false; // ResumeMsg will trigger re-render next batch
        case RequestWindowSizeMsg():
          scheduleResizeMsg();
          return false;
        case RequestForegroundColorMsg():
          query('\x1b]10;?\x07', () => ForegroundColorMsg(0xFFFFFF));
          return false;
        case RequestBackgroundColorMsg():
          query('\x1b]11;?\x07', () {
            final reply = BackgroundColorMsg(0x000000);
            syntheticBackgroundReplies.add(reply);
            return reply;
          });
          return false;
        case RequestCursorColorMsg():
          query('\x1b]12;?\x07', () => CursorColorMsg(0xFFFFFF));
          return false;
        case RequestCursorPositionMsg():
          query('\x1b[6n', () => CursorPositionMsg(x: 0, y: 0));
          return false;
        case RequestTerminalVersionMsg():
          query('\x1b[>0c', () => TerminalVersionMsg('unknown'));
          return false;
        case RequestCapabilityMsg(:final name):
          query('\x1bP+q${_hexEncode(name)}\x1b\\',
              () => CapabilityMsg('$name=unknown'));
          return false;
        case SetClipboardMsg():
          control('\x1b]52;c;${_base64(msg.value)}\x07');
          return false;
        case ReadClipboardMsg():
          query('\x1b]52;c;?\x07');
          return false;
        case SetPrimaryClipboardMsg():
          control('\x1b]52;p;${_base64(msg.value)}\x07');
          return false;
        case ReadPrimaryClipboardMsg():
          query('\x1b]52;p;?\x07');
          return false;
        case RawMsg():
          control('${msg.value}');
          return false;
        case KittyImageMsg():
          // A picture shows through the cells of the view, so without a
          // renderer (as in tests) it is not sent. Nor is it while something
          // else has the terminal: it would go to the wrong screen.
          if (!plainOutput && !_disableRenderer && !_terminalReleased) {
            control(msg.sequence);
            final ids = _imageIds.$1 == runId
                ? _imageIds.$2
                : (_imageIds = (runId, <int>{})).$2;
            msg.keeps ? ids.add(msg.id) : ids.remove(msg.id);
          }
          return false;
        case ClearScreenMsg():
          _renderer?.clearScreen();
          return true;
        case EnterAltScreenMsg():
          _renderer?.setAltScreen(true);
          return false;
        case ExitAltScreenMsg():
          _renderer?.setAltScreen(false);
          return false;
        case HideCursorMsg():
          _renderer?.setCursorVisibility(false);
          return false;
        case ShowCursorMsg():
          _renderer?.setCursorVisibility(true);
          return false;
        case SetWindowTitleMsg():
          control(windowTitleSequence(msg.title));
          return false;
        case ClearScrollAreaMsg():
          // The renderer clears once: the alternate screen, or only the
          // inline frame on the normal screen.
          _renderer?.clearScreen();
          return true;
        case ScrollMsg():
          _renderer?.scroll(msg.lines, up: msg.up);
          return false;
        case PrintLineMsg():
          _renderer?.insertAbove(msg.messageBody);
          return true;
        case BatchMsg():
          for (final c in msg.cmds) {
            unawaited(runCmd(c, from ?? cause));
          }
          return false;
        case SequenceMsg():
          // Run in order without blocking the event loop, as Bubble Tea does.
          final cmds = msg.cmds;
          unawaited(() async {
            for (final c in cmds) {
              if (!await runCmd(c, from ?? cause)) break;
            }
          }());
          return false;
        case ExecMsg():
          if (msg.inheritStdio && pendingReplies.isNotEmpty) {
            // Let the terminal's replies to the startup queries reach our
            // decoder first. A terminal that never replies costs 500 ms, once.
            if (usesSharedStdin && !_disableInput) {
              await _sharedStdin.reading
                  .timeout(const Duration(seconds: 1), onTimeout: () {});
            }
            await repliesReceived.future
                .timeout(const Duration(milliseconds: 500), onTimeout: () {});
            pendingReplies.clear();
          }
          if (!current()) return false;
          // Stop reading, and wait until the stdin reader has stopped, so the
          // child gets every byte typed once the terminal is released.
          _inputSub?.pause();
          var inheritedExecLease = false;
          try {
            if (msg.inheritStdio) {
              _setRawMode(false);
              inheritedExecLease = true;
              await _sharedStdin.beginInheritedExec();
            }
            if (!current()) return false;
            await releaseTerminal(resetRenderer: true);
            if (!current()) return false;
            int exitCode;
            try {
              if (msg.inheritStdio) {
                final process = await Process.start(
                  msg.cmd,
                  msg.args,
                  environment: msg.env,
                  mode: ProcessStartMode.inheritStdio,
                );
                exitCode = await process.exitCode;
              } else {
                final result = await Process.run(
                  msg.cmd,
                  msg.args,
                  environment: msg.env,
                );
                exitCode = result.exitCode;
              }
            } on ProcessException catch (error) {
              // Shell exit codes: 126 when found but cannot run, else 127.
              // Windows has many codes for a file it cannot run, so these are
              // the ones for a missing file: FILE_NOT_FOUND, PATH_NOT_FOUND,
              // BAD_NETPATH, BAD_NET_NAME, INVALID_PARAMETER (an empty name),
              // INVALID_NAME, CANT_RESOLVE_FILENAME (a symlink loop).
              // POSIX: EPERM, ENOEXEC, EACCES, EISDIR, ETXTBSY.
              const windowsNotFound = {2, 3, 53, 67, 87, 123, 1921};
              const posixCannotRun = {1, 8, 13, 21, 26};
              final cannotRun = Platform.isWindows
                  ? !windowsNotFound.contains(error.errorCode)
                  : posixCannotRun.contains(error.errorCode);
              exitCode = cannotRun ? 126 : 127;
            }
            if (msg.onExit != null && current()) {
              final followUp = msg.onExit!(exitCode);
              if (followUp != null) enqueue(followUp, from ?? cause);
            }
          } finally {
            try {
              if (runId == _runs) await restoreTerminal();
            } finally {
              if (runId == _runs) _inputSub?.resume();
              if (inheritedExecLease) _sharedStdin.endInheritedExec();
            }
          }
          return current();
        default:
      }

      if (msg is ModeReportMsg &&
          msg.mode == 2026 &&
          (msg.value == 1 || msg.value == 2)) {
        _renderer?.setSyncUpdates(true);
      }
      if (msg is ModeReportMsg &&
          msg.mode == 2027 &&
          (msg.value == 1 || msg.value == 2 || msg.value == 3)) {
        _unicodeCoreSupported = true;
        _renderer?.setUnicodeCore(true);
      }
      if (msg is WindowSizeMsg) {
        final size = (msg.width, msg.height);
        // Resizing can reflow content and move the physical cursor even when
        // the model's view is unchanged. Polling the same size must be a no-op.
        // So can the first size: the frame before it was drawn without one, and
        // on the alternate screen its long lines went on in the next rows. Its
        // height does not matter: the renderers read the rows of the terminal
        // themselves and leave out the lines below the last one.
        if (lastWindowSize == null
            ? (_renderer?.altScreenActive ?? false) &&
                (lastRenderedView?.content.split('\n') ?? const [])
                    .any((line) => getWidth(line) > size.$1)
            : size != lastWindowSize) {
          _renderer?.clearScreen();
        }
        lastWindowSize = size;
      }
      if (msg is MouseMsg) {
        final onMouse = lastRenderedView?.onMouse;
        if (onMouse != null) {
          try {
            unawaited(runCmd(onMouse(msg), cause));
          } catch (e, st) {
            if (!_disableCatchPanics) {
              stderr.writeln('Caught mouse handler exception: $e');
              stderr.writeln(st);
            }
            enqueue(InterruptMsg());
          }
        }
      }
      // The view that answers this message already follows the terminal.
      if (msg is BackgroundColorMsg &&
          (!syntheticBackground || !identical(msg, rawMsg))) {
        Style.hasDarkBackground = isDarkRgb(msg.rgb);
      }
      final updateClock = inspected == null ? null : (Stopwatch()..start());
      final (nextModel, cmd) = model.update(msg);
      inspected?.updateMicros = updateClock?.elapsedMicroseconds;
      if (!current()) return false;
      runModel = nextModel;
      _runningModel = nextModel;
      // Fire cmd asynchronously so its result message is queued and processed
      // in the next event-loop batch, unblocking key-event handling.
      unawaited(runCmd(cmd, cause));
      return true;
    }

    // Styles read the process-wide colour defaults; this run owns them until
    // it ends. ponytail: one owner at a time, so overlapping Programs in one
    // isolate share them; scope them per run (zone value) if that case appears,
    // at the cost of a zone lookup in Style's colour path.
    var defaultsRestored = false;
    late final void Function() restorePrevious;
    void restoreStyleDefaults() {
      if (defaultsRestored) return;
      defaultsRestored = true;
      restorePrevious();
      _restoreStyleDefaults = null;
    }

    _restoreStyleDefaults = restoreStyleDefaults;
    var devRegistered = false;
    try {
      final profile = _resolveProfile();
      restorePrevious = _applyStyleDefaults(profile);
      _logSink = switch (_logFile) {
        final file? => openLogFile(file),
        null => null,
      };
      runLogSink = _logSink;
      _renderer = _disableRenderer
          ? NilRenderer()
          : plainOutput
              ? PlainRenderer(_output)
              : _useCellRenderer
                  ? CellRenderer(
                      output: frameBytes ?? _output,
                      terminalColumns: frameBytes?.columns,
                      terminalLines: frameBytes?.lines,
                      logSink: _logSink,
                      defaultAltScreen: _altScreen,
                      defaultHideCursor: _hideCursor,
                      defaultMouseMode: _defaultMouseMode,
                      defaultReportFocus: _defaultReportFocus,
                      takesInput: !isDeaf,
                    )
                  : AnsiRenderer(
                      output: frameBytes ?? _output,
                      terminalColumns: frameBytes?.columns,
                      terminalLines: frameBytes?.lines,
                      logSink: _logSink,
                      defaultAltScreen: _altScreen,
                      defaultHideCursor: _hideCursor,
                      defaultMouseMode: _defaultMouseMode,
                      defaultReportFocus: _defaultReportFocus,
                      takesInput: !isDeaf,
                    );
      if (!_disableRenderer) {
        _setRawMode(true);
      }
      bench('raw_mode');

      if (!const bool.fromEnvironment('dart.vm.product')) {
        _livePrograms.add(this);
        devRegistered = true;
        _registerDevExtensions();
        _inspector?.program(this, 'start');
      }

      if (!_disableSignalHandler) {
        _sigintSub = ProcessSignal.sigint.watch().listen((_) {
          _endSignal = ProcessSignal.sigint;
          if (_running) enqueue(InterruptMsg());
        });
        if (Platform.isWindows) {
          _resizeTimer = watchWindowsConsoleSize(scheduleResizeMsg);
        } else {
          _sigSub =
              ProcessSignal.sigwinch.watch().listen((_) => scheduleResizeMsg());
          // As in Bubble Tea, SIGTERM quits so the terminal is restored.
          _sigtermSub = ProcessSignal.sigterm.watch().listen((_) {
            _endSignal = ProcessSignal.sigterm;
            if (_running) enqueue(QuitMsg());
          });
        }
      }

      scheduleResizeMsg();
      enqueue(ColorProfileMsg(profile));
      enqueue(EnvMsg(_environment));
      bench('terminal_queries');

      if (!_disableInput) {
        final source = usesSharedStdin ? _sharedStdin.claim() : _input!;
        void accept((Msg, List<int>) entry) {
          final (msg, input) = entry;
          final reply = switch (msg) {
            ModeReportMsg(mode: 2026) => 2026,
            ModeReportMsg(mode: 2027) => 2027,
            BackgroundColorMsg() => 11,
            _ => null,
          };
          if (reply != null &&
              pendingReplies.remove(reply) &&
              pendingReplies.isEmpty) {
            repliesReceived.complete();
          }
          enqueue(msg, null, input);
        }

        runInputSub = source.listen(
          (bytes) {
            _loneEscTimer?.cancel();
            _loneEscTimer = null;
            for (final byte in bytes) {
              splitter.feed(byte).forEach(accept);
            }
            if (splitter.hasPendingLoneEscape) {
              _loneEscTimer = Timer(const Duration(milliseconds: 10), () {
                _loneEscTimer = null;
                if (!_running) return;
                splitter.takeLoneEscape().forEach(accept);
              });
            }
          },
          onError: (Object error, StackTrace stackTrace) {
            if (!_disableCatchPanics) {
              stderr.writeln('Caught input exception: $error');
              stderr.writeln(stackTrace);
            }
            enqueue(InterruptMsg());
          },
          onDone: () {
            if (!_endsWithInput) return;
            _loneEscTimer?.cancel();
            splitter.takeLoneEscape().forEach(accept);
            // Behind the keys that still wait.
            queue.add((InterruptMsg(), null, null));
            _activityWake?.complete();
            _activityWake = null;
          },
          cancelOnError: true,
        );
        _inputSub = runInputSub;
      }
      bench('input_ready');

      if (_tickInterval != null) {
        _tickTimer?.cancel();
        _tickTimer = Timer.periodic(_tickInterval!, (_) {
          enqueue(TickMsg(DateTime.now()));
        });
      }

      final initCmd = _runningModel!.init();
      bench('init_cmd_created');
      // Render the first frame immediately before firing the init command.
      // This matches Bubbletea's behaviour: Init() runs concurrently while
      // the initial view is already visible on screen.
      await render(_runningModel!);
      bench('first_frame');

      // Send capability queries AFTER the first frame so the first visible
      // output reaches the terminal without being delayed by query bytes.
      if (!_disableInput && !muted && !isDeaf) {
        pendingReplies.addAll(const [2026, 2027, 11]);
        control('\x1b[?2026\$p');
        control('\x1b[?2027\$p');
        // OSC 11: auto-detect terminal background color.
        // The response arrives as BackgroundColorMsg in the event loop.
        control('\x1b]11;?\x07');
      }

      if (initCmd != null) {
        unawaited(runCmd(initCmd, const _Cause.init()));
      }

      final externalCancellation = _externalCancellation;
      if (externalCancellation != null) {
        unawaited(externalCancellation().then((_) {
          if (current()) {
            enqueue(InterruptMsg());
          }
        }));
      }

      while (_running && runId == _runs) {
        // Drain all pending messages without rendering between them.
        // This ensures rapid key events are processed immediately without
        // each one incurring the FPS-throttle delay.
        var needsRender = false;
        while (queue.isNotEmpty && _running && runId == _runs) {
          final (msg, from, _) = queue.removeFirst();
          needsRender |= await applyMsg(msg, from);
          final m = runModel;
          if (m is OutcomeModel && m.outcome != null) {
            _running = false;
            break;
          }
        }
        // Render once for the entire drained batch, including the batch that
        // quit, so the final frame shows the last update (unless killed).
        if (needsRender && !_killed && runId == _runs) {
          await render(runModel);
        }
        if (_running) {
          await waitForActivity();
        }
      }
    } finally {
      if (!const bool.fromEnvironment('dart.vm.product') &&
          devRegistered &&
          runId == _runs) {
        _livePrograms.remove(this);
        _inspector?.program(this, 'stop');
      }
      restoreStyleDefaults();
      if (identical(_unreadLeftover, unreadLeftover)) _unreadLeftover = null;
      if (runId == _runs) _shutdown();
      for (final timer in commandTimers) {
        timer.cancel();
      }
      commandTimers.clear();
      final inputCancelled = runInputSub?.cancel();
      unreadLeftover();
      try {
        // A sync prompt blocks this isolate and a child process may read the
        // terminal, so the helper must have stopped reading by now.
        if (usesSharedStdin) await _sharedStdin.settle();
        if (runId == _runs && !_disableRenderer) {
          // Move to a fresh line so the shell prompt appears cleanly after
          // exit (leaving the alt screen already restores the cursor), then
          // flush so all reset sequences reach the terminal before the shell
          // gets control.
          if (!_endedInAltScreen) _output.writeln();
          await _output.flush();
        }
      } finally {
        finished.complete();
      }
      await externalMsgSub.cancel();
      await inputCancelled;
      if (runLogSink != null) {
        await runLogSink.done.then((_) {}, onError: (_) {});
      }
    }

    return (_killed ? StateError('program killed') : null, runModel);
  }

  /// The [withColorProfile] profile, the detected one for stdout, or trueColor.
  ColorProfile _resolveProfile() =>
      _profile ??
      (identical(_output, stdout)
          ? detectColorProfile(
              environment: _environment,
              isTerminal: stdoutIsTerminal(),
            )
          : ColorProfile.trueColor);

  /// Sets the [Style] colour defaults for a run; returns what restores them.
  void Function() _applyStyleDefaults([ColorProfile? profile]) {
    final previousProfile = Style.defaultProfile;
    final previousDarkBackground = Style.hasDarkBackground;
    Style.defaultProfile = profile ?? _resolveProfile();
    if (darkBackgroundFromColorFgBg(_environment['COLORFGBG'])
        case final dark?) {
      Style.hasDarkBackground = dark;
    }
    return () {
      Style.defaultProfile = previousProfile;
      Style.hasDarkBackground = previousDarkBackground;
    };
  }

  void _shutdown() {
    if (!_running && _cleanedUp) return;
    _cleanedUp = true;
    _restoreStyleDefaults?.call();
    _running = false;
    final activityWake = _activityWake;
    _activityWake = null;
    if (activityWake != null && !activityWake.isCompleted) {
      activityWake.complete();
    }
    _tickTimer?.cancel();
    _tickTimer = null;
    _loneEscTimer?.cancel();
    _loneEscTimer = null;
    _resizeTimer?.cancel();
    _resizeTimer = null;
    // Stop reading before the terminal is cooked again.
    final inputSub = _inputSub;
    _inputSub = null;
    if (inputSub != null) unawaited(inputSub.cancel());
    final unread = _unreadLeftover;
    _unreadLeftover = null;
    unread?.call();
    if (!_disableRenderer) {
      _setRawMode(false);
    }
    _terminalReleased = true;
    _endedInAltScreen = _renderer?.altScreenActive ?? false;
    // Each screen has its own pictures, so they go before the screen does. An
    // inline program leaves its last view, with the pictures, on the screen.
    final (imageRun, imageIds) = _imageIds;
    _imageIds = (0, const {});
    try {
      if (_endedInAltScreen && imageRun == _runs) {
        imageIds.map(kittyDelete).forEach(_output.write);
      }
    } catch (_) {
      // The terminal must still be restored below, which reports an output
      // that is closed for good.
    }
    _renderer?.close();
    _renderer = null;
    unawaited(_sigSub?.cancel());
    _sigSub = null;
    unawaited(_sigintSub?.cancel());
    _sigintSub = null;
    unawaited(_sigtermSub?.cancel());
    _sigtermSub = null;
    final logSink = _logSink;
    _logSink = null;
    if (logSink != null) {
      unawaited(logSink.close().then((_) {}, onError: (_) {}));
    }
  }
}

String _base64(String s) => base64Encode(utf8.encode(s));

String _hexEncode(String input) =>
    input.codeUnits.map((c) => c.toRadixString(16).padLeft(2, '0')).join();
