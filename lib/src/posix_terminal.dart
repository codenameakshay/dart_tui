// coverage:ignore-file
// POSIX termios (FFI) code. It only acts on a real TTY, which `dart test`
// never has; tool/pty_program_runtime_test.py exercises it in a PTY instead.
import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

typedef _TcGetAttrC = Int32 Function(Int32, Pointer<Uint8>);
typedef _TcGetAttrD = int Function(int, Pointer<Uint8>);
typedef _TcSetAttrC = Int32 Function(Int32, Int32, Pointer<Uint8>);
typedef _TcSetAttrD = int Function(int, int, Pointer<Uint8>);
typedef _DupC = Int32 Function(Int32);
typedef _DupD = int Function(int);
typedef _CloseC = Int32 Function(Int32);
typedef _CloseD = int Function(int);
typedef _PollC = Int32 Function(Pointer<Uint8>, UnsignedLong, Int32);
typedef _PollD = int Function(Pointer<Uint8>, int, int);

typedef _SigActionC = Int32 Function(Int32, Pointer<Void>, Pointer<IntPtr>);
typedef _SigActionD = int Function(int, Pointer<Void>, Pointer<IntPtr>);
typedef _TcGetPgrpC = Int32 Function(Int32);
typedef _TcGetPgrpD = int Function(int);
typedef _AtExitC = Int32 Function(Pointer<Void>, Pointer<Uint8>, Pointer<Void>);
typedef _AtExitD = int Function(Pointer<Void>, Pointer<Uint8>, Pointer<Void>);
typedef _GetPgrpC = Int32 Function();
typedef _GetPgrpD = int Function();

// Larger than `struct termios` on macOS (72 bytes) and Linux (60 bytes).
const int _termiosBytes = 256;
const int _tcsaNow = 0;
const Duration _stdinRestoreTimeout = Duration(seconds: 2);

// Bits of c_iflag / c_lflag that were set before raw mode, or null when raw
// input is not active.
({int iflag, int lflag})? _saved;

/// Clears the termios flags that dart:io's `lineMode`/`echoMode` leave set:
/// `ISIG` (Ctrl+C/Z/\ become signals), `IEXTEN` (Ctrl+V/O are swallowed) and
/// `IXON` (Ctrl+S/Q pause output). With them cleared those keys arrive as
/// bytes, as in Bubble Tea's raw mode, so a model can bind `ctrl+z` to
/// `suspend` instead of the kernel stopping the process without cleanup.
///
/// No-op off macOS/Linux or when stdin is not a terminal. The previous bits are
/// saved for [restorePosixRawInput].
void enablePosixRawInput() => _setRawInput(true);

/// Restores the flags cleared by [enablePosixRawInput]. No-op if raw input is
/// not active.
void restorePosixRawInput() => _setRawInput(false);

/// Whether fd 0 is a terminal, or null when that is not known: off macOS and
/// Linux, when `stdin` is overridden, or when `isatty` cannot be looked up.
bool? posixStdinIsTerminal() {
  if (!Platform.isMacOS && !Platform.isLinux || !_isNativeStdin) return null;
  final int Function(int) isatty;
  try {
    isatty = DynamicLibrary.process()
        .lookupFunction<Int32 Function(Int32), int Function(int)>('isatty');
  } on ArgumentError {
    return null;
  }
  return isatty(0) == 1;
}

final class _NativeIO extends IOOverrides {}

bool get _isNativeStdin {
  if (IOOverrides.current == null) return true;
  final current = stdin;
  try {
    return identical(current, _NativeIO().stdin);
  } on IOException {
    return false;
  }
}

/// Keeps stdin open while a Dart stdin reader is cancelled, which closes fd 0.
///
/// Pass the returned descriptor to [restoreStdin] after cancelling the
/// reader. Returns null off macOS/Linux or when stdin cannot be duplicated.
int? preserveStdin() {
  if (!Platform.isMacOS && !Platform.isLinux) return null;
  final dup = DynamicLibrary.process().lookupFunction<_DupC, _DupD>('dup');
  final saved = dup(0);
  return saved < 0 ? null : saved;
}

