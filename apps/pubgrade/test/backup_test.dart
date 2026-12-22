import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pubgrade/src/backup.dart';
import 'package:pubgrade/src/errors.dart';
import 'package:pubgrade/src/pubspec.dart';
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
}
