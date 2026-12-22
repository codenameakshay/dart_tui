@TestOn('windows')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dart_tui/src/dev/service_file.dart';
import 'package:dart_tui/src/dev/windows_private_file.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

/// Who may use the service file on Windows: only the user who runs the app.
void main() {
  final uri = Uri.parse('http://127.0.0.1:8181/token=/');
  final system32 = p.join(Platform.environment['SystemRoot']!, 'System32');
  final icacls = p.join(system32, 'icacls.exe');
  late Directory root;

  void setRules(String path, List<String> arguments) =>
      expect(Process.runSync(icacls, [path, ...arguments]).exitCode, 0);

  final sid = RegExp(r'"(S-1-[0-9-]+)"\s*$').firstMatch('${Process.runSync(
    p.join(system32, 'whoami.exe'),
    ['/user', '/fo', 'csv', '/nh'],
    stdoutEncoding: latin1,
  ).stdout}')![1]!;
  // Windows writes the built-in Administrator as LA.
  final user = sid.startsWith('S-1-5-21-') && sid.endsWith('-500') ? 'LA' : sid;

  /// The access rules of [path] in Windows' text form (SDDL), read by a tool
  /// that shares no code with the writer.
  String rules(String path) {
    final saved = File(p.join(root.path, 'saved'));
    // icacls takes a leading slash for an option.
    setRules(p.normalize(p.absolute(path)), ['/save', saved.path]);
    // UTF-16: the file name on one line, its rules on the next.
    final units = Uint16List.sublistView(saved.readAsBytesSync());
    saved.deleteSync();
    return String.fromCharCodes(units).trim().split('\n').last;
  }

  // Protected from inheritance (P), and one entry: full access for the user.
  // An integrity label (S:) can follow; it gives nobody access.
  final private = matches(
      RegExp(r'^D:P(AR|AI)*\(A;;FA;;;' + RegExp.escape(user) + r'\)(S:.*)?$'));

  /// The names in the service file's directory.
  List<String> names([String? project]) => [
        for (final entry
            in Directory(p.dirname(serviceFilePath(project ?? root.path)))
                .listSync())
          p.basename(entry.path),
      ];

  setUp(() {
    root = Directory.systemTemp.createTempSync('dart_tui_access');
    // A project folder that every user may read and change.
    setRules(root.path, ['/grant', '*S-1-1-0:(OI)(CI)F']);
  });
  tearDown(() => root.deleteSync(recursive: true));

  test('only the user can open the file, in a folder open to all', () async {
    final path = serviceFilePath(root.path);
    final writer = ServiceFileWriter(root.path);
    await writer.write(null);
    expect(rules(path), private);
    await writer.write(uri);
    expect(rules(path), private);
    expect(readServiceFile(root.path)?.uri, uri);
    expect(names(), ['service.json']);

    // The folder's rules reach another file, and a change of them too. They do
    // not reach this one.
    final other = File(p.join(p.dirname(path), 'other'))..createSync();
    expect(rules(other.path), contains(';WD)'));
    expect(rules(other.path), isNot(contains(';BG)')));
    setRules(root.path, ['/grant', '*S-1-5-32-546:(OI)(CI)F']);
    expect(rules(other.path), contains(';BG)'));
    expect(rules(path), private);
    other.deleteSync();

    await writer.close();
    expect(names(), isEmpty);
  });

  test('the user owns the file, also in an elevated process', () async {
    final writer = ServiceFileWriter(root.path);
    await writer.write(uri);
    final result = Process.runSync(
        p.join(system32, 'WindowsPowerShell', 'v1.0', 'powershell.exe'), [
      '-NoProfile',
      '-Command',
      // Not Get-Acl: started from PowerShell 7, as in hosted CI, Windows
      // PowerShell cannot load the module it is in.
      "[IO.File]::GetAccessControl('${serviceFilePath(root.path)}')"
          '.GetOwner([Security.Principal.SecurityIdentifier]).Value; '
          r'$me = [Security.Principal.WindowsIdentity]::GetCurrent(); '
          r'$me.Owner.Value; '
          r'([Security.Principal.WindowsPrincipal]$me)'
          '.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)',
    ]);
    final lines = '${result.stdout}'.trim().split(RegExp(r'\r?\n'));
    // This proves something only where new files belong to someone else by
    // default, as they can in an elevated process. So the log says who.
    print('service.json: owner ${lines.first}, user $sid; '
        'default owner, elevated: ${lines.skip(1).join(', ')}');
    expect(lines, [sid, startsWith('S-1-'), anyOf('True', 'False')],
        reason: '${result.stderr}');
    await writer.close();
  });

  test('replaces a file that was open to all', () async {
    final path = serviceFilePath(root.path);
    File(path)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('{"session":"old","uri":null}');
    expect(rules(path), contains(';WD)'));
    final writer = ServiceFileWriter(root.path);
    await writer.write(uri);
    expect(rules(path), private);
    expect(readServiceFile(root.path)?.uri, uri);
    await writer.close();
  });

  test('the file is private before it has its final name', () async {
    var seen = 0;
    final writer = ServiceFileWriter(root.path, writePrivate: (path, bytes) {
      expect(names(), everyElement('service.json'));
      expect(writePrivateWindowsFile(path, bytes), isTrue);
      expect(rules(path), private);
      expect(File(path).readAsBytesSync(), bytes);
      seen++;
      return true;
    });
    await writer.write(null);
    await writer.write(uri);
    expect(seen, 2);
    await writer.close();
  });

  test('accepts a folder with an integrity label', () async {
    setRules(root.path, ['/setintegritylevel', '(OI)(CI)Low']);
    final writer = ServiceFileWriter(root.path);
    await writer.write(uri);
    expect(readServiceFile(root.path)?.uri, uri);
    expect(rules(serviceFilePath(root.path)), private);
    await writer.close();
  });

  test('works with unusual and long paths', () async {
    var near = root.path;
    while (near.length < 200) {
      near = p.join(near, 'a' * 10);
    }
    // service.json stays below 260 characters; the new file does not.
    near = p.join(near, 'b' * (218 - near.length));
    final slashes = p.join(root.path, 'slash').replaceAll(r'\', '/');
    // A path without a drive is on the drive of the current directory. In
    // hosted CI that is not the drive of the temporary directory.
    final sameDrive = p.rootPrefix(p.current).toLowerCase() ==
        p.rootPrefix(root.path).toLowerCase();
    for (final project in [
      p.join(root.path, 'with spaces & more'),
      p.join(root.path, 'caf\u00e9_\u65e5\u672c\u8a9e'),
      sameDrive ? slashes.substring(2) : slashes,
      near,
    ]) {
      expect(p.isWithin(root.path, p.normalize(p.absolute(project))), isTrue,
          reason: project);
      Directory(project).createSync(recursive: true);
      final writer = ServiceFileWriter(project);
      await writer.write(uri);
      expect(readServiceFile(project)?.uri, uri, reason: project);
      expect(rules(serviceFilePath(project)), private, reason: project);
      expect(names(project), ['service.json'], reason: project);
      await writer.close();
    }
  });

  group('writes no token', () {
    final bytes = utf8.encode('token');

    test('where the access rules are ignored', () {
      // As a FAT disk does, this device takes the rules and does not keep them.
      expect(writePrivateWindowsFile(r'\\.\NUL', bytes), isFalse);
    });

    test('to a file or a link that is already there', () {
      final planted = File(p.join(root.path, 'planted'))
        ..writeAsStringSync('planted');
      expect(writePrivateWindowsFile(planted.path, bytes), isFalse);
      expect(planted.readAsStringSync(), 'planted');
      final junction = p.join(root.path, 'junction');
      expect(
          Process.runSync(p.join(system32, 'cmd.exe'),
              ['/c', 'mklink', '/J', junction, root.path]).exitCode,
          0);
      expect(writePrivateWindowsFile(junction, bytes), isFalse);
      Directory(junction).deleteSync();
    });

    test('in a folder that is not there', () {
      expect(writePrivateWindowsFile(p.join(root.path, 'no', 'file'), bytes),
          isFalse);
    });

    test('and leaves no file when the file cannot be private', () async {
      final writer = ServiceFileWriter(root.path, writePrivate: (path, bytes) {
        File(path).createSync(); // as on a disk without access rules
        return false;
      });
      await writer.write(null);
      await writer.write(uri);
      expect(names(), isEmpty);
      await writer.close();
    });
  });

  test('frees what it takes', () {
    // 2000 writes leak at least 2000 handles if one is not closed.
    int handles() => int.parse('${Process.runSync(
          p.join(system32, 'WindowsPowerShell', 'v1.0', 'powershell.exe'),
          ['-NoProfile', '-Command', '(Get-Process -Id $pid).HandleCount'],
        ).stdout}'
            .trim());
    final before = handles();
    for (var i = 0; i < 2000; i++) {
      final path = p.join(root.path, 'f');
      expect(writePrivateWindowsFile(path, Uint8List(10)), isTrue);
      expect(writePrivateWindowsFile(path, Uint8List(10)), isFalse);
      File(path).deleteSync();
    }
    expect(handles() - before, lessThan(200));
  });
}
