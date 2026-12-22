import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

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

  group('stopping leaves nothing behind that still writes:', () {
    Future<Process> start(String executable, List<String> arguments,
        {String? workingDirectory}) async {
      final process = await Process.start(executable, arguments,
          workingDirectory: workingDirectory);
      var exited = false;
      unawaited(process.exitCode.whenComplete(() => exited = true));
      addTearDown(() async {
        if (!exited) {
          await killTree(process.pid);
          process.kill(ProcessSignal.sigkill);
          await process.exitCode;
        }
      });
      return process;
    }

    Future<ProcessResult> listProcesses() async {
      if (Platform.isLinux) {
        final proc = readProcProcesses();
        if (proc != null) return ProcessResult(0, 0, proc, '');
      }
      return Process.run('ps', ['-A', '-o', 'pid=,ppid=,stat=']);
    }

    test('a child that starts another one after ps listed them', () async {
      final root = makeProject({
        'tool.sh': 'sh child.sh & wait',
        'child.sh': 'echo go\n'
            'while [ ! -e start ]; do sleep 0.02; done\n'
            '(echo x > started; sleep 1; echo x > late) & wait',
      });
      bool exists(String name) => File(p.join(root, name)).existsSync();
      final tool = await start('sh', ['tool.sh'], workingDirectory: root);
      await tool.stdout.first;
      var triggered = false;
      await killTree(tool.pid, ps: () async {
        final list = await listProcesses();
        if (!triggered) {
          triggered = true;
          File(p.join(root, 'start')).writeAsStringSync('');
          for (var i = 0; i < 250 && !exists('started'); i++) {
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
        }
        return list;
      });
      expect(exists('started'), isTrue);
      await tool.exitCode;
      await Future<void>.delayed(const Duration(milliseconds: 1300));
      expect(exists('late'), isFalse);
    });

    test('a SIGTERM handler that starts a job, like the one of flutter',
        () async {
      final root = makeProject({
        'tool.sh': 'trap "(sleep 1; echo x > late) & exit" TERM\n'
            'echo go; while :; do sleep 0.05; done',
      });
      final cancel = Cancel();
      addTearDown(cancel.request);
      final result = await runTool('sh', ['tool.sh'],
          workingDirectory: root,
          onLine: (_) => cancel.request(),
          cancel: cancel);
      expect(result.exitCode, ExitCode.cancelled);
      await Future<void>.delayed(const Duration(milliseconds: 1300));
      expect(File(p.join(root, 'late')).existsSync(), isFalse);
    });

    test('when ps fails at first', () async {
      final root = makeProject({
        'tool.sh': 'sh -c "echo go; sleep 1; echo x > late" & wait',
      });
      final tool = await start('sh', ['tool.sh'], workingDirectory: root);
      await tool.stdout.first;
      var calls = 0;
      await killTree(tool.pid, ps: () async {
        calls++;
        if (calls == 1) throw const ProcessException('ps', []);
        if (calls == 2) return ProcessResult(0, 1, '', '');
        return listProcesses();
      });
      expect(calls, greaterThan(2));
      await tool.exitCode;
      await Future<void>.delayed(const Duration(milliseconds: 1300));
      expect(File(p.join(root, 'late')).existsSync(), isFalse);
    });

    test('when ps never works, the tool itself still ends', () async {
      final tool = await start('sleep', ['20']);
      await killTree(tool.pid, ps: () async => ProcessResult(0, 1, '', ''));
      expect(await tool.exitCode, isNot(0));
    });

    test('a tool that an earlier run left frozen', () async {
      final root = makeProject({
        'pubspec.yaml': 'name: x\n',
        'tool.sh': 'echo go; sleep 20; echo x > late',
      });
      final tool = await start('sh', ['tool.sh'], workingDirectory: root);
      await tool.stdout.first;
      Process.killPid(tool.pid, ProcessSignal.sigstop);
      Backup.create(root, ['pubspec.yaml'])
          .toolStarted(tool.pid, 'tool.sh', tool: 'sh');
      await Backup.find(root)!.stopLeftoverTool();
      expect(await tool.exitCode, isNot(0));
      expect(File(p.join(root, 'late')).existsSync(), isFalse);
    });

    test('ignores non-positive pids', () async {
      var called = false;
      for (final bad in [0, -1, -42]) {
        await killTree(
          bad,
          ps: () async {
            called = true;
            return ProcessResult(0, 0, '', '');
          },
          kill: (id, sig) {
            called = true;
            return true;
          },
        );
        expect(await isRunning(bad, 'test'), isFalse);
      }
      expect(called, isFalse);
    });

    test('treats Linux traced (t) and dead (X) states as stopped or gone',
        () async {
      final signals = <(int, ProcessSignal)>[];
      var alive = true;
      final clock = Stopwatch()..start();
      await killTree(
        100,
        ps: () async => ProcessResult(
          0,
          0,
          alive ? '100 1 tl\n101 100 X\n' : '',
          '',
        ),
        kill: (id, sig) {
          signals.add((id, sig));
          if (sig == ProcessSignal.sigkill) alive = false;
          return true;
        },
      );
      expect(clock.elapsed, lessThan(const Duration(milliseconds: 500)));
      expect(signals, contains((100, ProcessSignal.sigkill)));
      expect(signals.where((s) => s.$1 == 101), isEmpty);
    });

    test('does not wait for a process that cannot be signalled (EPERM)',
        () async {
      final signals = <(int, ProcessSignal)>[];
      var parentAlive = true;
      final clock = Stopwatch()..start();
      await killTree(
        100,
        ps: () async => ProcessResult(
          0,
          0,
          parentAlive ? '100 1 T\n200 100 S\n' : '200 1 S\n',
          '',
        ),
        kill: (id, sig) {
          signals.add((id, sig));
          if (id == 200) return false;
          if (id == 100 && sig == ProcessSignal.sigkill) parentAlive = false;
          return true;
        },
      );
      expect(clock.elapsed, lessThan(const Duration(milliseconds: 500)));
      expect(parentAlive, isFalse);
      expect(signals, contains((100, ProcessSignal.sigkill)));
    });

    test('waits for uninterruptible sleep (D) without spinning in a tight loop',
        () async {
      var psCalls = 0;
      var alive = true;
      final kills = <int>[];
      await killTree(
        100,
        ps: () async {
          psCalls++;
          return ProcessResult(0, 0, alive ? '100 1 D\n' : '', '');
        },
        kill: (id, sig) {
          if (sig == ProcessSignal.sigkill) {
            kills.add(id);
            alive = false;
          }
          return true;
        },
      );
      expect(kills, [100]);
      // ~100 iterations over 1 s at 10 ms/iter, never a tight spin loop.
      expect(psCalls, lessThan(180));
    });

    test('re-freezes a child woken by SIGCONT before killing', () async {
      final stops = <int>[];
      var stage = 0;
      final clock = Stopwatch()..start();
      await killTree(
        100,
        ps: () async {
          stage++;
          // Stage 1: running -> first SIGSTOP; 2: stopped; 3: woke up (e.g.
          // orphaned process group SIGCONT); 4-5: re-stopped and confirmed.
          final out = switch (stage) {
            1 || 3 => '100 1 T\n200 100 S\n',
            2 || 4 || 5 => '100 1 T\n200 100 T\n',
            _ => '',
          };
          return ProcessResult(0, 0, out, '');
        },
        kill: (id, sig) {
          if (sig == ProcessSignal.sigstop) stops.add(id);
          if (sig == ProcessSignal.sigkill) stage = 10;
          return true;
        },
      );
      expect(stops.where((id) => id == 200).length, 2);
      expect(clock.elapsed, lessThan(const Duration(milliseconds: 500)));
    });

    test('confirms with a second ps before killing to catch lower-PID children',
        () async {
      final killed = <int>[];
      final stopped = <int>[];
      var calls = 0;
      var childAlive = true;
      var parentAlive = true;
      await killTree(
        100,
        ps: () async {
          calls++;
          // Call 1 missed wrapped-around PID 50 forked just before 100 froze.
          if (calls == 1) return ProcessResult(0, 0, '100 1 T\n', '');
          final lines = <String>[
            if (childAlive) '50 100 ${stopped.contains(50) ? 'T' : 'S'}',
            if (parentAlive) '100 1 T',
          ];
          return ProcessResult(0, 0, lines.join('\n'), '');
        },
        kill: (id, sig) {
          if (sig == ProcessSignal.sigstop) stopped.add(id);
          if (sig == ProcessSignal.sigkill) {
            killed.add(id);
            if (id == 50) childAlive = false;
            if (id == 100) parentAlive = false;
          }
          return true;
        },
      );
      expect(stopped, contains(50));
      expect(killed, [50, 100]);
    });

    test('sends SIGKILL to children before their parents', () async {
      final killed = <int>[];
      var alive = true;
      await killTree(
        100,
        ps: () async => ProcessResult(
          0,
          0,
          alive ? '300 200 T\n200 100 T\n100 1 T\n' : '',
          '',
        ),
        kill: (id, sig) {
          if (sig == ProcessSignal.sigkill) {
            killed.add(id);
            if (id == 100) alive = false;
          }
          return true;
        },
      );
      expect(killed, [300, 200, 100]);
    });

    test('finds a live grandchild behind a parent that became a zombie',
        () async {
      final killed = <int>[];
      final stopped = <int>[];
      var grandAlive = true;
      var rootAlive = true;
      await killTree(
        100,
        ps: () async {
          final lines = <String>[
            if (grandAlive) '50 101 ${stopped.contains(50) ? 'T' : 'S'}',
            '101 100 Z',
            if (rootAlive) '100 1 T',
          ];
          return ProcessResult(0, 0, lines.join('\n'), '');
        },
        kill: (id, sig) {
          if (sig == ProcessSignal.sigstop) stopped.add(id);
          if (sig == ProcessSignal.sigkill) {
            killed.add(id);
            if (id == 50) grandAlive = false;
            if (id == 100) rootAlive = false;
          }
          return true;
        },
      );
      expect(stopped, contains(50));
      expect(stopped, isNot(contains(101)));
      expect(killed, [50, 100]);
    });

    test('kills every frozen child when ps fails half-way', () async {
      final killed = <int>[];
      var calls = 0;
      await killTree(
        100,
        ps: () async {
          calls++;
          if (calls == 1) {
            return ProcessResult(0, 0, '100 1 T\n200 100 S\n', '');
          }
          return ProcessResult(0, 1, '', '');
        },
        kill: (id, sig) {
          if (sig == ProcessSignal.sigkill) killed.add(id);
          return true;
        },
      );
      expect(killed, [200, 100]);
    });

    test('returns immediately when the root process is already gone', () async {
      final killed = <int>[];
      var calls = 0;
      await killTree(
        999,
        ps: () async {
          calls++;
          return ProcessResult(0, 0, '1 0 S\n', '');
        },
        kill: (id, sig) {
          if (sig == ProcessSignal.sigkill) killed.add(id);
          return false;
        },
      );
      expect(calls, 1);
      expect(killed, isEmpty);
    });

    test('readProcProcesses and readProcCommandLine parse Linux /proc', () {
      final proc = makeProject({
        '1/stat': '1 (systemd) S 0 1 1 0\n',
        '42/stat': '42 (my (weird) proc) t 1 42 42 0\n',
        '42/cmdline': 'dart\x00pub\x00get\x00',
        '99/stat': '99 (zombie) Z 42 42 42 0\n',
        '99/cmdline': '',
        'self/stat': 'ignored',
        'cpuinfo': 'ignored',
      });
      // Non-UTF-8 bytes in process name must not crash the parser.
      File(p.join(proc, '77', 'stat'))
        ..parent.createSync()
        ..writeAsBytesSync([
          ...'77 (bad '.codeUnits,
          0xFF,
          0xFE,
          ...') T 42 42\n'.codeUnits,
        ]);

      final lines = const LineSplitter()
          .convert(readProcProcesses(procPath: proc)!)
          .toSet();
      expect(lines, {'1 0 S', '42 1 t', '99 42 Z', '77 42 T'});
      expect(readProcCommandLine(42, procPath: proc), 'dart pub get');
      expect(readProcCommandLine(99, procPath: proc), '');
      expect(readProcCommandLine(404, procPath: proc), isNull);
      expect(readProcCommandLine(0, procPath: proc), isNull);

      final empty = makeProject({});
      expect(readProcProcesses(procPath: empty), isNull);
      expect(readProcProcesses(procPath: p.join(empty, 'missing')), isNull);
    });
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

  test(
      'windowsShellCommand handles drives, workspaces, UNC, relative and bare files',
      () {
    final win = p.Context(style: p.Style.windows, current: r'C:\work\app');
    String cmd(String exe, String cwd) =>
        windowsShellCommand(exe, cwd, context: win);

    // Project root and workspace member on another drive than current dir.
    expect(
      cmd(r'D:\a=b\.fvm\flutter_sdk\bin\flutter.bat', r'D:\a=b'),
      r'.fvm\flutter_sdk\bin\flutter.bat',
    );
    expect(
      cmd(r'D:\a=b\.fvm\flutter_sdk\bin\flutter.bat', r'd:\a=b\packages\sub=1'),
      r'..\..\.fvm\flutter_sdk\bin\flutter.bat',
    );
    // Different drives keep the absolute path unchanged.
    expect(
      cmd(r'D:\a=b\.fvm\flutter.bat', r'C:\other'),
      r'D:\a=b\.fvm\flutter.bat',
    );
    expect(
      cmd(r'C:\a=b\.fvm\flutter.bat', r'D:\other'),
      r'C:\a=b\.fvm\flutter.bat',
    );
    // A batch file directly in workingDirectory gets .\ so cmd.exe never
    // falls back to PATH under NoDefaultCurrentDirectoryInExePath.
    expect(cmd(r'C:\a=b\tool.bat', r'C:\a=b'), r'.\tool.bat');
    expect(cmd(r'D:\a=b\tool.bat', r'D:\a=b'), r'.\tool.bat');
    // Relative workingDirectory resolves against current dir.
    expect(cmd(r'C:\work\app\.fvm\flutter.bat', '.'), r'.fvm\flutter.bat');
    expect(cmd(r'C:\work\app\.fvm\flutter.bat', 'pkg'), r'..\.fvm\flutter.bat');
    // Empty and drive-relative workingDirectory stay unchanged.
    expect(cmd(r'C:\a=b\.fvm\flutter.bat', ''), r'C:\a=b\.fvm\flutter.bat');
    expect(
        cmd(r'C:\a=b\.fvm\flutter.bat', 'D:sub'), r'C:\a=b\.fvm\flutter.bat');
    // UNC working directories stay absolute because cmd.exe resets cwd to Windows\.
    expect(
      cmd(r'\\server\share\proj\.fvm\flutter.bat', r'\\server\share\proj'),
      r'\\server\share\proj\.fvm\flutter.bat',
    );
    expect(
      cmd('//server/share/proj/.fvm/flutter.bat', '//server/share/proj'),
      '//server/share/proj/.fvm/flutter.bat',
    );
    final uncWin =
        p.Context(style: p.Style.windows, current: r'\\server\share\proj');
    expect(
      windowsShellCommand(r'\\server\share\proj\.fvm\flutter.bat', '.',
          context: uncWin),
      r'\\server\share\proj\.fvm\flutter.bat',
    );
    // Native .exe paths do not use cmd.exe.
    expect(cmd(r'C:\a=b\dart.exe', r'C:\a=b'), r'C:\a=b\dart.exe');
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

  group('Upgrade._write failures', () {
    Plan planFor(String root) {
      final project = Project.load(root);
      final report =
          joinReport(project, [pub('a', '1.0.0', resolvable: '2.0.0')]);
      return Plan(project, {report.candidates.first: Target.resolvable});
    }

    final realIo = _RealIo();

    test('a write that fails halfway leaves the backup open and rolls back',
        () async {
      const original = 'name: x\ndependencies:\n  a: ^1.0.0\n';
      final root = makeProject({'pubspec.yaml': original});
      final upgrade = Upgrade(planFor(root), FakeTools([]).run);
      addTearDown(() async {
        if (upgrade.isOpen) await upgrade.rollBack();
      });
      final status = await IOOverrides.runZoned(
        () => upgrade.run(),
        createFile: (path) => _InterceptFile(
          realIo.createFile(path),
          onWrite: (inner, bytes) {
            if (p.basename(path) == 'pubspec.yaml') {
              inner.writeAsBytesSync(bytes.sublist(0, 5), flush: true);
              throw FileSystemException('No space left on device', path);
            }
            inner.writeAsBytesSync(bytes, flush: true);
          },
        ),
      );
      expect(status, ApplyStatus.failed);
      expect(upgrade.isOpen, isTrue);
      expect(upgrade.errorCode, ExitCode.io);
      await upgrade.rollBack();
      expect(File(p.join(root, 'pubspec.yaml')).readAsStringSync(), original);
      expect(Backup.find(root), isNull);
    });

    test('when changed() throws, keeps the backup open and the write error',
        () async {
      const original = 'name: x\ndependencies:\n  a: ^1.0.0\n';
      final root = makeProject({'pubspec.yaml': original});
      final upgrade = Upgrade(planFor(root), FakeTools([]).run);
      var writeFailed = false;
      final status = await IOOverrides.runZoned(
        () => upgrade.run(),
        createFile: (path) => _InterceptFile(
          realIo.createFile(path),
          onWrite: (inner, bytes) {
            if (p.basename(path) == 'pubspec.yaml') {
              writeFailed = true;
              throw FileSystemException('write denied', path);
            }
            inner.writeAsBytesSync(bytes, flush: true);
          },
          onRead: (inner) {
            if (writeFailed && p.basename(path) == 'pubspec.yaml') {
              throw FileSystemException('read locked', path);
            }
            return inner.readAsBytesSync();
          },
        ),
      );
      expect(status, ApplyStatus.failed);
      expect(upgrade.isOpen, isTrue);
      expect(upgrade.errorCode, ExitCode.io);
      expect(upgrade.output.single, contains('write denied'));
      await upgrade.rollBack();
      expect(File(p.join(root, 'pubspec.yaml')).readAsStringSync(), original);
      expect(Backup.find(root), isNull);
    });

    test('when discarding backup throws, keeps it open and preserves error',
        () async {
      const original = 'name: x\ndependencies:\n  a: ^1.0.0\n';
      final root = makeProject({'pubspec.yaml': original});
      final upgrade = Upgrade(planFor(root), FakeTools([]).run);
      addTearDown(() async {
        if (upgrade.isOpen) await upgrade.rollBack();
      });
      final status = await IOOverrides.runZoned(
        () => upgrade.run(),
        createFile: (path) => _InterceptFile(
          realIo.createFile(path),
          onWrite: (inner, bytes) {
            if (p.basename(path) == 'pubspec.yaml') {
              throw FileSystemException('write denied', path);
            }
            inner.writeAsBytesSync(bytes, flush: true);
          },
          onDelete: (inner) {
            if (p.basename(path) == 'manifest.json') {
              throw FileSystemException('manifest locked', path);
            }
            inner.deleteSync();
          },
        ),
      );
      expect(status, ApplyStatus.failed);
      expect(upgrade.isOpen, isTrue);
      expect(Backup.find(root), isNotNull);
      expect(upgrade.errorCode, ExitCode.io);
      expect(upgrade.output.single, contains('write denied'));
      // Once the transient lock on manifest.json clears, rollBack cleans up.
      await upgrade.rollBack();
      expect(Backup.find(root), isNull);
    });
  });
}

final class _RealIo extends IOOverrides {}

final class _InterceptFile implements File {
  _InterceptFile(this._inner, {this.onWrite, this.onRead, this.onDelete});
  final File _inner;
  final void Function(File inner, List<int> bytes)? onWrite;
  final List<int> Function(File inner)? onRead;
  final void Function(File inner)? onDelete;

  @override
  String get path => _inner.path;
  @override
  Directory get parent => _inner.parent;
  @override
  bool existsSync() => _inner.existsSync();
  @override
  RandomAccessFile openSync({FileMode mode = FileMode.read}) =>
      _inner.openSync(mode: mode);
  @override
  String readAsStringSync({Encoding encoding = utf8}) =>
      _inner.readAsStringSync(encoding: encoding);
  @override
  void writeAsStringSync(String contents,
          {FileMode mode = FileMode.write,
          Encoding encoding = utf8,
          bool flush = false}) =>
      _inner.writeAsStringSync(contents,
          mode: mode, encoding: encoding, flush: flush);
  @override
  File renameSync(String newPath) => _inner.renameSync(newPath);
  @override
  void setLastModifiedSync(DateTime time) => _inner.setLastModifiedSync(time);

  @override
  void writeAsBytesSync(List<int> bytes,
      {FileMode mode = FileMode.write, bool flush = false}) {
    if (onWrite != null) {
      onWrite!(_inner, bytes);
    } else {
      _inner.writeAsBytesSync(bytes, mode: mode, flush: flush);
    }
  }

  @override
  Uint8List readAsBytesSync() => onRead != null
      ? Uint8List.fromList(onRead!(_inner))
      : _inner.readAsBytesSync();

  @override
  void deleteSync({bool recursive = false}) {
    if (onDelete != null) {
      onDelete!(_inner);
    } else {
      _inner.deleteSync(recursive: recursive);
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
