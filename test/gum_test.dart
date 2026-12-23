import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/testing.dart';
import 'package:test/test.dart';

/// Drives [body] (a gum helper) with the test harness.
TuiTester _drive(Future<Object?> Function() body,
    {List<ProgramOption> options = const []}) {
  final t = TuiTester.run(body, width: 40, height: 10, options: options);
  addTearDown(t.dispose);
  return t;
}

void main() {
  group('filter', () {
    test('empty options returns null immediately', () async {
      expect(await filter(const []), isNull);
    });

    test('typing narrows and enter picks the match', () async {
      final t = _drive(() => filter(['apple', 'banana', 'apricot']));
      await t.type('b'); // only 'banana' matches
      await t.press('enter');
      expect((await t.done()).value, 'banana');
    });

    test('down moves the highlight before enter picks it', () async {
      final t = _drive(() => filter(['apple', 'apricot', 'banana']));
      await t.type('ap'); // apple, apricot
      await t.press('down');
      expectScreen(t.screen, 'test/goldens/gum_filter.txt');
      await t.press('enter');
      expect((await t.done()).value, 'apricot');
    });

    test('esc cancels', () async {
      final t = _drive(() => filter(['a', 'b']));
      await t.press('esc');
      expect((await t.done()).value, isNull);
    });
  });

  group('spin', () {
    test('animates while the task runs and returns its result', () async {
      final task = Completer<int>();
      // No fake clock: a short tick interval and waitFor follow real time.
      final t = _drive(() => spin(task.future, label: 'Working'),
          options: [withTickInterval(const Duration(milliseconds: 5))]);
      final first = t.screen;
      expectScreen(first, 'test/goldens/gum_spin.txt');
      await t.waitFor((screen) => screen != first);
      task.complete(42);
      expect((await t.done()).value, 42);
    });

    test('rethrows the task error', () async {
      final t = _drive(() => spin<int>(Future<int>.error(StateError('boom'))));
      await expectLater(t.done(), throwsStateError);
    });

    test(
      'still raises SIGINT when a tick runs after Ctrl+C',
      () async {
        final dir = Directory.systemTemp.createTempSync('dart_tui_spin_sigint');
        addTearDown(() => dir.deleteSync(recursive: true));
        final script = File('${dir.path}${Platform.pathSeparator}probe.dart')
          ..writeAsStringSync(_spinSigintProbe);
        final packageConfig = (await Isolate.packageConfig)!.toFilePath();
        final process = await Process.start(
          Platform.resolvedExecutable,
          ['--packages=$packageConfig', script.path],
        );
        addTearDown(() => process.kill(ProcessSignal.sigkill));

        final output = StringBuffer();
        final ready = Completer<bool>();
        final stdoutDone = process.stdout
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .forEach((line) {
          output.writeln(line);
          if (line == 'READY' && !ready.isCompleted) ready.complete(true);
        }).whenComplete(() {
          if (!ready.isCompleted) ready.complete(false);
        });
        final errors = process.stderr.transform(utf8.decoder).join();

        if (await ready.future.timeout(const Duration(seconds: 15))) {
          process.stdin.add(const [0x03]);
          await process.stdin.flush();
        }

        final code =
            await process.exitCode.timeout(const Duration(seconds: 15));
        await stdoutDone;
        expect(code, 0, reason: await errors);
        expect(output.toString(), contains('GOT_SIGINT'));
      },
      skip: Platform.isWindows ? 'POSIX signal test' : null,
    );

    test(
      'still delivers SIGINT when the task finishes during teardown',
      () async {
        final dir = Directory.systemTemp
            .createTempSync('dart_tui_spin_teardown_sigint');
        addTearDown(() => dir.deleteSync(recursive: true));
        final script = File('${dir.path}${Platform.pathSeparator}probe.dart')
          ..writeAsStringSync(_spinTeardownSigintProbe);
        final packageConfig = (await Isolate.packageConfig)!.toFilePath();
        final process = await Process.start(
          Platform.resolvedExecutable,
          ['--packages=$packageConfig', script.path],
        );
        addTearDown(() => process.kill(ProcessSignal.sigkill));

        final output = StringBuffer();
        final ready = Completer<bool>();
        final stdoutDone = process.stdout
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .forEach((line) {
          output.writeln(line);
          if (line == 'READY' && !ready.isCompleted) ready.complete(true);
        }).whenComplete(() {
          if (!ready.isCompleted) ready.complete(false);
        });
        final errors = process.stderr.transform(utf8.decoder).join();

        final gotReady =
            await ready.future.timeout(const Duration(seconds: 15));
        if (gotReady) {
          process.kill(ProcessSignal.sigint);
        }

        final code =
            await process.exitCode.timeout(const Duration(seconds: 15));
        await stdoutDone;
        final stderrText = await errors;
        expect(gotReady, isTrue, reason: stderrText);
        expect(
          code,
          -ProcessSignal.sigint.signalNumber,
          reason: 'stdout:\n$output\nstderr:\n$stderrText',
        );
        expect(output.toString(), isNot(contains('SURVIVED')));
      },
      skip: Platform.isWindows ? 'POSIX signal test' : null,
    );

    for (final (name, signal) in [
      ('SIGINT', ProcessSignal.sigint),
      ('SIGTERM', ProcessSignal.sigterm),
    ]) {
      test(
        'delivers real $name once when the app handles it',
        () async {
          final result = await _runSignalProbe(
            _spinHandledSignalProbe,
            signal,
            args: [name.toLowerCase()],
          );
          expect(result.ready, isTrue, reason: result.stderr);
          expect(
            result.exitCode,
            0,
            reason: 'stdout:\n${result.stdout}\nstderr:\n${result.stderr}',
          );
          final lines = LineSplitter.split(result.stdout).toList();
          expect(lines, contains('COUNT=1'));
          expect(lines, contains('VALUE=42'));
        },
        skip: Platform.isWindows ? 'POSIX signal test' : null,
      );
    }

    test(
      'still terminates on real SIGTERM when the app does not handle it',
      () async {
        final result = await _runSignalProbe(
          _spinUnhandledSigtermProbe,
          ProcessSignal.sigterm,
        );
        expect(result.ready, isTrue, reason: result.stderr);
        expect(
          result.exitCode,
          -ProcessSignal.sigterm.signalNumber,
          reason: 'stdout:\n${result.stdout}\nstderr:\n${result.stderr}',
        );
        expect(result.stdout, isNot(contains('SURVIVED')));
      },
      skip: Platform.isWindows ? 'POSIX signal test' : null,
    );

    test(
      'does not signal the parent process group on Ctrl+C over a pipe',
      () async {
        final dir =
            Directory.systemTemp.createTempSync('dart_tui_spin_pipe_sigint');
        addTearDown(() => dir.deleteSync(recursive: true));
        final sep = Platform.pathSeparator;
        final parentScript = File('${dir.path}${sep}parent.dart')
          ..writeAsStringSync(_spinPipeSigintParentProbe);
        final childScript = File('${dir.path}${sep}child.dart')
          ..writeAsStringSync(_spinPipeSigintChildProbe);
        final packageConfig = (await Isolate.packageConfig)!.toFilePath();
        final process = await Process.start(
          Platform.resolvedExecutable,
          [
            '--packages=$packageConfig',
            parentScript.path,
            packageConfig,
            childScript.path,
          ],
        );
        addTearDown(() => process.kill(ProcessSignal.sigkill));

        final stdoutFuture = process.stdout.transform(utf8.decoder).join();
        final stderrFuture = process.stderr.transform(utf8.decoder).join();
        final code =
            await process.exitCode.timeout(const Duration(seconds: 20));
        final out = await stdoutFuture;
        final err = await stderrFuture;
        final reason = 'stdout:\n$out\nstderr:\n$err';

        expect(code, 0, reason: reason);
        final lines = LineSplitter.split(out).toList();
        expect(
          lines,
          contains('CHILD_CODE=${-ProcessSignal.sigint.signalNumber}'),
          reason: reason,
        );
        expect(lines, contains('PARENT_SIGINT=0'), reason: reason);
        expect(lines, isNot(contains('PARENT_GOT_SIGINT')), reason: reason);
      },
      skip: Platform.isWindows ? 'POSIX signal test' : null,
    );
  });

  group('pager', () {
    test('shows the content and exits on q', () async {
      final t = _drive(() => pager('line1\nline2\nline3', height: 5));
      expectScreen(t.screen, 'test/goldens/gum_pager.txt');
      await t.press('q');
      await t.done();
    });
  });

  test('filter goes on after backspace in an empty filter', () async {
    final t = TuiTester.run(() => filter(['main', 'dev branch', 'docs']));
    addTearDown(t.dispose);
    await t.press('backspace');
    await t.type('v b');
    await t.press('enter');
    expect((await t.done()).value, 'dev branch');
  });

  test('Ctrl+C ends the spinner, and spin still gives the result', () async {
    final task = Completer<int>();
    final t = TuiTester.run(() => spin(task.future, label: 'Working'));
    addTearDown(t.dispose);
    await t.waitFor((screen) => screen.contains('Working'));
    await t.press('ctrl+c');
    expect(t.isRunning, isTrue);
    task.complete(42);
    expect((await t.done()).value, 42);
  });

  test('spin waits for its task when the run ends before it', () async {
    final value = spin(
      Future.delayed(const Duration(milliseconds: 100), () => 42),
      options: [
        withInput(null),
        withoutRenderer(),
        withContext(() async {}),
      ],
    );
    expect(await value, 42);
    final failing = spin<int>(
      Future.delayed(
          const Duration(milliseconds: 100), () => throw StateError('late')),
      options: [
        withInput(null),
        withoutRenderer(),
        withContext(() async {}),
      ],
    );
    await expectLater(failing, throwsStateError);
  });
}

