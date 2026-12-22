// coverage:ignore-file
// Windows-only console (Win32 FFI) code. The coverage floor is measured on
// Linux and macOS, where none of it runs. tool/windows_console_test.py runs it
// in a real console on the Windows CI runner instead.
import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

// Windows console input-mode flags (consoleapi / wincon.h).
const int _enableProcessedInput = 0x0001;
const int _enableLineInput = 0x0002;
const int _enableEchoInput = 0x0004;
const int _enableMouseInput = 0x0010;
const int _enableQuickEditMode = 0x0040;
const int _enableExtendedFlags = 0x0080;
const int _enableVirtualTerminalInput = 0x0200;
// Output-mode flag.
const int _enableVirtualTerminalProcessing = 0x0004;
const int _stdInputHandle = 0xFFFFFFF6; // (DWORD)-10
const int _stdOutputHandle = 0xFFFFFFF5; // (DWORD)-11

typedef _GetStdHandleC = IntPtr Function(Uint32);
typedef _GetStdHandleD = int Function(int);
typedef _GetConsoleModeC = Int32 Function(IntPtr, Pointer<Uint32>);
typedef _GetConsoleModeD = int Function(int, Pointer<Uint32>);
typedef _SetConsoleModeC = Int32 Function(IntPtr, Uint32);
typedef _SetConsoleModeD = int Function(int, int);

typedef _ConsoleInputC = Int32 Function(
    IntPtr, Pointer<Uint8>, Uint32, Pointer<Uint32>);
typedef _ConsoleInputD = int Function(
    int, Pointer<Uint8>, int, Pointer<Uint32>);
typedef _ReadConsoleC = Int32 Function(
    IntPtr, Pointer<Uint16>, Uint32, Pointer<Uint32>, Pointer<Void>);
typedef _ReadConsoleD = int Function(
    int, Pointer<Uint16>, int, Pointer<Uint32>, Pointer<Void>);
typedef _WaitForSingleObjectC = Uint32 Function(IntPtr, Uint32);
typedef _WaitForSingleObjectD = int Function(int, int);
typedef _WaitForMultipleC = Uint32 Function(
    Uint32, Pointer<IntPtr>, Int32, Uint32);
typedef _WaitForMultipleD = int Function(int, Pointer<IntPtr>, int, int);
typedef _CreateEventC = IntPtr Function(
    Pointer<Void>, Int32, Int32, Pointer<Utf16>);
typedef _CreateEventD = int Function(Pointer<Void>, int, int, Pointer<Utf16>);
typedef _SetEventC = Int32 Function(IntPtr);
typedef _SetEventD = int Function(int);
typedef _VkKeyScanC = Int16 Function(Uint16);
typedef _VkKeyScanD = int Function(int);

const int _keyEvent = 0x0001;
const int _inputRecordBytes = 20; // sizeof(INPUT_RECORD)
const int _recordBatch = 64;
const int _lineUnits = 4096;
const int _ctrlPressed = 0x0008 | 0x0004; // left, right
const int _altKey = 0x12; // VK_MENU
const int _enterKey = 0x0d; // VK_RETURN
const int _waitObject = 0; // WAIT_OBJECT_0
const int _waitTimeout = 0x102; // WAIT_TIMEOUT
const int _infinite = 0xFFFFFFFF;

final DynamicLibrary _k32 = DynamicLibrary.open('kernel32.dll');
final _getStdHandle =
    _k32.lookupFunction<_GetStdHandleC, _GetStdHandleD>('GetStdHandle');
final _getConsoleMode =
    _k32.lookupFunction<_GetConsoleModeC, _GetConsoleModeD>('GetConsoleMode');
final _setConsoleMode =
    _k32.lookupFunction<_SetConsoleModeC, _SetConsoleModeD>('SetConsoleMode');
final _countInput = _k32.lookupFunction<_GetConsoleModeC, _GetConsoleModeD>(
    'GetNumberOfConsoleInputEvents');
final _peekInput =
    _k32.lookupFunction<_ConsoleInputC, _ConsoleInputD>('PeekConsoleInputW');
final _readInput =
    _k32.lookupFunction<_ConsoleInputC, _ConsoleInputD>('ReadConsoleInputW');
final _writeInput =
    _k32.lookupFunction<_ConsoleInputC, _ConsoleInputD>('WriteConsoleInputW');
final _readConsole =
    _k32.lookupFunction<_ReadConsoleC, _ReadConsoleD>('ReadConsoleW');
