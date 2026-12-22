import 'dart:io';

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
}