const _spinSigintProbe = r'''
import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/testing.dart';

void main() async {
  // Put the child in its own process group so raising SIGINT to pgid 0 stays
  // in this process and never signals the test runner.
  DynamicLibrary.process()
      .lookupFunction<Int32 Function(Int32, Int32), int Function(int, int)>(
        'setpgid',
      )(0, 0);

  final gotSigint = Completer<void>();
  final sigSub = ProcessSignal.sigint.watch().listen((_) {
    if (!gotSigint.isCompleted) gotSigint.complete();
  });

  final task = Completer<int>();
  final quitting = Completer<void>();
  var ready = false;
  var sawCtrlC = false;
  var sawTickAfterCtrlC = false;
  var heldQuit = false;

  final run = spin(
    task.future,
    label: 'Working',
    spinner: const Spinner(
      ['-', r'\'],
      Duration(milliseconds: 5),
    ),
    options: [
      withPlainMode(false),
      withOutput(CaptureSink()),
      withFilter((model, msg) {
        if (!ready && msg is EnvMsg) {
          ready = true;
          stdout.writeln('READY');
        }
        if (msg case KeyPressMsg(key: 'ctrl+c')) {
          sawCtrlC = true;
          return msg;
        }
        if (sawCtrlC && !sawTickAfterCtrlC && msg is QuitMsg) {
          heldQuit = true;
          return null;
        }
        if (sawCtrlC && !sawTickAfterCtrlC && msg is TickMsg) {
          sawTickAfterCtrlC = true;
          return msg;
        }
        if (heldQuit && sawTickAfterCtrlC && msg is TickMsg) {
          if (!quitting.isCompleted) quitting.complete();
          return QuitMsg();
        }
        if (sawTickAfterCtrlC && msg is QuitMsg) {
          if (!quitting.isCompleted) quitting.complete();
          return msg;
        }
        return msg;
      }),
    ],
  );

  await quitting.future;
  await gotSigint.future.timeout(
    const Duration(seconds: 1),
    onTimeout: () {},
  );
  stdout.writeln(gotSigint.isCompleted ? 'GOT_SIGINT' : 'NO_SIGINT');
  task.complete(0);
  await run;
  await sigSub.cancel();
}
''';