/// Reclaims fd 0 from [savedFd] after a Dart stdin reader closes it,
/// returning whether it succeeded within two seconds.
///
/// Throws [UnsupportedError] off macOS/Linux. Each `dup` atomically chooses
/// the lowest unused descriptor. If fd 0 is still occupied, only the
/// descriptor allocated by that attempt is closed before yielding and
/// retrying. On macOS/Linux, [savedFd] is closed on every exit.
Future<bool> restoreStdin(int savedFd) async {
  if (!Platform.isMacOS && !Platform.isLinux) {
    throw UnsupportedError('restoreStdin is only available on macOS/Linux');
  }
  final libc = DynamicLibrary.process();
  final dup = libc.lookupFunction<_DupC, _DupD>('dup');
  final close = libc.lookupFunction<_CloseC, _CloseD>('close');
  try {
    final timeout = Stopwatch()..start();
    do {
      final restored = dup(savedFd);
      if (restored == 0) return true;
      if (restored < 0) return false;
      close(restored);
      await Future<void>.delayed(const Duration(milliseconds: 1));
    } while (timeout.elapsed < _stdinRestoreTimeout);
    return false;
  } finally {
    close(savedFd);
  }
}

/// Whether a byte can be read from fd 0 within [timeout], without reading it.
///
/// Sync prompts use it after an `ESC` byte: a lone Escape key sends nothing
/// more, while an arrow key's `ESC [ A` is already waiting. This uses
/// `poll(2)`, not `VMIN=0`/`VTIME`: with those, `stdin.readByteSync` returns
/// -1 on a timeout, the same as the end of input. End of input or a hang-up
/// counts as readable, so the next read returns -1 at once. Returns true off
/// macOS/Linux, where a blocking read is the only option.
bool posixInputReady(Duration timeout) {
  if (!Platform.isMacOS && !Platform.isLinux) return true;
  final poll = DynamicLibrary.process().lookupFunction<_PollC, _PollD>('poll');
  // struct pollfd { int fd; short events; short revents; }
  final fds = calloc<Uint8>(8);
  try {
    final data = ByteData.sublistView(fds.asTypedList(8));
    final clock = Stopwatch()..start();
    while (true) {
      data
        ..setInt32(0, 0, Endian.host)
        ..setInt16(4, 0x1, Endian.host) // POLLIN
        ..setInt16(6, 0, Endian.host);
      final left = timeout.inMilliseconds - clock.elapsedMilliseconds;
      final ready = poll(fds, 1, left < 0 ? 0 : left);
      if (ready > 0) return true;
      if (ready == 0 || left <= 0) return false;
      // -1: interrupted by a signal; poll again for the time left.
    }
  } finally {
    calloc.free(fds);
  }
}

/// A copy of stdin's terminal settings (`struct termios`), or null off
/// macOS/Linux or when stdin is not a terminal.
Uint8List? posixTerminalSettings() {
  if (!Platform.isMacOS && !Platform.isLinux) return null;
  final tcgetattr = DynamicLibrary.process()
      .lookupFunction<_TcGetAttrC, _TcGetAttrD>('tcgetattr');
  final termios = calloc<Uint8>(_termiosBytes);
  try {
    if (tcgetattr(0, termios) != 0) return null;
    return Uint8List.fromList(termios.asTypedList(_termiosBytes));
  } finally {
    calloc.free(termios);
  }
}

/// Sets stdin's terminal settings back to [settings], from
/// [posixTerminalSettings], if they differ now. Returns whether it did.
bool restorePosixTerminalSettings(Uint8List settings) {
  final now = posixTerminalSettings();
  if (now == null) return false;
  var same = now.length == settings.length;
  for (var i = 0; same && i < now.length; i++) {
    same = now[i] == settings[i];
  }
  if (same) return false;
  final tcsetattr = DynamicLibrary.process()
      .lookupFunction<_TcSetAttrC, _TcSetAttrD>('tcsetattr');
  final termios = calloc<Uint8>(_termiosBytes);
  try {
    termios.asTypedList(_termiosBytes).setAll(0, settings);
    return tcsetattr(0, _tcsaNow, termios) == 0;
  } finally {
    calloc.free(termios);
  }
}

