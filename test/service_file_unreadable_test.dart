import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:dart_tui/cli.dart';
import 'package:dart_tui/src/dev/devtools.dart';
import 'package:dart_tui/src/dev/service_file.dart';
import 'package:dart_tui/testing.dart' show CaptureSink;
import 'package:ffi/ffi.dart';
import 'package:test/test.dart';

/// A service file that is there but cannot be opened: Windows has it locked,
/// or it is another user's.
void main() {
  final uri = Uri.parse('http://127.0.0.1:8181/token=/');
  late Directory root;
  late String path;

  setUp(() {
    root = Directory.systemTemp.createTempSync('dart_tui_unreadable');
    path = serviceFilePath(root.path);
    File(path).parent.createSync(recursive: true);
  });
  tearDown(() => root.deleteSync(recursive: true));

  /// Runs `dart_tui devtools` and returns its exit code and error output.
  Future<(int?, String)> devtools() async {
    final err = CaptureSink();
    final runner = CliRunner<int>('dart_tui', 'Test.',
        logger: Logger(stdout: CaptureSink(), stderr: err))
      ..addCommand(DevtoolsCommand(root: root.path));
    return (await runner.run(['--plain', 'devtools']), err.text);
  }

  test('devtools without a file says how to start the app first', () async {
    final (code, text) = await devtools();
    expect(code, 64);
    final lines = text.trim().split('\n');
    expect(lines.first, contains('is missing'));
    expect(text, contains('  dart_tui dev\n'));
    // What to do on a drive without file permissions comes last, and is short.
    expect(lines[lines.length - 2], contains('without file permissions'));
    expect(lines.last, contains('dart run --enable-vm-service'));
  });

  test("devtools does not call another user's file missing", () async {
    final file = File(path)..writeAsStringSync('{}');
    var why = 'root can read every file';
    if (Platform.isWindows) {
      final system32 = '${Platform.environment['SystemRoot']}\\System32';
      void icacls(List<String> arguments) => expect(
          Process.runSync('$system32\\icacls.exe', [path, ...arguments])
              .exitCode,
          0);
      // Only the system may open it. Read the rules back, so that the skip
      // below cannot hide that they were not set.
      icacls(['/inheritance:r', '/grant:r', '*S-1-5-18:F']);
      final saved = File('${root.path}\\saved');
      icacls(['/save', saved.path]);
      final rules =
          String.fromCharCodes(Uint16List.sublistView(saved.readAsBytesSync()))
              .trim()
              .split('\n')
              .last;
      expect(rules, matches(r'^D:P(AR|AI)*\(A;;FA;;;SY\)(S:.*)?$'));
      final privileges =
          '${Process.runSync('$system32\\whoami.exe', ['/priv']).stdout}'
              .split('\n')
              .where((line) => line.startsWith('SeBackupPrivilege'))
              .map((line) => line.trim().replaceAll(RegExp(' +'), ' '));
      why = 'this user can read a file that only the system may open '
          '(rules: $rules; backup privilege: '
          '${privileges.firstOrNull ?? 'none'})';
    } else {
      expect(Process.runSync('chmod', ['000', path]).exitCode, 0);
    }
    try {
      file.readAsStringSync();
      markTestSkipped(why);
      return;
    } on FileSystemException {
      // As intended.
    }
    final (code, text) = await devtools();
    expect(code, 77);
    expect(text, contains('You may not read'));
    expect(text, isNot(contains('missing')));
  });

  group('locked by Windows', () {
    test('devtools says so, and not that the user may not read it', () async {
      File(path).writeAsStringSync('{}');
      final unlock = _lock(path);
      try {
        final (code, text) = await devtools();
        expect(code, 69);
        expect(text, contains('locked'));
        expect(text, isNot(contains('may not read')));
        expect(text, isNot(contains('missing')));
      } finally {
        unlock();
      }
    });

    test('close still deletes the file of this run', () async {
      final writer = ServiceFileWriter(root.path);
      await writer.write(uri);
      final unlock = _lock(path);
      // Longer than readServiceFile waits.
      final closed = writer.close();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      unlock();
      await closed;
      expect(File(path).existsSync(), isFalse);
    });

    test('close leaves the file of another run', () async {
      final first = ServiceFileWriter(root.path);
      final second = ServiceFileWriter(root.path);
      await first.write(uri);
      await second.write(uri);
      final unlock = _lock(path);
      final closed = first.close();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      unlock();
      await closed;
      expect(readServiceFile(root.path)?.uri, uri);
      await second.close();
    });

    test('close gives up on a lock that stays', () async {
      final writer = ServiceFileWriter(root.path);
      await writer.write(uri);
      final unlock = _lock(path);
      final clock = Stopwatch()..start();
      await writer.close();
      unlock();
      expect(clock.elapsedMilliseconds, lessThan(2000));
      expect(File(path).existsSync(), isTrue);
    });
  }, skip: Platform.isWindows ? false : 'only Windows locks files');
}

/// Opens [path] so that nobody else can, and returns what closes it.
void Function() _lock(String path) {
  final k32 = DynamicLibrary.open('kernel32.dll');
  final open = k32.lookupFunction<
      IntPtr Function(Pointer<Utf16>, Uint32, Uint32, Pointer<Void>, Uint32,
          Uint32, IntPtr),
      int Function(Pointer<Utf16>, int, int, Pointer<Void>, int, int,
          int)>('CreateFileW');
  final close = k32
      .lookupFunction<Int32 Function(IntPtr), int Function(int)>('CloseHandle');
  final name = path.toNativeUtf16();
  // GENERIC_READ, shared with nobody, OPEN_EXISTING.
  final handle = open(name, 0x80000000, 0, nullptr, 3, 0, 0);
  calloc.free(name);
  if (handle == -1) throw StateError('could not lock $path');
  return () => close(handle);
}
