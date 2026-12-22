import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pub_semver/pub_semver.dart';
import 'package:yaml/yaml.dart';

import 'errors.dart';

/// Where a dependency comes from. Only [hosted] ones have versions to upgrade.
enum Source { hosted, path, git, sdk }

/// One entry under `dependencies` or `dev_dependencies`.
final class Declaration {
  Declaration._(this.file, this.package, this.isDev, this.source, this._node)
      : constraint = switch (_node?.value) {
          null => 'any',
          final value => '$value',
        };

  final PubspecFile file;
  final String package;
  final bool isDev;
  final Source source;
  final YamlNode? _node;

  /// The constraint without its quotes; `any` when there is none.
  final String constraint;

  /// The parsed [constraint], or null when it is not valid.
  late final VersionConstraint? parsed = () {
    try {
      return VersionConstraint.parse(constraint);
    } on FormatException {
      return null;
    }
  }();

  /// Whether this is one exact version, which is how people pin on purpose.
  bool get isPinned => parsed is Version;

  /// The comment on the same line, such as `# 2.0 breaks iOS`.
  late final String? comment = () {
    final end = _node?.span.end.offset;
    if (end == null) return null;
    final line = file.text.substring(end).split('\n').first;
    return RegExp(r'^[^#]*\s#\s*(.*?)\s*$').firstMatch(line)?.group(1);
  }();

  /// The place of the constraint text between its quotes, or null when it is
  /// written in a way that cannot be changed in place: an anchor, an alias, a
  /// block scalar, or escapes.
  late final ({int start, int end})? editable = () {
    final node = _node;
    if (node is! YamlScalar || node.value is! String) return null;
    final quote = switch (node.style) {
      ScalarStyle.PLAIN => '',
      ScalarStyle.SINGLE_QUOTED => "'",
      ScalarStyle.DOUBLE_QUOTED => '"',
      _ => null,
    };
    if (quote == null) return null;
    final (start, end) = (node.span.start.offset, node.span.end.offset);
    if (file.text.substring(start, end) != '$quote$constraint$quote') {
      return null;
    }
    return (start: start + quote.length, end: end - quote.length);
  }();
}

/// A pubspec.yaml as it is on disk.
final class PubspecFile {
  PubspecFile._(this.path, this.bytes, this.text, this.root);

  /// Reads the file at [path]. Throws [AppError] when it is missing or is not
  /// a pubspec this app can read.
  factory PubspecFile.read(String path) {
    final List<int> bytes;
    try {
      bytes = File(path).readAsBytesSync();
    } on FileSystemException catch (e) {
      if (!File(path).existsSync()) {
        throw AppError(
            ExitCode.noPubspec, 'No pubspec.yaml in ${p.dirname(path)}.');
      }
      throw AppError(
          ExitCode.io, 'Cannot read $path: ${e.osError?.message ?? e.message}');
    }
    try {
      // utf8.decode drops a byte order mark; [encode] puts it back.
      final text = utf8.decode(bytes);
      final root = loadYamlNode(text, sourceUrl: p.toUri(path));
      if (root is! YamlMap) throw const FormatException('it is not a map');
      return PubspecFile._(path, bytes, text, root);
    } on FormatException catch (e) {
      // YamlException is a FormatException too.
      throw AppError(ExitCode.badPubspec, 'Cannot read $path: ${e.message}');
    }
  }

  final String path;
  final List<int> bytes;
  final String text;
  final YamlMap root;

  String get directory => p.dirname(path);

  String? get name => root['name'] is String ? root['name'] as String : null;

  bool get inWorkspace => root['resolution'] == 'workspace';

  bool get usesFlutter =>
      (root['environment'] is YamlMap &&
          (root['environment'] as YamlMap).containsKey('flutter')) ||
      declarations.any((d) =>
          d.source == Source.sdk &&
          (d.package == 'flutter' || d.package.startsWith('flutter_')));

  late final List<Declaration> declarations = [
    for (final (section, isDev) in const [
      ('dependencies', false),
      ('dev_dependencies', true),
    ])
      if (root.nodes[section] case final YamlMap map)
        for (final MapEntry(:key, :value) in map.nodes.entries)
          _declaration('${(key as YamlNode).value}', isDev, value),
  ];

  Declaration _declaration(String package, bool isDev, YamlNode node) {
    if (node is! YamlMap) {
      return Declaration._(this, package, isDev, Source.hosted, node);
    }
    final source = switch (node) {
      _ when node.containsKey('path') => Source.path,
      _ when node.containsKey('git') => Source.git,
      _ when node.containsKey('sdk') => Source.sdk,
      _ => Source.hosted,
    };
    return Declaration._(this, package, isDev, source, node.nodes['version']);
  }