final _wait = _k32.lookupFunction<_WaitForSingleObjectC, _WaitForSingleObjectD>(
    'WaitForSingleObject');

final _waitAny = _k32.lookupFunction<_WaitForMultipleC, _WaitForMultipleD>(
    'WaitForMultipleObjects');
final _setEvent = _k32.lookupFunction<_SetEventC, _SetEventD>('SetEvent');

final _resetEvent = _k32.lookupFunction<_SetEventC, _SetEventD>('ResetEvent');

/// An event every isolate of this process shares. Isolates share no memory, so
/// it has a name.
int _event(String kind, {required bool manualReset, required bool set}) {
  final name = 'Local\\dart_tui_${kind}_$pid'.toNativeUtf16();
  try {
    return _k32.lookupFunction<_CreateEventC, _CreateEventD>('CreateEventW')(
        nullptr, manualReset ? 1 : 0, set ? 1 : 0, name);
  } finally {
    calloc.free(name);
  }
}

// How holdWindowsConsoleInput stops the stream from windowsConsoleInput. A
// message to its isolate is too slow: a key typed just after a Program ended
// would still go to the stream, not to the sync prompt that comes next.

/// Set while the stream must take no input, which is how it starts.
final int _holdEvent = _event('hold', manualReset: true, set: true);

/// A lock: the stream looks at the hold and reads as one step. It is an event,
/// not a mutex, because a mutex belongs to a thread.
final int _readLock = _event('read_lock', manualReset: false, set: true);

/// Set while the stream reads a line. A wait on it clears it, so either the
/// stream (when the line is done) or the hold gets it, not both.
final int _lineReadEvent = _event('line_read', manualReset: false, set: false);

bool get _held => _wait(_holdEvent, 0) == _waitObject;

/// The virtual key that types NUL (Ctrl+Space, Ctrl+@) on this keyboard. Its
/// records hold the character 0, like those of a key without a character.
final int _nulKey = DynamicLibrary.open('user32.dll')
        .lookupFunction<_VkKeyScanC, _VkKeyScanD>('VkKeyScanW')(0) &
    0xff;

int? _savedMode;

/// The console mode of a standard handle, or null when it is not a console.
int? _mode(int stdHandle) {
  final mode = calloc<Uint32>();
  try {
    return _getConsoleMode(_getStdHandle(stdHandle), mode) == 0
        ? null
        : mode.value;
  } finally {
    calloc.free(mode);
  }
}

/// The `KEY_EVENT_RECORD` fields the readers need, at record [index].
({bool down, int repeat, int key, int char, int state})? _keyAt(
    Pointer<Uint8> records, int index) {
  final r = records + index * _inputRecordBytes;
  int word(int offset) => r[offset] | r[offset + 1] << 8;
  if (word(0) != _keyEvent) return null;
  return (
    down: (word(4) | word(6)) != 0,
    repeat: word(8),
    key: word(10),
    char: word(14),
    state: word(16),
  );
}

/// The UTF-16 unit record [index] types, or null. A code typed with Alt and
/// the number pad arrives when Alt is released.
({int unit, int count})? _typedAt(Pointer<Uint8> records, int index) {
  final key = _keyAt(records, index);
  if (key == null) return null;
  if (!key.down) {
    return key.key == _altKey && key.char != 0
        ? (unit: key.char, count: 1)
        : null;
  }
  if (key.char == 0 &&
      !(key.state & _ctrlPressed != 0 &&
          (key.key == 0 || key.key == _nulKey))) {
    return null;
  }
  return (unit: key.char, count: key.repeat < 1 ? 1 : key.repeat);
}

/// Whether the console has a character to read within [timeout].
///
/// Sync prompts call it after an `ESC` byte to tell a lone Escape key from the
/// start of a sequence such as `ESC [ A`. The console input handle is also
/// signalled by records that hold no character (key releases, focus, mouse
/// and resize events). Those are removed, so they cannot signal again.
///
/// Returns true off Windows, and when stdin is not a console (a pipe or a
/// file), where a blocking read returns the next byte or the end of input.
bool windowsInputReady(Duration timeout) {
  if (!Platform.isWindows) return true;
  final handle = _getStdHandle(_stdInputHandle);
  final n = calloc<Uint32>();
  final records = calloc<Uint8>(_inputRecordBytes * _recordBatch);
  try {
    final clock = Stopwatch()..start();
    while (true) {
      if (_countInput(handle, n) == 0) return true; // not a console
      if (n.value > 0) {
        if (_peekInput(handle, records, _recordBatch, n) == 0) return true;
        final seen = n.value;
        for (var i = 0; i < seen; i++) {
          if (_typedAt(records, i) != null) return true;
        }
        // None of the peeked records is a character: drop them.
        if (_readInput(handle, records, seen, n) == 0) return true;
        continue;
      }
      final left = timeout.inMilliseconds - clock.elapsedMilliseconds;
      if (left <= 0) return false;
      if (_wait(handle, left) == _waitTimeout) return false;
    }
  } finally {
    calloc.free(records);
    calloc.free(n);
  }
}

