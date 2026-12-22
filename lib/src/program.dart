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
import 'input_decoder.dart';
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

bool _stdinHasTerminal() {
  try {
    return stdin.hasTerminal;
  } on FileSystemException {
    return false;
  } on StdinException {
    return false;
  }
}

bool _isCompleteEscapeSequence(List<int> bytes) {
  final length = bytes.length;
  if (length < 3 || bytes[0] != 0x1b) return false;
  final last = bytes[length - 1];
  return switch (bytes[1]) {
    0x5b => last >= 0x40 && last <= 0x7e, // CSI
    0x5d => last == 0x07 ||
        (length >= 4 && bytes[length - 2] == 0x1b && last == 0x5c), // OSC
    0x50 => length >= 4 && bytes[length - 2] == 0x1b && last == 0x5c, // DCS
    _ => false,
  };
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
  int _deliverySeq = 0;
  final Map<StreamController<List<int>>, int> _readerBirth = {};
  final Expando<StreamController<List<int>>> _streamOwner =
      Expando<StreamController<List<int>>>();
  final Expando<int> _readerDelivery = Expando<int>();
  final Set<StreamController<List<int>>> _deferredClose = {};
  final Set<StreamController<List<int>>> _liveDonors = {};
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
  /// Another reader that still listens has had them already unless it joined
  /// after [source]'s last delivery.
  void unread(List<int> bytes, {Stream<List<int>>? source}) {
    if (bytes.isEmpty) return;
    final open = [
      for (final r in _readers)
        if (!r.isClosed) r,
    ];
    if (open.isEmpty) {
      _pending.insertAll(0, bytes);
      return;
    }
    if (source != null) {
      final owner = _streamOwner[source];
      final delivery = owner == null ? null : _readerDelivery[owner];
      if (delivery != null &&
          open.every((r) => (_readerBirth[r] ?? 0) >= delivery)) {
        final seq = ++_deliverySeq;
        for (final r in open) {
          _readerDelivery[r] = seq;
          r.add(bytes);
        }
      }
    }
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

  void finishDonor(Stream<List<int>>? source) {
    if (source == null) return;
    final owner = _streamOwner[source];
    if (owner == null || !_liveDonors.remove(owner)) return;
    if (_closed && _deferredClose.isNotEmpty) {
      scheduleMicrotask(_closeDeferredIfReady);
    }
  }

  bool _hasUnreadDonorFor(StreamController<List<int>> reader) {
    final birth = _readerBirth[reader] ?? 0;
    if (birth == 0) return false;
    bool isDonor(StreamController<List<int>> other) {
      if (identical(other, reader)) return false;
      final delivery = _readerDelivery[other];
      return delivery != null && delivery <= birth;
    }

    return _readers.any(isDonor) || _liveDonors.any(isDonor);
  }

  void _closeDeferredIfReady() {
    if (_deferredClose.isEmpty) return;
    final toClose = [
      for (final reader in _deferredClose)
        if (!_hasUnreadDonorFor(reader)) reader,
    ];
    for (final reader in toClose) {
      _deferredClose.remove(reader);
      unawaited(reader.close());
    }
  }

  Stream<List<int>> claim({bool trackDonor = false}) {
    if (_closed) {
      // Still a reader while it drains what is left, so [busy] sees it.
      final rest = takePending();
      late final StreamController<List<int>> leftover;
      leftover = StreamController<List<int>>(
        onListen: () {
          _readers.add(leftover);
          if (trackDonor) _liveDonors.add(leftover);
          _readerBirth[leftover] = _deliverySeq;
          if (rest.isNotEmpty) {
            final seq = ++_deliverySeq;
            _readerDelivery[leftover] = seq;
            leftover.add(rest);
          }
          if (_hasUnreadDonorFor(leftover)) {
            _deferredClose.add(leftover);
          } else {
            unawaited(leftover.close());
          }
        },
        onCancel: () {
          _readers.remove(leftover);
          _readerBirth.remove(leftover);
          _deferredClose.remove(leftover);
          if (_deferredClose.isNotEmpty) {
            scheduleMicrotask(_closeDeferredIfReady);
          }
        },
      );
      final stream = leftover.stream;
      _streamOwner[stream] = leftover;
      return stream;
    }
    late final StreamController<List<int>> reader;
    reader = StreamController<List<int>>(
      onListen: () {
        _readers.add(reader);
        if (trackDonor) _liveDonors.add(reader);
        _readerBirth[reader] = _deliverySeq;
        final rest = takePending();
        if (rest.isNotEmpty) {
          final seq = ++_deliverySeq;
          _readerDelivery[reader] = seq;
          reader.add(rest);
        }
        _sync();
      },
      onPause: _sync,
      onResume: _sync,
      onCancel: () {
        _readers.remove(reader);
        _readerBirth.remove(reader);
        _deferredClose.remove(reader);
        if (_closed && _deferredClose.isNotEmpty) {
          scheduleMicrotask(_closeDeferredIfReady);
        }
        _sync();
      },
    );
    final stream = reader.stream;
    _streamOwner[stream] = reader;
    return stream;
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
    _stdinHasTerminal();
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
        final seq = ++_deliverySeq;
        for (final reader in [..._readers]) {
          _readerDelivery[reader] = seq;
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
          if (_hasUnreadDonorFor(reader)) {
            _deferredClose.add(reader);
          } else {
            unawaited(reader.close());
          }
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

ProgramOption withContext(Future<void> Function() cancellation) {
  return (p) {
    p._externalCancellation = cancellation;
  };
}

/// Reads input from [input] instead of the terminal, or no input when null.
///
/// Without this option a [Program] reads the process stdin, which only the
/// main isolate may do; programs in other isolates must pass an input stream
/// or null.
ProgramOption withInput(Stream<List<int>>? input) {
  return (p) {
    p._input = input;
    p._disableInput = input == null;
  };
}

ProgramOption withOutput(IOSink output) {
  return (p) {
    p._output = output;
  };
}

ProgramOption withEnvironment(Map<String, String> env) {
  return (p) {
    p._environment = Map<String, String>.unmodifiable(env);
  };
}

/// Forces plain mode on or off for this program.
///
/// In plain mode the one-shot helpers ([promptSelect], [promptConfirm],
/// [promptInput], [filter], [spin], [pager] and `Form.run`) ask plain line
/// questions and write no escape codes, for pipes, CI, screen readers and AI
/// agents. Without this option plain mode is on when `DART_TUI_ACCESSIBLE` or
/// `ACCESSIBLE` is set (see [withEnvironment]), or when the helper uses the
/// real stdin and stdout and either is not a terminal, or `TERM=dumb`. A
/// forced `false` wins over all of these.
///
/// A custom [Program] in plain mode renders nothing while it runs and writes
/// its final frame as plain text once on exit.
ProgramOption withPlainMode([bool on = true]) => (p) => p._plain = on;

ProgramOption withoutSignalHandler() => (p) => p._disableSignalHandler = true;
ProgramOption withoutCatchPanics() => (p) => p._disableCatchPanics = true;
ProgramOption withoutRenderer() => (p) => p._disableRenderer = true;
ProgramOption withCellRenderer() => (p) => p._useCellRenderer = true;
ProgramOption withFilter(Msg? Function(Model model, Msg msg) filter) =>
    (p) => p._filter = filter;
ProgramOption withFps(int fps) => (p) => p._fps = fps.clamp(1, 120);

/// Pins the [ColorProfile] for the run instead of detecting it.
///
/// Every [Style] without its own profile uses it while the program runs (see
/// [Style.defaultProfile]). Without this option, a program that writes to the
/// real stdout uses [detectColorProfile]; one with a custom [withOutput] sink
/// uses [ColorProfile.trueColor].
ProgramOption withColorProfile(ColorProfile profile) =>
    (p) => p._profile = profile;
ProgramOption withWindowSize(int width, int height) {
  return (p) {
    p._width = width;
    p._height = height;
  };
}

/// Enter the alternate screen buffer at startup.
///
/// Without it, the program renders inline: the view starts on the cursor's
/// row, below the shell history, and every redraw moves relative to the
/// view's top row. A view taller than the terminal shows its last rows, and
/// lines are cut to the terminal width. On exit the last frame stays, with the
/// cursor on the line below it. Known limit: when the terminal is made
/// narrower, terminals that reflow wrapped lines can leave stale rows above
/// the redrawn view.
ProgramOption withAltScreen() => (p) => p._altScreen = true;

/// Hide the terminal cursor at startup (default behaviour).
/// Pass `false` to keep the cursor visible.
ProgramOption withHideCursor([bool hide = true]) => (p) => p._hideCursor = hide;

/// Emit tick messages on a fixed [interval].
ProgramOption withTickInterval(Duration interval) =>
    (p) => p._tickInterval = interval;

/// Append renderer output to [file] while the program is running.
ProgramOption withLogFile(File file) => (p) => p._logFile = file;

/// Enable cell-motion mouse tracking at startup (button events + drag).
ProgramOption withMouseCellMotion() =>
    (p) => p._defaultMouseMode = MouseMode.cellMotion;

/// Enable all-motion mouse tracking at startup (includes hover).
ProgramOption withMouseAllMotion() =>
    (p) => p._defaultMouseMode = MouseMode.allMotion;

/// Enable terminal focus/blur reporting at startup.
ProgramOption withReportFocus() => (p) => p._defaultReportFocus = true;

/// Runs a [Model]: reads input, sends messages to `update`, and renders
/// `view` to the terminal.
///
/// When the program uses the real stdin and stdout and stdout is not a
/// terminal (a pipe, a file, CI), or when [withPlainMode] forces it, it
/// writes no cursor, erase or query codes while it runs. On exit it writes
/// its final frame once, as plain text; lines from [println] go out at once.
/// Input is read as usual.
final class Program {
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

  Future<T?> runForResult<T>(OutcomeModel<T> initial) async {
    final model = await run(initial);
    if (model is OutcomeModel<T>) {
      return model.outcome;
    }
    return null;
  }

  void send(Msg msg) {
    if (!_running) return;
    if (_msgs.isClosed) return;
    _msgs.add(msg);
  }

  void quit() => send(QuitMsg());

  void kill() {
    _killed = true;
    _shutdown();
  }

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

  void println([Object? value]) => send(PrintLineMsg('${value ?? ''}'));
  void printf(String template, [List<Object?> args = const []]) =>
      send(PrintLineMsg(formatPrintf(template, args)));

  Future<void> wait() => _finished?.future ?? Future<void>.value();

  bool get _usesSharedStdin =>
      !_disableInput && (_input == null || identical(_input, stdin));

  void _checkStdinIsolate() {
    if (_usesSharedStdin && Isolate.current.debugName != 'main') {
      // Each isolate would start its own reader on fd 0, and readers in
      // different isolates race for input and for the descriptor itself.
      throw StateError(
        'Default stdin can only be read from the main isolate. Pass '
        'withInput(...) to a Program in another isolate, or withInput(null) '
        'for no input.',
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
    _terminalReleased = false;
    final runId = ++_runs;
    final usesSharedStdin = _usesSharedStdin;
    final finished = Completer<void>();
    _finished = finished;
    _activityWake = null;
    _runningModel = initial;
    var runModel = initial;
    StreamSubscription<List<int>>? runInputSub;
    Stream<List<int>>? runInputSource;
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
    // Input bytes that do not make a whole message yet.
    final partialInput = <int>[];
    final syntheticBackgroundReplies = Set<BackgroundColorMsg>.identity();

    var unreadDone = false;
    void unreadLeftover() {
      if (unreadDone || !usesSharedStdin) return;
      unreadDone = true;
      _sharedStdin.unread([
        for (final (msg, _, input) in queue)
          if (msg is KeyMsg || msg is PasteMsg) ...?input,
        ...partialInput,
      ], source: runInputSource);
      _sharedStdin.finishDonor(runInputSource);
      partialInput.clear();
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
      if (runId == _runs && !_killed && !_terminalReleased) {
        if (clock != null) {
          frameBytes?.start();
          clock.reset();
        }
        var renderMicros = 0;
        var bytes = 0;
        try {
          _renderer?.render(_devBanner == null || _renderer is PlainRenderer
              ? v
              : _withDevBanner(
                  v,
                  width: lastWindowSize?.$1 ?? 80,
                  // In the alternate screen the banner takes the bottom row.
                  height: v.altScreen ||
                          _altScreen ||
                          (_renderer?.altScreenActive ?? false)
                      ? lastWindowSize?.$2
                      : null,
                ));
          if (clock != null) renderMicros = clock.elapsedMicroseconds;
        } finally {
          if (clock != null) bytes = frameBytes?.stop() ?? 0;
        }
        if (clock != null) {
          _inspector?.frame(this, viewMicros, renderMicros, bytes);
        }
      }
      lastRenderedView = v;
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
        (_input == null &&
            !_disableInput &&
            identical(_output, stdout) &&
            !stdoutIsTerminal()));
    void control(String sequence) {
      if (!plainOutput) _output.write(sequence);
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
          control('\x1b]10;?\x07');
          if (_disableInput) enqueue(ForegroundColorMsg(0xFFFFFF));
          return false;
        case RequestBackgroundColorMsg():
          control('\x1b]11;?\x07');
          if (_disableInput) {
            final reply = BackgroundColorMsg(0x000000);
            syntheticBackgroundReplies.add(reply);
            enqueue(reply);
          }
          return false;
        case RequestCursorColorMsg():
          control('\x1b]12;?\x07');
          if (_disableInput) enqueue(CursorColorMsg(0xFFFFFF));
          return false;
        case RequestCursorPositionMsg():
          control('\x1b[6n');
          if (_disableInput) enqueue(CursorPositionMsg(x: 0, y: 0));
          return false;
        case RequestTerminalVersionMsg():
          control('\x1b[>0c');
          if (_disableInput) enqueue(TerminalVersionMsg('unknown'));
          return false;
        case RequestCapabilityMsg():
          final encoded = _hexEncode(msg.name);
          control('\x1bP+q$encoded\x1b\\');
          if (_disableInput) enqueue(CapabilityMsg('${msg.name}=unknown'));
          return false;
        case SetClipboardMsg():
          control('\x1b]52;c;${_base64(msg.value)}\x07');
          return false;
        case ReadClipboardMsg():
          control('\x1b]52;c;?\x07');
          return false;
        case SetPrimaryClipboardMsg():
          control('\x1b]52;p;${_base64(msg.value)}\x07');
          return false;
        case ReadPrimaryClipboardMsg():
          control('\x1b]52;p;?\x07');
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
            if (msg.inheritStdio) {
              final process = await Process.start(
                msg.cmd,
                msg.args,
                environment: msg.env,
                mode: ProcessStartMode.inheritStdio,
              );
              final exitCode = await process.exitCode;
              if (msg.onExit != null && current()) {
                final followUp = msg.onExit!(exitCode);
                if (followUp != null) enqueue(followUp, from ?? cause);
              }
            } else {
              final result = await Process.run(
                msg.cmd,
                msg.args,
                environment: msg.env,
              );
              if (msg.onExit != null && current()) {
                final followUp = msg.onExit!(result.exitCode);
                if (followUp != null) enqueue(followUp, from ?? cause);
              }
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
        if (lastWindowSize != null && size != lastWindowSize) {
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
      _logSink = _logFile?.openWrite(mode: FileMode.append);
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
          if (_running) enqueue(InterruptMsg());
        });
        if (Platform.isWindows) {
          _resizeTimer = watchWindowsConsoleSize(scheduleResizeMsg);
        } else {
          _sigSub =
              ProcessSignal.sigwinch.watch().listen((_) => scheduleResizeMsg());
          // As in Bubble Tea, SIGTERM quits so the terminal is restored.
          _sigtermSub = ProcessSignal.sigterm.watch().listen((_) {
            if (_running) enqueue(QuitMsg());
          });
        }
      }

      scheduleResizeMsg();
      enqueue(ColorProfileMsg(profile));
      enqueue(EnvMsg(_environment));
      bench('terminal_queries');

      if (!_disableInput) {
        final source = usesSharedStdin
            ? (runInputSource = _sharedStdin.claim(trackDonor: true))
            : _input!;
        final decoder = TerminalInputDecoder();
        var inPaste = false;
        void accept(List<Msg> msgs, {int? trailingByte}) {
          if (msgs.isEmpty) {
            if (!inPaste && _isCompleteEscapeSequence(partialInput)) {
              partialInput.clear();
            }
            return;
          }
          if (msgs.first is PasteStartMsg) {
            inPaste = true;
            for (final msg in msgs) {
              enqueue(msg, null, const <int>[]);
            }
            return;
          }
          if (msgs.first is PasteMsg) {
            inPaste = false;
            var input = List.of(partialInput);
            partialInput.clear();
            for (final msg in msgs) {
              enqueue(msg, null, input);
              input = const [];
            }
            return;
          }
          final keepTrailing = trailingByte != null &&
              (decoder.hasPendingLoneEscape ||
                  (partialInput.length >= 2 &&
                      trailingByte >= 0xc2 &&
                      trailingByte <= 0xf4 &&
                      msgs.last is KeyPressMsg &&
                      (msgs.last as KeyPressMsg).keyEvent.code ==
                          KeyCode.unknown &&
                      !(partialInput[0] == 0x1b &&
                          (partialInput[1] == 0x4f ||
                              partialInput[1] == 0x5b))));
          final consumedLen =
              keepTrailing ? partialInput.length - 1 : partialInput.length;
          final consumed = partialInput.sublist(0, consumedLen);
          if (keepTrailing) {
            partialInput
              ..clear()
              ..add(trailingByte);
          } else {
            partialInput.clear();
          }
          if (msgs.length == 1 || msgs.first is! KeyPressMsg) {
            var input = consumed;
            for (final msg in msgs) {
              enqueue(msg, null, input);
              input = const [];
            }
          } else {
            final firstLen = consumed.length - (msgs.length - 1);
            enqueue(msgs.first, null, consumed.sublist(0, firstLen));
            for (var i = 1; i < msgs.length; i++) {
              enqueue(msgs[i], null, [consumed[firstLen + i - 1]]);
            }
          }
        }

        runInputSub = source.listen(
          (bytes) {
            _loneEscTimer?.cancel();
            _loneEscTimer = null;
            // One byte at a time, to know which bytes each message came from.
            for (final byte in bytes) {
              partialInput.add(byte);
              final msgs = decoder.feed([byte]);
              accept(msgs, trailingByte: byte);
              for (final msg in msgs) {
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
              }
            }
            if (decoder.hasPendingLoneEscape) {
              _loneEscTimer = Timer(const Duration(milliseconds: 10), () {
                _loneEscTimer = null;
                if (!_running) return;
                accept(decoder.takeLoneEscapeIfStillPending());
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
      if (!_disableInput && !plainOutput) {
        pendingReplies.addAll(const [2026, 2027, 11]);
        _output.write('\x1b[?2026\$p');
        _output.write('\x1b[?2027\$p');
        // OSC 11: auto-detect terminal background color.
        // The response arrives as BackgroundColorMsg in the event loop.
        _output.write('\x1b]11;?\x07');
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
      if (usesSharedStdin) await _sharedStdin.settle();
      if (runId == _runs && !_disableRenderer) {
        // Move to a fresh line so the shell prompt appears cleanly after exit
        // (leaving the alt screen already restores the cursor), then flush so
        // all reset sequences reach the terminal before the shell gets control.
        if (!_endedInAltScreen) _output.writeln();
        await _output.flush();
      }
      if (!finished.isCompleted) finished.complete();
      await externalMsgSub.cancel();
      await inputCancelled;
      if (runLogSink != null) await runLogSink.done;
    }

    return (_killed ? StateError('program killed') : null, runModel);
  }

  /// The [withColorProfile] profile, or the detected one.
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
      unawaited(logSink.close());
    }
  }
}

String _base64(String s) => base64Encode(utf8.encode(s));

String _hexEncode(String input) =>
    input.codeUnits.map((c) => c.toRadixString(16).padLeft(2, '0')).join();
