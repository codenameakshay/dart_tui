import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:dart_tui/testing.dart';
import 'package:path/path.dart' as p;
import 'package:pubgrade/src/backup.dart';
import 'package:pubgrade/src/errors.dart';
import 'package:pubgrade/src/pubspec.dart';
import 'package:pubgrade/src/tools.dart';
import 'package:pubgrade/src/tui.dart';
import 'package:test/test.dart';

import 'support/helpers.dart';
import 'support/sample.dart';

void main() {
  late String root;
  late TuiTester t;

  void start(
    RunTool run, {
    Map<String, String> files = const {'pubspec.yaml': samplePubspec},
    int width = 100,
    int height = 24,
  }) {
    root = makeProject(files);
    t = TuiTester.run(() => runUpgrader(Project.load(root), run),
        width: width, height: height);
    addTearDown(t.dispose);
  }

  Future<void> loaded() => t.waitFor((s) => s.contains('selected'));
  Future<Ending> end() async =>
      (await t.done(timeout: const Duration(seconds: 10))).value! as Ending;
  String pubspec() => File(p.join(root, 'pubspec.yaml')).readAsStringSync();

  test('shows the dependencies before pub has answered', () async {
    final answer = Completer<void>();
    final fake = FakeTools(sampleOutdated());
    start((exe, args, {required workingDirectory, onLine, cancel}) async {
      await answer.future;
      return fake.run(exe, args, workingDirectory: workingDirectory);
    });
    await t.waitFor((s) => s.contains('http          ^0.13.0'));
    expect(t.screen, contains('looking for newer versions'));
    answer.complete();
    await loaded();
    expectScreen(t.screen, 'test/goldens/pick.txt');
    await t.press('a');
    await t.press('down');
    expectScreen(t.screen, 'test/goldens/pick_all.txt');
    await t.press('enter');
    expectScreen(t.screen, 'test/goldens/review.txt');
  });

  test('selects, retargets and applies', () async {
    final tools = FakeTools(sampleOutdated());
    start(tools.run);
    await loaded();
    await t.press('enter');
    expect(t.screen, contains('Nothing is selected.'));

    await t.press('b');
    expect(t.screen, contains('2 selected'));
    expect(t.screen, isNot(contains('[x] http')));
    await t.press('down');
    await t.press('space');
    expect(t.screen, contains('[x] http'));
    await t.press('t');
    expect(t.screen, contains('no other version of http'));
    await t.press('G');
    await t.press('space');
    expect(t.screen, contains('local_kit comes from a path.'));

    await t.press('enter');
    expect(t.screen, contains('+  http: ^1.7.0 # 1.0 renames the client'));
    expect(t.screen, contains('run tests: off'));
    await t.press('enter');
    final ending = await end();
    expect(ending.exitCode, 0);
    expect(ending.upgrade!.plan.targets, hasLength(3));
    expect(pubspec(), contains('http: ^1.7.0'));
    expect(pubspec(), contains('lints: ^2.0.0'));
    expect(Backup.find(root), isNull);
  });

  test('t moves a package between its targets, b picks the safe one', () async {
    start(FakeTools([
      pub('http', '0.13.3',
          upgradable: '0.13.6', resolvable: '1.2.0', latest: '1.7.0'),
    ]).run);
    await loaded();
    expect(t.screen, contains('0.13.3 → 1.2.0'));
    await t.press('b');
    expect(t.screen, contains('[x] http  0.13.3 → 0.13.6  patch'));
    await t.press('t');
    expect(t.screen, contains('0.13.3 → 1.2.0'));
    await t.press('t');
    expect(t.screen, contains('0.13.3 → 1.7.0'));
    expect(t.screen, contains('pub says 1.7.0 does not work'));
    await t.press('t');
    expect(t.screen, contains('0.13.3 → 0.13.6'));
  });

  test('the filter narrows the list, and "all" then means these', () async {
    start(FakeTools(sampleOutdated()).run);
    await loaded();
    await t.press('/');
    await t.type('li');
    expect(t.screen, contains('lints'));
    expect(t.screen, isNot(contains('http')));
    await t.press('enter');
    await t.press('a');
    await t.press('esc');
    expect(t.screen, contains('1 selected'));
    expect(t.screen, contains('http'));
    await t.press('/');
    await t.type('zzz🎯');
    expect(t.screen, contains('No package matches'));
    await t.press('space');
    await t.press('down');
    await t.press('enter');
    await t.press('space');
    await t.press('enter');
    expect(t.screen, contains('+  lints: ^6.1.0'));
  });

  test('a failure shows why, and r restores every byte', () async {
    start(
        FakeTools(sampleOutdated(), onGet: (root, _) async {
          File(p.join(root, 'pubspec.lock')).writeAsStringSync('half');
          return (1, 'Because a depends on b, version solving failed.');
        }).run,
        files: {
          'pubspec.yaml': samplePubspec,
          'pubspec.lock': 'old\r\n',
        });
    final before = snapshot(root);
    await loaded();
    for (final key in ['a', 'enter', 'enter']) {
      await t.press(key);
    }
    await t.waitFor((s) => s.contains('failed: get packages'));
    expect(t.screen, contains('version solving failed.'));
    expect(pubspec(), contains('http: ^1.7.0'));
    await t.press('r');
    final ending = await end();
    expect(ending.exitCode, ExitCode.rolledBack);
    expect(snapshot(root), before);
  });

  test('failing tests: k keeps the changes', () async {
    start(
      FakeTools(sampleOutdated(), onTest: (_) => (1, 'Actual: 41')).run,
      files: {'pubspec.yaml': samplePubspec, 'test/a_test.dart': ''},
    );
    await loaded();
    for (final key in ['a', 'enter', 't', 'enter']) {
      await t.press(key);
    }
    await t.waitFor((s) => s.contains('failed: run the tests'));
    expect(t.screen, contains('Actual: 41'));
    await t.press('k');
    expect((await end()).exitCode, ExitCode.failedKept);
    expect(pubspec(), contains('http: ^1.7.0'));
    expect(Backup.find(root), isNull);
  });

  /// `pub get` that writes a lockfile and then hangs until it is cancelled.
  Future<(int, String)> hang(String root, Cancel? cancel) async {
    File(p.join(root, 'pubspec.lock')).writeAsStringSync('half');
    await cancel!.future;
    // Something that is still written while the tool is being stopped.
    File(p.join(root, 'pubspec.lock')).writeAsStringSync('late');
    return (ExitCode.cancelled, '');
  }

  test('Ctrl+C in the middle rolls back', () async {
    start(FakeTools(sampleOutdated(), onGet: hang).run);
    final before = snapshot(root);
    await loaded();
    for (final key in ['a', 'enter', 'enter']) {
      await t.press(key);
    }
    await t.waitFor((s) => s.contains('stop and roll back'));
    await t.press('q'); // Not a stop key here.
    expect(t.isRunning, isTrue);
    await t.press('ctrl+c');
    final ending = await end();
    expect(ending.exitCode, ExitCode.cancelled);
    expect(ending.message, contains('as they were'));
    expect(snapshot(root), before);
  });

  test('a program that is stopped from outside rolls back too', () async {
    start(FakeTools(sampleOutdated(), onGet: hang).run);
    final before = snapshot(root);
    await loaded();
    for (final key in ['a', 'enter', 'enter']) {
      await t.press(key);
    }
    await t.waitFor((s) => s.contains('stop and roll back'));
    // SIGTERM and a closed terminal end the program this way.
    await t.quit(timeout: const Duration(seconds: 10));
    expect(snapshot(root), before);
    expect(Backup.find(root), isNull);
  });

  test('no network: shows why, and r tries again', () async {
    var tries = 0;
    final fake = FakeTools(sampleOutdated());
    start((exe, args, {required workingDirectory, onLine, cancel}) async {
      if (exe != 'git' && tries++ == 0) {
        return ToolResult(69, '', ['Got socket error']);
      }
      return fake.run(exe, args, workingDirectory: workingDirectory);
    });
    await t.waitFor((s) => s.contains('Got socket error'));
    await t.press('r');
    await loaded();
    await t.press('q');
    expect((await end()).exitCode, ExitCode.cancelled);
  });

  test('nothing to upgrade ends by itself', () async {
    start(FakeTools([]).run);
    final ending = await end();
    expect(ending.exitCode, 0);
    expect(ending.message,
        'Everything is up to date.\nlocal_kit comes from a path.');
  });

  test('every screen fits any terminal', () async {
    start(
      FakeTools(sampleOutdated(), onGet: (_, __) async => (1, 'x ' * 300)).run,
    );
    Future<void> squeeze() async {
      for (final (width, height) in [
        (1, 1), (3, 2), (20, 4), (40, 9), (84, 10), (300, 60), (0, 0),
        (100, 24), //
      ]) {
        await t.resize(width, height);
        final lines = t.screen.split('\n');
        expect(lines.length, height == 0 ? 1 : height);
        for (final line in lines) {
          expect(line.length, lessThanOrEqualTo(width));
        }
      }
    }

    await loaded();
    await squeeze();
    await t.press('a');
    await t.press('enter');
    await squeeze();
    await t.press('enter');
    await t.waitFor((s) => s.contains('failed: get packages'));
    await squeeze();
  });

  test('a list of 2000 packages stays fast', () async {
    String name(int i) => 'package_${'$i'.padLeft(4, '0')}';
    Future<TuiTester> list(int length) async {
      start(
        FakeTools([
          for (var i = 0; i < length; i++)
            pub(name(i), '1.0.0', resolvable: '2.0.0'),
        ]).run,
        files: {
          'pubspec.yaml': 'name: big\ndependencies:\n'
              '${[
            for (var i = 0; i < length; i++) '  ${name(i)}: ^1.0.0\n'
          ].join()}',
        },
      );
      await loaded();
      return t;
    }

    Future<int> microseconds(TuiTester tester) async {
      final clock = Stopwatch()..start();
      for (final key in ['down', 'up']) {
        for (var i = 0; i < 10; i++) {
          await tester.press(key);
        }
      }
      return clock.elapsedMicroseconds;
    }

    // Only the rows on screen are drawn, so a key in a long list costs little
    // more than in one that just fills the screen: about 3 times, because the
    // header counts every package. Drawing every row makes it 10 times and
    // more. The two lists take turns, and the best of many short rounds counts,
    // because a limit in milliseconds fails on a busy machine.
    final short = await list(40), long = await list(2000);
    var bestShort = await microseconds(short);
    var bestLong = await microseconds(long);
    for (var round = 1; round < 16; round++) {
      bestShort = math.min(bestShort, await microseconds(short));
      bestLong = math.min(bestLong, await microseconds(long));
    }
    expect(bestLong / bestShort, lessThan(7),
        reason: '20 keys: $bestLong µs in 2000 packages, '
            '$bestShort µs in 40');

    expect(long.screen, contains('› [ ] package_0000'));
    await long.press('G');
    expect(long.screen, contains('› [ ] package_1999'));
  });

  test('rollback failure in TUI returns io exit code without double rollback',
      () async {
    start(
      FakeTools(sampleOutdated(), onGet: (root, _) async {
        Process.runSync('chmod', ['444', p.join(root, 'pubspec.yaml')]);
        return (1, 'pub get failed');
      }).run,
    );
    addTearDown(
        () => Process.runSync('chmod', ['644', p.join(root, 'pubspec.yaml')]));
    await loaded();
    for (final key in ['a', 'enter', 'enter']) {
      await t.press(key);
    }
    await t.waitFor((s) => s.contains('r roll back'));
    await t.press('r');
    final ending = await end();
    expect(ending.exitCode, ExitCode.io);
    expect(ending.message, contains('Rolling back failed.'));
  }, testOn: '!windows');

  test('pre-backup I/O failure in TUI returns exit code 74', () async {
    start(
      FakeTools(sampleOutdated()).run,
      files: {'pubspec.yaml': samplePubspec, '.dart_tool/keep': ''},
    );
    final dt = Directory(p.join(root, '.dart_tool'));
    addTearDown(() => Process.runSync('chmod', ['755', dt.path]));
    await loaded();
    Process.runSync('chmod', ['555', dt.path]);
    for (final key in ['a', 'enter', 'enter']) {
      await t.press(key);
    }
    final ending = await end();
    expect(ending.exitCode, ExitCode.io);
  }, testOn: '!windows');

  test(
      'b while filtered shows notice even if an off-filter package is selected',
      () async {
    start(FakeTools(sampleOutdated()).run);
    await loaded();
    await t.press('space'); // select collection
    await t.press('/');
    await t.type('lints');
    await t.press('enter');
    await t.press('b');
    expect(t.screen, contains('There is no non-breaking upgrade here.'));
  });

  test('runUpgrader returns immediately when cancel is already requested',
      () async {
    final dir = makeProject({'pubspec.yaml': samplePubspec});
    var called = false;
    final ending = await runUpgrader(
      Project.load(dir),
      (_, __, {required workingDirectory, onLine, cancel}) async {
        called = true;
        return ToolResult(0, '', []);
      },
      cancel: Cancel()..request(),
    );
    expect(ending.exitCode, ExitCode.cancelled);
    expect(called, isFalse);
  });

  test('quit during active rollback still reports stopped, not nothing changed',
      () async {
    final finishCancel = Completer<void>();
    start(
      FakeTools(sampleOutdated(), onGet: (root, cancel) async {
        File(p.join(root, 'pubspec.lock')).writeAsStringSync('half');
        await cancel!.future;
        await finishCancel.future;
        return (ExitCode.cancelled, '');
      }).run,
    );
    final before = snapshot(root);
    await loaded();
    for (final key in ['a', 'enter', 'enter']) {
      await t.press(key);
    }
    await t.waitFor((s) => s.contains('stop and roll back'));
    await t.press('ctrl+c');
    await t.waitFor((s) => s.contains('Stopping…'));
    finishCancel.complete();
    final ending =
        (await t.quit(timeout: const Duration(seconds: 10))).value! as Ending;
    expect(ending.exitCode, ExitCode.cancelled);
    expect(ending.message, contains('as they were'));
    expect(snapshot(root), before);
  });
}