/// Reads the console on stdin as UTF-16 and returns it as UTF-8 bytes.
///
/// `dart:io`'s stdin reads the console with `ReadFile`, which has two faults:
///
/// - It converts each UTF-16 unit on its own, so a character outside the
///   Basic Multilingual Plane (an emoji) arrives as two U+FFFD.
/// - A paused `stdin` subscription keeps a read pending. That read takes the
///   next input, which was meant for a sync prompt or a child process.
///
/// This class starts a read only when a key is waiting, so between reads the
/// input stays in the console for whoever reads next.
final class WindowsConsoleInput {
  WindowsConsoleInput._(this._handle, this._canHold);

  /// The console on stdin, or null off Windows or when stdin is a pipe or a
  /// file.
  ///
  /// With [canHold], [holdWindowsConsoleInput] stops this reader.
  static WindowsConsoleInput? open({bool canHold = false}) {
    if (!Platform.isWindows || _mode(_stdInputHandle) == null) return null;
    return WindowsConsoleInput._(_getStdHandle(_stdInputHandle),
        canHold && _holdEvent != 0 && _readLock != 0 && _lineReadEvent != 0);
  }

  final int _handle;
  final bool _canHold;

  /// The first half of a surrogate pair whose second half has not come yet.
  int? _high;

  /// Whether the last [read] returned a line typed in line mode.
  bool readLine = false;

  /// Whether [holdWindowsConsoleInput] ended the last line read.
  bool _lineEnded = false;

  /// The next input: null when nothing came within [timeout] (no limit
  /// without one), and an empty list at the end of input.
  ///
  /// In raw mode it returns the keys typed so far. In line mode it waits for
  /// a key without a limit past [timeout], then lets the console edit and
  /// echo the line until Enter. It returns null when the mode changes between
  /// raw and line mode while it waits, and when [holdWindowsConsoleInput]
  /// stopped it.
  List<int>? read([Duration? timeout]) {
    final n = calloc<Uint32>();
    final records = calloc<Uint8>(_inputRecordBytes * _recordBatch);
    final handles = calloc<IntPtr>(2)
      ..[0] = _handle
      ..[1] = _canHold ? _holdEvent : 0;
    try {
      final clock = Stopwatch()..start();
      final lineMode = _isLineMode;
      _lineEnded = false;
      while (true) {
        if (_canHold) _wait(_readLock, _infinite);
        final List<int>? units;
        try {
          if (_canHold && _held) return null;
          if (_countInput(_handle, n) == 0) return const [];
          if (n.value == 0) {
            units = const [];
          } else {
            if (_isLineMode != lineMode && timeout != null) return null;
            units = _isLineMode ? _line(records, n) : _keys(records, n);
          }
        } finally {
          if (_canHold) _setEvent(_readLock);
        }
        if (_lineEnded) return null;
        if (units == null) return const [];
        if (units.isNotEmpty) {
          final bytes = _encode(units);
          if (bytes.isNotEmpty) return bytes;
          continue;
        }
        var left = _infinite;
        if (timeout != null) {
          left = timeout.inMilliseconds - clock.elapsedMilliseconds;
          if (left <= 0) return null;
        }
        _waitAny(_canHold ? 2 : 1, handles, 0, left);
      }
    } finally {
      calloc.free(handles);
      calloc.free(records);
      calloc.free(n);
    }
  }

  static bool get _isLineMode =>
      (_mode(_stdInputHandle) ?? 0) & _enableLineInput != 0;