  /// The packages under `dependency_overrides`.
  Set<String> get overrides => {
        if (root['dependency_overrides'] case final YamlMap map)
          for (final key in map.keys) '$key',
      };

  /// [text] as bytes, with this file's byte order mark if it has one.
  List<int> encode(String text) => [
        if (bytes.length >= 3 &&
            bytes[0] == 0xEF &&
            bytes[1] == 0xBB &&
            bytes[2] == 0xBF) ...const [0xEF, 0xBB, 0xBF],
        ...utf8.encode(text),
      ];

  /// [text] with the constraint of every declaration in [changes] replaced,
  /// and every other character as it was.
  ///
  /// Checks the result by parsing it again: throws [AppError] when anything
  /// but those constraints would change.
  String withConstraints(Map<Declaration, String> changes) {
    var out = text;
    final edits = changes.entries.toList();
    for (final entry in edits) {
      if (entry.key.editable == null) {
        throw AppError(ExitCode.badPubspec,
            'Cannot change only the constraints in $path. Nothing was written.');
      }
    }
    edits.sort((a, b) => b.key.editable!.start - a.key.editable!.start);
    for (var i = 1; i < edits.length; i++) {
      if (edits[i].key.editable!.end > edits[i - 1].key.editable!.start) {
        throw AppError(ExitCode.badPubspec,
            'Cannot change only the constraints in $path. Nothing was written.');
      }
    }
    for (final MapEntry(key: declaration, value: constraint) in edits) {
      final (:start, :end) = declaration.editable!;
      final node = declaration._node;
      final needsQuotes = node is YamlScalar &&
          node.style == ScalarStyle.PLAIN &&
          constraint.startsWith('>');
      out = out.replaceRange(
          start, end, needsQuotes ? '"$constraint"' : constraint);
    }

    final wanted = _plain(root) as Map<Object?, Object?>;
    for (final MapEntry(key: declaration, value: constraint) in edits) {
      final section =
          wanted[declaration.isDev ? 'dev_dependencies' : 'dependencies']
              as Map<Object?, Object?>;
      final entry = section[declaration.package];
      if (entry is Map<Object?, Object?>) {
        entry['version'] = constraint;
      } else {
        section[declaration.package] = constraint;
      }
    }
    Object? got;
    try {
      got = _plain(loadYamlNode(out));
    } on YamlException {
      got = null;
    }
    if (!_same(got, wanted)) {
      throw AppError(ExitCode.badPubspec,
          'Cannot change only the constraints in $path. Nothing was written.');
    }
    return out;
  }
}

/// A YAML node as fresh maps and lists. An alias becomes a copy, so a shared
/// constraint that changes in two places is noticed.
Object? _plain(YamlNode node) => switch (node) {
      YamlMap() => <Object?, Object?>{
          for (final MapEntry(:key, :value) in node.nodes.entries)
            _plain(key as YamlNode): _plain(value),
        },
      YamlList() => <Object?>[for (final item in node.nodes) _plain(item)],
      _ => node.value,
    };

bool _same(Object? a, Object? b) => switch ((a, b)) {
      (final Map<Object?, Object?> a, final Map<Object?, Object?> b) =>
        a.length == b.length &&
            a.keys.every((k) => b.containsKey(k) && _same(a[k], b[k])),
      (final List<Object?> a, final List<Object?> b) => a.length == b.length &&
          [for (var i = 0; i < a.length; i++) i]
              .every((i) => _same(a[i], b[i])),
      _ => a == b && a.runtimeType == b.runtimeType,
    };

/// The pubspecs that are resolved together: one package, or a pub workspace.
final class Project {
  Project._(this.root, this.pubspecs, this.overrides);

