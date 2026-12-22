@TestOn('windows')
library;

import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pubgrade/src/errors.dart';
import 'package:pubgrade/src/tools.dart';
import 'package:test/test.dart';

Future<List<int>> _findPings(String mark) async {
  final left = await Process.run('powershell', [
    '-NoProfile',
    '-Command',
    'Get-CimInstance Win32_Process -Filter "Name=\'PING.EXE\'" | '
        "Where-Object { \$_.CommandLine -like '*$mark*' } | "
        r'ForEach-Object { $_.ProcessId }',
  ]);
  expect(left.exitCode, 0, reason: '${left.stderr}');
  return '${left.stdout}'
      .split(RegExp(r'\s+'))
      .map(int.tryParse)
      .nonNulls
      .toList();
}

void main() {
  // flutter.bat starts Dart, which starts pub. A stop while that happens must
  // not leave the last one behind.
  test('a stop also ends a child that starts at that moment', () async {
    final root = Directory.systemTemp.createTempSync('pubgrade_tools_');
    addTearDown(() => root.deleteSync(recursive: true));
    // The number of pings marks the children of this test.
    final mark = '-n ${25 + pid % 30} 127.0.0.1';
    final cancel = Cancel();
    addTearDown(() async {
      cancel.request();
      final ids = await _findPings(mark);
      if (ids.isNotEmpty) {
        await Process.run('taskkill', [
          for (final id in ids) ...['/PID', '$id'],
          '/F',
        ]);
      }
    });
    final bat = File(p.join(root.path, 'tool.bat'))
      ..writeAsStringSync('@echo off\r\n'
          'start /b ping $mark >nul\r\n'
          'echo started\r\n'
          'for /L %%i in (1,1,200) do start /b ping $mark >nul\r\n'
          'ping $mark >nul\r\n');
    final started = Completer<void>();
    final run = runTool(
      bat.path,
      const [],
      workingDirectory: root.path,
      cancel: cancel,
      onLine: (line) {
        if (line == 'started' && !started.isCompleted) started.complete();
      },
    );
    unawaited(run.then((r) {
      if (!started.isCompleted) {
        started.completeError(StateError(
            'tool.bat exited before starting: ${r.exitCode} ${r.lines}'));
      }
    }));
    await started.future.timeout(const Duration(seconds: 10));
    cancel.request();
    final result = await run;
    expect(result.exitCode, ExitCode.cancelled, reason: '${result.lines}');
    final ids = await _findPings(mark);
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
      Directory(p.join(root.path, name, 'packages', 'member'))
          .createSync(recursive: true);
      for (final from in ['', 'packages', p.join('packages', 'member')]) {
        final result = await runTool(bat.path, const ['pub'],
            workingDirectory: p.join(root.path, name, from));
        expect(result.exitCode, 0, reason: '$name $from: ${result.lines}');
        expect(result.lines, ['ran pub'], reason: '$name $from');
      }
    }
  });

  test(
      'runs a batch file directly in workingDirectory even with '
      'NoDefaultCurrentDirectoryInExePath', () async {
    final root = Directory.systemTemp.createTempSync('pubgrade_tools_');
    addTearDown(() => root.deleteSync(recursive: true));
    final dir = Directory(p.join(root.path, 'a=b;c,d'))..createSync();
    final shadow = Directory(p.join(root.path, 'shadow'))..createSync();
    final bat = File(p.join(dir.path, 'flutter.bat'))
      ..writeAsStringSync('@echo local %1\r\n');
    File(p.join(shadow.path, 'flutter.bat'))
        .writeAsStringSync('@echo wrong-from-path\r\n');
    final result = await runTool(
      bat.path,
      const ['pub'],
      workingDirectory: dir.path,
      environment: {
        'NoDefaultCurrentDirectoryInExePath': '1',
        'PATH': '${shadow.path};${Platform.environment['PATH'] ?? ''}',
      },
    );
    expect(result.exitCode, 0, reason: '${result.lines}');
    expect(result.lines, ['local pub']);
  });

  test('runs a batch file from a relative workingDirectory', () async {
    final root = Directory.systemTemp.createTempSync('pubgrade_tools_');
    addTearDown(() => root.deleteSync(recursive: true));
    final project = Directory(p.join(root.path, 'a=b;c,d'))..createSync();
    final bat = File(p.join(project.path, '.fvm', 'flutter.bat'))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('@echo ran %1\r\n');
    final member = Directory(p.join(project.path, 'packages', 'sub'))
      ..createSync(recursive: true);
    final saved = Directory.current;
    Directory.current = project;
    addTearDown(() => Directory.current = saved);
    for (final cwd in ['.', p.join('packages', 'sub')]) {
      final result =
          await runTool(bat.path, const ['pub'], workingDirectory: cwd);
      expect(result.exitCode, 0, reason: '$cwd: ${result.lines}');
      expect(result.lines, ['ran pub'], reason: cwd);
    }
    expect(member.existsSync(), isTrue);
  });

  test('empty workingDirectory keeps original executable in error', () async {
    final root = Directory.systemTemp.createTempSync('pubgrade_tools_');
    addTearDown(() => root.deleteSync(recursive: true));
    final bat = File(p.join(root.path, 'a=b', '.fvm', 'flutter.bat'))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('@echo ran\r\n');
    await expectLater(
      () => runTool(bat.path, const [], workingDirectory: ''),
      throwsA(isA<AppError>()
          .having((e) => e.exitCode, 'exitCode', ExitCode.unavailable)
          .having((e) => e.message, 'message', contains(bat.path))),
    );
  });

  test('runs a batch file from a UNC workingDirectory', () async {
    final root = Directory.systemTemp.createTempSync('pubgrade_tools_');
    addTearDown(() => root.deleteSync(recursive: true));
    final dir = Directory(p.join(root.path, 'simple'))..createSync();
    File(p.join(dir.path, '.fvm', 'flutter.bat'))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('@echo unc %1\r\n');
    if (dir.path.length < 3 || dir.path[1] != ':') return;
    final drive = dir.path[0].toLowerCase();
    final uncDir = r'\\localhost\' + drive + r'$' + dir.path.substring(2);
    final uncBat = p.join(uncDir, '.fvm', 'flutter.bat');
    if (!File(uncBat).existsSync()) return;
    final result =
        await runTool(uncBat, const ['pub'], workingDirectory: uncDir);
    expect(result.exitCode, 0, reason: '${result.lines}');
    expect(result.lines, contains('unc pub'));
  });

  test('normal exit leaves a background child alive even after late cancel',
      () async {
    final root = Directory.systemTemp.createTempSync('pubgrade_tools_');
    final marker = File(p.join(root.path, 'survived.txt'));
    addTearDown(() async {
      // Wait for the short background script to exit so root can be deleted.
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (!marker.existsSync() && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
      root.deleteSync(recursive: true);
    });
    final script = File(p.join(root.path, 'bg.dart'))..writeAsStringSync('''
import 'dart:io';
void main() async {
  await Future<void>.delayed(const Duration(milliseconds: 2600));
  File(r'${marker.path}').writeAsStringSync('alive');
}
''');
    final bat = File(p.join(root.path, 'bin', 'run.bat'))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('@echo done\r\n'
          'start /b "" "${Platform.resolvedExecutable}" "${script.path}" '
          '<nul >nul 2>&1\r\n');
    final cancel = Cancel();
    final result = await runTool(
      bat.path,
      const [],
      workingDirectory: root.path,
      cancel: cancel,
    );
    expect(result.exitCode, 0, reason: '${result.lines}');
    expect(marker.existsSync(), isFalse);
    // Cancelling after runTool closed the job must neither crash nor kill it.
    cancel.request();
    final deadline = DateTime.now().add(const Duration(seconds: 10));
    while (!marker.existsSync() && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(marker.existsSync(), isTrue);
    expect(marker.readAsStringSync(), 'alive');
  });
}