  /// Every character in the input buffer now; null when it cannot be read.
  List<int>? _keys(Pointer<Uint8> records, Pointer<Uint32> n) {
    readLine = false;
    final units = <int>[];
    while (_countInput(_handle, n) != 0 && n.value > 0) {
      if (_readInput(_handle, records, _recordBatch, n) == 0) return null;
      for (var i = 0; i < n.value; i++) {
        if (_typedAt(records, i) case (:final unit, :final count)) {
          for (var repeat = 0; repeat < count; repeat++) {
            units.add(unit);
          }
        }
      }
    }
    return units;
  }

  /// A line, once a key has been pressed; null at the end of input (Ctrl+Z at
  /// the start of the line).
  List<int>? _line(Pointer<Uint8> records, Pointer<Uint32> n) {
    if (_peekInput(_handle, records, _recordBatch, n) == 0) return null;
    final seen = n.value;
    var pressed = false;
    for (var i = 0; !pressed && i < seen; i++) {
      pressed = _keyAt(records, i)?.down ?? false;
    }
    if (!pressed) {
      return _readInput(_handle, records, seen, n) == 0 ? null : const [];
    }
    final units = <int>[];
    if (_canHold) _setEvent(_lineReadEvent);
    final buffer = calloc<Uint16>(_lineUnits);
    try {
      do {
        if (_readConsole(_handle, buffer, _lineUnits, n, nullptr) == 0) {
          return null;
        }
        units.addAll(buffer.asTypedList(n.value));
        // Nothing read: Ctrl+C ended the read, and its signal is on its way.
      } while (n.value > 0 && units.last != 0x0a);
    } finally {
      calloc.free(buffer);
      _lineEnded = _canHold && _wait(_lineReadEvent, 0) != _waitObject;
    }
    readLine = true;
    return units.isNotEmpty && units.first == 0x1a ? null : units;
  }

  List<int> _encode(List<int> units) {
    final all = [if (_high case final high?) high, ...units];
    _high = null;
    if (all.isNotEmpty && all.last & 0xfc00 == 0xd800) {
      _high = all.removeLast();
    }
    // An unpaired surrogate becomes U+FFFD.
    return utf8.encode(String.fromCharCodes(all));
  }
}

/// The console on stdin as a byte stream that can replace [stdin], or null
/// off Windows or when stdin is not a console. See [WindowsConsoleInput].
///
/// The reads block the isolate, for at most 50 ms while no key is pressed, so
/// listen in a helper isolate, and in line mode until Enter once the user has
/// started a line. The isolate cannot see a pause meanwhile, so also call
/// [holdWindowsConsoleInput], which works from any isolate.
Stream<List<int>>? windowsConsoleInput() {
  final input = WindowsConsoleInput.open(canHold: true);
  if (input == null) return null;
  late final StreamController<List<int>> controller;
  var running = false;
  void step() {
    if (controller.isPaused || !controller.hasListener) {
      running = false;
      return;
    }
    final bytes = input.read(const Duration(milliseconds: 50));
    if (bytes != null && bytes.isEmpty) {
      unawaited(controller.close());
      return;
    }
    if (bytes != null) controller.add(bytes);
    // After a line, leave time for the pause of a prompt that has its answer.
    Timer(
      bytes != null && input.readLine
          ? const Duration(milliseconds: 5)
          : Duration.zero,
      step,
    );
  }

  void start() {
    if (running) return;
    running = true;
    Timer.run(step);
  }

  controller = StreamController(onListen: start, onResume: start);
  return controller.stream;
}

/// Stops ([hold]) the stream from [windowsConsoleInput] in any isolate from
/// taking input, or lets it go on. No-op off Windows. Only the owner of the
/// process stdin may call it.
///
/// Once a hold returns, the stream takes nothing more. A line the user has
/// started is dropped, because its blocked read would keep the isolate, and so
/// the process, from ending. An Enter key completes that read: the console
/// carries on a cancelled one (`CancelIoEx`), which then takes the next line.
/// If the user presses Enter in the same instant, the added one is left over.
void holdWindowsConsoleInput(bool hold) {
  if (!Platform.isWindows) return;
  if (!hold) {
    _resetEvent(_holdEvent);
    return;
  }
  _setEvent(_holdEvent);
  // A read of keys ends at once. The limit is for a reader that has died.
  final clock = Stopwatch()..start();
  while (clock.elapsedMilliseconds < 1000) {
    if (_wait(_readLock, 1) == _waitObject) {
      _setEvent(_readLock);
      return;
    }
    if (_wait(_lineReadEvent, 0) == _waitObject) _pressEnter();
  }
}

