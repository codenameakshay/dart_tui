// The app under test in tool/windows_console_test.py. It runs in a real
// Windows console and writes what it gets to a log file, one event per line.
import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:dart_tui/cli.dart';
import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/src/windows_terminal.dart';
import 'package:dart_tui/testing.dart' show CaptureSink;
import 'package:ffi/ffi.dart';

late final File _log;

/// The command `r` runs: the arguments after `--child`.
List<String> _child = const [];

void log(String line) =>
    _log.writeAsStringSync('$line\n', mode: FileMode.append, flush: true);

Future<void> main(List<String> args) async {
  _log = File(args[0]);
  var rest = args.sublist(2);
  final child = rest.indexOf('--child');
  if (child >= 0) {
    _child = rest.sublist(child + 1);
    rest = rest.sublist(0, child);
  }
  switch (args[1]) {
    case 'program':
      await Program(options: [
        if (rest.contains('alt')) withAltScreen(),
        if (rest.contains('mouse')) withMouseCellMotion(),
        if (rest.contains('cell')) withCellRenderer(),
        if (rest.contains('fixed-size')) withWindowSize(33, 11),
      ]).run(EventModel());
      log('done');
    case 'prompt':
      final value = await _prompt(rest[0], sync: rest[1] == 'sync');
      log('result:$value');
    case 'logger':
      final value = rest[0] == 'sync'
          ? Logger().chooseOneSync('PROMPT', choices: const ['A', 'B'])
          : await Logger().chooseOne('PROMPT', choices: const ['A', 'B']);
      log('result:$value');
    case 'chain':
      // Each step starts raw mode again after the one before it left it.
      log('sync1:${promptSelectSync(const ['A', 'B'], title: 'STEP1')}');
      log('async:${await promptConfirm('STEP2')}');
      log('sync2:${promptInputSync('STEP3')}');
      await Program().run(EventModel());
      log('sync3:${promptConfirmSync('STEP5')}');
    case 'hidden':
      final plain = [withPlainMode()];
      final logger = Logger(environment: const {'ACCESSIBLE': '1'});
      for (final kind in rest) {
        log('$kind:${switch (kind) {
          'async' => await promptInput('ASYNC:', hidden: true, options: plain),
          'sync' => promptInputSync('SYNC:', hidden: true, options: plain),
          'logger' => await logger.prompt('LOGGER:', hidden: true),
          'logger-sync' => logger.promptSync('LOGGERSYNC:', hidden: true),
          _ => throw ArgumentError(kind),
        }}');
      }
    case 'colour':
      // A Logger line in the colours it finds. The log has what they are.
      log('profile:${detectColorProfile().name}');
      Logger().success('COLOURED');
    case 'end':
      final program = Program();
      if (rest[0] == 'kill') {
        Timer(const Duration(milliseconds: 500), program.kill);
      }
      try {
        await program.run(rest[0] == 'kill' ? EventModel() : _Thrower());
      } on StateError catch (error) {
        log('caught:${error.message}');
      }
      log('ended:${rest[0]}');
    case 'type-ahead':
      // The keys of each step are typed while nothing reads.
      Future<void> gap(int n) {
        log('gap$n');
        return Future<void>.delayed(const Duration(seconds: 1));
      }
      log('async:${await promptConfirm('STEP1')}');
      await gap(1);
      log('sync:${promptConfirmSync('STEP2')}');
      await gap(2);
      await Program().run(EventModel());
      await gap(3);
      log('async:${await promptConfirm('STEP4')}');
    case 'handover':
      // The test answers the sync prompt as soon as the async one is done.
      for (var i = 0; i < 20; i++) {
        log('async$i:${await promptConfirm('ASYNC$i')}');
        log('sync$i:${promptConfirmSync('SYNC$i')}');
      }
    case 'instant':
      // The program is over before its stdin reader has started.
      await Program().run(_Instant());
      log('sync:${promptConfirmSync('STEP')}');
    case 'plain':
      final plain = [withPlainMode()];
      log('async:${await promptInput('FIRST:', options: plain)}');
      log('sync:${promptInputSync('SECOND:', options: plain)}');
    case 'cooked-quit':
      // Line mode: a half-typed line must not keep the process alive.
      final program = Program(options: [withoutRenderer()]);
      Timer(const Duration(seconds: 2), program.quit);
      await program.run(EventModel());
      log('done');
      if (rest.contains('then-sync')) {
        log('sync:${promptInputSync('NEXT:', options: [withPlainMode()])}');
      }
    case 'slow-close':
      // Keys typed while the renderer closes belong to the next prompt.
      final program = Program(options: [
        withOutput(_SlowCloseSink()),
        if (rest.contains('alt')) withAltScreen(),
      ]);
      if (rest.contains('kill')) {
        Timer(const Duration(seconds: 1), program.kill);
      }
      try {
        await program.run(EventModel());
      } on StateError {
        log('caught');
      }
      log('sync:${promptConfirmSync('STEP')}');
    case 'release':
      final program = Program();
      final done = program.run(EventModel());
      await Future<void>.delayed(const Duration(milliseconds: 500));
      await program.releaseTerminal();
      await program.releaseTerminal(); // twice: input must still come back
      log('released');
      // With nothing else pending, the process must wait, not end.
      if (rest.contains('idle')) await Completer<void>().future;
      await Future<void>.delayed(const Duration(seconds: 1));
      log('restored');
      await program.restoreTerminal();
      await done;
      log('done');
    case 'plain-paste':
      // A busy main isolate, so its pauses come late.
      final busy = Timer.periodic(const Duration(milliseconds: 1),
          (_) => sleep(const Duration(milliseconds: 20)));
      final plain = [withPlainMode()];
      log('async:${await promptInput('FIRST:', options: plain)}');
      log('sync:${promptInputSync('SECOND:', options: plain)}');
      busy.cancel();
    case 'overridden-stdin':
      final fake = _FakeStdin(['Ada\n']);
      IOOverrides.runZoned(
        () {
          final answer = promptInputSync(
            'Name',
            options: [withPlainMode(), withOutput(CaptureSink())],
          );
          log('answer:$answer');
          final sw = Stopwatch()..start();
          final ready = windowsInputReady(const Duration(seconds: 2));
          log('ready:$ready:${sw.elapsedMilliseconds}');
        },
        stdin: () => fake,
      );
      final emptyFake = _FakeStdin([]);
      IOOverrides.runZoned(
        () {
          final empty = promptInputSync(
            'Name',
            options: [withPlainMode(), withOutput(CaptureSink())],
          );
          log('empty:$empty');
        },
        stdin: () => emptyFake,
      );
    case 'line-no-processed':
      _withInputMode(
        (mode) => (mode | _enableLineInput) & ~_enableProcessedInput,
        () {
          final input = WindowsConsoleInput.open()!;
          log('ready');
          final bytes = input.read(const Duration(seconds: 3));
          log('bytes:${bytes == null ? 'null' : bytes.join(',')}');
          log('readLine:${input.readLine}');
        },
      );
    case 'long-line':
      final plain = [withPlainMode()];
      final a = await promptInput('L1:', options: plain);
      log(
        'async:${a?.length}:'
        '${a?.runes.where((r) => r == 0x1f44d).length}:'
        '${a?.contains('\uFFFD')}',
      );
      final s = promptInputSync('L2:', options: plain);
      log(
        'sync:${s?.length}:'
        '${s?.runes.where((r) => r == 0x1f44d).length}:'
        '${s?.contains('\uFFFD')}',
      );
    case 'dead-reader':
      holdWindowsConsoleInput(false);
      final ready = ReceivePort();
      final isolate = await Isolate.spawn(_deadReaderEntry, ready.sendPort);
      try {
        await ready.first;
      } finally {
        ready.close();
      }
      log('spawned');
      await Future<void>.delayed(const Duration(milliseconds: 250));
      isolate.kill(priority: Isolate.immediate);
      holdWindowsConsoleInput(true);
      log('hold1:done');
      final sw = Stopwatch()..start();
      holdWindowsConsoleInput(true);
      log('hold2:${sw.elapsedMilliseconds}');
      holdWindowsConsoleInput(false);
      final next = WindowsConsoleInput.open(canHold: true)!;
      log('next-ready');
      final got = next.read(const Duration(seconds: 3));
      log('next:${got == null ? 'null' : utf8.decode(got).trim()}');
      holdWindowsConsoleInput(true);
    case 'held-spin':
      holdWindowsConsoleInput(true);
      final before = _processCpuMs();
      final sub = windowsConsoleInput()!.listen((_) {});
      await Future<void>.delayed(const Duration(milliseconds: 250));
      await sub.cancel();
      final cpuMs = _processCpuMs() - before;
      log('cpu:$cpuMs');
    case 'input-ready-flood':
      enableWindowsVtInput();
      try {
        log('ready');
        await Future<void>.delayed(const Duration(milliseconds: 80));
        final sw = Stopwatch()..start();
        final ready = windowsInputReady(const Duration(milliseconds: 50));
        log('result:$ready:${sw.elapsedMilliseconds}');
      } finally {
        restoreWindowsVtInput();
      }
    case 'raw-flood':
      enableWindowsVtInput();
      holdWindowsConsoleInput(false);
      try {
        final input = WindowsConsoleInput.open(canHold: true)!;
        log('ready');
        await Future<void>.delayed(const Duration(milliseconds: 80));
        final sw = Stopwatch()..start();
        final bytes = input.read(const Duration(milliseconds: 50));
        log('result:${bytes == null ? 'null' : bytes.length}:${sw.elapsedMilliseconds}');
      } finally {
        holdWindowsConsoleInput(true);
        restoreWindowsVtInput();
      }
    case 'raw-records':
      _withInputMode(
        (mode) =>
            mode &
            ~(_enableVirtualTerminalInput |
                _enableLineInput |
                _enableEchoInput |
                _enableProcessedInput),
        () {
          final input = WindowsConsoleInput.open()!;
          log('step1');
          final b1 = input.read(const Duration(seconds: 3));
          log('s1:${b1 == null ? 'null' : b1.join(',')}');
          log('step2');
          final b2 = input.read(const Duration(seconds: 3));
          log('s2:${b2 == null ? 'null' : utf8.decode(b2)}');
          log('step3a');
          final b3a = input.read(const Duration(milliseconds: 200));
          log('s3a:${b3a == null ? 'null' : b3a.join(',')}');
          log('step3b');
          final b3b = input.read(const Duration(seconds: 3));
          log('s3b:${b3b == null ? 'null' : _hex(utf8.decode(b3b))}');
          log('step4');
          final b4 = input.read(const Duration(seconds: 3));
          log('s4:${b4 == null ? 'null' : _hex(utf8.decode(b4))}');
        },
      );
    default:
      throw ArgumentError(args[1]);
  }
}