const _spinTeardownSigintProbe = r'''
import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/testing.dart';

final class SlowFlushSink implements IOSink {
  SlowFlushSink(this._onFlush);

  final void Function() _onFlush;
  final CaptureSink _inner = CaptureSink();

  @override
  Encoding get encoding => _inner.encoding;
  @override
  set encoding(Encoding value) => _inner.encoding = value;
  @override
  void write(Object? object) => _inner.write(object);
  @override
  void writeln([Object? object = '']) => _inner.writeln(object);
  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) =>
      _inner.writeAll(objects, separator);
  @override
  void writeCharCode(int charCode) => _inner.writeCharCode(charCode);
  @override
  void add(List<int> data) => _inner.add(data);
  @override
  void addError(Object error, [StackTrace? stackTrace]) =>
      _inner.addError(error, stackTrace);
  @override
  Future<void> addStream(Stream<List<int>> stream) => _inner.addStream(stream);

  @override
  Future<void> flush() async {
    _onFlush();
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }

  @override
  Future<void> close() => _inner.close();
  @override
  Future<void> get done => _inner.done;
}

void main() async {
  // Put the child in its own process group so signals stay in this process
  // and never reach the test runner.
  DynamicLibrary.process()
      .lookupFunction<Int32 Function(Int32, Int32), int Function(int, int)>(
        'setpgid',
      )(0, 0);

  final task = Completer<int>();
  var ready = false;

  final value = await spin(
    task.future,
    label: 'Working',
    options: [
      withInput(null),
      withOutput(
        SlowFlushSink(() {
          if (!task.isCompleted) task.complete(99);
        }),
      ),
      withPlainMode(false),
      withFilter((model, msg) {
        if (!ready && msg is EnvMsg) {
          ready = true;
          stdout.writeln('READY');
        }
        return msg;
      }),
    ],
  );
  stdout.writeln('SURVIVED=$value');
}
''';

