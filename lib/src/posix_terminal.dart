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

/// Reclaims fd 0 from [savedFd] after a Dart stdin reader closes it.
///
/// Each `dup` atomically chooses the lowest unused descriptor. If fd 0 is
/// still occupied, only the descriptor allocated by that attempt is closed
/// before yielding and retrying. The saved descriptor is closed on every exit.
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
/// For a signal from elsewhere (SIGINT, SIGTERM, SIGHUP) a helper isolate
/// restores the terminal. It needs a few milliseconds to start. When an
/// uncaught error ends the process, [_atExit] does it. Not covered: SIGKILL,
/// SIGQUIT and other signals, crashes of the VM, and an app that calls `exit`
/// while the prompt waits (`exit` runs no exit handlers in newer SDKs).
final class HiddenPosixInput {
  HiddenPosixInput._(
    this._settings,
    this._interrupt,
    this._suspend,
    this._generation,
    int id,
  ) {
    unawaited(Isolate.spawn(
      _guardHiddenInput,
      (
        _stopped.address,
        _guardHeader.address,
        _activeSettings.address,
        id,
        _settings,
      ),
      debugName: 'dart_tui hidden input',
    ).then<void>((_) {}, onError: (Object _) {
      if (_done) {
        calloc.free(_stopped);
      } else {
        _spawnFailed = true;
      }
    }));
  }

  /// Turns echo off, or returns null off macOS/Linux or when stdin is not a
  /// terminal.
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
    final generation = ++_activeGeneration;
    _activeSettings.asTypedList(_termiosBytes).setAll(0, settings);
    _guardHeader[2] = 0;
    _guardHeader[0] = 1;
    _atExit(_sttyCommand(settings,
        eol: cc + (macOS ? 1 : 11), eol2: cc + (macOS ? 2 : 16)));
    if (!restorePosixTerminalSettings(hidden)) {
      if (_activeGeneration == generation) {
        _guardHeader[0] = 0;
        _atExit('');
      }
      return null;
    }
    return HiddenPosixInput._(
      settings,
      interrupt == unset ? -1 : interrupt,
      suspend == unset ? -1 : suspend,
      generation,
      ++_nextGuardId,
    );
  }

  final Uint8List _settings;
  final int _interrupt;
  final int _suspend;
  final int _generation;
  bool _done = false;
  bool _spawnFailed = false;

  /// Set to 1 by [stop]. The guard frees it: a sync prompt gets no messages,
  /// so it cannot learn where to send one.
  final Pointer<Uint8> _stopped = calloc<Uint8>();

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
    if (_generation == _activeGeneration) {
      _guardHeader[0] = 0;
      _atExit('');
    }
    if (_spawnFailed) {
      calloc.free(_stopped);
    } else {
      _stopped.value = 1;
    }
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

// [0]: active hidden prompt (0/1), [1]: highest guard id with registered
// watchers, [2]: signal number caught during handoff.
final Pointer<Uint32> _guardHeader = calloc<Uint32>(3);
final Pointer<Uint8> _activeSettings = calloc<Uint8>(_termiosBytes);
int _activeGeneration = 0;
int _nextGuardId = 0;

/// The command [_atExit] runs, as a C string; empty for none.
final Pointer<Uint8> _exitCommand = () {
  final command = calloc<Uint8>(_termiosBytes);
  final libc = DynamicLibrary.process();
  libc.lookupFunction<_AtExitC, _AtExitD>('__cxa_atexit')(
      libc.lookup<Void>('system'), command, nullptr);
  return command;
}();

/// Runs the shell [command] when `main` ends or an uncaught error ends the
/// process, instead of the one set before.
///
/// No Dart code runs then, so libc's `system` is the exit handler. It stays
/// for the life of the process: after the first hidden prompt, the end of the
/// process starts one shell, which does nothing when [command] is empty.
void _atExit(String command) {
  final units = command.codeUnits;
  if (units.length >= _termiosBytes) return;
  _exitCommand.asTypedList(_termiosBytes)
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
void _guardHiddenInput((int, int, int, int, Uint8List) message) {
  final (address, headerAddress, activeSettingsAddress, id, settings) = message;
  final stopped = Pointer<Uint8>.fromAddress(address);
  final header = Pointer<Uint32>.fromAddress(headerAddress);
  final activeSettings = Pointer<Uint8>.fromAddress(activeSettingsAddress);
  var ended = false;
  var idleTicks = 0;
  var handoffTicks = 0;
  final signals = <ProcessSignal, StreamSubscription<ProcessSignal>>{};
  Timer? timer;

  void shutdown() {
    if (ended) return;
    ended = true;
    timer?.cancel();
    final cancels = [for (final signal in signals.values) signal.cancel()];
    if (cancels.isEmpty) {
      calloc.free(stopped);
    } else {
      unawaited(Future.wait(cancels).whenComplete(() => calloc.free(stopped)));
    }
  }

  void checkMissed() {
    final missed = header[2];
    if (missed == 0) return;
    for (final signal in [...signals.keys]) {
      if (signal.signalNumber == missed) {
        final sub = signals.remove(signal)!;
        unawaited(sub.cancel());
        if (_hasDefaultAction(signal)) Process.killPid(pid, signal);
        break;
      }
    }
  }

  void poll() {
    if (ended) return;
    checkMissed();
    if (stopped.value == 0) return;
    // Wait two full ticks after a newer guard registers, or after no prompt is
    // active, so any signal already queued on this guard runs before cancel.
    if (header[1] > id) {
      if (++handoffTicks >= 2) shutdown();
      return;
    }
    handoffTicks = 0;
    if (header[0] == 0) {
      if (++idleTicks >= 5) shutdown();
    } else {
      idleTicks = 0;
    }
  }

  if (stopped.value != 0) {
    shutdown();
    return;
  }

  for (final signal in [
    ProcessSignal.sigint,
    ProcessSignal.sigterm,
    ProcessSignal.sighup,
  ]) {
    if (_signalDisposition(signal) == 1) continue;
    late final StreamSubscription<ProcessSignal> subscription;
    subscription = signal.watch().listen((_) {
      if (!ended && stopped.value == 0) {
        restorePosixTerminalSettings(settings);
      } else if (header[0] != 0) {
        restorePosixTerminalSettings(
          Uint8List.fromList(activeSettings.asTypedList(_termiosBytes)),
        );
      }
      signals.remove(signal);
      // Without this watcher the signal has its earlier effect again. Send it
      // once more, unless the app handles it (and got it too) or ignores it.
      // The echo stays on then, because such an app is most likely ending.
      unawaited(subscription.cancel());
      header[2] = signal.signalNumber;
      if (_hasDefaultAction(signal)) Process.killPid(pid, signal);
    });
    signals[signal] = subscription;
  }
  if (header[1] < id) header[1] = id;
  checkMissed();
  timer = Timer.periodic(const Duration(milliseconds: 10), (_) => poll());
}

int? _signalDisposition(ProcessSignal signal) {
  final sigaction = DynamicLibrary.process()
      .lookupFunction<_SigActionC, _SigActionD>('sigaction');
  // The handler is the first field of `struct sigaction`; SIG_DFL is 0, SIG_IGN is 1.
  final action = calloc<IntPtr>(64);
  try {
    return sigaction(signal.signalNumber, nullptr, action) == 0
        ? action.value
        : null;
  } finally {
    calloc.free(action);
  }
}

/// Whether [signal] (one with the same number on macOS and Linux) ends the
/// process.
bool _hasDefaultAction(ProcessSignal signal) => _signalDisposition(signal) == 0;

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