  /// Reads the project in [directory]. For a workspace member, that is its
  /// whole workspace, because pub resolves it as one.
  factory Project.load(String directory) {
    var dir = p.normalize(p.absolute(directory));
    final start = PubspecFile.read(p.join(dir, 'pubspec.yaml'));
    var root = start;
    while (root.inWorkspace) {
      final parent = p.dirname(dir);
      if (parent == dir) {
        throw AppError(ExitCode.badPubspec,
            '${root.path} has "resolution: workspace", but no folder above it has the workspace.');
      }
      dir = parent;
      final file = p.join(dir, 'pubspec.yaml');
      if (File(file).existsSync()) root = PubspecFile.read(file);
    }
    final pubspecs = <PubspecFile>[];
    void add(PubspecFile pubspec) {
      if (pubspecs.any((other) => p.equals(other.path, pubspec.path))) return;
      pubspecs.add(pubspec);
      for (final member in _members(pubspec)) {
        if (!p.isWithin(dir, member) && !p.equals(dir, member)) {
          throw AppError(ExitCode.badPubspec,
              'The workspace entry "$member" in ${pubspec.path} is outside $dir.');
        }
        add(PubspecFile.read(p.join(member, 'pubspec.yaml')));
      }
    }

    add(root);
    if (start.inWorkspace &&
        !pubspecs.any((other) => p.equals(other.path, start.path))) {
      throw AppError(ExitCode.badPubspec,
          '${start.path} has "resolution: workspace", but ${root.path} does not include it in its workspace.');
    }
    return Project._(dir, pubspecs, {
      for (final pubspec in pubspecs) ...[
        ...pubspec.overrides,
        if (File(p.join(pubspec.directory, 'pubspec_overrides.yaml'))
            case final file when file.existsSync())
          ..._overridesIn(file),
      ],
    });
  }

  static Set<String> _overridesIn(File file) {
    // It can be empty, which is not a map.
    try {
      return PubspecFile.read(file.path).overrides;
    } on AppError {
      return const {};
    }
  }

  static Iterable<String> _members(PubspecFile pubspec) sync* {
    final members = pubspec.root['workspace'];
    if (members is! YamlList) return;
    for (final member in members) {
      final parts = p.posix.split('$member');
      final hasGlob = parts.any((part) => part.contains('*'));
      var found = [pubspec.directory];
      for (var i = 0; i < parts.length; i++) {
        final part = parts[i];
        final isLast = i == parts.length - 1;
        if (!part.contains('*')) {
          found = [for (final dir in found) p.normalize(p.join(dir, part))];
          continue;
        }
        // ponytail: only `*` inside one path part, as in `packages/*`. Use
        // package:glob if someone needs `**` or `{a,b}`.
        if (part.contains('**')) {
          throw AppError(ExitCode.badPubspec,
              'The workspace entry "$member" in ${pubspec.path} is not supported.');
        }
        final name =
            RegExp('^${part.split('*').map(RegExp.escape).join('.*')}\$');
        found = [
          for (final dir in found)
            if (Directory(dir).existsSync())
              for (final entry in Directory(dir).listSync())
                if (entry is Directory &&
                    name.hasMatch(p.basename(entry.path)) &&
                    (!isLast ||
                        File(p.join(entry.path, 'pubspec.yaml')).existsSync()))
                  entry.path,
        ]..sort();
      }
      for (final dir in found) {
        if (!hasGlob || File(p.join(dir, 'pubspec.yaml')).existsSync()) {
          yield dir;
        }
      }
    }
  }

  /// The folder with the lockfile.
  final String root;

  /// The root pubspec first, then the workspace members.
  final List<PubspecFile> pubspecs;

  /// Packages with a `dependency_overrides` entry anywhere. Their
  /// constraints have no effect.
  final Set<String> overrides;

  String get name => pubspecs.first.name ?? p.basename(root);

  bool get usesFlutter => pubspecs.any((pubspec) => pubspec.usesFlutter);

  File get lockfile => File(p.join(root, 'pubspec.lock'));

  /// [path] as shown to the user: relative to [root], with `/`.
  String shown(String path) =>
      p.posix.joinAll(p.split(p.relative(path, from: root)));

  /// The versions in the lockfile; empty when there is none.
  Map<String, String> lockedVersions() => {
        for (final MapEntry(:key, :value) in _locked().entries)
          if (value case {'version': final String version}) '$key': version,
      };

  Map<Object?, Object?> _locked() {
    try {
      final yaml = loadYaml(lockfile.readAsStringSync());
      if (yaml case {'packages': final YamlMap packages}) return packages;
    } on Exception {
      // No lockfile, or not a valid one.
    }
    return const {};
  }

  /// The package server that [package] comes from, or null for pub's default.
  String? serverOf(String package) {
    for (final pubspec in pubspecs) {
      for (final section in ['dependencies', 'dev_dependencies']) {
        final entry = pubspec.root[section];
        if (entry is! YamlMap) continue;
        switch (entry[package]) {
          case {'hosted': final String url} ||
                {'hosted': {'url': final String url}}:
            return url;
        }
      }
    }
    if (_locked()[package]
        case final Map<Object?, Object?> entry &&
            {'description': {'url': final String url}}
        when entry['source'] == null || entry['source'] == 'hosted') {
      return url;
    }
    final env = Platform.environment['PUB_HOSTED_URL'];
    return env == null || env.trim().isEmpty ? null : env;
  }
}
