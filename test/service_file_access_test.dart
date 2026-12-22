@TestOn('windows')
library;

import 'dart:convert';
import 'dart:io';

import 'package:dart_tui/src/dev/service_file.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

/// Who may use the service file on Windows: only the user who runs the app.
void main() {
  final uri = Uri.parse('http://127.0.0.1:8181/token=/');
  final system32 = p.join(Platform.environment['SystemRoot']!, 'System32');
  final icacls = p.join(system32, 'icacls.exe');
  const everyone = '*S-1-1-0:(OI)(CI)F';
  late Directory root;

  Future<ProcessResult> tool(String name, List<String> arguments) =>
      Process.run(name, arguments,
          stdoutEncoding: latin1, stderrEncoding: latin1);

  /// The access rules of [path] in Windows' text form (SDDL).
  String rules(String path) {
    final saved = p.join(root.path, 'saved');
    final result = Process.runSync(icacls, [path, '/save', saved]);
    expect(result.exitCode, 0);
    // UTF-16: the file name on one line, its rules on the next.
    return String.fromCharCodes(
            File(saved).readAsBytesSync().where((byte) => byte != 0))
        .trim()
        .split('\n')
        .last;
  }

  // Protected from inheritance, and one entry: full access for one user.
  final private = matches(RegExp(r'^D:P[A-Z]*\(A;;FA;;;[^;()]+\)$'));

  /// Every file below [root] that is not one of the test's own.
  List<String> leftovers() => [
        for (final entry
            in Directory(p.dirname(serviceFilePath(root.path))).listSync())
          p.basename(entry.path),
      ];

  setUp(() {
    root = Directory.systemTemp.createTempSync('dart_tui_access');
    // A project folder that every user may read and change.
    expect(
        Process.runSync(icacls, [root.path, '/grant', everyone]).exitCode, 0);
  });
  tearDown(() => root.deleteSync(recursive: true));

  test('only the user can open the file, in a folder open to all', () async {
    final writer = ServiceFileWriter(root.path);
    await writer.write(null);
    expect(rules(serviceFilePath(root.path)), private);
    await writer.write(uri);
    final path = serviceFilePath(root.path);
    expect(rules(path), private);
    expect(readServiceFile(root.path)?.uri, uri);
    expect(leftovers(), ['service.json']);

    // The folder's rules do reach another file, and a later change of them
    // does not reach this one.
    final other = File(p.join(p.dirname(path), 'other'))..createSync();
    expect(rules(other.path), contains(';WD)'));
    expect(
        Process.runSync(
            icacls, [root.path, '/grant', '*S-1-5-32-545:(OI)(CI)F']).exitCode,
        0);
    expect(rules(other.path), contains(';BU)'));
    expect(rules(path), private);
    other.deleteSync();

    await writer.close();
    expect(leftovers(), isEmpty);
  });

  test('the token is written after the file is private', () async {
    final tools = <String>[];
    final writer = ServiceFileWriter(root.path, run: (name, arguments) async {
      tools.add(name);
      for (final entry in root.listSync(recursive: true)) {
        if (entry is File && p.basename(entry.path) != 'access') {
          expect(entry.readAsStringSync(), isEmpty);
        }
      }
      return tool(name, arguments);
    });
    await writer.write(uri);
    expect(readServiceFile(root.path)?.uri, uri);
    // Never through PATH.
    expect(tools.map((name) => name.toLowerCase()).toSet(),
        {icacls.toLowerCase(), p.join(system32, 'whoami.exe').toLowerCase()});
    await writer.close();
  });

  group('writes no file when it cannot be private:', () {
    final cases = <String, RunTool>{
      'icacls fails': (name, arguments) async => name == icacls
          ? ProcessResult(0, 5, '', 'Access is denied.')
          : tool(name, arguments),
      // As on a disk without access rules, such as FAT.
      'icacls changes nothing and reports success': (name, arguments) async =>
          name == icacls && !arguments.contains('/save')
              ? ProcessResult(0, 0, '', '')
              : tool(name, arguments),
      'there is no icacls': (name, arguments) =>
          tool(name == icacls ? '$icacls.missing' : name, arguments),
      'whoami does not name the user': (name, arguments) async => name == icacls
          ? tool(name, arguments)
          : ProcessResult(0, 1, '', 'ERROR'),
    };
    cases.forEach((name, run) {
      test(name, () async {
        final writer = ServiceFileWriter(root.path, run: run);
        await writer.write(null);
        await writer.write(uri);
        expect(leftovers(), isEmpty);
        await writer.close();
      });
    });
  });
}
