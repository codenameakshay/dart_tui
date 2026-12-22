import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pubgrade/src/apply.dart';
import 'package:pubgrade/src/backup.dart';
import 'package:pubgrade/src/errors.dart';
import 'package:pubgrade/src/outdated.dart';
import 'package:pubgrade/src/plan.dart';
import 'package:pubgrade/src/pubspec.dart';
import 'package:pubgrade/src/tools.dart';
import 'package:test/test.dart';

import 'support/helpers.dart';

void main() {
  final isBusy =
      throwsA(isA<AppError>().having((e) => e.exitCode, 'code', ExitCode.busy));

  test('restores bytes, removes new files and forgets itself', () {
    final root = makeProject({
      'pubspec.yaml': 'name: x\r\n# é',
      '.dart_tool/package_config.json': '{}',
    });
    final before = snapshot(root);
    Backup.create(root, filesToBackUp(Project.load(root)));

    File(p.join(root, 'pubspec.yaml')).writeAsStringSync('');
    File(p.join(root, 'pubspec.lock')).writeAsStringSync('new');
    File(p.join(root, '.dart_tool/package_config.json')).deleteSync();

    final found = Backup.find(root)!;
    expect(found.changed(), [
      'pubspec.yaml',
      'pubspec.lock',
      '.dart_tool/package_config.json',
    ]);
    found.restore();
    expect(snapshot(root), before);
    expect(Backup.find(root), isNull);
  });

  test('a restore that stopped half way can run again', () {
    final root =
        makeProject({'pubspec.yaml': 'name: x\n', 'pubspec.lock': 'l'});
    final before = snapshot(root);
    Backup.create(root, ['pubspec.yaml', 'pubspec.lock']);
    // As if the process died while writing the first file.
    File(p.join(root, 'pubspec.yaml')).writeAsStringSync('na');
    Backup.find(root)!.restore();
    expect(snapshot(root), before);
  });

  test('copies without a manifest are no backup', () {
    final root = makeProject({
      'pubspec.yaml': 'name: x\n',
      '.dart_tool/pubgrade/backup/0.bak': 'half',
      '.dart_tool/pubgrade/backup/manifest.json.tmp': '{"vers',
    });
    expect(Backup.find(root), isNull);
    Backup.create(root, ['pubspec.yaml']).restore();
    expect(File(p.join(root, 'pubspec.yaml')).readAsStringSync(), 'name: x\n');
  });

  test('a manifest that points outside the project is refused', () {
    for (final path in ['../victim', '/tmp/victim', 'a/../../victim']) {
      final root = makeProject({
        'pubspec.yaml': 'name: x\n',
        '.dart_tool/pubgrade/backup/0.bak': 'evil',
        '.dart_tool/pubgrade/backup/manifest.json': jsonEncode({
          'version': 1,
          'createdAt': '2026-01-01T00:00:00Z',
          'files': {path: '0.bak'},
        }),
      });
      expect(() => Backup.find(root), isBusy, reason: path);
    }
  });

  test('a damaged manifest is reported and not deleted', () {
    final root = makeProject({
      'pubspec.yaml': 'name: x\n',
      '.dart_tool/pubgrade/backup/manifest.json': '{',
    });
    expect(() => Backup.find(root), isBusy);
    expect(
        File(p.join(root, '.dart_tool/pubgrade/backup/manifest.json'))
            .existsSync(),
        isTrue);
  });

  test('restore writes through a symlink and keeps the file mode', () {
    final root = makeProject({'real.yaml': 'name: x\n'});
    final real = File(p.join(root, 'real.yaml'));
    Process.runSync('chmod', ['640', real.path]);
    Link(p.join(root, 'pubspec.yaml')).createSync('real.yaml');
    Backup.create(root, ['pubspec.yaml']);
    real.writeAsStringSync('changed');
    Backup.find(root)!.restore();
    expect(real.readAsStringSync(), 'name: x\n');
    expect(real.statSync().modeString(), 'rw-r-----');
    expect(FileSystemEntity.isLinkSync(p.join(root, 'pubspec.yaml')), isTrue);
  }, testOn: '!windows');

  test('a Flutter project also backs up its plugin registrants', () {
    final root = makeProject({
      'pubspec.yaml': 'name: x\nworkspace: [app]\n',
      'app/pubspec.yaml': 'name: app\nresolution: workspace\n'
          'dependencies:\n  flutter: {sdk: flutter}\n',
    });
    final files = filesToBackUp(Project.load(root));
    expect(files, contains('app/linux/flutter/generated_plugins.cmake'));
    expect(files, isNot(contains('linux/flutter/generated_plugins.cmake')));
    expect(files.last, '.dart_tool/package_config.json');
  });

  test('a manifest with a non-string backup name is reported as busy', () {
    for (final bad in [123, '', '..', 'sub/0.bak']) {
      final root = makeProject({
        'pubspec.yaml': 'name: x\n',
        '.dart_tool/pubgrade/backup/manifest.json': jsonEncode({
          'version': 1,
          'createdAt': '2026-01-01T00:00:00Z',
          'files': {'pubspec.yaml': bad},
        }),
      });
      expect(() => Backup.find(root), isBusy, reason: '$bad');
    }
  });

  test('restore skips untouched read-only files and restores the rest', () {
    final root = makeProject({
      'pubspec.yaml': 'name: x\n',
      'pubspec.lock': 'old lock\n',
    });
    final ro = File(p.join(root, 'pubspec.yaml'));
    final rw = File(p.join(root, 'pubspec.lock'));
    Process.runSync('chmod', ['444', ro.path]);
    addTearDown(() => Process.runSync('chmod', ['644', ro.path]));

    Backup.create(root, ['pubspec.yaml', 'pubspec.lock']);
    rw.writeAsStringSync('new lock\n');
    Backup.find(root)!.restore();
    expect(rw.readAsStringSync(), 'old lock\n');
    expect(Backup.find(root), isNull);
  }, testOn: '!windows');

  test('a failing file during restore does not stop restoring other files', () {
    final root = makeProject({
      'pubspec.yaml': 'name: x\n',
      'pubspec.lock': 'old lock\n',
    });
    final pubspec = File(p.join(root, 'pubspec.yaml'));
    final lock = File(p.join(root, 'pubspec.lock'));
    Backup.create(root, ['pubspec.yaml', 'pubspec.lock']);
    pubspec.writeAsStringSync('name: changed\n');
    lock.writeAsStringSync('new lock\n');
    Process.runSync('chmod', ['444', pubspec.path]);
    addTearDown(() => Process.runSync('chmod', ['644', pubspec.path]));

    expect(
      () => Backup.find(root)!.restore(),
      throwsA(isA<AppError>()
          .having((e) => e.exitCode, 'exitCode', ExitCode.io)
          .having((e) => e.message, 'message', contains('pubspec.yaml'))),
    );
    // The writable file was still restored, and the backup stays for retry.
    expect(lock.readAsStringSync(), 'old lock\n');
    expect(Backup.find(root), isNotNull);
  }, testOn: '!windows');

  test('Upgrade.keep succeeds and closes even when the backup dir vanished',
      () async {
    final root =
        makeProject({'pubspec.yaml': 'name: x\ndependencies:\n  a: ^1.0.0\n'});
    final project = Project.load(root);
    final report =
        joinReport(project, [pub('a', '1.0.0', resolvable: '2.0.0')]);
    final plan = Plan(project, {report.candidates.first: Target.resolvable});
    final upgrade = Upgrade(plan, (e, a,
        {required workingDirectory, environment, onLine, cancel}) async {
      Directory(p.join(root, '.dart_tool', 'pubgrade', 'backup'))
          .deleteSync(recursive: true);
      return ToolResult(0, '', []);
    });
    expect(await upgrade.run(), ApplyStatus.success);
    upgrade.keep();
    expect(upgrade.isOpen, isFalse);
  });

  test('runTool stops reading pipes after timeout and returns cleanly',
      () async {
    final root = makeProject({});
    var lateLines = 0;
    var returned = false;
    final result = await runTool(
      'sh',
      ['-c', '(sleep 3; echo LATE) & echo FIRST'],
      workingDirectory: root,
      onLine: (_) {
        if (returned) lateLines++;
      },
    );
    returned = true;
    final countAtReturn = result.lines.length;
    await Future<void>.delayed(const Duration(milliseconds: 1400));
    expect(result.lines, ['FIRST']);
    expect(result.lines.length, countAtReturn);
    expect(lateLines, 0);
  }, testOn: '!windows');

  test('isRunning does not match unrelated commands containing "test"',
      () async {
    final proc = await Process.start(
      'sh',
      ['-c', 'sleep 5; echo latest'],
    );
    addTearDown(() async {
      proc.kill(ProcessSignal.sigkill);
      await proc.exitCode;
    });
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(await isRunning(proc.pid, 'test'), isFalse);
  }, testOn: '!windows');

  test('runTool skips launching when cancel was already requested', () async {
    final root = makeProject({});
    final cancel = Cancel()..request();
    final result = await runTool(
      'sh',
      ['-c', 'echo ran > ran.txt'],
      workingDirectory: root,
      cancel: cancel,
    );
    expect(result.exitCode, ExitCode.cancelled);
    expect(File(p.join(root, 'ran.txt')).existsSync(), isFalse);
  }, testOn: '!windows');

  test('runTool stops the child if onStart throws', () async {
    final root = makeProject({
      'tool.sh': '#!/bin/sh\nsleep 1; echo orphan > orphan.txt\n',
    });
    final cancel = Cancel(onStart: (_) => throw StateError('disk full'));
    await expectLater(
      () => runTool('sh', ['tool.sh'], workingDirectory: root, cancel: cancel),
      throwsStateError,
    );
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    expect(File(p.join(root, 'orphan.txt')).existsSync(), isFalse);
  }, testOn: '!windows');

  test('Backup.create refuses to overwrite an existing manifest', () {
    final root = makeProject({'pubspec.yaml': 'name: x\n'});
    Backup.create(root, ['pubspec.yaml']);
    expect(() => Backup.create(root, ['pubspec.yaml']), isBusy);
  });

  test(
      'Upgrade detects pubspec change on lockfile-only upgrades and records io error',
      () async {
    final root = makeProject({
      'pubspec.yaml': 'name: x\ndependencies:\n  a: any\n',
    });
    final project = Project.load(root);
    final report =
        joinReport(project, [pub('a', '1.0.0', resolvable: '2.0.0')]);
    final plan = Plan(project, {report.candidates.first: Target.resolvable});
    expect(plan.newTexts, isEmpty);

    File(p.join(root, 'pubspec.yaml'))
        .writeAsStringSync('name: x\ndependencies:\n  a: ^1.0.0\n');
    final upgrade = Upgrade(plan, FakeTools([]).run);
    expect(await upgrade.run(), ApplyStatus.failed);
    expect(upgrade.isOpen, isFalse);
    expect(upgrade.errorCode, ExitCode.busy);

    final roRoot = makeProject({
      'pubspec.yaml': 'name: x\ndependencies:\n  a: ^1.0.0\n',
      '.dart_tool/keep': '',
    });
    final roProject = Project.load(roRoot);
    final roReport =
        joinReport(roProject, [pub('a', '1.0.0', resolvable: '2.0.0')]);
    final roPlan =
        Plan(roProject, {roReport.candidates.first: Target.resolvable});
    final dt = Directory(p.join(roRoot, '.dart_tool'));
    Process.runSync('chmod', ['555', dt.path]);
    addTearDown(() => Process.runSync('chmod', ['755', dt.path]));
    final roUpgrade = Upgrade(roPlan, FakeTools([]).run);
    expect(await roUpgrade.run(), ApplyStatus.failed);
    expect(roUpgrade.isOpen, isFalse);
    expect(roUpgrade.errorCode, ExitCode.io);
  }, testOn: '!windows');

  test('needsWindowsShell enables shell for bare names and .bat/.cmd paths',
      () {
    expect(needsWindowsShell('flutter', isWindows: true), isTrue);
    expect(needsWindowsShell('dart', isWindows: true), isTrue);
    expect(
      needsWindowsShell(r'C:\proj\.fvm\flutter_sdk\bin\flutter.bat',
          isWindows: true),
      isTrue,
    );
    expect(
      needsWindowsShell(r'C:\tools\tool.CMD', isWindows: true),
      isTrue,
    );
    expect(
      needsWindowsShell('/opt/fvm/flutter_sdk/bin/flutter.bat',
          isWindows: true),
      isTrue,
    );
    expect(
      needsWindowsShell(r'C:\dart\bin\dart.exe', isWindows: true),
      isFalse,
    );
    expect(
      needsWindowsShell('/opt/fvm/flutter_sdk/bin/flutter', isWindows: false),
      isFalse,
    );
  });

  test('matchesCommandLine checks tool name and token boundaries', () {
    expect(
      matchesCommandLine('/opt/bin/dart test', 'test', tool: 'dart'),
      isTrue,
    );
    expect(
      matchesCommandLine(r'C:\dart\bin\dart.exe test', 'test', tool: 'dart'),
      isTrue,
    );
    expect(
      matchesCommandLine(
        r'cmd.exe /c "C:\proj\.fvm\flutter_sdk\bin\flutter.bat" pub get --no-example',
        'pub get --no-example',
        tool: 'flutter',
      ),
      isTrue,
    );
    expect(
      matchesCommandLine('/usr/bin/python3 -c "# latest"', 'test',
          tool: 'dart'),
      isFalse,
    );
    expect(
      matchesCommandLine('/usr/bin/python3 -c "# latest"', 'test'),
      isFalse,
    );
    // What `flutter pub get` really runs as, after its script's `exec`.
    expect(
      matchesCommandLine(
        '/sdk/bin/cache/dart-sdk/bin/dartvm '
            '--packages=/sdk/packages/flutter_tools/.dart_tool/package_config.json '
            '/sdk/bin/cache/flutter_tools.snapshot pub get --no-example',
        'pub get --no-example',
        tool: 'flutter',
      ),
      isTrue,
    );
    expect(
      matchesCommandLine('/usr/bin/other test', 'test', tool: 'dart'),
      isFalse,
    );
    expect(matchesCommandLine('/opt/bin/dart test', ''), isFalse);
  });
}
