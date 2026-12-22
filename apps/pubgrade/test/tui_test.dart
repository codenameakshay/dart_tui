import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:dart_tui/dart_tui.dart'
    show BackgroundColorMsg, ColorProfile, getWidth;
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
    ColorProfile profile = ColorProfile.noColor,
    bool darkBackground = true,
  }) {
    root = makeProject(files);
    t = TuiTester.run(() => runUpgrader(Project.load(root), run),
        width: width,
        height: height,
        profile: profile,
        darkBackground: darkBackground);
    addTearDown(t.dispose);
  }

  Future<void> loaded() => t.waitFor((s) => s.contains('selected'));
  Future<Ending> end() async =>
      (await t.done(timeout: const Duration(seconds: 10))).value! as Ending;
  String pubspec() => File(p.join(root, 'pubspec.yaml')).readAsStringSync();

  test('shows the dependencies before pub has answered', () async {
    final answer = Completer<void>();
    final fake = FakeTools(sampleOutdated());
    start((exe, args,
        {required workingDirectory, environment, onLine, cancel}) async {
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
    expect(t.screen, contains('Keep the changes?'));
    await t.press('enter'); // "Back" has the focus.
    expect(t.screen, isNot(contains('Keep the changes?')));
    await t.press('k');
    await t.press('left');
    await t.press('enter');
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

  test('Ctrl+C in the keep dialog rolls back', () async {
    start(FakeTools(sampleOutdated(), onGet: (_, __) async => (1, 'no')).run);
    final before = snapshot(root);
    await loaded();
    for (final key in ['a', 'enter', 'enter']) {
      await t.press(key);
    }
    await t.waitFor((s) => s.contains('failed: get packages'));
    await t.press('k');
    await t.press('ctrl+c');
    expect((await end()).exitCode, ExitCode.rolledBack);
    expect(snapshot(root), before);
  });

  test('resize and external quit while the keep dialog is open never keep',
      () async {
    start(FakeTools(sampleOutdated(), onGet: (_, __) async => (1, 'no')).run);
    final before = snapshot(root);
    await loaded();
    for (final key in ['a', 'enter', 'enter']) {
      await t.press(key);
    }
    await t.waitFor((s) => s.contains('failed: get packages'));
    await t.press('k');
    expect(t.screen, contains('Keep the changes?'));
    for (final (w, h) in [(40, 10), (1, 1), (100, 24)]) {
      await t.resize(w, h);
    }
    await t.press('enter'); // Back still has focus after resize.
    expect(t.isRunning, isTrue);
    expect(t.screen, isNot(contains('Keep the changes?')));
    expect(Backup.find(root), isNotNull);

    await t.press('k');
    expect(t.screen, contains('Keep the changes?'));
    await t.quit(timeout: const Duration(seconds: 10));
    expect(snapshot(root), before);
    expect(Backup.find(root), isNull);
  });

  test('? explains the app, and the keys behind it do nothing', () async {
    start(FakeTools(sampleOutdated()).run);
    await loaded();
    await t.press('?');
    expectScreen(t.screen, 'test/goldens/help.txt');
    await t.press('a');
    await t.press('q');
    await t.press('esc');
    expect(t.screen, contains('0 selected'));
    expect(t.screen, isNot(contains('How pubgrade works')));
  });

  test('without the details, the line below explains the package', () async {
    start(FakeTools(sampleOutdated()).run, width: 60, height: 15);
    await loaded();
    expect(t.screen, contains('Files change only after that.'));
    await t.press('down');
    expect(t.screen, contains('Press c to read what changed.'));
    await t.press('?');
    expect(t.screen, contains('latest is the newest.'));
    expect(t.screen, contains('[ Close ]'));
  });

  test('the first screen says when fvm has not set up its Flutter', () async {
    start(FakeTools(sampleOutdated()).run, files: {
      'pubspec.yaml': samplePubspec.replaceFirst(
          'sdk: ^3.5.0', 'sdk: ^3.5.0\n  flutter: any'),
      '.fvmrc': '{"flutter": "3.24.0"}',
    });
    await loaded();
    expect(t.screen, contains('fvm asks for Flutter 3.24.0;'));
    await t.press('a');
    await t.press('enter');
    expect(t.screen, contains('fvm asks for Flutter 3.24.0;'));
  });

  test('load failure shows the fvm notice and r refreshes it after fvm install',
      () async {
    var tries = 0;
    final fake = FakeTools(sampleOutdated());
    start(
      (exe, args,
          {required workingDirectory, environment, onLine, cancel}) async {
        if (exe != 'git' && tries++ == 0) {
          return ToolResult(69, '', ['Cannot run "flutter".']);
        }
        return fake.run(exe, args, workingDirectory: workingDirectory);
      },
      files: {
        'pubspec.yaml': samplePubspec.replaceFirst(
            'sdk: ^3.5.0', 'sdk: ^3.5.0\n  flutter: any'),
        '.fvmrc': '{"flutter": "3.24.0"}',
      },
    );
    await t.waitFor((s) => s.contains('Cannot run "flutter".'));
    expect(t.screen, contains('fvm asks for Flutter 3.24.0;'));

    final name = Platform.isWindows ? 'flutter.bat' : 'flutter';
    File(p.join(root, '.fvm', 'flutter_sdk', 'bin', name))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('');
    await t.press('r');
    await loaded();
    expect(t.screen, isNot(contains('fvm asks for Flutter 3.24.0;')));
    await t.press('a');
    await t.press('enter');
    expect(t.screen, isNot(contains('fvm asks for Flutter 3.24.0;')));
  });

  test('dim text adapts across profiles and NO_COLOR', () async {
    start(FakeTools(sampleOutdated()).run, profile: ColorProfile.noColor);
    await loaded();
    expect(t.styledScreen, isNot(contains('\x1b[3')));
    expect(t.styledScreen, isNot(contains('\x1b[9')));
    await t.press('q');
    await end();
    await t.dispose();

    start(FakeTools(sampleOutdated()).run,
        profile: ColorProfile.ansi, darkBackground: true);
    await loaded();
    expect(t.styledScreen, contains('\x1b[37m'));
    expect(t.styledScreen, isNot(contains('\x1b[30m')));
    await t.send(BackgroundColorMsg(0xFFFFFF));
    // Black or dark grey, and never white or light grey.
    expect(t.styledScreen, contains(RegExp('\x1b\\[(30|90)m')));
    expect(t.styledScreen, isNot(contains(RegExp('\x1b\\[[39]7m'))));
    await t.press('q');
    await end();
  });

  test('the details never cover the versions in the list', () async {
    const name = 'a_package_with_quite_a_long_name';
    start(FakeTools([pub(name, '10.0.0', resolvable: '11.0.0')]).run,
        files: {'pubspec.yaml': 'name: x\ndependencies:\n  $name: ^10.0.0\n'},
        width: 90);
    await loaded();
    for (final width in [84, 90, 100, 120, 200]) {
      await t.resize(width, 24);
      expect(t.screen, contains('10.0.0 → 11.0.0  breaking'));
    }
    expect(t.screen, contains('← target'));
  });

  group('changelog', () {
    const http = '# Changelog\r\n\r\n'
        '## 1.7.0\r\n\r\n* Add `retryDelay` to \x1b[31mRetryClient.\r\n\r\n'
        '## 1.0.0\r\n\r\n* **BREAKING**: `Client` is an `interface class`.\r\n'
        '* Fixes.\r\n\r\n'
        '## 0.13.6\r\n\r\n* old\r\n';

    /// Answers `pub cache add` with [add], which gets the package and can
    /// write its changelog with the callback; everything else as usual.
    late List<(String, Cancel)> adds;
    RunTool tools(
      Future<(int, String)> Function(
              String package, Cancel cancel, void Function(String text) write)
          add,
    ) {
      adds = [];
      final fake = FakeTools(sampleOutdated());
      final places = <String, Map<String, Object?>>{};
      return (exe, args,
          {required workingDirectory, environment, onLine, cancel}) async {
        if (args case ['pub', 'cache', 'add', final name, _, final version]) {
          adds.add((name, cancel!));
          final folder = p.join(root, '.cache', '$name-$version');
          Directory(folder).createSync(recursive: true);
          places[name] = {
            version: {'location': folder},
          };
          final (code, output) = await add(name, cancel,
              File(p.join(folder, 'CHANGELOG.md')).writeAsStringSync);
          return ToolResult(code, output, [output]);
        }
        if (args case ['pub', 'cache', 'list']) {
          return ToolResult(0, jsonEncode({'packages': places}), const []);
        }
        return fake.run(exe, args, workingDirectory: workingDirectory);
      };
    }

    /// Moves to http, the second package.
    Future<void> toHttp() async {
      await loaded();
      await t.press('down');
      await t.press('c');
    }

    test('shows the versions in between, and n finds what breaks', () async {
      start(tools((_, __, write) async {
        write(http);
        return (0, '');
      }));
      await toHttp();
      await t.waitFor((s) => s.contains('RetryClient'));
      expectScreen(t.screen, 'test/goldens/changelog.txt');
      await t.resize(40, 9);
      expect(t.screen, contains('1.7.0'));
      await t.press('n');
      expect(t.screen.split('\n')[1], startsWith('! '));
      await t.press('n');
      expect(t.screen, contains('! • BREAKING'));
      // The second time it comes from the session, not from pub.
      await t.press('esc');
      await t.press('c');
      expect(t.screen, contains('1.7.0'));
      expect(adds, hasLength(1));
      await t.press('q');
      expect(t.screen, contains('› [ ] http'));
      expect(t.isRunning, isTrue);
    });

    test('esc stops the download; a late answer is dropped', () async {
      final late = Completer<void>();
      start(tools((name, cancel, write) async {
        if (name == 'http') await late.future;
        write('## 9.0.0\nabout $name');
        return (0, '');
      }));
      await toHttp();
      await t.waitFor((s) => s.contains('Downloading http 1.7.0'));
      expect(t.screen, contains('esc stop'));
      await t.press('tab');
      expect(adds.first.$2.requested, isTrue);
      await t.waitFor((s) => s.contains('about old_thing'));
      late.complete();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(t.screen, contains('about old_thing'));
      await t.press('esc');
      expect(t.screen, contains('0 selected'));
    });

    test('Ctrl+C stops the download and the app', () async {
      start(tools((_, cancel, __) async {
        await cancel.future;
        return (ExitCode.cancelled, '');
      }));
      await toHttp();
      await t.waitFor((s) => s.contains('Downloading'));
      await t.press('ctrl+c');
      expect((await end()).exitCode, ExitCode.cancelled);
      expect(adds.single.$2.requested, isTrue);
    });

    test('a failure shows pub\'s words and a link; the next one waits less',
        () async {
      var isOffline = true;
      start(tools((_, cancel, write) async {
        if (isOffline) return (69, 'Got socket error');
        await cancel.future;
        return (ExitCode.cancelled, '');
      }));
      await toHttp();
      await t.waitFor((s) => s.contains('Got socket error'));
      expect(t.screen,
          contains('https://pub.dev/packages/http/versions/1.7.0/changelog'));
      isOffline = false;
      await t.press('r');
      await t.waitFor((s) => s.contains('stops after 15 seconds'));
      await t.press('esc');
    });

    test('no changelog, or one without versions, says so', () async {
      start(tools((name, _, write) async {
        if (name == 'http') write('See our website.');
        return (0, '');
      }));
      await toHttp();
      await t.waitFor((s) => s.contains('See our website.'));
      expect(t.screen, contains('No version headings found'));
      await t.press('n');
      expect(t.screen, contains('That is no proof.'));
      await t.press('tab');
      await t.waitFor((s) => s.contains('old_thing 1.0.4 has no changelog.'));
      await t.press('n');
      expect(t.screen, isNot(contains('That is no proof.')));
      await t.press('esc');
      await t.press('G');
      await t.press('c');
      expect(t.screen, contains('no changelog to show'));
    });

    test('the review shows them too, breaking ones first', () async {
      start(tools((name, _, write) async {
        write('## 1.0.0\nabout $name');
        return (0, '');
      }));
      await loaded();
      await t.press('a');
      await t.press('enter');
      await t.press('c');
      await t.waitFor((s) => s.contains('about http'));
      expect(t.screen, contains('next package (1/5)'));
      await t.press('tab');
      await t.waitFor((s) => s.contains('about lints'));
      await t.press('esc');
      expect(t.screen, contains('+  http: ^1.7.0'));
      await t.press('enter');
      expect((await end()).exitCode, 0);
    });

    test('fits any terminal', () async {
      start(tools((_, __, write) async {
        write('$http\n${'wide 漢字🎯 ' * 200}');
        return (0, '');
      }));
      await toHttp();
      await t.waitFor((s) => s.contains('RetryClient'));
      for (final (width, height) in [
        (1, 1),
        (3, 2),
        (20, 4),
        (0, 0),
        (300, 60)
      ]) {
        await t.resize(width, height);
        final lines = t.screen.split('\n');
        expect(lines.length, height == 0 ? 1 : height);
        for (final line in lines) {
          expect(getWidth(line), lessThanOrEqualTo(width));
        }
      }
    });

    test('local cache hit and stale errors do not corrupt the retry limit',
        () async {
      final lateFail = Completer<void>();
      start(tools((name, cancel, write) async {
        if (name == 'http') return (69, 'Got socket error');
        if (name == 'pinned_thing') {
          await lateFail.future;
          throw AppError(ExitCode.unavailable, 'late failure');
        }
        if (name == 'yaml') {
          write('## 3.1.4\nfix\n');
          return (0, '');
        }
        await cancel.future;
        return (ExitCode.cancelled, '');
      }));
      // Put old_thing 1.0.4 in the local cache beside 1.0.0 (no download).
      Directory(p.join(root, '.dart_tool')).createSync(recursive: true);
      final cache = p.join(root, '.local_cache');
      File(p.join(cache, 'old_thing-1.0.4', 'pubspec.yaml'))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('');
      File(p.join(cache, 'old_thing-1.0.4', 'CHANGELOG.md'))
          .writeAsStringSync('## 1.0.4\ncached\n');
      File(p.join(root, '.dart_tool', 'package_config.json'))
          .writeAsStringSync(jsonEncode({
        'packages': [
          {
            'name': 'old_thing',
            'rootUri': '${p.toUri(p.join(cache, 'old_thing-1.0.0'))}',
          },
        ],
      }));

      await toHttp();
      await t.waitFor((s) => s.contains('Got socket error'));
      // Visiting locally-cached old_thing needs no network, so it must not
      // reset the shorter timeout for subsequent downloads.
      await t.press('tab');
      await t.waitFor((s) => s.contains('cached'));
      await t.press('tab'); // pinned_thing (uncached)
      await t.waitFor((s) => s.contains('stops after 15 seconds'));
      // Tab to yaml, which succeeds over the network (clears _serverIsSlow).
      await t.press('tab');
      await t.waitFor((s) => s.contains('fix'));
      // Late error from abandoned pinned_thing must not re-enable slow mode.
      lateFail.complete();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await t.press('tab'); // lints (uncached, hangs)
      await t.waitFor((s) => s.contains('Downloading lints 6.1.0'));
      expect(t.screen, isNot(contains('stops after 15 seconds')));
      await t.press('esc');
    });

    test('n after a resize jumps from the new layout, not a stale row',
        () async {
      final body = '## 1.7.0\n\n'
          '${'word ' * 45}\n\n'
          '- **BREAKING**: middle change\n'
          '- **BREAKING**: last change\n\n'
          '${[for (var i = 0; i < 12; i++) 'filler $i  '].join('\n')}\n';
      start(
        tools((_, __, write) async {
          write(body);
          return (0, '');
        }),
        width: 30,
        height: 40,
      );
      await toHttp();
      await t.waitFor((s) => s.contains('middle change'));
      // At width 30, height 40 the whole doc fits (yOffset stays 0) and
      // "middle change" sits past row 10.
      await t.press('n');
      // Resize wider and shorter: "middle change" moves above row 10 while
      // yOffset stays 0; pressing n must land on it rather than wrapping to 0.
      await t.resize(100, 10);
      await t.press('n');
      expect(t.screen.split('\n')[2], contains('middle change'));
    });

    test('changelog updates adaptive grey when background colour changes',
        () async {
      start(
        tools((_, __, write) async {
          write(http);
          return (0, '');
        }),
        profile: ColorProfile.trueColor,
        darkBackground: true,
      );
      await toHttp();
      await t.waitFor((s) => s.contains('RetryClient'));
      expect(t.styledScreen, contains('\x1b[38;2;160;160;160m'));
      await t.send(BackgroundColorMsg(0xFFFFFF));
      expect(t.styledScreen, contains('\x1b[38;2;95;95;95m'));
      expect(t.styledScreen, isNot(contains('\x1b[38;2;160;160;160m')));
    });

    test('close waits for every overlapping download to finish', () async {
      final finishFirst = Completer<void>();
      final finishSecond = Completer<void>();
      start(tools((name, cancel, write) async {
        await cancel.future;
        await (name == 'http' ? finishFirst : finishSecond).future;
        return (ExitCode.cancelled, '');
      }));
      await toHttp();
      await t.waitFor((s) => s.contains('Downloading http 1.7.0'));
      await t.press('tab');
      await t.waitFor((s) => s.contains('Downloading old_thing 1.0.4'));
      await t.press('ctrl+c');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(adds.every((a) => a.$2.requested), isTrue);
      var finished = false;
      final done = end().then((e) {
        finished = true;
        return e;
      });
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(finished, isFalse);
      finishFirst.complete();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(finished, isFalse);
      finishSecond.complete();
      expect((await done).exitCode, ExitCode.cancelled);
    });
  });

  test('no network: shows why, and r tries again', () async {
    var tries = 0;
    final fake = FakeTools(sampleOutdated());
    start((exe, args,
        {required workingDirectory, environment, onLine, cancel}) async {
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
      (_, __, {required workingDirectory, environment, onLine, cancel}) async {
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
