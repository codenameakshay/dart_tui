@Timeout(Duration(minutes: 2))
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pubgrade/src/backup.dart';
import 'package:pubgrade/src/errors.dart';
import 'package:test/test.dart';

import 'support/fake_pub.dart';
import 'support/helpers.dart';

/// The compiled app and the real `dart pub`, with a package server on this
/// machine.
void main() {
  late Directory shared;
  late String app;
  late FakePub server;

  setUpAll(() async {
    shared = Directory.systemTemp.createTempSync('pubgrade_e2e_');
    app = p.join(shared.path, 'pubgrade.exe');
    final compiled = await Process.run(Platform.resolvedExecutable,
        ['compile', 'exe', 'bin/pubgrade.dart', '-o', app]);
    expect(compiled.exitCode, 0, reason: '${compiled.stderr}');
    server = await FakePub.start();
  });
  tearDownAll(() async {
    await server.close();
    shared.deleteSync(recursive: true);
  });

  Map<String, String> environment() => {
        'PUB_HOSTED_URL': server.url,
        'PUB_CACHE': p.join(shared.path, 'cache'),
        'PATH': [
          p.dirname(Platform.resolvedExecutable),
          Platform.environment['PATH'],
        ].join(Platform.isWindows ? ';' : ':'),
      };

  Future<ProcessResult> run(String root, String tool, List<String> args) =>
      Process.run(tool, args,
          workingDirectory: root, environment: environment());

  /// A project with a lockfile, and `.dart_tool` as `pub get` leaves it.
  Future<String> project(Map<String, String> files) async {
    final root = makeProject(files);
    final got = await run(root, Platform.resolvedExecutable, ['pub', 'get']);
    expect(got.exitCode, 0, reason: '${got.stderr}');
    // Lock the oldest versions, so there is something to upgrade.
    final down =
        await run(root, Platform.resolvedExecutable, ['pub', 'downgrade']);
    expect(down.exitCode, 0, reason: '${down.stderr}');
    return root;
  }

  const pubspec = 'name: demo\n'
      'environment:\n  sdk: ^3.5.0\n'
      'dependencies:\n'
      '  alpha: ^1.0.0 # keep me\r\n'
      '  zero: "^0.1.0"\n'
      '  needs_old_alpha: \'^1.0.0\'\n'
      '  steady: any\n'
      'dev_dependencies:\n  test: ^1.0.0';

  Map<String, Object?> jsonOf(ProcessResult result) {
    expect(result.stdout, startsWith('{'), reason: '${result.stderr}');
    return jsonDecode(result.stdout as String) as Map<String, Object?>;
  }

  test('a closed pipe does not end the app, or an upgrade halfway', () async {
    final root = await project({'pubspec.yaml': pubspec});
    final sync = p.join(shared.path, 'pipe_sync');
    if (FileSystemEntity.typeSync(sync) != FileSystemEntityType.notFound) {
      File(sync).deleteSync();
    }
    expect(Process.runSync('mkfifo', [sync]).exitCode, 0);
    addTearDown(() {
      if (FileSystemEntity.typeSync(sync) != FileSystemEntityType.notFound) {
        File(sync).deleteSync();
      }
    });

    // The reader closes its end of the pipe before unblocking the writer,
    // deterministically triggering EPIPE as `head` does when it has enough.
    Future<ProcessResult> closedStdout(List<String> args) => run(root, 'sh', [
          '-c',
          'sync=\$1; app=\$2; shift 2; '
              '{ read _ < "\$sync"; "\$app" "\$@"; echo "exit \$?" >&2; } | '
              '{ exec <&-; : > "\$sync"; }',
          '_',
          sync,
          app,
          ...args,
        ]);

    Future<ProcessResult> closedStderr(List<String> args) => run(root, 'sh', [
          '-c',
          'sync=\$1; app=\$2; shift 2; exec 3>&1; '
              '{ read _ < "\$sync"; "\$app" "\$@" 2>&1 1>&3; '
              'echo "exit \$?" >&3; } | { exec <&- 3>&-; : > "\$sync"; }',
          '_',
          sync,
          app,
          ...args,
        ]);

    final report = await closedStdout(const []);
    expect(report.stderr, 'exit 0\n');

    final beforeFail = snapshot(root);
    final failed = await closedStderr(
        const ['-p', 'alpha@latest', '-p', 'needs_old_alpha@latest']);
    expect(failed.stdout, endsWith('exit ${ExitCode.rolledBack}\n'));
    expect(snapshot(root), beforeFail);
    expect(Backup.findFor(root), isNull);

    final upgraded = await closedStdout(const ['--safe']);
    expect(upgraded.stderr, 'exit 0\n');
    expect(
        File(p.join(root, 'pubspec.yaml')).readAsStringSync(),
        pubspec
            .replaceFirst('^1.0.0 #', '^1.2.0 #')
            .replaceFirst('^0.1.0', '^0.1.1'));
    expect(Backup.findFor(root), isNull);
  }, testOn: '!windows');

  test('--safe upgrades, installs and tests', () async {
    final root = await project({
      'pubspec.yaml': pubspec,
      'test/fails_with.txt': 'nothing like this',
    });
    final result = await run(root, app, ['--safe', '--test', '--json']);
    expect(result.exitCode, 0, reason: '${result.stdout}');
    expect(jsonOf(result)['installed'], {'alpha': '1.2.0', 'zero': '0.1.1'});
    expect(
        File(p.join(root, 'pubspec.yaml')).readAsStringSync(),
        pubspec
            .replaceFirst('^1.0.0 #', '^1.2.0 #')
            .replaceFirst('^0.1.0', '^0.1.1'));
    expect(Backup.find(root), isNull);
  });

  test('versions that do not work together: explained, rolled back', () async {
    final root = await project({'pubspec.yaml': pubspec});
    final before = snapshot(root);
    final result = await run(root, app,
        ['-p', 'alpha@latest', '-p', 'needs_old_alpha@latest', '--json']);
    expect(result.exitCode, ExitCode.rolledBack);
    expect((jsonOf(result)['error']! as Map)['output'],
        contains('version solving failed'));
    expect(snapshot(root), before);
  });

  test('says so when pub picks an older version than asked for', () async {
    final root = await project({
      'pubspec.yaml': pubspec
          .replaceFirst("'^1.0.0'", "'>=1.0.0 <2.0.0'")
          .replaceFirst('alpha: ^1.0.0 #', 'alpha: ^2.0.0 #'),
    });
    final result = await run(root, app, ['-p', 'needs_old_alpha@latest']);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(result.stdout, contains('Upgraded 0 packages.'));
    expect(result.stderr, contains('needs_old_alpha is at 1.0.0, not 2.0.0'));
  });

  test('failing tests: rolled back, and pub agrees with the result', () async {
    final root = await project({
      'pubspec.yaml': pubspec,
      'test/fails_with.txt': 'version: "2.0.0"',
    });
    final before = snapshot(root);
    final result = await run(root, app, ['-p', 'alpha', '--latest', '--test']);
    expect(result.exitCode, ExitCode.rolledBack, reason: '${result.stdout}');
    expect(result.stderr, contains('Actual: 41'));
    expect(snapshot(root), before);
    // The package config is back too: this fails when it is out of date.
    final check = await run(root, Platform.resolvedExecutable,
        ['pub', 'get', '--offline', '--enforce-lockfile']);
    expect(check.exitCode, 0, reason: '${check.stderr}');
    expect(snapshot(root)['pubspec.lock'], before['pubspec.lock']);
  });

  test('a real workspace', () async {
    final root = await project({
      'pubspec.yaml': 'name: root\npublish_to: none\n'
          'environment: {sdk: ^3.6.0}\nworkspace: [a, b]\n',
      for (final name in ['a', 'b'])
        '$name/pubspec.yaml': 'name: $name\npublish_to: none\n'
            'environment: {sdk: ^3.6.0}\nresolution: workspace\n'
            'dependencies: {alpha: ^1.0.0}\n',
    });
    final result = await run(p.join(root, 'b'), app, ['--all', '--json']);
    expect(result.exitCode, 0, reason: '${result.stdout}');
    for (final name in ['a', 'b']) {
      expect(File(p.join(root, name, 'pubspec.yaml')).readAsStringSync(),
          endsWith('dependencies: {alpha: ^2.0.0}\n'));
    }
  }, skip: _dartIsOlderThan(3, 6) ? 'workspaces need Dart 3.6' : null);

  test('killed in the middle: the next run finds it and restores', () async {
    final root = await project({
      'pubspec.yaml':
          pubspec.replaceFirst('  steady: any\n', '  slow: ^1.0.0\n'),
    });
    final before = snapshot(root);
    // Downloading slow 2.0.0 takes a minute.
    final process = await Process.start(app, ['-p', 'slow@latest'],
        workingDirectory: root, environment: environment());
    process.stdout.listen((_) {});
    process.stderr.listen((_) {});
    final tool = File(p.join(root, '.dart_tool/pubgrade/backup/tool.json'));
    while (!tool.existsSync() || tool.lengthSync() == 0) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    process.kill(ProcessSignal.sigkill);
    await process.exitCode;
    expect(snapshot(root), isNot(before));
    final pub = (jsonDecode(tool.readAsStringSync()) as Map)['pid'] as int;

    final blocked = await run(root, app, ['--all']);
    expect(blocked.exitCode, ExitCode.busy);
    expect(blocked.stderr, contains('pubgrade restore'));

    final restored = await run(root, app, ['restore']);
    expect(restored.exitCode, 0, reason: '${restored.stderr}');
    expect(snapshot(root), before);
    if (!Platform.isWindows) {
      // The orphaned pub is gone, so it cannot write the lockfile later.
      expect((await Process.run('ps', ['-p', '$pub'])).exitCode, 1);
    }
  });

  for (final (signal, code) in [
    (ProcessSignal.sigint, 130),
    (ProcessSignal.sigterm, 143),
    (ProcessSignal.sighup, 129),
  ]) {
    test('$signal in the middle rolls back', () async {
      final root = await project({
        'pubspec.yaml':
            pubspec.replaceFirst('  steady: any\n', '  slow: ^1.0.0\n'),
      });
      final before = snapshot(root);
      final process = await Process.start(app, ['-p', 'slow@latest'],
          workingDirectory: root, environment: environment());
      process.stdout.listen((_) {});
      final errors = process.stderr.transform(utf8.decoder).join();
      final tool = File(p.join(root, '.dart_tool/pubgrade/backup/tool.json'));
      while (!tool.existsSync()) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      process.kill(signal);
      expect(await process.exitCode, code);
      expect(await errors, contains('Your files are as they were.'));
      expect(snapshot(root), before);
      expect(Backup.find(root), isNull);
    }, testOn: '!windows');
  }

  test('--json outputs one JSON object on unknown flags and on SIGTERM',
      () async {
    final root = await project({
      'pubspec.yaml':
          pubspec.replaceFirst('  steady: any\n', '  slow: ^1.0.0\n'),
    });
    final badFlag = await run(root, app, ['--json', '--no-such-flag']);
    expect(badFlag.exitCode, ExitCode.usage);
    expect(badFlag.stderr, isEmpty);
    final badJson = jsonOf(badFlag);
    expect(badJson['status'], 'error');
    expect((badJson['error']! as Map)['code'], ExitCode.usage);

    if (!Platform.isWindows) {
      final before = snapshot(root);
      final process = await Process.start(app, ['--json', '-p', 'slow@latest'],
          workingDirectory: root, environment: environment());
      final stdout = process.stdout.transform(utf8.decoder).join();
      final stderr = process.stderr.transform(utf8.decoder).join();
      final tool = File(p.join(root, '.dart_tool/pubgrade/backup/tool.json'));
      while (!tool.existsSync() || tool.lengthSync() == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      process.kill(ProcessSignal.sigterm);
      expect(await process.exitCode, 143);
      expect(await stderr, isEmpty);
      final json = jsonDecode(await stdout) as Map<String, Object?>;
      expect(json['status'], 'cancelled');
      expect((json['error']! as Map)['code'], 143);
      expect(snapshot(root), before);
    }
  });

  test('a pubspec that cannot be written is an error, not a rollback',
      () async {
    final root = await project({'pubspec.yaml': pubspec});
    final before = snapshot(root);
    final file = p.join(root, 'pubspec.yaml');
    void readOnly(bool on) => Platform.isWindows
        ? Process.runSync('attrib', [on ? '+R' : '-R', file])
        : Process.runSync('chmod', [on ? '444' : '644', file]);
    readOnly(true);
    addTearDown(() => readOnly(false));
    final result = await run(root, app, ['--package', 'alpha', '--json']);
    expect(result.exitCode, ExitCode.io, reason: '${result.stderr}');
    expect(jsonOf(result)['status'], 'error');
    expect(snapshot(root), before);
    expect(Backup.find(root), isNull);
  });

  test('changelog downloads from the server of the package', () async {
    final root = makeProject({
      'pubspec.yaml': 'name: demo\nenvironment:\n  sdk: ^3.5.0\n'
          'dependencies:\n'
          '  alpha: {hosted: "${server.url}", version: 1.0.1}\n'
          '  zero: {hosted: "${server.url}", version: 0.1.0}\n',
    });
    // pub's default server is not the one that has the packages.
    final env = {
      ...environment(),
      'PUB_HOSTED_URL': 'http://localhost:1',
      // An empty cache in a folder with a space.
      'PUB_CACHE': p.join(shared.path, 'other cache'),
    };
    Future<ProcessResult> at(String tool, List<String> args) =>
        Process.run(tool, args,
            workingDirectory: root,
            environment: env,
            // The app writes UTF-8, also where the system's encoding differs.
            stdoutEncoding: utf8,
            stderrEncoding: utf8);
    final got = await at(Platform.resolvedExecutable, ['pub', 'get']);
    expect(got.exitCode, 0, reason: '${got.stderr}');
    final before = snapshot(root);

    final json = jsonOf(await at(app, ['changelog', 'alpha', '--json']));
    expect(json['status'], 'changelog');
    expect(json['link'], '${server.url}/packages/alpha');
    final sections = (json['sections'] as List).cast<Map<String, Object?>>();
    expect(sections.map((s) => s['version']), ['2.0.0', '1.2.0']);
    expect(sections.map((s) => s['breakingVersion']), [true, false]);
    expect(sections.last['text'], '## 1.2.0\n\n- Add `newName`.');

    // The archive is where the upgrade looks for it, and nothing else moved.
    final package = File(p.join(root, '.dart_tool', 'package_config.json'));
    final uri = RegExp(r'"(file:[^"]*)alpha-1\.0\.1"')
        .firstMatch(package.readAsStringSync())!
        .group(1)!;
    expect(File(p.join(p.fromUri(uri), 'alpha-2.0.0', 'pubspec.yaml')),
        predicate((File file) => file.existsSync()));
    expect(snapshot(root), before);

    final plain = await at(app, ['changelog', 'alpha@latest']);
    expect(plain.exitCode, 0);
    expect(plain.stdout, contains('• BREAKING: remove `oldName`.'));
    expect(plain.stdout, isNot(contains('\x1b')));
    final none = await at(app, ['changelog', 'zero']);
    expect(none.exitCode, 0);
    expect(none.stderr, contains('zero 0.2.0 has no changelog.'));
    final unknown = await at(app, ['changelog', 'nothing', '--json']);
    expect(unknown.exitCode, ExitCode.usage);
    expect(jsonOf(unknown)['status'], 'error');
    expect((await at(app, ['changelog'])).exitCode, ExitCode.usage);
  });

  test('SIGTERM during changelog --json stops pub and prints JSON', () async {
    final root = await project({
      'pubspec.yaml':
          pubspec.replaceFirst('  steady: any\n', '  slow: ^1.0.0\n'),
    });
    final before = snapshot(root);
    final process = await Process.start(
      app,
      ['changelog', 'slow', '--json'],
      workingDirectory: root,
      environment: environment(),
    );
    final stdout = process.stdout.transform(utf8.decoder).join();
    final stderr = process.stderr.transform(utf8.decoder).join();
    Future<bool> downloading() async {
      final ps = await Process.run('ps', ['-A', '-o', 'command=']);
      return '${ps.stdout}'.contains('cache add slow --version 2.0.0');
    }

    while (!await downloading()) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    process.kill(ProcessSignal.sigterm);
    expect(await process.exitCode, 143);
    expect(await stderr, isEmpty);
    final json = jsonDecode(await stdout) as Map<String, Object?>;
    expect(json['status'], 'cancelled');
    expect((json['error']! as Map)['code'], 143);
    expect(await downloading(), isFalse);
    expect(snapshot(root), before);
  }, testOn: '!windows');

  test('a second run while an upgrade is active reports busy, not unfinished',
      () async {
    final root = await project({
      'pubspec.yaml':
          pubspec.replaceFirst('  steady: any\n', '  slow: ^1.0.0\n'),
    });
    final before = snapshot(root);
    final first = await Process.start(app, ['-p', 'slow@latest'],
        workingDirectory: root, environment: environment());
    first.stdout.listen((_) {});
    first.stderr.listen((_) {});
    final tool = File(p.join(root, '.dart_tool/pubgrade/backup/tool.json'));
    while (!tool.existsSync() || tool.lengthSync() == 0) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    try {
      final second = await run(root, app, ['--all']);
      expect(second.exitCode, ExitCode.busy);
      expect(second.stderr, contains('Another pubgrade is changing'));
      expect(second.stderr, isNot(contains('did not finish')));
    } finally {
      first.kill(ProcessSignal.sigterm);
      await first.exitCode;
    }
    expect(snapshot(root), before);
  }, testOn: '!windows');
}

bool _dartIsOlderThan(int major, int minor) {
  final [a, b, ...] = Platform.version.split('.').map(int.tryParse).toList();
  return a! < major || (a == major && b! < minor);
}