Future<Object?> _prompt(String kind, {required bool sync}) async {
  const choices = ['A', 'B', 'C'];
  return switch (kind) {
    'select' => sync
        ? promptSelectSync(choices, title: 'PROMPT')
        : await promptSelect(choices, title: 'PROMPT'),
    'multi' => sync
        ? promptMultiSelectSync(choices, title: 'PROMPT')
        : await promptMultiSelect(choices, title: 'PROMPT'),
    'confirm' =>
      sync ? promptConfirmSync('PROMPT') : await promptConfirm('PROMPT'),
    'input' => sync ? promptInputSync('PROMPT') : await promptInput('PROMPT'),
    'hidden' => sync
        ? promptInputSync('PROMPT', hidden: true)
        : await promptInput('PROMPT', hidden: true),
    _ => throw ArgumentError(kind),
  };
}

final class _Instant extends EventModel {
  @override
  Cmd? init() => () => quit();
}

final class _Thrower extends EventModel {
  @override
  (Model, Cmd?) update(Msg msg) => throw StateError('boom');
}

final class _ExecDone extends Msg {
  _ExecDone(this.code);
  final int code;
}

/// Logs every event. `q` and Ctrl+C quit, `x` throws, `e` calls exit(7), and
/// `r` runs a child process.
final class EventModel extends Model {
  EventModel([this.count = 0, this.size = '']);