void _pressEnter() {
  final record = calloc<Uint8>(_inputRecordBytes);
  final n = calloc<Uint32>();
  try {
    record[0] = _keyEvent;
    record[4] = 1; // bKeyDown
    record[8] = 1; // wRepeatCount
    record[10] = _enterKey;
    record[14] = 0x0d;
    _writeInput(_getStdHandle(_stdInputHandle), record, 1, n);
  } finally {
    calloc.free(n);
    calloc.free(record);
  }
}

/// Calls [onResize] each time the size of the console window has changed.
/// Windows has no `SIGWINCH`, so this looks at the size ten times a second.
///
/// Returns null off Windows or when stdout is not a console. Cancel the timer
/// to stop.
Timer? watchWindowsConsoleSize(void Function() onResize) {
  if (!Platform.isWindows || _mode(_stdOutputHandle) == null) return null;
  (int, int)? size() {
    try {
      return (stdout.terminalColumns, stdout.terminalLines);
    } on StdoutException {
      return null; // the console is closing
    }
  }

  var last = size();
  return Timer.periodic(const Duration(milliseconds: 100), (_) {
    final now = size();
    if (now == null || now == last) return;
    last = now;
    onResize();
  });
}

/// The input and output modes of the console, or null off Windows or when
/// stdin or stdout is not a console. Pass them to [restoreWindowsConsoleModes].
({int input, int output})? windowsConsoleModes() {
  if (!Platform.isWindows) return null;
  final input = _mode(_stdInputHandle);
  final output = _mode(_stdOutputHandle);
  return input == null || output == null
      ? null
      : (input: input, output: output);
}

/// Sets the console back to [modes], from [windowsConsoleModes], if it differs
/// now. Returns whether it did. For a parent whose child ended without
/// restoring the console.
bool restoreWindowsConsoleModes(({int input, int output}) modes) {
  final now = windowsConsoleModes();
  if (now == null || now == modes) return false;
  final input = _setConsoleMode(_getStdHandle(_stdInputHandle), modes.input);
  final output = _setConsoleMode(_getStdHandle(_stdOutputHandle), modes.output);
  return input != 0 && output != 0;
}

/// Puts the Windows console **input** handle into raw virtual-terminal mode so
/// arrow keys, Esc, Shift+Tab, function keys and the mouse arrive as the escape
/// sequences [TerminalInputDecoder] understands.
///
/// Flipping Dart's `stdin.lineMode`/`echoMode` alone is not enough on Windows:
/// it leaves the console in legacy input mode, where those events never reach
/// the byte stream at all (only plain ASCII does). Enabling
/// `ENABLE_VIRTUAL_TERMINAL_INPUT` is what makes them work; clearing
/// `ENABLE_QUICK_EDIT_MODE` is what lets mouse clicks through instead of being
/// captured as text selection, and clearing `ENABLE_PROCESSED_INPUT` delivers
/// Ctrl+C as a byte (matching Unix raw mode) rather than a console signal.
///
/// It also turns escape sequences on for output when they are off. The Dart VM
/// turns them on at startup and restores the mode at exit, but a child process
/// can turn them off in between.
///
/// No-op on non-Windows platforms or when stdin is not a real console. Call it
/// while entering raw mode; the previous mode is saved for [restoreWindowsVtInput].
void enableWindowsVtInput() {
  if (!Platform.isWindows) return;
  final output = _mode(_stdOutputHandle);
  if (output != null && output & _enableVirtualTerminalProcessing == 0) {
    _setConsoleMode(_getStdHandle(_stdOutputHandle),
        output | _enableVirtualTerminalProcessing);
  }
  final mode = _mode(_stdInputHandle);
  if (mode == null) return; // not a console
  _savedMode ??= mode;
  final next = (mode |
          _enableVirtualTerminalInput |
          _enableExtendedFlags |
          _enableMouseInput) &
      ~(_enableQuickEditMode |
          _enableLineInput |
          _enableEchoInput |
          _enableProcessedInput);
  _setConsoleMode(_getStdHandle(_stdInputHandle), next);
}

/// Restores the console input mode captured by the first [enableWindowsVtInput]
/// call. No-op on non-Windows platforms or if it was never enabled.
void restoreWindowsVtInput() {
  if (!Platform.isWindows) return;
  final saved = _savedMode;
  if (saved == null) return;
  _setConsoleMode(_getStdHandle(_stdInputHandle), saved);
  _savedMode = null;
}