/// Runs a probe script in a child Dart process, sends [signal] once the child
/// prints `READY`, and returns its readiness, exit code, stdout, and stderr.
Future<({bool ready, int exitCode, String stdout, String stderr})>
    _runSignalProbe(
  String source,
  ProcessSignal signal, {
  List<String> args = const [],
}) async {
  final dir = Directory.systemTemp.createTempSync('dart_tui_spin_signal');
  addTearDown(() => dir.deleteSync(recursive: true));
  final script = File('${dir.path}${Platform.pathSeparator}probe.dart')
    ..writeAsStringSync(source);
  final packageConfig = (await Isolate.packageConfig)!.toFilePath();
  final process = await Process.start(
    Platform.resolvedExecutable,
    ['--packages=$packageConfig', script.path, ...args],
  );
  addTearDown(() => process.kill(ProcessSignal.sigkill));

  final output = StringBuffer();
  final ready = Completer<bool>();
  final stdoutDone = process.stdout
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .forEach((line) {
    output.writeln(line);
    if (line == 'READY' && !ready.isCompleted) ready.complete(true);
  }).whenComplete(() {
    if (!ready.isCompleted) ready.complete(false);
  });
  final errors = process.stderr.transform(utf8.decoder).join();

  final gotReady = await ready.future.timeout(const Duration(seconds: 15));
  if (gotReady) {
    process.kill(signal);
  }

  final code = await process.exitCode.timeout(const Duration(seconds: 15));
  await stdoutDone;
  return (
    ready: gotReady,
    exitCode: code,
    stdout: output.toString(),
    stderr: await errors,
  );
}