final int _isig = Platform.isMacOS ? 0x80 : 0x1;

/// A flag word of a `struct termios`.
int _flags(ByteData termios, int word) => Platform.isMacOS
    ? termios.getUint64(word * 8, Endian.host)
    : termios.getUint32(word * 4, Endian.host);

void _setFlags(ByteData termios, int word, int value) => Platform.isMacOS
    ? termios.setUint64(word * 8, value, Endian.host)
    : termios.setUint32(word * 4, value, Endian.host);

/// Echo turned off on the terminal for one hidden line, without leaving it
/// off when the process ends or stops meanwhile.
///
/// The kernel still edits the line, but Ctrl+C and Ctrl+Z do not send their
/// signal: like Enter, they end the line. The caller gets the byte, calls
/// [stop] and then [raise]. So the terminal is restored first, even in a sync
/// prompt, which blocks the isolate and could not run a signal handler. Ctrl+\
/// does nothing.
///
/// For a signal from elsewhere (SIGINT, SIGTERM, SIGHUP) a helper isolate, the
/// guard, restores the terminal. [start] and [stop] wait for it, so it never
/// watches a moment too short or too long. When an uncaught error ends the
/// process, [_atExit] does it. Both are extras: where the system lacks what
/// they need, the prompt works without them. Not covered: SIGKILL, SIGQUIT and
/// other signals, crashes of the VM, and an app that calls `exit` while the
/// prompt waits (`exit` runs no exit handlers in newer SDKs).
final class HiddenPosixInput {
  HiddenPosixInput._(this._settings, this._interrupt, this._suspend) {
    unawaited(Isolate.spawn(
      _guardHiddenInput,
      (_state.address, _settings),
      debugName: 'dart_tui hidden input',
    ).then<void>((_) {}, onError: (Object _) {}));
    _waitForGuard(_guardWatches);
  }

  /// Turns echo off, or returns null off macOS/Linux, when stdin is not a
  /// terminal, or when settings cannot be changed (including if echo and
  /// `ISIG` are already off).
  static HiddenPosixInput? start() {
    final settings = posixTerminalSettings();
    if (settings == null) return null;
    final hidden = Uint8List.fromList(settings);
    final data = ByteData.sublistView(hidden);
    // <termios.h>: c_cc follows the four flag words, on Linux after c_line.
    final macOS = Platform.isMacOS;
    final cc = macOS ? 32 : 17;
    final unset = macOS ? 0xff : 0; // _POSIX_VDISABLE
    var interrupt = unset;
    var suspend = unset;
    var lflag = _flags(data, 3) & ~0x8; // ECHO
    if (lflag & _isig != 0) {
      lflag &= ~_isig;
      interrupt = hidden[cc + (macOS ? 8 : 0)]; // VINTR
      suspend = hidden[cc + 10]; // VSUSP
      hidden[cc + (macOS ? 1 : 11)] = interrupt; // VEOL
      hidden[cc + (macOS ? 2 : 16)] = suspend; // VEOL2
    }
    _setFlags(data, 3, lflag);
    final input = HiddenPosixInput._(
      settings,
      interrupt == unset ? -1 : interrupt,
      suspend == unset ? -1 : suspend,
    );
    _atExit(_sttyCommand(settings,
        eol: cc + (macOS ? 1 : 11), eol2: cc + (macOS ? 2 : 16)));
    if (restorePosixTerminalSettings(hidden)) return input;
    input.stop();
    return null;
  }

  static const int _guardWatches = 1;
  static const int _guardEnded = 2;

  final Uint8List _settings;
  final int _interrupt;
  final int _suspend;
  bool _done = false;

  /// Shared with the guard, because a sync prompt gets no messages. [stop]
  /// sets the first byte; the guard writes how far it is into the second.
  ///
  /// ponytail: never freed, two bytes for each hidden prompt. To free them,
  /// both isolates would have to agree that the other one is done.
  final Pointer<Uint8> _state = calloc<Uint8>(2);

