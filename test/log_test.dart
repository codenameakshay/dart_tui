import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/testing.dart';
import 'package:test/test.dart';

void main() {
  test('FileLog appends timestamped lines', () async {
    final dir = Directory.systemTemp.createTempSync('log_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/app.log';

    final log = FileLog(path, clock: () => DateTime.utc(2020, 1, 2, 3, 4, 5));
    log('hello');
    log('world');
    await log.close();

    final content = File(path).readAsStringSync();
    expect(content, contains('hello'));
    expect(content, contains('world'));
    expect(content, contains('2020-01-02'));
    expect(content.trim().split('\n'), hasLength(2));
  });

  test('FileLog append mode preserves earlier content', () async {
    final dir = Directory.systemTemp.createTempSync('log_test2');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/app.log';

    var log = FileLog(path);
    log('first');
    await log.close();
    log = FileLog(path);
    log('second');
    await log.close();

    final content = File(path).readAsStringSync();
    expect(content, contains('first'));
    expect(content, contains('second'));
  });

  test('FileLog.none discards silently', () async {
    final log = FileLog.none();
    log('ignored');
    await log.close();
    expect(true, isTrue); // no throw, no file
  });

  group('a file that cannot be opened', () {
    late Directory dir;
    late String path;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('log_test3');
      path = '${dir.path}/missing/app.log';
    });
    tearDown(() => dir.deleteSync(recursive: true));

    /// Runs [body] and returns what it wrote to stderr. An unhandled error
    /// fails the test.
    Future<String> stderrOf(Future<void> Function() body) async {
      final err = _Stderr();
      await IOOverrides.runZoned(body, stderr: () => err);
      return err.sink.text;
    }

    /// Runs [body] in a guarded zone with [stderr] replaced and returns what
    /// was written to stderr along with any unhandled async errors.
    Future<(String, List<Object>)> captureRun(
      Future<void> Function() body, {
      Stdout? stderr,
    }) async {
      final err = _Stderr();
      final errors = <Object>[];
      final done = Completer<void>();
      unawaited(
        runZonedGuarded<Future<void>>(
          () async {
            try {
              await IOOverrides.runZoned(body, stderr: () => stderr ?? err);
              await Future<void>.delayed(const Duration(milliseconds: 20));
            } catch (error, stack) {
              if (!done.isCompleted) done.completeError(error, stack);
            } finally {
              if (!done.isCompleted) done.complete();
            }
          },
          (error, _) => errors.add(error),
        ),
      );
      await done.future;
      return (err.sink.text, errors);
    }

    test('FileLog says so once on stderr, and the app goes on', () async {
      final text = await stderrOf(() async {
        final log = FileLog(path);
        log('first');
        await Future<void>.delayed(const Duration(milliseconds: 100));
        log('second');
        await log.close();
      });
      expect('The log is not written:'.allMatches(text), hasLength(1));
      expect(text, contains(path));
    });

    test('withLogFile says so, and the program runs', () async {
      Model? model;
      final text = await stderrOf(() async {
        model = await Program(options: [
          withInput(null),
          withOutput(CaptureSink()),
          withLogFile(File(path)),
        ]).run(_Ticks());
      });
      expect(model, isA<_Ticks>());
      expect('The log is not written:'.allMatches(text), hasLength(1));
    });

    test('FileLog with no writes reports once and has no unhandled error',
        () async {
      final (text, errors) = await captureRun(() async {
        final log = FileLog(path);
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await log.close();
      });
      expect(errors, isEmpty);
      expect('The log is not written:'.allMatches(text), hasLength(1));
      expect(text, contains(path));
    });

    test('withLogFile with plain mode reports once with no unhandled error',
        () async {
      Model? model;
      final (text, errors) = await captureRun(() async {
        model = await Program(options: [
          withInput(null),
          withOutput(CaptureSink()),
          withPlainMode(),
          withLogFile(File(path)),
        ]).run(_Ticks());
      });
      expect(model, isA<_Ticks>());
      expect(errors, isEmpty);
      expect('The log is not written:'.allMatches(text), hasLength(1));
      expect(text, contains(path));
    });

    test('withLogFile without renderer reports once with no unhandled error',
        () async {
      Model? model;
      final (text, errors) = await captureRun(() async {
        model = await Program(options: [
          withInput(null),
          withOutput(CaptureSink()),
          withoutRenderer(),
          withLogFile(File(path)),
        ]).run(_Ticks());
      });
      expect(model, isA<_Ticks>());
      expect(errors, isEmpty);
      expect('The log is not written:'.allMatches(text), hasLength(1));
      expect(text, contains(path));
    });

    test('valid FileLog after failed one writes lines in order on close',
        () async {
      final goodPath = '${dir.path}/good.log';
      var second = 0;
      DateTime clock() => DateTime.utc(2020, 1, 2, 3, 4, second++);

      final (text, errors) = await captureRun(() async {
        final failed = FileLog(path);
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await failed.close();

        final valid = FileLog(goodPath, clock: clock);
        valid('first');
        valid('second');
        valid('third');
        await valid.close();
      });

      expect(errors, isEmpty);
      expect('The log is not written:'.allMatches(text), hasLength(1));
      expect(
        File(goodPath).readAsStringSync(),
        '[2020-01-02T03:04:00.000Z] first\n'
        '[2020-01-02T03:04:01.000Z] second\n'
        '[2020-01-02T03:04:02.000Z] third\n',
      );
    });

    test('throwing stderr on open failure leaves no unhandled error', () async {
      final (_, errors) = await captureRun(
        () async {
          final log = FileLog(path);
          log('first');
          await Future<void>.delayed(const Duration(milliseconds: 100));
          await log.close();
        },
        stderr: _ThrowingStderr(),
      );
      expect(errors, isEmpty);
    });

    test('failing close future on shutdown leaves no unhandled error',
        () async {
      Model? model;
      final (_, errors) = await captureRun(() async {
        model = await Program(options: [
          withInput(null),
          withOutput(CaptureSink()),
          withoutRenderer(),
          withLogFile(_FailingCloseFile()),
        ]).run(_Ticks());
      });
      expect(model, isA<_Ticks>());
      expect(errors, isEmpty);
    });
  });
}

/// Quits after a while, when the file has failed to open.
final class _Ticks extends Model {
  @override
  Cmd? init() => tick(const Duration(milliseconds: 100), TickMsg.new);
  @override
  (Model, Cmd?) update(Msg msg) => (this, msg is TickMsg ? quit : null);
  @override
  View view() => newView('hi');
}

class _Stderr implements Stdout {
  final sink = CaptureSink();
  @override
  void writeln([Object? object = '']) => sink.writeln(object);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ThrowingStderr implements Stdout {
  @override
  void writeln([Object? object = '']) {
    throw const FileSystemException('broken pipe');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FailingCloseSink implements IOSink {
  @override
  Future<void> get done => Future<void>.value();

  @override
  void add(List<int> data) {}

  @override
  Future<void> close() =>
      Future<void>.error(const FileSystemException('close failed'));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FailingCloseFile implements File {
  @override
  IOSink openWrite({
    FileMode mode = FileMode.write,
    Encoding encoding = utf8,
  }) =>
      _FailingCloseSink();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
