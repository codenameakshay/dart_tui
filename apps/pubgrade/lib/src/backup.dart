import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'errors.dart';
import 'pubspec.dart';
import 'tools.dart';

/// Copies of the files an upgrade can change, in `.dart_tool/<app>/backup`.
///
/// The manifest is written last, in one step. So a manifest means: the copies
/// are complete, and an upgrade was started and not finished. Without one,
/// nothing was changed yet.
final class Backup {
  Backup._(this.root, this.createdAt, this._files);

  final String root;
  final DateTime createdAt;

  /// Path relative to [root], with `/`, and the name of the copy; null when
  /// the file did not exist.
  final Map<String, String?> _files;

  static Directory _directory(String root) =>
      Directory(p.join(root, '.dart_tool', appName, 'backup'));

  static File _manifest(String root) =>
      File(p.join(_directory(root).path, 'manifest.json'));

  /// The backup an earlier run left behind in [root], if any.
  static Backup? find(String root) {
    final manifest = _manifest(root);
    if (!manifest.existsSync()) return null;
    try {
      final json = jsonDecode(manifest.readAsStringSync());
      if (json
          case {
            'version': 1,
            'createdAt': final String createdAt,
            'files': final Map<String, Object?> files,
          }) {
        final mapped = <String, String?>{};
        for (final MapEntry(:key, :value) in files.entries) {
          // Never write outside the project, whatever the file says.
          if (p.posix.isAbsolute(key) ||
              p.isAbsolute(key) ||
              !p.isWithin(root, p.join(root, key))) {
            throw FormatException('bad path $key');
          }
          if (value == null) {
            mapped[key] = null;
          } else if (value is String &&
              value.isNotEmpty &&
              value != '.' &&
              value != '..' &&
              p.basename(value) == value &&
              p.posix.basename(value) == value) {
            mapped[key] = value;
          } else {
            throw FormatException('bad backup name $value');
          }
        }
        return Backup._(root, DateTime.parse(createdAt), mapped);
      }
      throw const FormatException('unknown format');
    } on Exception catch (e) {
      throw AppError(ExitCode.busy,
          'Cannot read the backup in ${_directory(root).path} ($e). It was not touched.');
    }
  }

  /// The backup for the project in [directory], which can be a workspace
  /// member. Reads no pubspec, because a crash can leave a broken one.
  static Backup? findFor(String directory) {
    final start = p.normalize(p.absolute(directory));
    final target = p.join(start, 'pubspec.yaml');
    for (var dir = start;; dir = p.dirname(dir)) {
      final backup = find(dir);
      if (backup != null &&
          backup._files.keys
              .any((file) => p.equals(p.join(dir, file), target))) {
        return backup;
      }
      if (p.dirname(dir) == dir) return null;
    }
  }

  /// Copies [paths] (relative to [root]) and checks the copies. Throws, and
  /// changes nothing, when that fails.
  static Backup create(String root, List<String> paths) {
    final directory = _directory(root);
    if (_manifest(root).existsSync()) {
      throw AppError(ExitCode.busy,
          'A backup already exists in ${directory.path}. It was not touched.');
    }
    // Copies without a manifest are from a run that stopped before it
    // changed anything.
    if (directory.existsSync()) directory.deleteSync(recursive: true);
    directory.createSync(recursive: true);
    final files = <String, String?>{};
    for (final path in paths) {
      final original = File(p.join(root, path));
      if (!original.existsSync()) {
        files[path] = null;
        continue;
      }
      final bytes = original.readAsBytesSync();
      final name = '${files.length}.bak';
      final copy = File(p.join(directory.path, name))
        ..writeAsBytesSync(bytes, flush: true);
      if (!_equal(copy.readAsBytesSync(), bytes)) {
        throw FileSystemException('The copy is not the same', copy.path);
      }
      files[path] = name;
    }
    final createdAt = DateTime.now();
    final manifest = _manifest(root);
    File('${manifest.path}.tmp')
      ..writeAsStringSync(
        jsonEncode({
          'version': 1,
          'createdAt': createdAt.toUtc().toIso8601String(),
          'files': files,
        }),
        flush: true,
      )
      ..renameSync(manifest.path);
    return Backup._(root, createdAt, files);
  }

  File get _tool => File(p.join(_directory(root).path, 'tool.json'));

  /// Remembers the tool that is changing the files.
  void toolStarted(int pid, String arguments, {String? tool}) {
    final file = _tool;
    File('${file.path}.tmp')
      ..writeAsStringSync(
        jsonEncode({
          'pid': pid,
          if (tool != null) 'tool': tool,
          'arguments': arguments,
        }),
        flush: true,
      )
      ..renameSync(file.path);
  }

