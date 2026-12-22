import 'dart:io';
import 'dart:isolate';

import 'package:dart_tui/src/dev/service_file.dart';
import 'package:test/test.dart';

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('dart_tui_service'));
  tearDown(() => root.deleteSync(recursive: true));

  // Windows does not replace or delete a file that another process has open.
  // `dart_tui devtools` opens this one five times a second.
  test('a reader that has the file open does not lose the address', () async {
    final uri = Uri.parse('http://127.0.0.1:8181/token=/');
    final writer = ServiceFileWriter(root.path);
    await writer.write(null);

    final reader = File(serviceFilePath(root.path)).openSync();
    final written = writer.write(uri);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    reader.closeSync();
    await written;
    expect(readServiceFile(root.path)?.uri, uri);

    final last = File(serviceFilePath(root.path)).openSync();
    final closed = writer.close();
    await Future<void>.delayed(const Duration(milliseconds: 60));
    last.closeSync();
    await closed;
    expect(File(serviceFilePath(root.path)).existsSync(), isFalse);
  });

  // On Windows, opening the file while `dart_tui dev` renames over it briefly
  // hits ERROR_SHARING_VIOLATION; `readServiceFile` must not report it missing.
  test('reading while the writer replaces the file does not miss it', () async {
    final writer = ServiceFileWriter(root.path);
    await writer.write(Uri.parse('http://127.0.0.1:8100/token=/'));

    final ready = ReceivePort();
    final sendReady = ready.sendPort;
    final rootPath = root.path;
    final stopPath = '${root.path}${Platform.pathSeparator}stop';
    final reader = Isolate.run(() {
      final stop = File(stopPath);
      final file = File(serviceFilePath(rootPath));
      var nulls = 0;
      // What a read without the retries runs into, by error code.
      final errors = <int?, int>{};
      readServiceFile(rootPath);
      sendReady.send(null);
      while (!stop.existsSync()) {
        if (readServiceFile(rootPath) == null) nulls++;
        try {
          file.readAsStringSync();
        } on FileSystemException catch (e) {
          errors.update(e.osError?.errorCode, (n) => n + 1, ifAbsent: () => 1);
        }
      }
      return (nulls, errors);
    });
    late final (int, Map<int?, int>) result;
    try {
      await ready.first;
      // Many on Windows, to hit the race. Elsewhere each write runs chmod.
      final writes = Platform.isWindows ? 100 : 15;
      for (var i = 1; i <= writes; i++) {
        await writer.write(Uri.parse('http://127.0.0.1:${8100 + i}/token=/'));
      }
    } finally {
      ready.close();
      File(stopPath).writeAsStringSync('');
      result = await reader;
      await writer.close();
    }
    final (nulls, errors) = result;
    expect(nulls, 0, reason: 'errors of plain reads, by code: $errors');
  });
}
