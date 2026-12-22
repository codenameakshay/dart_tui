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

  // Windows locks the file for a moment while `dart_tui dev` renames over it.
  // `readServiceFile` waits for most of these locks. `InspectorLink` takes
  // three misses in a row for the end of the app.
  test('reads while the writer replaces the file do not miss it three times',
      () async {
    final writer = ServiceFileWriter(root.path);
    await writer.write(Uri.parse('http://127.0.0.1:8100/token=/'));

    final ready = ReceivePort();
    final sendReady = ready.sendPort;
    final rootPath = root.path;
    final stopPath = '${root.path}${Platform.pathSeparator}stop';
    final reader = Isolate.run(() {
      final stop = File(stopPath);
      final file = File(serviceFilePath(rootPath));
      var misses = 0;
      var mostInARow = 0;
      // What reads without the retries run into, for the failure message.
      final errors = <int?, int>{};
      readServiceFile(rootPath);
      sendReady.send(null);
      while (!stop.existsSync()) {
        misses = readServiceFile(rootPath) == null ? misses + 1 : 0;
        if (misses > mostInARow) mostInARow = misses;
        try {
          file.readAsStringSync();
        } on FileSystemException catch (e) {
          errors.update(e.osError?.errorCode, (n) => n + 1, ifAbsent: () => 1);
        }
      }
      return (mostInARow, errors);
    });
    late final (int, Map<int?, int>) result;
    try {
      await ready.first;
      for (var i = 1; i <= 20; i++) {
        await writer.write(Uri.parse('http://127.0.0.1:${8100 + i}/token=/'));
      }
    } finally {
      ready.close();
      File(stopPath).writeAsStringSync('');
      result = await reader;
      await writer.close();
    }
    final (mostInARow, errors) = result;
    expect(mostInARow, lessThan(3),
        reason: 'errors of plain reads, by code: $errors');
  });
}
