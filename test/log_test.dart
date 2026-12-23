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