const _spinHandledSignalProbe = r'''
import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/testing.dart';

void main(List<String> args) async {
  // Put the child in its own process group so signals stay in this process
  // and never reach the test runner.
  DynamicLibrary.process()
      .lookupFunction<Int32 Function(Int32, Int32), int Function(int, int)>(
        'setpgid',
      )(0, 0);

  final signal =
      args.single == 'sigterm' ? ProcessSignal.sigterm : ProcessSignal.sigint;
  final task = Completer<int>();
  var count = 0;
  final sigSub = signal.watch().listen((_) {
    count++;
    Timer(const Duration(milliseconds: 50), () {
      if (!task.isCompleted) task.complete(42);
    });
  });

  var ready = false;
  final value = await spin(
    task.future,
    label: 'Working',
    options: [
      withInput(null),
      withOutput(CaptureSink()),
      withPlainMode(false),
      withFilter((model, msg) {
        if (!ready && msg is EnvMsg) {
          ready = true;
          stdout.writeln('READY');
        }
        return msg;
      }),
    ],
  );

  // Give any re-sent signal time to arrive before printing the count.
  await Future<void>.delayed(const Duration(milliseconds: 200));
  stdout.writeln('COUNT=$count');
  stdout.writeln('VALUE=$value');
  await sigSub.cancel();
}
''';

const _spinUnhandledSigtermProbe = r'''
import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/testing.dart';

void main() async {
  // Put the child in its own process group so signals stay in this process
  // and never reach the test runner.
  DynamicLibrary.process()
      .lookupFunction<Int32 Function(Int32, Int32), int Function(int, int)>(
        'setpgid',
      )(0, 0);

  final task = Completer<int>();
  var ready = false;

  final value = await spin(
    task.future,
    label: 'Working',
    options: [
      withInput(null),
      withOutput(CaptureSink()),
      withPlainMode(false),
      withFilter((model, msg) {
        if (!ready && msg is EnvMsg) {
          ready = true;
          stdout.writeln('READY');
        }
        return msg;
      }),
    ],
  );
  stdout.writeln('SURVIVED=$value');
}
''';

const _spinPipeSigintParentProbe = r'''
import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

void main(List<String> args) async {
  // Put this parent and its child in their own process group so signals stay
  // inside this test and never reach the test runner.
  final setpgid = DynamicLibrary.process()
      .lookupFunction<Int32 Function(Int32, Int32), int Function(int, int)>(
        'setpgid',
      );
  if (setpgid(0, 0) != 0) {
    throw StateError('setpgid failed');
  }

  var parentSigintCount = 0;
  final sigSub = ProcessSignal.sigint.watch().listen((_) {
    parentSigintCount++;
    stdout.writeln('PARENT_GOT_SIGINT');
  });

  final child = await Process.start(
    Platform.resolvedExecutable,
    ['--packages=${args[0]}', args[1]],
  );

  final ready = Completer<bool>();
  final childOut = child.stdout
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .forEach((line) {
    if (line == 'CHILD_READY' && !ready.isCompleted) ready.complete(true);
  }).whenComplete(() {
    if (!ready.isCompleted) ready.complete(false);
  });
  final childErr = child.stderr.transform(utf8.decoder).join();

  final gotReady = await ready.future.timeout(
    const Duration(seconds: 15),
    onTimeout: () => false,
  );
  if (gotReady) {
    child.stdin.add(const [0x03]);
    await child.stdin.flush();
  } else {
    child.kill(ProcessSignal.sigkill);
  }

  final code = await child.exitCode.timeout(
    const Duration(seconds: 15),
    onTimeout: () {
      child.kill(ProcessSignal.sigkill);
      return -999;
    },
  );
  await childOut;
  final errText = await childErr;
  if (errText.isNotEmpty) stderr.write(errText);
  await Future<void>.delayed(const Duration(milliseconds: 100));
  stdout.writeln('CHILD_CODE=$code');
  stdout.writeln('PARENT_SIGINT=$parentSigintCount');
  await sigSub.cancel();
}
''';

const _spinPipeSigintChildProbe = r'''
import 'dart:async';
import 'dart:io';

import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/testing.dart';

void main() async {
  var ready = false;
  await spin(
    Future<void>.delayed(const Duration(seconds: 30)),
    options: [
      withPlainMode(false),
      withOutput(CaptureSink()),
      withFilter((model, msg) {
        if (!ready && msg is EnvMsg) {
          ready = true;
          stdout.writeln('CHILD_READY');
        }
        return msg;
      }),
    ],
  );
}
''';
