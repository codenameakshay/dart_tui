@TestOn('windows')
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pubgrade/src/tools.dart';
import 'package:test/test.dart';

void main() {
  // flutter.bat starts Dart, which starts pub. A stop while that happens must
  // not leave the last one behind.
  test('a stop also ends a child that starts at that moment', () async {
    final root = Directory.systemTemp.createTempSync('pubgrade_tools_');
    addTearDown(() => root.deleteSync(recursive: true));
    // The number of pings marks the children of this test.
    final mark = '-n ${40 + pid % 50} 127.0.0.1';
    final bat = File(p.join(root.path, 'tool.bat'))
      ..writeAsStringSync('@echo off\r\n'
          'for /L %%i in (1,1,1000) do start /b ping $mark >nul\r\n'
          'ping $mark >nul\r\n');
    final cancel = Cancel();
    final run = runTool(bat.path, const [],
        workingDirectory: root.path, cancel: cancel);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    cancel.request();
    await run;
    final left = await Process.run('powershell', [
      '-NoProfile',
      '-Command',
      'Get-CimInstance Win32_Process -Filter "Name=\'PING.EXE\'" | '
          "Where-Object { \$_.CommandLine -match '$mark' } | "
          r'ForEach-Object { $_.ProcessId }',
    ]);
    final ids =
        '${left.stdout}'.split(RegExp(r'\s+')).map(int.tryParse).nonNulls;
    ids.forEach(Process.killPid);
    expect(ids, isEmpty);
  });

  // fvm's flutter.bat is in the project folder, and cmd.exe runs it.
  test('runs a batch file in a folder with any name', () async {
    final root = Directory.systemTemp.createTempSync('pubgrade_tools_');
    addTearDown(() => root.deleteSync(recursive: true));
    for (final name in ['a & b', 'a&b', '(old)', 'a^b', 'a=b;c,d', 'a@ b']) {
      final bat = File(p.join(root.path, name, '.fvm', 'flutter.bat'))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('@echo ran %1\r\n');
      Directory(p.join(root.path, name, 'packages')).createSync();
      for (final from in ['', 'packages']) {
        final result = await runTool(bat.path, const ['pub'],
            workingDirectory: p.join(root.path, name, from));
        expect(result.lines, ['ran pub'], reason: '$name $from');
      }
    }
  });
}