  /// Waits for the guard, a few milliseconds. On a machine too busy to run it,
  /// the prompt goes on without it after half a second.
  void _waitForGuard(int status) {
    final clock = Stopwatch()..start();
    while (_state[1] < status && clock.elapsedMilliseconds < 500) {
      sleep(const Duration(milliseconds: 1));
    }
  }

  /// The signal that [byte] asks for, or null when it is part of the line.
  ProcessSignal? signalFor(int byte) => byte == _interrupt
      ? ProcessSignal.sigint
      : byte == _suspend
          ? ProcessSignal.sigtstp
          : null;

  /// Restores the terminal.
  void stop() {
    if (_done) return;
    _done = true;
    restorePosixTerminalSettings(_settings);
    _atExit('');
    _state[0] = 1;
    // A signal raised now must not go to a guard that is just ending.
    _waitForGuard(_guardEnded);
  }

  /// Sends [signal] as the terminal would: to the whole foreground job, so a
  /// script that started this process stops too.
  ///
  /// Returns how long to wait before hiding the input again. A stop takes
  /// effect a little later, on any thread; raise it again while the job is
  /// [inBackground]. Ctrl+C only comes back when the app handles it: that
  /// leaves the app time to clean up and exit with the terminal restored.
  static Duration raise(ProcessSignal signal) {
    Process.killPid(0, signal);
    return Duration(milliseconds: signal == ProcessSignal.sigint ? 1000 : 100);
  }

  /// Whether another job has the terminal now (after `bg`).
  static bool get inBackground {
    final libc = DynamicLibrary.process();
    final owner = libc.lookupFunction<_TcGetPgrpC, _TcGetPgrpD>('tcgetpgrp')(0);
    return owner > 0 &&
        owner != libc.lookupFunction<_GetPgrpC, _GetPgrpD>('getpgrp')();
  }
}

/// The command [_atExit] runs, as a C string; empty for none. Null where the C
/// library does not have the functions, as in a static build.
final Pointer<Uint8>? _exitCommand = () {
  try {
    final libc = DynamicLibrary.process();
    final system = libc.lookup<Void>('system');
    final atExit = libc.lookupFunction<_AtExitC, _AtExitD>('__cxa_atexit');
    final command = calloc<Uint8>(_termiosBytes);
    atExit(system, command, nullptr);
    return command;
  } on ArgumentError {
    return null;
  }
}();

/// Runs the shell [command] when `main` ends or an uncaught error ends the
/// process, instead of the one set before.
///
/// No Dart code runs then, so libc's `system` is the exit handler. It stays
/// for the life of the process: after the first hidden prompt, the end of the
/// process starts one shell, which does nothing when [command] is empty.
void _atExit(String command) {
  final units = command.codeUnits;
  final target = _exitCommand;
  if (target == null || units.length >= _termiosBytes) return;
  target.asTypedList(_termiosBytes)
    ..setAll(0, units)
    ..[units.length] = 0;
}

/// The `stty` command for what [HiddenPosixInput.start] changes in [settings],
/// where [eol] and [eol2] are indexes. The formats of `stty -g` differ too
/// much between systems to write one.
String _sttyCommand(Uint8List settings, {required int eol, required int eol2}) {
  final lflag = _flags(ByteData.sublistView(settings), 3);
  final unset = Platform.isMacOS ? 0xff : 0;
  String key(int index) {
    final byte = settings[index];
    if (byte == unset) return 'undef';
    if (byte < 0x20) return "'^${String.fromCharCode(byte + 0x40)}'";
    if (byte == 0x7f) return "'^?'";
    return 'undef';
  }

  final args = '${lflag & 0x8 == 0 ? '-' : ''}echo '
      '${lflag & _isig == 0 ? '-' : ''}isig '
      'eol ${key(eol)} eol2 ${key(eol2)}';
  return '(stty $args || stty $args </dev/tty) 2>/dev/null';
}

