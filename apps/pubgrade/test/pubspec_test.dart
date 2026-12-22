import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;
import 'package:pub_semver/pub_semver.dart';
import 'package:pubgrade/src/errors.dart';
import 'package:pubgrade/src/outdated.dart';
import 'package:pubgrade/src/plan.dart';
import 'package:pubgrade/src/pubspec.dart';
import 'package:test/test.dart';

import 'support/helpers.dart';

PubspecFile read(String text, {List<int> prefix = const []}) {
  final root = makeProject({});
  final file = File(p.join(root, 'pubspec.yaml'))
    ..writeAsBytesSync([...prefix, ...utf8.encode(text)]);
  return PubspecFile.read(file.path);
}

String change(PubspecFile pubspec, Map<String, String> to) =>
    pubspec.withConstraints({
      for (final d in pubspec.declarations)
        if (to[d.package] case final constraint?) d: constraint,
    });

void main() {
  test('changes only the constraint text in an ugly file', () {
    const ugly = '# Ünïcode 🎯 comment: ^1.0.0\r\n'
        'name:   demo\r\n'
        '\r\n'
        'dependencies:   # all of them\r\n'
        '    a:    ^1.0.0    # a: ^1.0.0, do not touch\r\n'
        '    b: "^1.0.0"\n' // Mixed line endings.
        "    c: '>=1.0.0  <2.0.0'\t# tab\r\n"
        '    "d": ^1.0.0\r\n'
        '    e: {hosted: https://pub.example.com, version: ^1.0.0}\r\n'
        '    f:\r\n'
        '      version:   ^1.0.0\r\n'
        '      hosted:\r\n'
        '        name: f\r\n'
        '        url: https://pub.example.com\r\n'
        'dev_dependencies: {a_test: ^1.0.0,b_test: ^1.0.0}   \r\n'
        '\r\n\r\n'
        'flutter: {assets: [ a.png,  b.png ]}'; // No final newline.
    final pubspec = read(ugly);
    final next = {
      for (final name in ['a', 'b', 'd', 'e', 'f', 'b_test']) name: '^22.0.0',
      'c': '>=1.0.0  <23.0.0',
    };
    final got = change(pubspec, next);
    expect(
      got,
      ugly
          .replaceFirst('a:    ^1.0.0', 'a:    ^22.0.0')
          .replaceFirst('b: "^1.0.0"', 'b: "^22.0.0"')
          .replaceFirst('<2.0.0', '<23.0.0')
          .replaceFirst('"d": ^1.0.0', '"d": ^22.0.0')
          .replaceFirst('com, version: ^1.0.0', 'com, version: ^22.0.0')
          .replaceFirst('version:   ^1.0.0', 'version:   ^22.0.0')
          .replaceFirst('b_test: ^1.0.0', 'b_test: ^22.0.0'),
    );
  });

  test('keeps a byte order mark', () {
    const bom = [0xEF, 0xBB, 0xBF];
    final pubspec = read('dependencies:\n  a: ^1.0.0\n', prefix: bom);
    expect(pubspec.encode(change(pubspec, {'a': '^2.0.0'})),
        [...bom, ...utf8.encode('dependencies:\n  a: ^2.0.0\n')]);
  });

  test('random files keep every other byte', () {
    final random = Random(7);
    T pick<T>(List<T> from) => from[random.nextInt(from.length)];
    for (var round = 0; round < 300; round++) {
      final eol = pick(['\n', '\r\n']);
      final quote = pick(['', '"', "'"]);
      final parts = <String>[];
      final names = [for (var i = 0; i < 1 + random.nextInt(8); i++) 'p$i'];
      for (final name in names) {
        parts.add('${pick(['', '  # note: ^9.9.9$eol', eol])}'
            '  $name:${pick([' ', '   '])}$quote\x00$name\x00$quote'
            '${pick(['', '  ', ' # ^1.0.0 "x"'])}$eol');
      }
      final template = 'name: x${eol}dependencies:$eol${parts.join()}'
          '${pick(['', 'homepage: "https://x.y"$eol', '# end'])}';
      String fill(String Function(String name) constraint) => template
          .replaceAllMapped(RegExp('\x00(p\\d)\x00'), (m) => constraint(m[1]!));
      final changed = {
        for (final name in names)
          if (random.nextBool()) name: '^12.${random.nextInt(99)}.0',
      };
      final pubspec = read(fill((_) => '^1.0.0'));
      expect(change(pubspec, changed), fill((n) => changed[n] ?? '^1.0.0'));
    }
  });

  test('knows which constraints cannot be edited in place', () {
    final pubspec = read('dependencies:\n'
        '  anchor: &v ^1.0.0\n'
        '  alias: *v\n'
        '  folded: >-\n    >=1.0.0 <2.0.0\n'
        '  number: 1.0\n'
        '  empty:\n'
        '  fine: ^1.0.0\n');
    expect({
      for (final d in pubspec.declarations)
        if (d.editable != null) d.package,
    }, {
      'fine'
    });
    expect(pubspec.declarations.firstWhere((d) => d.package == 'empty').parsed,
        VersionConstraint.any);
  });

  test('refuses an edit that changes something else', () {
    // Both sections are the same YAML node.
    final pubspec = read('dependencies: &d\n  a: ^1.0.0\n'
        'dev_dependencies: *d\n');
    expect(
      () => pubspec.withConstraints({pubspec.declarations.first: '^2.0.0'}),
      throwsA(isA<AppError>()
          .having((e) => e.exitCode, 'exitCode', ExitCode.badPubspec)),
    );
  });

  test('refuses overlapping edits from an aliased dependency map', () {
    final pubspec = read('dependencies:\n'
        '  a: &h\n    version: ^1.0.0\n'
        '  b: *h\n');
    expect(
      () => pubspec.withConstraints({
        pubspec.declarations[0]: '^2.0.0',
        pubspec.declarations[1]: '^2.0.0',
      }),
      throwsA(isA<AppError>()
          .having((e) => e.exitCode, 'exitCode', ExitCode.badPubspec)),
    );
  });

  test('quotes a plain scalar when the new constraint starts with >', () {
    final pubspec = read('dependencies:\n  a: <2.0.0\n');
    final got = pubspec.withConstraints({
      pubspec.declarations.first: '>=2.0.0 <3.0.0',
    });
    expect(got, 'dependencies:\n  a: ">=2.0.0 <3.0.0"\n');
  });

  test('reads sources, pins and comments', () {
    final pubspec = read('dependencies:\n'
        '  flutter:\n    sdk: flutter\n'
        '  p: {path: ../p}\n'
        '  g: {git: https://example.com/g.git}\n'
        '  pin: 1.2.3 # 1.3 breaks printing\n'
        '  range: ">=1.0.0 <2.0.0"\n');
    final byName = {for (final d in pubspec.declarations) d.package: d};
    expect(byName.map((k, v) => MapEntry(k, v.source)), {
      'flutter': Source.sdk,
      'p': Source.path,
      'g': Source.git,
      'pin': Source.hosted,
      'range': Source.hosted,
    });
    expect(byName['pin']!.isPinned, isTrue);
    expect(byName['pin']!.comment, '1.3 breaks printing');
    expect(byName['range']!.isPinned, isFalse);
    expect(pubspec.usesFlutter, isTrue);
  });

  test('errors have their own exit codes', () {
    Matcher fails(int code) =>
        throwsA(isA<AppError>().having((e) => e.exitCode, 'exitCode', code));
    expect(() => Project.load(makeProject({})), fails(ExitCode.noPubspec));
    expect(() => read('a: [1'), fails(ExitCode.badPubspec));
    expect(() => read('just text'), fails(ExitCode.badPubspec));
    expect(() => read('', prefix: [0xFF, 0xFE]), fails(ExitCode.badPubspec));
    expect(
        () => Project.load(
            makeProject({'pubspec.yaml': 'resolution: workspace\n'})),
        fails(ExitCode.badPubspec));
  });

  group('workspace', () {
    Map<String, String> files(String members) => {
          'pubspec.yaml': 'name: root\nworkspace:\n$members'
              'dependency_overrides:\n  o: 1.0.0\n',
          for (final name in ['x', 'y'])
            'packages/$name/pubspec.yaml':
                'name: $name\nresolution: workspace\n',
          'packages/notes/readme.md': '',
        };
    for (final (title, members) in [
      ('paths', '  - packages/x\n  - packages/y\n'),
      ('a glob', '  - packages/*\n'),
    ]) {
      test('members from $title, also from inside a member', () {
        final root = makeProject(files(members));
        for (final from in [root, p.join(root, 'packages', 'x')]) {
          final project = Project.load(from);
          expect(project.root, root);
          expect(project.pubspecs.map((f) => project.shown(f.path)), [
            'pubspec.yaml',
            'packages/x/pubspec.yaml',
            'packages/y/pubspec.yaml',
          ]);
          expect(project.overrides, {'o'});
        }
      });
    }

    test('members from an intermediate glob and member pubspec_overrides.yaml',
        () {
      final root = makeProject({
        'pubspec.yaml': 'name: root\nworkspace:\n  - packages/*/app\n',
        'packages/one/app/pubspec.yaml':
            'name: one_app\nresolution: workspace\n',
        'packages/one/app/pubspec_overrides.yaml':
            'dependency_overrides:\n  member_override: 1.0.0\n',
        'packages/two/notes.txt': '',
      });
      final project = Project.load(root);
      expect(project.pubspecs.map((f) => project.shown(f.path)), [
        'pubspec.yaml',
        'packages/one/app/pubspec.yaml',
      ]);
      expect(project.overrides, {'member_override'});
    });

    test('rejects resolution: workspace when parent does not include it', () {
      final root = makeProject({
        'pubspec.yaml': 'name: unrelated_parent\n',
        'child/pubspec.yaml': 'name: child\nresolution: workspace\n',
      });
      expect(
        () => Project.load(p.join(root, 'child')),
        throwsA(isA<AppError>()
            .having((e) => e.exitCode, 'exitCode', ExitCode.badPubspec)),
      );
    });
  });

  group('bumpConstraint', () {
    for (final (from, target, to) in [
      ('^1.0.0', '1.4.0', '^1.4.0'),
      ('^1.0.0', '2.1.0', '^2.1.0'),
      ('^0.13.0', '1.0.0', '^1.0.0'),
      ('^1.4.0', '1.4.0', null),
      ('^2.0.0', '3.0.0-beta.2', '^3.0.0-beta.2'),
      ('1.2.3', '2.0.0', '2.0.0'),
      ('1.2.3+4', '1.2.3+5', '1.2.3+5'),
      ('any', '9.0.0', null),
      ('>=1.0.0 <2.0.0', '1.9.0', null),
      ('>=1.0.0 <2.0.0', '2.3.0', '>=1.0.0 <3.0.0'),
      ('>=0.1.0 <0.2.0', '0.4.1', '>=0.1.0 <0.5.0'),
      ('>=1.0.0 <=1.5.0', '1.6.0', '>=1.0.0 <=1.6.0'),
      ('<2.0.0', '2.0.0', '<3.0.0'),
      ('<2.0.0 >=1.0.0', '2.0.0', '<3.0.0 >=1.0.0'),
      ('>=1.0.0', '5.0.0', null),
      // Away from a retracted version, downwards.
      ('^1.2.3', '1.2.2', '^1.2.2'),
      ('>=1.2.3 <2.0.0', '1.2.2', '>=1.2.2 <2.0.0'),
      ('>=1.2.3 <3.0.0', '1.2.2', '>=1.2.2 <3.0.0'),
      ('>=1.0.0 <=2.0.0', '0.9.0', '>=0.9.0 <=2.0.0'),
      ('>=1.0.0', '0.9.0', '>=0.9.0'),
      ('>1.0.0', '1.0.0', '>=1.0.0'),
      ('<2.0.0 >=1.0.0', '0.9.0', '<2.0.0 >=0.9.0'),
      // Empty range does not crash.
      ('>2.0.0 <1.0.0', '1.5.0', '>=1.5.0 <2.0.0'),
      // Exact version equal to target needs no edit.
      ('1.2.3', '1.2.3', null),
    ]) {
      test('$from to $target', () {
        final version = Version.parse(target);
        expect(bumpConstraint(from, version), to);
        if (to != null) {
          expect(VersionConstraint.parse(to).allows(version), isTrue);
        }
      });
    }
  });

  test('unifiedDiff joins close changes and splits far ones', () {
    final before = [for (var i = 1; i <= 20; i++) 'line $i'];
    final after = [...before]
      ..[1] = 'new 2'
      ..[2] = 'new 3'
      ..[15] = 'new 16';
    expect(
      unifiedDiff('pubspec.yaml', before.join('\r\n'), after.join('\r\n')),
      '--- a/pubspec.yaml\n+++ b/pubspec.yaml\n'
      '@@ -1,5 +1,5 @@\n line 1\n-line 2\n-line 3\n+new 2\n+new 3\n line 4\n line 5\n'
      '@@ -14,5 +14,5 @@\n line 14\n line 15\n-line 16\n+new 16\n line 17\n line 18',
    );
  });

  test(
      'isBreaking treats major/0.x prereleases and major downgrades as breaking',
      () {
    Candidate cand(String current, String target, {bool retracted = false}) =>
        Candidate(
          name: 'a',
          declarations: const [],
          current: Version.parse(current),
          compatible: Version.parse(target),
          resolvable: Version.parse(target),
          latest: Version.parse(target),
          isRetracted: retracted,
        );

    final majorPre = cand('1.0.0', '2.0.0-beta.1');
    expect(majorPre.isBreaking(Version.parse('2.0.0-beta.1')), isTrue);
    expect(majorPre.change(Version.parse('2.0.0-beta.1')), 'breaking');
    expect(majorPre.safeTarget, isNull);

    final zeroMinorPre = cand('0.1.0', '0.2.0-beta.1');
    expect(zeroMinorPre.isBreaking(Version.parse('0.2.0-beta.1')), isTrue);
    expect(zeroMinorPre.safeTarget, isNull);

    final majorDown = cand('2.0.0', '1.9.0', retracted: true);
    expect(majorDown.isBreaking(Version.parse('1.9.0')), isTrue);
    expect(majorDown.safeTarget, isNull);

    final patchDown = cand('1.0.1', '1.0.0', retracted: true);
    expect(patchDown.isBreaking(Version.parse('1.0.0')), isFalse);
    expect(patchDown.change(Version.parse('1.0.0')), 'downgrade');
  });

  test('joinReport keeps upper-bound-only dependencies without a lockfile', () {
    final root = makeProject({
      'pubspec.yaml': 'name: x\ndependencies:\n  a: "<1.0.0"\n  b: any\n',
    });
    final project = Project.load(root);
    final report = joinReport(project, [
      pub('a', null, resolvable: '2.0.0'),
      pub('b', null, resolvable: '1.0.0'),
    ]);
    expect(report.candidates.map((c) => c.name), ['a']);
  });

  test('pickByName does not suggest @latest when latest is not newer', () {
    final root = makeProject({
      'pubspec.yaml': 'name: x\ndependencies:\n  a: ^2.0.0-beta.1\n',
    });
    final report = joinReport(Project.load(root), [
      pub('a', '2.0.0-beta.1',
          upgradable: '2.0.0-beta.1',
          resolvable: '2.0.0-beta.2',
          latest: '1.5.0'),
    ]);
    expect(
      () => pickByName(report, ['a@compatible']),
      throwsA(isA<FormatException>()
          .having((e) => e.message, 'message', isNot(contains('@latest')))),
    );
  });
}