  /// Stops the tool of a run that was killed. It survives that, and would
  /// write its files after they are restored.
  Future<void> stopLeftoverTool() async {
    if (!_tool.existsSync()) return;
    try {
      final data = jsonDecode(_tool.readAsStringSync());
      if (data
          case {'pid': final int pid, 'arguments': final String arguments}) {
        final tool = data['tool'];
        if (await isRunning(pid, arguments,
            tool: tool is String ? tool : null)) {
          await killTree(pid);
        }
      }
    } on FormatException {
      // Killed while writing it, so the tool had only just started.
    }
  }

  /// The files that are not as they were, relative to [root].
  List<String> changed() => [
        for (final path in _files.keys)
          if (!_isRestored(path)) path,
      ];

  /// Puts every file back byte for byte, removes the ones that did not exist,
  /// checks the result, and then forgets the backup. The backup stays when
  /// something fails, so it can be tried again.
  void restore() {
    var wroteAny = false;
    final errors = <String>[];
    for (final MapEntry(key: path, value: name) in _files.entries) {
      final file = File(p.join(root, path));
      try {
        if (name == null) {
          if (file.existsSync()) {
            file.deleteSync();
            wroteAny = true;
          }
        } else {
          final bytes = _copy(name).readAsBytesSync();
          if (file.existsSync() && _equal(file.readAsBytesSync(), bytes)) {
            if (wroteAny) {
              try {
                file.setLastModifiedSync(DateTime.now());
              } on FileSystemException {
                // Content is already identical; read-only files stay as is.
              }
            }
          } else {
            // In place, to keep permissions and symlinks.
            file.parent.createSync(recursive: true);
            file.writeAsBytesSync(bytes, flush: true);
            wroteAny = true;
          }
        }
      } on FileSystemException catch (e) {
        errors.add('$path (${e.osError?.message ?? e.message})');
      }
    }
    final List<String> left;
    try {
      left = changed();
    } on FileSystemException catch (e) {
      throw AppError(ExitCode.io,
          'Could not verify restored files ($e). The backup is in ${_directory(root).path}.');
    }
    if (errors.isNotEmpty || left.isNotEmpty) {
      final details = [
        ...errors,
        for (final path in left)
          if (!errors.any((e) => e.startsWith('$path ('))) path,
      ];
      throw AppError(ExitCode.io,
          'Could not restore ${details.join(', ')}. The backup is in ${_directory(root).path}.');
    }
    discard();
  }

  /// Forgets the backup and keeps the files as they are now.
  void discard() {
    // The manifest first: without it the rest is only leftovers.
    final manifest = _manifest(root);
    if (manifest.existsSync()) manifest.deleteSync();
    try {
      _directory(root).deleteSync(recursive: true);
    } on FileSystemException {
      // The next run removes it.
    }
  }

  File _copy(String name) => File(p.join(_directory(root).path, name));

  bool _isRestored(String path) {
    final file = File(p.join(root, path));
    final name = _files[path];
    if (name == null) return !file.existsSync();
    return file.existsSync() &&
        _equal(file.readAsBytesSync(), _copy(name).readAsBytesSync());
  }
}

bool _equal(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Files `pub get` writes, besides the pubspecs. `flutter pub get` also
/// writes plugin registrants, and many projects commit those.
///
/// pub's own files come last, so that after a restore they are newer than the
/// pubspecs, as pub expects.
List<String> filesToBackUp(Project project) => [
      for (final pubspec in project.pubspecs) project.shown(pubspec.path),
      'pubspec.lock',
      for (final pubspec in project.pubspecs)
        if (pubspec.usesFlutter)
          for (final file in _flutterFiles)
            p.posix.normalize(
                p.posix.join(project.shown(pubspec.directory), file)),
      '.dart_tool/version',
      '.dart_tool/package_graph.json',
      '.dart_tool/package_config.json',
    ];

final _flutterFiles = [
  '.flutter-plugins',
  '.flutter-plugins-dependencies',
  'android/app/src/main/java/io/flutter/plugins/GeneratedPluginRegistrant.java',
  'ios/Runner/GeneratedPluginRegistrant.h',
  'ios/Runner/GeneratedPluginRegistrant.m',
  'macos/Flutter/GeneratedPluginRegistrant.swift',
  for (final platform in ['linux', 'windows']) ...[
    '$platform/flutter/generated_plugin_registrant.cc',
    '$platform/flutter/generated_plugin_registrant.h',
    '$platform/flutter/generated_plugins.cmake',
  ],
];

/// Lets one run at a time change a project. The system drops the lock when
/// the process ends, however it ends.
final class ProjectLock {
  ProjectLock._(this._file);
  final RandomAccessFile _file;

  static ProjectLock acquire(String root) {
    final path = p.join(root, '.dart_tool', appName, 'lock');
    File(path).parent.createSync(recursive: true);
    final file = File(path).openSync(mode: FileMode.append);
    try {
      file.lockSync();
    } on FileSystemException {
      file.closeSync();
      throw AppError(
          ExitCode.busy, 'Another $appName is changing this project.');
    }
    return ProjectLock._(file);
  }

  void release() => _file.closeSync();
}