/// Helper-isolate entry point: restores the terminal when a signal ends the
/// process.
void _guardHiddenInput((int, Uint8List) message) {
  final (address, settings) = message;
  final state = Pointer<Uint8>.fromAddress(address);
  bool stopped() => state[0] != 0;
  if (stopped()) {
    state[1] = HiddenPosixInput._guardEnded;
    return;
  }
  final signals = <StreamSubscription<ProcessSignal>>[];
  for (final signal in [
    ProcessSignal.sigint,
    ProcessSignal.sigterm,
    ProcessSignal.sighup,
  ]) {
    // `nohup` ignores SIGHUP: leave that as it is. Without `sigaction` the
    // signal could not be sent on, so do not take it.
    final handler = _signalHandler(signal);
    if (handler == null || handler == _sigIgn) continue;
    late final StreamSubscription<ProcessSignal> subscription;
    subscription = signal.watch().listen((_) {
      // Without this watcher the signal has its earlier effect again. Send it
      // once more, unless the app handles it (and got it too). The echo stays
      // on then too, because such an app is most likely ending.
      unawaited(subscription.cancel());
      final ends = _signalHandler(signal) == _sigDfl;
      if (ends || !stopped()) restorePosixTerminalSettings(settings);
      if (ends) Process.killPid(pid, signal);
    }, onError: (Object _) {});
    signals.add(subscription);
  }
  state[1] = HiddenPosixInput._guardWatches;
  Timer.periodic(const Duration(milliseconds: 5), (timer) {
    if (!stopped()) return;
    timer.cancel();
    for (final signal in signals) {
      unawaited(signal.cancel());
    }
    state[1] = HiddenPosixInput._guardEnded;
  });
}

const int _sigDfl = 0;
const int _sigIgn = 1;

/// Whether [signal] still uses the default OS action (`SIG_DFL`).
///
/// Returns true off macOS/Linux, or when `sigaction` cannot be queried.
bool posixSignalIsDefault(ProcessSignal signal) {
  if (!Platform.isMacOS && !Platform.isLinux) return true;
  final handler = _signalHandler(signal);
  return handler == null || handler == _sigDfl;
}

/// The address of the handler for [signal] (one with the same number on macOS
/// and Linux), [_sigDfl], [_sigIgn], or null when it is not known.
int? _signalHandler(ProcessSignal signal) {
  final _SigActionD sigaction;
  try {
    sigaction = DynamicLibrary.process()
        .lookupFunction<_SigActionC, _SigActionD>('sigaction');
  } on ArgumentError {
    return null;
  }
  // The handler is the first field of `struct sigaction`.
  final action = calloc<IntPtr>(64);
  try {
    return sigaction(signal.signalNumber, nullptr, action) == 0
        ? action.value
        : null;
  } finally {
    calloc.free(action);
  }
}

void _setRawInput(bool raw) {
  if (!Platform.isMacOS && !Platform.isLinux) return;
  if (raw == (_saved != null)) return;
  // <termios.h>: tcflag_t is unsigned long on macOS, unsigned int on Linux;
  // c_iflag is the first flag word and c_lflag the fourth.
  final ixon = Platform.isMacOS ? 0x200 : 0x400;
  final lflagBits = _isig | (Platform.isMacOS ? 0x400 : 0x8000); // IEXTEN
  final libc = DynamicLibrary.process();
  final tcgetattr = libc.lookupFunction<_TcGetAttrC, _TcGetAttrD>('tcgetattr');
  final tcsetattr = libc.lookupFunction<_TcSetAttrC, _TcSetAttrD>('tcsetattr');
  final termios = calloc<Uint8>(_termiosBytes);
  try {
    if (tcgetattr(0, termios) != 0) return; // not a terminal
    final data = ByteData.sublistView(termios.asTypedList(_termiosBytes));
    var iflag = _flags(data, 0);
    var lflag = _flags(data, 3);
    if (raw) {
      _saved = (iflag: iflag & ixon, lflag: lflag & lflagBits);
      iflag &= ~ixon;
      lflag &= ~lflagBits;
    } else {
      iflag = (iflag & ~ixon) | _saved!.iflag;
      lflag = (lflag & ~lflagBits) | _saved!.lflag;
      _saved = null;
    }
    _setFlags(data, 0, iflag);
    _setFlags(data, 3, lflag);
    tcsetattr(0, _tcsaNow, termios);
  } finally {
    calloc.free(termios);
  }
}
