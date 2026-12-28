import 'dart:convert';
import 'dart:io';

import 'package:dart_tui/cli.dart';
import 'package:dart_tui/testing.dart';
import 'package:path/path.dart' as p;
import 'package:pubgrade/src/backup.dart';
import 'package:pubgrade/src/cli.dart';
import 'package:pubgrade/src/errors.dart';
import 'package:pubgrade/src/pubspec.dart';
import 'package:pubgrade/src/tools.dart';
import 'package:test/test.dart';

import 'support/helpers.dart';
import 'support/sample.dart';

Map<String, Object?> jsonOf(CliResult result) =>
    jsonDecode(result.out) as Map<String, Object?>;

List<Object?> pluck(Object? list, String key) =>
    [for (final item in list! as List<Object?>) (item! as Map)[key]];

void main() {
  test('--version, the pubspec and the changelog name the same version',
      () async {
    final result = await runCli(['--version'], FakeTools(sampleOutdated()).run);
    final version = RegExp(r'^version: (\S+)$', multiLine: true)
        .firstMatch(File('pubspec.yaml').readAsStringSync())![1]!;
    expect(result.code, 0);
    expect(result.out.trim(), '$appName version $version');
    expect(File('CHANGELOG.md').readAsStringSync(), startsWith('## $version '));
  });

  test('without flags it reports, changes nothing and asks nothing', () async {
    final root = makeProject({'pubspec.yaml': samplePubspec});
    final before = snapshot(root);
    final tools = FakeTools(sampleOutdated());
    final result = await runCli(['-C', root], tools.run);
    expect(result.code, 0);
    expect(result.out, contains('http          0.13.6   1.7.0'));
    expect(result.out, contains('Nothing was changed.'));
    expect(snapshot(root), before);
    expect(Directory(p.join(root, '.dart_tool')).existsSync(), isFalse);
    expect(tools.calls, ['dart pub outdated --json']);
  });

  test('--json prints only JSON, with every fact about a package', () async {
    final root = makeProject({'pubspec.yaml': samplePubspec});
    final result =
        await runCli(['--json', '-C', root], FakeTools(sampleOutdated()).run);
    final json = jsonOf(result);
    expect(json['status'], 'report');
    expect(result.err, isEmpty);
    final packages = {
      for (final package in json['packages']! as List<Object?>)
        (package! as Map)['name']: package as Map,
    };
    expect(packages.keys, isNot(contains('transitive')));
    expect(packages['http'], {
      'name': 'http',
      'kind': 'direct',
      'current': '0.13.6',
      'compatible': '0.13.6',
      'resolvable': '1.7.0',
      'latest': '1.7.0',
      'change': 'breaking',
      'breaking': true,
      'pinned': false,
      'discontinued': false,
      'replacedBy': null,
      'retracted': false,
      'advisory': false,
      'constraints': [
        {'file': 'pubspec.yaml', 'constraint': '^0.13.0'},
      ],
    });
    expect(
        packages['old_thing'],
        allOf(containsPair('discontinued', true),
            containsPair('replacedBy', 'new_thing')));
    expect(packages['pinned_thing'], containsPair('pinned', true));
    expect(packages['yaml'], containsPair('advisory', true));
    expect(packages['stuck'], containsPair('change', 'held-back'));
    expect(packages['lints'], containsPair('kind', 'dev'));
    expect(json['skipped'], [
      {'name': 'local_kit', 'reason': 'comes from a path'},
    ]);
  });

  test('--safe leaves out breaking, pinned and held back packages', () async {
    final root = makeProject({'pubspec.yaml': samplePubspec});
    final before = snapshot(root);
    final result = await runCli(['--safe', '--dry-run', '--json', '-C', root],
        FakeTools(sampleOutdated(), gitStatus: ' M pubspec.yaml\n').run);
    final json = jsonOf(result);
    expect(json['status'], 'dry-run');
    expect(pluck(json['changes'], 'name'), ['collection', 'old_thing']);
    expect(json['uncommitted'], ['pubspec.yaml']);
    expect(json['diff'], contains('+  collection: ^1.19.1'));
    expect(snapshot(root), before);
  });

  test('--safe never takes a version that can need a breaking one', () async {
    // From a real project: gen 10.6.0 is a minor version, but needs lib 13.
    final root = makeProject({
      'pubspec.yaml': 'dependencies:\n  gen: ^10.5.0\n  lib: ^10.0.0\n',
    });
    final result = await runCli(
        ['--safe', '-n', '--json', '-C', root],
        FakeTools([
          pub('gen', '10.5.0', resolvable: '10.6.0'),
          pub('lib', '10.0.1', upgradable: '10.0.2', resolvable: '13.3.0'),
        ]).run);
    expect(jsonOf(result)['changes'], [
      {'name': 'lib', 'from': '10.0.1', 'to': '10.0.2', 'breaking': false},
    ]);
  });

  test('--all applies, keeps the comments and reports', () async {
    final root = makeProject({'pubspec.yaml': samplePubspec});
    final tools = FakeTools(sampleOutdated());
    final result = await runCli(
        ['--all', '--exclude', 'lints', '--test', '-C', root], tools.run);
    expect(result.code, 0, reason: result.err);
    expect(
      File(p.join(root, 'pubspec.yaml')).readAsStringSync(),
      samplePubspec
          .replaceFirst('^1.17.0', '^1.19.1')
          .replaceFirst('http: ^0.13.0', 'http: ^1.7.0')
          .replaceFirst('old_thing: ^1.0.0', 'old_thing: ^1.0.4')
          .replaceFirst('<3.1.2', '<4.0.0'),
    );
    // yaml's old version still fits its new range, so pub get would keep it.
    expect(tools.calls.last, 'dart pub upgrade yaml --no-example');
    expect(result.out, contains('Upgraded 4 packages.'));
    expect(Backup.find(root), isNull);
  });

  test('after a success, says which tests to run when none were', () async {
    Future<String> out(Map<String, String> files, [String? flag]) async {
      final root = makeProject(
          {'pubspec.yaml': 'dependencies:\n  a: ^1.0.0\n', ...files});
      return (await runCli(['--all', if (flag != null) flag, '-C', root],
              FakeTools([pub('a', '1.0.0', resolvable: '2.0.0')]).run))
          .out;
    }

    const test = {'test/a_test.dart': ''};
    expect(await out(test), endsWith('Tests were not run. Next: dart test\n'));
    expect(await out(test, '--test'), isNot(contains('were not run')));
    expect(await out({}), isNot(contains('were not run')));
    expect(await out({'test': 'not a directory'}),
        isNot(contains('were not run')));
    expect(
        await out({
          'pubspec.yaml': 'workspace: [app]\ndependencies:\n  a: ^1.0.0\n',
          'app/pubspec.yaml': 'name: app\nresolution: workspace\n'
              'dependencies: {flutter: {sdk: flutter}}\n',
          'app/test/a_test.dart': '',
        }),
        endsWith('Next: flutter test in app\n'));
    expect(
        await out({
          'pubspec.yaml': 'workspace: [pkg, app]\ndependencies:\n  a: ^1.0.0\n',
          'pkg/pubspec.yaml': 'name: pkg\nresolution: workspace\n',
          'pkg/test/a_test.dart': '',
          'app/pubspec.yaml': 'name: app\nresolution: workspace\n'
              'dependencies: {flutter: {sdk: flutter}}\n',
          'app/test/a_test.dart': '',
        }),
        endsWith('Next: dart test in pkg; flutter test in app\n'));
    expect(
        await out({
          'pubspec.yaml': 'workspace: [pkg]\ndependencies:\n'
              '  flutter: {sdk: flutter}\n  a: ^1.0.0\n',
          'test/root_test.dart': '',
          'pkg/pubspec.yaml': 'name: pkg\nresolution: workspace\n',
          'pkg/test/a_test.dart': '',
        }),
        endsWith('Next: dart test in pkg; flutter test in .\n'));
  });

  test('full-screen success respects toggled test run in next-step hint',
      () async {
    Future<String> runFullScreen({required bool toggleTests}) async {
      final root = makeProject({
        'pubspec.yaml': 'dependencies:\n  a: ^1.0.0\n',
        'test/a_test.dart': '',
      });
      final out = CaptureSink();
      final err = CaptureSink();
      final logger = Logger(stdout: out, stderr: err, environment: const {});
      final tools = FakeTools([pub('a', '1.0.0', resolvable: '2.0.0')]);
      final t = TuiTester.run(
        () => createRunner(logger: logger, run: tools.run, isTerminal: true)
            .run(['upgrade', '-C', root]),
      );
      addTearDown(t.dispose);
      await t.waitFor((s) => s.contains('selected'));
      await t.press('a');
      await t.press('enter');
      if (toggleTests) await t.press('t');
      await t.press('enter');
      expect((await t.done(timeout: const Duration(seconds: 10))).value, 0);
      return plainScreen(out.text);
    }

    expect(await runFullScreen(toggleTests: false),
        endsWith('Tests were not run. Next: dart test\n'));
    expect(await runFullScreen(toggleTests: true),
        isNot(contains('were not run')));
  });

  test('--package picks by name, also pinned and held back ones', () async {
    final root = makeProject({'pubspec.yaml': samplePubspec});
    final tools = FakeTools(sampleOutdated());
    final result = await runCli(
        ['-p', 'pinned_thing,stuck@latest', '--json', '-C', root], tools.run);
    expect(result.code, 0, reason: result.out);
    final text = File(p.join(root, 'pubspec.yaml')).readAsStringSync();
    expect(text, contains('pinned_thing: 2.2.0 # 2.2 breaks printing'));
    expect(text, contains('stuck: ^3.0.0'));
    expect(tools.calls.last, 'dart pub get --no-example');
  });

  test('wrong choices end with code 64 and change nothing', () async {
    final root = makeProject({'pubspec.yaml': samplePubspec});
    final before = snapshot(root);
    for (final (args, message) in [
      (['-p', 'nope'], '"nope" is not a dependency with a newer version.'),
      (['-p', 'local_kit'], '"local_kit" comes from a path.'),
      (['-p', 'stuck'], 'Use stuck@latest to try 3.0.0.'),
      (['-p', 'http@2'], 'http@resolvable or http@latest.'),
    ]) {
      final result =
          await runCli([...args, '-C', root], FakeTools(sampleOutdated()).run);
      expect(result.code, ExitCode.usage);
      expect(result.err, contains(message));
    }
    expect(snapshot(root), before);
  });

  test('a failing pub get is explained and rolled back', () async {
    final root = makeProject(
        {'pubspec.yaml': samplePubspec, 'pubspec.lock': '# old lock\r\n'});
    final before = snapshot(root);
    final tools = FakeTools(sampleOutdated(), onGet: (root, _) async {
      File(p.join(root, 'pubspec.lock')).writeAsStringSync('half');
      return (1, 'Because a depends on b, version solving failed.');
    });
    final result = await runCli(['--all', '-C', root], tools.run);
    expect(result.code, ExitCode.rolledBack);
    expect(result.err, contains('version solving failed.'));
    expect(result.err, contains('Rolled back.'));
    expect(snapshot(root), before);
    expect(Backup.find(root), isNull);
  });

  test('failing tests are rolled back; there was no lockfile', () async {
    final root =
        makeProject({'pubspec.yaml': samplePubspec, 'test/a_test.dart': ''});
    final before = snapshot(root);
    final tools = FakeTools(sampleOutdated(),
        onTest: (_) => (1, 'Expected: 42\n  Actual: 41'));
    final result =
        await runCli(['--all', '--test', '--json', '-C', root], tools.run);
    expect(result.code, ExitCode.rolledBack);
    final json = jsonOf(result);
    expect(json['status'], 'rolled-back');
    expect(json['error'], containsPair('step', 'test'));
    expect(json['error'], containsPair('output', contains('Actual: 41')));
    expect(snapshot(root), before);
  });

  test('--no-rollback keeps the changes and says so', () async {
    final root = makeProject({'pubspec.yaml': samplePubspec});
    final tools =
        FakeTools(sampleOutdated(), onGet: (_, __) async => (1, 'no'));
    final result =
        await runCli(['--all', '--no-rollback', '-C', root], tools.run);
    expect(result.code, ExitCode.failedKept);
    expect(File(p.join(root, 'pubspec.yaml')).readAsStringSync(),
        contains('http: ^1.7.0'));
    expect(Backup.find(root), isNull);
  });

  test('an unfinished upgrade blocks the next one until restore', () async {
    final root = makeProject({'pubspec.yaml': samplePubspec});
    final before = snapshot(root);
    Backup.create(root, ['pubspec.yaml', 'pubspec.lock']);
    File(p.join(root, 'pubspec.yaml')).writeAsStringSync('name: broken\n');
    File(p.join(root, 'pubspec.lock')).writeAsStringSync('x');

    final tools = FakeTools(sampleOutdated());
    final blocked = await runCli(['--all', '--json', '-C', root], tools.run);
    expect(blocked.code, ExitCode.busy);
    expect(jsonOf(blocked)['error'],
        containsPair('message', contains('pubgrade restore')));
    expect(tools.calls, isEmpty);

    final restored = await runCli(['restore', '-C', root], tools.run);
    expect(restored.code, 0);
    expect(restored.out, contains('Restored pubspec.yaml, pubspec.lock.'));
    expect(snapshot(root), before);
    expect((await runCli(['restore', '-C', root], tools.run)).out,
        contains('nothing to restore'));
  });

  test('restore works when the crash left a broken pubspec.yaml', () async {
    final root = makeProject({'pubspec.yaml': samplePubspec});
    final before = snapshot(root);
    Backup.create(root, ['pubspec.yaml']);
    File(p.join(root, 'pubspec.yaml')).writeAsStringSync('');
    final result = await runCli(['restore', '-C', root], FakeTools([]).run);
    expect(result.code, 0, reason: result.err);
    expect(snapshot(root), before);
  });

  test('restore --discard keeps the files', () async {
    final root = makeProject({'pubspec.yaml': samplePubspec});
    Backup.create(root, ['pubspec.yaml']);
    File(p.join(root, 'pubspec.yaml')).writeAsStringSync('name: mine\n');
    await runCli(['restore', '--discard', '-C', root], FakeTools([]).run);
    expect(
        File(p.join(root, 'pubspec.yaml')).readAsStringSync(), 'name: mine\n');
    expect(Backup.find(root), isNull);
  });

  test('a pubspec that changed after the report is not overwritten', () async {
    final root = makeProject({'pubspec.yaml': samplePubspec});
    final fake = FakeTools(sampleOutdated());
    final result = await runCli(['--all', '-C', root], (exe, args,
        {required workingDirectory, environment, onLine, cancel}) async {
      if (exe == 'git') {
        File(p.join(root, 'pubspec.yaml'))
            .writeAsStringSync('$samplePubspec# edited\n');
      }
      return fake.run(exe, args,
          workingDirectory: workingDirectory, onLine: onLine, cancel: cancel);
    });
    expect(result.code, ExitCode.busy);
    expect(result.err, contains('changed on disk'));
    expect(File(p.join(root, 'pubspec.yaml')).readAsStringSync(),
        '$samplePubspec# edited\n');
  });

  group('projects', () {
    test('no pubspec.yaml', () async {
      final result = await runCli(['-C', makeProject({})], FakeTools([]).run);
      expect(result.code, ExitCode.noPubspec);
      expect(result.err, contains('No pubspec.yaml in'));
    });

    test('nothing to upgrade', () async {
      final root =
          makeProject({'pubspec.yaml': 'dependencies:\n  a: ^1.0.0\n'});
      final result = await runCli(['--all', '-C', root], FakeTools([]).run);
      expect(result.code, 0);
      expect(result.out, contains('Everything is up to date.'));
      final json =
          await runCli(['--all', '--json', '-C', root], FakeTools([]).run);
      expect(jsonOf(json)['status'], 'nothing');
    });

    test('no network: pub\'s message and code 69', () async {
      final root = makeProject({'pubspec.yaml': samplePubspec});
      final before = snapshot(root);
      final result = await runCli(
          ['--all', '-C', root],
          (_, __,
                  {required workingDirectory,
                  environment,
                  onLine,
                  cancel}) async =>
              ToolResult(
                  69, '', ['Got socket error trying to find package http.']));
      expect(result.code, ExitCode.unavailable);
      expect(result.err, contains('Got socket error'));
      expect(snapshot(root), before);
    });

    test('sources and constraints of every kind', () async {
      final root = makeProject({
        'pubspec.yaml': '''
name: x
dependencies:
  any_thing: any
  custom:
    version: ^1.0.0
    hosted: https://pub.example.com
  fork:
    git: https://example.com/fork.git
  held: ^1.0.0
  range: ">=1.0.0 <2.0.0"
  retracted: ^1.0.1
dev_dependencies:
  forced: ^1.0.0
dependency_overrides:
  held: 1.0.0
''',
        'pubspec_overrides.yaml': 'dependency_overrides:\n  forced: 1.0.0\n',
      });
      final tools = FakeTools([
        pub('any_thing', '1.0.0', resolvable: '3.0.0'),
        pub('custom', '1.0.0', resolvable: '2.0.0'),
        pub('held', '1.0.0',
            resolvable: '1.0.0', latest: '2.0.0', overridden: true),
        pub('range', '1.5.0', resolvable: '2.5.0'),
        pub('retracted', '1.0.1', resolvable: '1.0.0', retracted: true),
        pub('forced', '1.0.0', resolvable: '2.0.0'),
      ]);
      final result = await runCli(['--all', '--json', '-C', root], tools.run);
      expect(result.code, 0, reason: result.out);
      final json = jsonOf(result);
      expect(pluck(json['skipped'], 'name'), ['forced', 'fork', 'held']);
      final text = File(p.join(root, 'pubspec.yaml')).readAsStringSync();
      expect(text, contains('any_thing: any\n'));
      expect(text, contains('version: ^2.0.0\n    hosted: https'));
      expect(text, contains('range: ">=1.0.0 <3.0.0"'));
      expect(text, contains('retracted: ^1.0.0\n'));
      // These still fit their new constraints, so pub get would keep them.
      expect(tools.calls.last,
          'dart pub upgrade any_thing range retracted --no-example');
    });

    test('rolls back when only some pubspecs could be written', () async {
      final root = makeProject({
        'pubspec.yaml': 'name: root\nworkspace: [a, b]\n',
        'a/pubspec.yaml': 'name: a\nresolution: workspace\n'
            'dependencies:\n  http: ^0.13.0\n',
        'b/pubspec.yaml': 'name: b\nresolution: workspace\n'
            'dependencies:\n  http: ^0.13.0\n',
      });
      final before = snapshot(root);
      final locked = p.join(root, 'b', 'pubspec.yaml');
      void readOnly(bool on) => Platform.isWindows
          ? Process.runSync('attrib', [on ? '+R' : '-R', locked])
          : Process.runSync('chmod', [on ? '444' : '644', locked]);
      readOnly(true);
      addTearDown(() => readOnly(false));
      final tools = FakeTools([pub('http', '0.13.6', resolvable: '1.7.0')]);
      final result = await runCli(['--all', '--json', '-C', root], tools.run);
      expect(jsonOf(result)['status'], 'rolled-back');
      expect(result.code, ExitCode.rolledBack);
      expect(snapshot(root), before);
      expect(Backup.find(root), isNull);
      expect(
          tools.calls.where((call) =>
              call.startsWith('dart pub get') ||
              call.startsWith('dart pub up')),
          isEmpty);
    });

    test('a workspace changes every member that declares the package',
        () async {
      final root = makeProject({
        'pubspec.yaml': 'name: root\nworkspace: [a, b]\n',
        'a/pubspec.yaml': 'name: a\nresolution: workspace\n'
            'dependencies:\n  http: ^0.13.0\n  b: ^1.0.0\n',
        'b/pubspec.yaml': 'name: b\nresolution: workspace\n'
            'dev_dependencies:\n  http: ">=0.13.0 <0.14.0"\n',
        'a/test/a_test.dart': '',
        'b/test/b_test.dart': '',
      });
      final before = snapshot(root);
      final tested = <String>[];
      final tools = FakeTools(
        [
          pub('http', '0.13.6', resolvable: '1.7.0'),
          pub('b', '1.0.0', resolvable: '1.0.0', latest: '9.0.0'),
        ],
        onTest: (directory) {
          tested.add(p.basename(directory));
          return (tested.length == 3 ? 1 : 0, '');
        },
      );
      final args = ['--all', '--test', '-C', p.join(root, 'a')];
      expect((await runCli([...args, '--dry-run'], tools.run)).out,
          allOf(contains('a/pubspec.yaml'), contains('b/pubspec.yaml')));
      expect((await runCli(args, tools.run)).code, 0);
      expect(File(p.join(root, 'a/pubspec.yaml')).readAsStringSync(),
          contains('http: ^1.7.0\n  b: ^1.0.0\n'));
      expect(File(p.join(root, 'b/pubspec.yaml')).readAsStringSync(),
          contains('http: ">=0.13.0 <2.0.0"'));

      // The third test run fails: both members go back.
      for (final MapEntry(:key, :value) in before.entries) {
        File(p.join(root, key)).writeAsBytesSync(value);
      }
      File(p.join(root, 'pubspec.lock')).deleteSync();
      expect((await runCli(args, tools.run)).code, ExitCode.rolledBack);
      expect(tested, ['a', 'b', 'a']);
      expect(snapshot(root), before);
    });

    const flutterApp = '''
name: app
dependencies:
  flutter:
    sdk: flutter
  meta: ^1.9.0
dev_dependencies:
  flutter_test:
    sdk: flutter
''';

    test('Flutter: uses flutter, and the SDK holds back meta', () async {
      final root =
          makeProject({'pubspec.yaml': flutterApp, 'test/a_test.dart': ''});
      final tools = FakeTools([
        pub('meta', '1.9.0', resolvable: '1.16.0', latest: '1.19.0'),
      ]);
      final result = await runCli(['--all', '--test', '-C', root], tools.run);
      expect(result.code, 0, reason: result.err);
      expect(tools.calls, [
        'flutter pub outdated --json',
        startsWith('git'),
        'flutter pub get --no-example',
        'flutter test',
      ]);
      expect(File(p.join(root, 'pubspec.yaml')).readAsStringSync(),
          contains('meta: ^1.16.0'));
    });

    test('Flutter: a rollback also restores the plugin registrants', () async {
      const registrant = 'linux/flutter/generated_plugins.cmake';
      final root =
          makeProject({'pubspec.yaml': flutterApp, registrant: '# old\n'});
      final before = snapshot(root);
      final tools = FakeTools([pub('meta', '1.9.0', resolvable: '1.16.0')],
          onGet: (root, _) async {
        File(p.join(root, registrant)).writeAsStringSync('# new\n');
        File(p.join(root, '.flutter-plugins-dependencies'))
            .writeAsStringSync('{}');
        return (1, 'failed');
      });
      expect((await runCli(['--all', '-C', root], tools.run)).code, 1);
      expect(snapshot(root), before);
    });

    test('Flutter: notices before the JSON are skipped', () async {
      final root = makeProject({'pubspec.yaml': flutterApp});
      final fake = FakeTools([pub('meta', '1.9.0', resolvable: '1.16.0')]);
      final result = await runCli(['--json', '-C', root], (exe, args,
          {required workingDirectory, environment, onLine, cancel}) async {
        final result =
            await fake.run(exe, args, workingDirectory: workingDirectory);
        return ToolResult(
            0, 'Waiting for another flutter command...\n${result.stdout}', []);
      });
      expect(pluck(jsonOf(result)['packages'], 'name'), ['meta']);
    });

    test('Flutter is not installed', () async {
      final root = makeProject({'pubspec.yaml': flutterApp});
      final result = await runCli(
          ['--all', '-C', root],
          (exe, args,
                  {required workingDirectory, environment, onLine, cancel}) =>
              // The real runner, with a tool that is not there.
              runTool('no-such-$exe', args,
                  workingDirectory: workingDirectory));
      expect(result.code, ExitCode.unavailable);
      expect(result.err, contains('Cannot run "no-such-flutter"'));
    }, testOn: '!windows');

    test('Flutter: the SDK that fvm set up for the project wins', () {
      final name = Platform.isWindows ? 'flutter.bat' : 'flutter';
      final root = makeProject({'.fvm/flutter_sdk/bin/$name': ''});
      expect(sdkTool(root, flutter: true),
          p.join(root, '.fvm', 'flutter_sdk', 'bin', name));
      expect(sdkTool(makeProject({}), flutter: true), 'flutter');
    });

    test('names the Flutter of fvm in what it tells the user to run', () async {
      final name = Platform.isWindows ? 'flutter.bat' : 'flutter';
      final root = makeProject({
        'pubspec.yaml': 'workspace: [app, pkg]\ndependencies:\n  a: ^1.0.0\n',
        'app/pubspec.yaml': 'name: app\nresolution: workspace\n'
            'dependencies: {flutter: {sdk: flutter}}\n',
        'app/test/a_test.dart': '',
        'pkg/pubspec.yaml': 'name: pkg\nresolution: workspace\n',
        'pkg/test/a_test.dart': '',
        '.fvm/flutter_sdk/bin/$name': '',
      });
      final stale = await runCli(
          ['-C', root],
          (_, __,
                  {required workingDirectory,
                  environment,
                  onLine,
                  cancel}) async =>
              ToolResult(69, '', [
                'Package not available (the pubspec for sky_engine from sdk).'
              ]));
      expect(stale.err, contains('Run `fvm flutter pub get` and try again.'));

      final done = await runCli(['--all', '-C', root],
          FakeTools([pub('a', '1.0.0', resolvable: '2.0.0')]).run);
      expect(done.out,
          endsWith('Next: dart test in pkg; fvm flutter test in app\n'));
    });

    test('advises pub get when the lockfile is from another SDK', () async {
      Future<String> err(String pubspec, List<String> lines) async {
        final root = makeProject({'pubspec.yaml': pubspec});
        final result = await runCli(
            ['-C', root],
            (_, __,
                    {required workingDirectory,
                    environment,
                    onLine,
                    cancel}) async =>
                ToolResult(69, '', lines));
        expect(result.code, ExitCode.unavailable);
        expect(result.err, contains(lines.last));
        return result.err;
      }

      const flutter = 'dependencies:\n  flutter:\n    sdk: flutter\n';
      const stale = 'Package not available (the pubspec for sky_engine '
          'from sdk has no version).';
      expect(await err(flutter, [stale]),
          contains('Run `flutter pub get` and try again.'));
      expect(await err('{}', [stale]),
          contains('Run `dart pub get` and try again.'));
      // A URL in an earlier Flutter notice must not hide a stale lockfile.
      expect(
          await err(flutter, ['See https://flutter.dev for details.', stale]),
          contains('Run `flutter pub get` and try again.'));
      for (final other in [
        'Got socket error trying to find package http at https://pub.dev.',
        'Package not available (Got socket error trying to find package http).',
        'Package not available (Got TLS error trying to find package http at '
            'https://pub.dev).',
        'Package not available (Got badly formatted response trying to find '
            'package path at http://127.0.0.1:8080).',
        'Package not available (500 Internal Server Error trying to find '
            'package http at https://pub.dev).',
        'Package not available (authentication failed).',
        'Package not available (authorization failed).',
        'Package not available (could not find package http at '
            'https://pub.dev).',
        'Package not available (Failed host lookup: \'pub.dev\').',
        'Because x depends on a any which does not exist, solving failed.',
      ]) {
        expect(await err(flutter, [other]), isNot(contains('try again')),
            reason: other);
      }
    });

    test('says when the Flutter that fvm should use is not set up', () async {
      const pubspec = 'dependencies:\n  flutter:\n    sdk: flutter\n'
          '  a: ^1.0.0\n';
      String at(String fvmrc, [Map<String, String> more = const {}]) =>
          makeProject({'pubspec.yaml': pubspec, '.fvmrc': fvmrc, ...more});
      final tools = FakeTools([pub('a', '1.0.0', resolvable: '2.0.0')]);
      final root = at('{"flutter": "3.24.0"}');
      const notice = 'fvm asks for Flutter 3.24.0; this is the one on PATH. '
          'Run `fvm install`.';
      expect((await runCli(['-C', root], tools.run)).err, contains(notice));
      final json = await runCli(['--json', '-C', root], tools.run);
      expect(json.err, isEmpty);
      expect(jsonOf(json)['notices'], [notice]);

      // Warns even when `pub outdated` fails (e.g. no flutter on PATH).
      Future<ToolResult> failing(String exe, List<String> args,
              {required String workingDirectory,
              Map<String, String>? environment,
              void Function(String line)? onLine,
              Cancel? cancel}) async =>
          ToolResult(69, '', ['Cannot run "$exe".']);
      final failedPlain = await runCli(['-C', root], failing);
      expect(failedPlain.code, ExitCode.unavailable);
      expect(failedPlain.err, contains(notice));
      final failedJson = await runCli(['--json', '-C', root], failing);
      expect(failedJson.err, isEmpty);
      expect(jsonOf(failedJson)['status'], 'error');

      // Full-screen mode warns even when nothing is upgradable and it quits.
      final out = CaptureSink();
      final err = CaptureSink();
      final logger = Logger(stdout: out, stderr: err, environment: const {});
      final t = TuiTester.run(
        () => createRunner(
                logger: logger, run: FakeTools([]).run, isTerminal: true)
            .run(['upgrade', '-C', root]),
      );
      addTearDown(t.dispose);
      expect((await t.done(timeout: const Duration(seconds: 10))).value, 0);
      expect(plainScreen(err.text), contains(notice));
      expect(plainScreen(out.text), contains('Everything is up to date.'));

      // Workspace with `.fvmrc` at root and Flutter only in a member.
      final ws = makeProject({
        'pubspec.yaml': 'workspace: [app]\n',
        '.fvmrc': '{"flutter": "3.24.0"}',
        'app/pubspec.yaml': 'name: app\nresolution: workspace\n'
            'dependencies:\n  flutter:\n    sdk: flutter\n  a: ^1.0.0\n',
      });
      final wsJson =
          await runCli(['--json', '-C', p.join(ws, 'app')], tools.run);
      expect(wsJson.err, isEmpty);
      expect(jsonOf(wsJson)['notices'], [notice]);

      // `changelog` command emits the fvm notice in plain and --json modes.
      final cachedRoot = at('{"flutter": "3.24.0"}', {
        'cache/a-2.0.0/pubspec.yaml': '',
        'cache/a-2.0.0/CHANGELOG.md': '## 2.0.0\n- change\n',
      });
      Directory(p.join(cachedRoot, '.dart_tool')).createSync();
      File(p.join(cachedRoot, '.dart_tool', 'package_config.json'))
          .writeAsStringSync(jsonEncode({
        'packages': [
          {
            'name': 'a',
            'rootUri': '${p.toUri(p.join(cachedRoot, 'cache/a-1.0.0'))}',
          },
        ],
      }));
      final clPlain =
          await runCli(['changelog', 'a', '-C', cachedRoot], tools.run);
      expect(clPlain.code, 0);
      expect(clPlain.err, contains(notice));
      final clJson = await runCli(
          ['changelog', 'a', '--json', '-C', cachedRoot], tools.run);
      expect(clJson.code, 0);
      expect(clJson.err, isEmpty);
      expect(jsonOf(clJson)['notices'], [notice]);
      final clFailed = await runCli(['changelog', 'a', '-C', root], failing);
      expect(clFailed.code, ExitCode.unavailable);
      expect(clFailed.err, contains(notice));
      final clFailedJson =
          await runCli(['changelog', 'a', '--json', '-C', root], failing);
      expect(clFailedJson.err, isEmpty);
      expect(jsonOf(clFailedJson)['status'], 'error');

      final dirFvmrc = makeProject({'pubspec.yaml': pubspec});
      Directory(p.join(dirFvmrc, '.fvmrc')).createSync();
      final badUtf8 = makeProject({'pubspec.yaml': pubspec});
      File(p.join(badUtf8, '.fvmrc')).writeAsBytesSync([0xFF, 0xFE]);

      final name = Platform.isWindows ? 'flutter.bat' : 'flutter';
      for (final fine in [
        at('{"flutter": "3.24.0"}', {'.fvm/flutter_sdk/bin/$name': ''}),
        at('{"flutter": "3.24.0", "pad": "${'x' * 70000}"}'),
        at('{"flutter": "\\u001b[2J"}'),
        at('[]'),
        at('no json'),
        dirFvmrc,
        badUtf8,
        makeProject({'pubspec.yaml': pubspec}),
        makeProject({'pubspec.yaml': '{}', '.fvmrc': '{"flutter": "3.24.0"}'}),
      ]) {
        expect(fvmNotice(Project.load(fine)), isNull);
      }
    });

    test('fvmNotice ignores a named pipe or device symlink .fvmrc', () {
      const pubspec = 'dependencies:\n  flutter:\n    sdk: flutter\n';
      final pipeRoot = makeProject({'pubspec.yaml': pubspec});
      expect(
          Process.runSync('mkfifo', [p.join(pipeRoot, '.fvmrc')]).exitCode, 0);
      expect(fvmNotice(Project.load(pipeRoot)), isNull);

      final devRoot = makeProject({'pubspec.yaml': pubspec});
      Link(p.join(devRoot, '.fvmrc')).createSync('/dev/zero');
      expect(fvmNotice(Project.load(devRoot)), isNull);
    }, testOn: '!windows');

    test('a project that does not resolve today can still be fixed', () async {
      final root =
          makeProject({'pubspec.yaml': 'dependencies:\n  a: ^1.0.0\n'});
      final result = await runCli(['--all', '--json', '-C', root],
          FakeTools([pub('a', null, resolvable: '2.0.0')]).run);
      expect(pluck(jsonOf(result)['changes'], 'to'), ['2.0.0']);
    });
  });

  test('a cancelled tool is stopped with everything it started', () async {
    final root = makeProject({
      // Like flutter: a shell that runs the real work in a child.
      'tool.sh': '#!/bin/sh\n'
          'sh -c "echo started; sleep 2; echo late > late.txt" &\nwait\n',
    });
    final cancel = Cancel();
    final result = await runTool('sh', ['tool.sh'],
        workingDirectory: root,
        onLine: (_) => cancel.request(),
        cancel: cancel);
    expect(result.exitCode, ExitCode.cancelled);
    await Future<void>.delayed(const Duration(milliseconds: 2300));
    expect(File(p.join(root, 'late.txt')).existsSync(), isFalse);
  }, testOn: '!windows');

  test(
      'withDefaultCommand keeps upgrade for package/dir names matching commands',
      () {
    expect(withDefaultCommand(['-p', 'restore']), ['upgrade', '-p', 'restore']);
    expect(withDefaultCommand(['-C', 'help']), ['upgrade', '-C', 'help']);
    expect(withDefaultCommand(['--all', '--help']),
        ['upgrade', '--all', '--help']);
    expect(withDefaultCommand(['--plain', '-p', 'restore']),
        ['--plain', 'upgrade', '-p', 'restore']);
    expect(withDefaultCommand(['--plain', 'restore']), ['--plain', 'restore']);
    expect(withDefaultCommand(['--help']), ['--help']);
  });

  test('--all --safe and --safe --latest are rejected with code 64', () async {
    final root = makeProject({'pubspec.yaml': samplePubspec});
    for (final args in [
      ['--all', '--safe', '--json', '-C', root],
      ['--safe', '--latest', '--json', '-C', root],
    ]) {
      final result = await runCli(args, FakeTools(sampleOutdated()).run);
      expect(result.code, ExitCode.usage, reason: '$args');
      final json = jsonOf(result);
      expect(json['status'], 'error');
      expect((json['error']! as Map)['code'], ExitCode.usage);
      expect(result.err, isEmpty);
    }
  });

  test('--json prints one JSON object on flag and usage errors', () async {
    final root = makeProject({'pubspec.yaml': samplePubspec});
    for (final args in [
      ['--json', '--no-such-flag', '-C', root],
      ['--json', 'extra_arg', '-C', root],
      ['--json', '--all', '-p', 'http', '-C', root],
      ['changelog', '--json', '-C', root],
      ['changelog', 'a', 'b', '--json', '-C', root],
      ['changelog', '--json', '--no-such-flag', '-C', root],
    ]) {
      final result = await runCli(args, FakeTools(sampleOutdated()).run);
      expect(result.code, ExitCode.usage, reason: '$args');
      final json = jsonOf(result);
      expect(json['status'], 'error');
      expect((json['error']! as Map)['code'], ExitCode.usage);
      expect(result.err, isEmpty);
    }
    final noPubspec = await runCli(
        ['changelog', 'http', '--json', '-C', makeProject({})],
        FakeTools([]).run);
    expect(noPubspec.code, ExitCode.noPubspec);
    expect(jsonOf(noPubspec)['status'], 'error');
    expect(noPubspec.err, isEmpty);
  });

  test('changelog omits the link line when no valid server URL exists',
      () async {
    final root = makeProject({
      'pubspec.yaml': 'name: x\ndependencies:\n'
          '  alpha:\n    hosted: "https:///bad"\n    version: ^1.0.0\n',
      'cache/alpha-2.0.0/pubspec.yaml': '',
    });
    Directory(p.join(root, '.dart_tool')).createSync();
    File(p.join(root, '.dart_tool', 'package_config.json'))
        .writeAsStringSync(jsonEncode({
      'packages': [
        {
          'name': 'alpha',
          'rootUri': '${p.toUri(p.join(root, 'cache/alpha-1.0.0'))}',
        },
      ],
    }));
    final result = await runCli(
      ['changelog', 'alpha', '-C', root],
      FakeTools([pub('alpha', '1.0.0', resolvable: '2.0.0')]).run,
    );
    expect(result.code, 0);
    expect(result.out, isEmpty);
    expect(result.err, contains('alpha 2.0.0 has no changelog.'));
  });

  test('restore rejects unexpected positional arguments', () async {
    final root = makeProject({'pubspec.yaml': samplePubspec});
    Backup.create(root, ['pubspec.yaml']);
    File(p.join(root, 'pubspec.yaml')).writeAsStringSync('name: edited\n');
    await expectLater(
      () => runCli(['restore', 'discard', '-C', root], FakeTools([]).run),
      throwsA(isA<Exception>()),
    );
    // The file was not overwritten by a mis-typed `restore discard`.
    expect(File(p.join(root, 'pubspec.yaml')).readAsStringSync(),
        'name: edited\n');
    expect(Backup.find(root), isNotNull);
  });

  test('read-only .dart_tool returns exit code 74, not 75', () async {
    final root =
        makeProject({'pubspec.yaml': samplePubspec, '.dart_tool/keep': ''});
    final dt = Directory(p.join(root, '.dart_tool'));
    Process.runSync('chmod', ['555', dt.path]);
    addTearDown(() => Process.runSync('chmod', ['755', dt.path]));
    final result = await runCli(
        ['--all', '--json', '-C', root], FakeTools(sampleOutdated()).run);
    expect(result.code, ExitCode.io);
    final json = jsonOf(result);
    expect(json['status'], 'error');
    expect((json['error']! as Map)['code'], ExitCode.io);
  }, testOn: '!windows');
}
