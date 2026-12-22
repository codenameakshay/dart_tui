import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pub_semver/pub_semver.dart';
import 'package:pubgrade/src/changelog.dart';
import 'package:pubgrade/src/errors.dart';
import 'package:pubgrade/src/outdated.dart';
import 'package:pubgrade/src/pubspec.dart';
import 'package:pubgrade/src/tools.dart';
import 'package:test/test.dart';

import 'support/helpers.dart';

Version v(String text) => Version.parse(text);

List<String?> versions(String text, String from, String to,
        {String package = 'http'}) =>
    [
      for (final section
          in parseChangelog(text, package: package, from: v(from), to: v(to))
              .sections)
        section.version?.toString(),
    ];

void main() {
  group('parsing', () {
    test('takes the versions after the current one, up to the target', () {
      const text = '# Changelog\n\n## 2.1.0\nnew\n## 2.0.0\nbig\n'
          '## 1.5.0\nmid\n## 1.0.0\nold\n';
      expect(versions(text, '1.0.0', '2.0.0'), ['2.0.0', '1.5.0']);
      final sections =
          parseChangelog(text, package: 'x', from: v('1.0.0'), to: v('2.0.0'))
              .sections;
      expect(sections.first.text, '## 2.0.0\nbig');
      expect(sections.map((s) => s.isBreakingStep), [true, false]);
    });

    test('newest first, also when the file is oldest first', () {
      expect(versions('## 1.0.0\n## 1.1.0\n## 1.2.0\n', '1.0.0', '1.2.0'),
          ['1.2.0', '1.1.0']);
      expect(versions('1.0.0\n-----\nold\n\n## 2.0.0\nnew\n', '1.0.0', '2.0.0'),
          ['2.0.0']);
    });

    test('merges duplicate headings and keeps breaking step accurate', () {
      const text = '## 2.0.0\n- part A\n\n## 2.0.0\n- part B\n\n## 1.0.0\n';
      final result =
          parseChangelog(text, package: 'x', from: v('1.0.0'), to: v('2.0.0'));
      expect(result.sections, hasLength(1));
      expect(result.sections.single.version, v('2.0.0'));
      expect(result.sections.single.isBreakingStep, isTrue);
      expect(result.sections.single.text,
          allOf(contains('part A'), contains('part B')));
    });

    test('handles CommonMark code fences and inline triple backticks', () {
      expect(
        versions('## 2.0.0\n```foo``` inline\n## 1.5.0\nreal\n## 1.0.0\n',
            '1.0.0', '2.0.0'),
        ['2.0.0', '1.5.0'],
      );
      expect(
        versions('## 2.0.0\n````markdown\n```\n## 1.9.0\n```\n````\n## 1.0.0\n',
            '1.0.0', '2.0.0'),
        ['2.0.0'],
      );
      expect(
        versions('## 2.0.0\n```\n```dart\n## 1.8.0\n```\n## 1.0.0\n', '1.0.0',
            '2.0.0'),
        ['2.0.0'],
      );
    });

    for (final heading in [
      '## 1.2.0',
      '# 1.2.0',
      '##1.2.0',
      '## v1.2.0',
      '## 1.2',
      '## [1.2.0] - 2024-01-02',
      '## [v1.2.0](https://example.com/v1.2.0) (2024-01-02)',
      '## Version 1.2.0 (2024-01-02)',
      '## http 1.2.0',
      '## [common-v1.2.0](https://example.com)',
      '## **1.2.0**',
      'v1.2.0',
      '1.2.0 (2024-01-02)',
      '1.2.0\n-----',
    ]) {
      test('reads the heading "${heading.replaceAll('\n', r'\n')}"', () {
        expect(versions('$heading\n\n* new\n\n## 1.1.0\n', '1.1.0', '1.2.0'),
            ['1.2.0']);
      });
    }

    test('does not take other numbers for a heading', () {
      const text = '## 2.0.0\n'
          '### 5.1.0 of the native SDK\n'
          '### Flutter 3.0.0 is needed\n'
          '1.5.0 was a mistake.\n'
          '* text\n'
          '1.6.0\n'
          '```\n'
          '## 1.7.0\n'
          '```\n'
          '## 1.2.3.4\n'
          'end\n';
      final section =
          parseChangelog(text, package: 'x', from: v('1.0.0'), to: v('2.0.0'))
              .sections
              .single;
      expect(section.text, text.trimRight());
    });

    test('prereleases and builds are ordered as pub orders them', () {
      const text = '## 2.0.0\n## 2.0.0-dev.2\n## 1.0.0+2\n## 1.0.0+1\n';
      expect(versions(text, '1.0.0+1', '2.0.0'),
          ['2.0.0', '2.0.0-dev.2', '1.0.0+2']);
    });

    test('says so when there are no versions, or none in between', () {
      final none = parseChangelog('All changes are on our website.',
          package: 'x', from: v('1.0.0'), to: v('2.0.0'));
      expect(none.sections.single.text, 'All changes are on our website.');
      expect(none.notice, contains('No version headings'));
      final gap = parseChangelog('## 1.0.0\nfirst',
          package: 'x', from: v('1.0.0'), to: v('2.0.0'));
      expect(gap.sections.single.text, '## 1.0.0\nfirst');
      expect(gap.notice, contains('Nothing between 1.0.0 and 2.0.0'));
    });

    test('drops the addresses of issues and commits, not of guides', () {
      expect(
          withoutNoisyLinks(
              '## [1.2.0](https://x.y/c) fix ([#12](https://x.y/12))'
              ' ([bab4cd3e](https://x.y/z)), see [the guide](https://x.y/g)'),
          '## 1.2.0 fix (#12) (bab4cd3e), see [the guide](https://x.y/g)');
    });

    test('knows when a line says that something breaks', () {
      for (final line in [
        '- **BREAKING**: removes `get`',
        '### Breaking changes',
        '* Breaking change: x',
        '- Breaking: x',
        '- breaking: x',
        '### ⚠ BREAKING CHANGES',
      ]) {
        expect(mentionsBreaking(line), isTrue, reason: line);
      }
      for (final line in [
        'No breaking changes.',
        '- a non-breaking change',
        '- fix line breaking in Thai',
        '- stop breaking the build',
        'breaking any class, as the end of a wrapped line',
      ]) {
        expect(mentionsBreaking(line), isFalse, reason: line);
      }
    });
  });

  group('untrusted files', () {
    test(
        'escape sequences, control chars, bidi and line separators are cleaned',
        () {
      final text = decodeChangelog(utf8.encode(
          '\uFEFF## 1.0.0\r\n\x1b[2Ja\x1b]0;title\x07b\x00\x9b31mc\rd\x08\te'));
      expect(text, '## 1.0.0\nab31mc\nd\te');
      expect(
        decodeChangelog(utf8.encode(
            '## 1.0.0\u2028\u202Eevil\u2066iso\u2069\u2029\x1b]0;unterminated\r## 2.0.0')),
        '## 1.0.0\neviliso\n\n## 2.0.0',
      );
    });

    test('reads UTF-16 and Latin-1', () {
      const text = 'é 1';
      final units = text.codeUnits;
      expect(
          decodeChangelog([
            0xFF, 0xFE, //
            for (final unit in units) ...[unit & 255, unit >> 8],
          ]),
          text);
      expect(
          decodeChangelog([
            0xFE, 0xFF, //
            for (final unit in units) ...[unit >> 8, unit & 255],
          ]),
          text);
      expect(decodeChangelog(latin1.encode(text)), text);
      expect(decodeChangelog(const []), '');
    });

    test('a huge file is cut, also inside a character', () {
      final root = makeProject({'CHANGELOG.md': 'x${'é' * maxChangelogBytes}'});
      final (:text, :isCut) = readChangelogFile(root)!;
      expect(isCut, isTrue);
      expect(text, startsWith('xéé'));
      expect(text.length, lessThanOrEqualTo(maxChangelogBytes ~/ 2 + 2));
    });

    test('hostile text does not take long', () {
      for (final text in [
        '\x1b]' * 100000,
        '## 1.1.0 ${'(' * 200000}',
        '[(' * 200000,
        '## 1.1.0\n' * 40000,
        '1.' * 200000,
        '1.1.0-${'a.' * 140}!\n' * 1000,
        '1.0.0${' ' * 280}!\n\n' * 200,
        '1.0.0 ${'-' * 280}!\n\n' * 500,
        '1.0.0${'*' * 280}!\n\n' * 500,
      ]) {
        final clock = Stopwatch()..start();
        final clean = decodeChangelog(utf8.encode(text));
        parseChangelog(clean, package: 'x', from: v('1.0.0'), to: v('2.0.0'))
            .sections
            .map((s) => s.saysBreaking)
            .toList();
        expect(clock.elapsedMilliseconds, lessThan(1500));
      }
    });

    test('a link is not followed, and any case of the name works', () {
      final root = makeProject({
        'secret': 'secret',
        'a/readme': '',
        'b/changelog.MD': '## 1.0.0',
        'c/CHANGELOG.md/file': 'a folder',
      });
      Link(p.join(root, 'a', 'CHANGELOG.md'))
          .createSync(p.join(root, 'secret'));
      expect(readChangelogFile(p.join(root, 'a')), isNull);
      expect(readChangelogFile(p.join(root, 'b'))!.text, '## 1.0.0');
      expect(readChangelogFile(p.join(root, 'c')), isNull);
    }, testOn: '!windows');
  });

  group('finding the file', () {
    /// A project that uses alpha 1.0.0 from a cache in `cache/`, which also
    /// has the files in [cached].
    (Project, Candidate) project(Map<String, String> cached,
        {String extra = ''}) {
      final root = makeProject({
        'pubspec.yaml': 'name: x\ndependencies:\n  alpha: ^1.0.0\n',
        'pubspec.lock': 'packages:\n  alpha:\n    description:\n'
            '      url: "https://pub.example.com"\n    version: "1.0.0"\n',
        for (final MapEntry(:key, :value) in cached.entries)
          'cache/my host/$key': value,
      });
      Directory(p.join(root, '.dart_tool')).createSync();
      File(p.join(root, '.dart_tool', 'package_config.json'))
          .writeAsStringSync(jsonEncode({
        'packages': [
          {
            'name': 'alpha',
            'rootUri': '${p.toUri(p.join(root, 'cache/my host/alpha-1.0.0'))}',
          },
        ],
      }));
      final project = Project.load(root);
      return (
        project,
        Candidate(
          name: 'alpha',
          declarations: project.pubspecs.single.declarations,
          current: v('1.0.0'),
          resolvable: v('2.0.0'),
          latest: v('2.0.0'),
        ),
      );
    }

    Future<ToolResult> noTool(String exe, List<String> args,
            {required String workingDirectory,
            Map<String, String>? environment,
            void Function(String)? onLine,
            Cancel? cancel}) =>
        throw StateError('$args');

    test('a version in the cache needs no process', () async {
      final (at, alpha) = project({
        'alpha-2.0.0/pubspec.yaml': '',
        'alpha-2.0.0/CHANGELOG.md': '## 2.0.0\nbig\n## 1.0.0\n',
      });
      final found =
          await readChangelog(at, alpha, v('2.0.0'), noTool, cancel: Cancel());
      expect(found.sections.single.text, '## 2.0.0\nbig');
      expect(found.notice, isNull);
    });

    test('says when there is no changelog, or none for the target', () async {
      final (at, alpha) = project({
        'alpha-2.0.0/pubspec.yaml': '',
        'alpha-2.1.0/pubspec.yaml': '',
        'alpha-2.1.0/CHANGELOG.md': '## 2.0.0\n',
      });
      final none =
          await readChangelog(at, alpha, v('2.0.0'), noTool, cancel: Cancel());
      expect(none.sections, isEmpty);
      expect(none.notice, 'alpha 2.0.0 has no changelog.');
      final old =
          await readChangelog(at, alpha, v('2.1.0'), noTool, cancel: Cancel());
      expect(old.notice, 'It has no entry for 2.1.0.');
    });

    test('downloads from the package\'s own server, then asks for the place',
        () async {
      final (at, alpha) = project({'elsewhere/CHANGELOG.md': '## 2.0.0\n'});
      final calls = <String>[];
      final found = await readChangelog(at, alpha, v('2.0.0'), (exe, args,
          {required workingDirectory, environment, onLine, cancel}) async {
        calls.add('${environment!['PUB_HOSTED_URL']} ${args.join(' ')}');
        return ToolResult(
            0,
            jsonEncode({
              'packages': {
                'alpha': {
                  '2.0.0': {
                    'location': p.join(at.root, 'cache/my host/elsewhere'),
                  },
                },
              },
            }),
            const []);
      }, cancel: Cancel());
      expect(found.sections, hasLength(1));
      expect(calls, [
        'https://pub.example.com pub cache add alpha --version 2.0.0',
        'https://pub.example.com pub cache list',
      ]);
    });

    test('fails with what pub said, and stops after the limit', () async {
      final (at, alpha) = project({});
      Matcher fails(int code, String text) => throwsA(isA<AppError>()
          .having((e) => e.exitCode, 'exitCode', code)
          .having((e) => e.message, 'message', contains(text)));
      await expectLater(
          readChangelog(
              at,
              alpha,
              v('2.0.0'),
              (_, __,
                      {required workingDirectory,
                      environment,
                      onLine,
                      cancel}) async =>
                  ToolResult(69, '', ['Got socket error']),
              cancel: Cancel()),
          fails(ExitCode.unavailable, 'Got socket error'));
      await expectLater(
          readChangelog(at, alpha, v('2.0.0'), (_, __,
              {required workingDirectory, environment, onLine, cancel}) async {
            await cancel!.future;
            return ToolResult(ExitCode.cancelled, '', const []);
          }, cancel: Cancel(), limit: const Duration(milliseconds: 20)),
          fails(ExitCode.unavailable, 'did not answer'));
    });

    test('links to pub.dev or to the private server', () {
      final (at, _) = project({});
      expect(packageLink(at, 'alpha', v('2.0.0')),
          'https://pub.example.com/packages/alpha');
      expect(at.serverOf('other'), Platform.environment['PUB_HOSTED_URL']);
      final hosted = Project.load(makeProject({
        'pubspec.yaml': 'name: x\ndependencies:\n'
            '  a:\n    hosted: https://a.example.com\n    version: ^1.0.0\n'
            '  b:\n    hosted: {name: b, url: https://b.example.com/}\n'
            '  c:\n    hosted: https://pub.dev\n',
      }));
      expect(hosted.serverOf('a'), 'https://a.example.com');
      expect(packageLink(hosted, 'b', v('2.0.0')),
          'https://b.example.com/packages/b');
      expect(packageLink(hosted, 'c', v('2.0.0')),
          'https://pub.dev/packages/c/versions/2.0.0/changelog');
      final withCreds = Project.load(makeProject({
        'pubspec.yaml': 'name: x\ndependencies:\n'
            '  a:\n    hosted: "https://user:secret@pub.example.com:8443/dart/?token=abc#frag"\n'
            '  b:\n    hosted: "https:///nohost"\n'
            '  c:\n    hosted: "https://pub.example.com///"\n'
            '  g: ^1.0.0\n'
            '  moved:\n    hosted: https://new.example.com\n    version: ^1.0.0\n',
        'pubspec.lock': 'packages:\n'
            '  g:\n    source: git\n    description:\n      url: "https://github.com/org/g.git"\n    version: "1.0.0"\n'
            '  moved:\n    source: hosted\n    description:\n      url: "https://old.example.com"\n    version: "1.0.0"\n',
      }));
      expect(packageLink(withCreds, 'a', v('2.0.0')),
          'https://pub.example.com:8443/dart/packages/a');
      expect(packageLink(withCreds, 'b', v('2.0.0')), '');
      expect(packageLink(withCreds, 'c', v('2.0.0')),
          'https://pub.example.com/packages/c');
      expect(withCreds.serverOf('g'), isNot('https://github.com/org/g.git'));
      expect(withCreds.serverOf('moved'), 'https://new.example.com');
    });

    test('rejects hostile package names and non-file rootUri without crashing',
        () async {
      final (at, alpha) = project({});
      for (final bad in ['../evil', '--flag', 'a&calc', 'a/b']) {
        final cand = Candidate(
          name: bad,
          declarations: const [],
          current: v('1.0.0'),
          resolvable: v('2.0.0'),
          latest: v('2.0.0'),
        );
        await expectLater(
          readChangelog(at, cand, v('2.0.0'), noTool, cancel: Cancel()),
          throwsA(isA<AppError>()
              .having((e) => e.exitCode, 'exitCode', ExitCode.usage)),
          reason: bad,
        );
      }

      // Non-file rootUri in package_config.json falls back cleanly to download.
      File(p.join(at.root, '.dart_tool', 'package_config.json'))
          .writeAsStringSync(jsonEncode({
        'packages': [
          {'name': 'alpha', 'rootUri': 'https://example.com/alpha-1.0.0'},
        ],
      }));
      File(p.join(at.root, 'elsewhere', 'CHANGELOG.md'))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('## 2.0.0\nok\n');
      final found = await readChangelog(at, alpha, v('2.0.0'), (_, args,
          {required workingDirectory, environment, onLine, cancel}) async {
        // Notice with `{` before the JSON line must not break parsing.
        return ToolResult(
            0,
            'Building tool {1}...\n${jsonEncode({
                  'packages': {
                    'alpha': {
                      '2.0.0': {'location': p.join(at.root, 'elsewhere')},
                    },
                  },
                })}',
            const []);
      }, cancel: Cancel());
      expect(found.sections.single.text, '## 2.0.0\nok');
    });

    test('reads downgrades from retracted versions from the current folder',
        () async {
      final (at, _) = project({
        'alpha-1.0.1/pubspec.yaml': '',
        'alpha-1.0.1/CHANGELOG.md': '## 1.0.1\nbad\n## 1.0.0\ngood\n',
      });
      File(p.join(at.root, '.dart_tool', 'package_config.json'))
          .writeAsStringSync(jsonEncode({
        'packages': [
          {
            'name': 'alpha',
            'rootUri':
                '${p.toUri(p.join(at.root, 'cache/my host/alpha-1.0.1'))}',
          },
        ],
      }));
      final retracted = Candidate(
        name: 'alpha',
        declarations: at.pubspecs.single.declarations,
        current: v('1.0.1'),
        resolvable: v('1.0.0'),
        latest: v('1.0.0'),
        isRetracted: true,
      );
      final found = await readChangelog(at, retracted, v('1.0.0'), noTool,
          cancel: Cancel());
      expect(found.sections.single.version, v('1.0.1'));
      expect(found.notice, 'You go back to 1.0.0, so these changes go away.');
    });

    test('cancelling right before timeout reports cancelled, not timeout',
        () async {
      final (at, alpha) = project({});
      final cancel = Cancel();
      await expectLater(
        readChangelog(
          at,
          alpha,
          v('2.0.0'),
          (_, __,
              {required workingDirectory, environment, onLine, cancel}) async {
            cancel!.request();
            // Simulate killTree taking longer than the timeout limit.
            await Future<void>.delayed(const Duration(milliseconds: 50));
            return ToolResult(ExitCode.cancelled, '', const []);
          },
          cancel: cancel,
          limit: const Duration(milliseconds: 10),
        ),
        throwsA(isA<AppError>()
            .having((e) => e.exitCode, 'exitCode', ExitCode.cancelled)),
      );
    });
  });
}