  final int count;
  final String size;

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case WindowSizeMsg():
        log('size:${msg.width}x${msg.height}');
        return (EventModel(count, '${msg.width}x${msg.height}'), null);
      case PasteMsg():
        log('paste:${_hex(msg.content)}');
      case _ExecDone():
        log('exec:${msg.code}');
        return (EventModel(count + 1, size), null);
      case MouseMsg():
        log('${msg.runtimeType}:${msg.mouse}');
      case KeyMsg():
        log('key:${msg.key}:${_hex(msg.keyEvent.text)}');
        switch (msg.key) {
          case 'q' || 'ctrl+c':
            return (this, () => quit());
          case 'x':
            throw StateError('boom');
          case 'e':
            exit(7);
          case 'r':
            return (
              this,
              execProcess(_child.first, _child.sublist(1),
                  onExit: _ExecDone.new),
            );
        }
        return (EventModel(count + 1, size), null);
      default:
    }
    return (this, null);
  }

  @override
  View view() => newView('READY count=$count size=$size \u00e9\u4e16');
}

String _hex(String text) =>
    text.runes.map((rune) => rune.toRadixString(16)).join(',');

final class _SlowCloseSink implements IOSink {
  @override
  void write(Object? object) {
    stdout.write(object);
    if ('$object'.contains('\x1b[?2004l')) {
      log('closing');
      sleep(const Duration(milliseconds: 500));
    }
  }

  @override
  void writeln([Object? object = '']) => write('$object\n');

  @override
  Future<void> flush() => stdout.flush();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeStdin implements Stdin {
  _FakeStdin(this._lines);

  final List<String> _lines;

  @override
  bool get hasTerminal => false;

  @override
  String? readLineSync({
    Encoding encoding = systemEncoding,
    bool retainNewlines = false,
  }) =>
      _lines.isEmpty ? null : _lines.removeAt(0);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void _deadReaderEntry(SendPort port) {
  final input = WindowsConsoleInput.open(canHold: true)!;
  port.send('ready');
  input.read();
}

const int _stdInputHandle = 0xFFFFFFF6; // (DWORD)-10
const int _enableProcessedInput = 0x0001;
const int _enableLineInput = 0x0002;
const int _enableEchoInput = 0x0004;
const int _enableVirtualTerminalInput = 0x0200;

typedef _GetStdHandleC = IntPtr Function(Uint32);
typedef _GetStdHandleD = int Function(int);
typedef _GetConsoleModeC = Int32 Function(IntPtr, Pointer<Uint32>);
typedef _GetConsoleModeD = int Function(int, Pointer<Uint32>);
typedef _SetConsoleModeC = Int32 Function(IntPtr, Uint32);
typedef _SetConsoleModeD = int Function(int, int);
typedef _GetCurrentProcessC = IntPtr Function();
typedef _GetCurrentProcessD = int Function();
typedef _GetProcessTimesC = Int32 Function(
  IntPtr,
  Pointer<Uint64>,
  Pointer<Uint64>,
  Pointer<Uint64>,
  Pointer<Uint64>,
);
typedef _GetProcessTimesD = int Function(
  int,
  Pointer<Uint64>,
  Pointer<Uint64>,
  Pointer<Uint64>,
  Pointer<Uint64>,
);

final DynamicLibrary _k32 = DynamicLibrary.open('kernel32.dll');
final _getStdHandle =
    _k32.lookupFunction<_GetStdHandleC, _GetStdHandleD>('GetStdHandle');
final _getConsoleMode =
    _k32.lookupFunction<_GetConsoleModeC, _GetConsoleModeD>('GetConsoleMode');
final _setConsoleMode =
    _k32.lookupFunction<_SetConsoleModeC, _SetConsoleModeD>('SetConsoleMode');
final _getCurrentProcess =
    _k32.lookupFunction<_GetCurrentProcessC, _GetCurrentProcessD>(
        'GetCurrentProcess');
final _getProcessTimes = _k32
    .lookupFunction<_GetProcessTimesC, _GetProcessTimesD>('GetProcessTimes');

int _getInputMode() {
  final mode = calloc<Uint32>();
  try {
    if (_getConsoleMode(_getStdHandle(_stdInputHandle), mode) == 0) {
      throw StateError('GetConsoleMode failed');
    }
    return mode.value;
  } finally {
    calloc.free(mode);
  }
}

void _setInputMode(int mode) {
  if (_setConsoleMode(_getStdHandle(_stdInputHandle), mode) == 0) {
    throw StateError('SetConsoleMode failed');
  }
}

void _withInputMode(int Function(int mode) transform, void Function() body) {
  final saved = _getInputMode();
  _setInputMode(transform(saved));
  try {
    body();
  } finally {
    _setInputMode(saved);
  }
}

int _processCpuMs() {
  final times = calloc<Uint64>(4);
  try {
    if (_getProcessTimes(
          _getCurrentProcess(),
          times,
          times + 1,
          times + 2,
          times + 3,
        ) ==
        0) {
      throw StateError('GetProcessTimes failed');
    }
    return (times[2] + times[3]) ~/ 10000;
  } finally {
    calloc.free(times);
  }
}
