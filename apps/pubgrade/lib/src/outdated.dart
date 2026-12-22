import 'dart:convert';

import 'package:pub_semver/pub_semver.dart';

import 'errors.dart';
import 'pubspec.dart';
import 'tools.dart';

/// Which version of a package to move to.
enum Target {
  /// The newest version that works within today's constraints.
  compatible,

  /// The newest version that works with the other packages and the SDK.
  resolvable,

  /// The newest version on the server, even when pub says it cannot work.
  latest,
}

/// A package that can move to another version.
final class Candidate {
  Candidate({
    required this.name,
    required this.declarations,
    required this.current,
    this.compatible,
    required this.resolvable,
    required this.latest,
    this.isDiscontinued = false,
    this.replacedBy,
    this.isRetracted = false,
    this.hasAdvisory = false,
  });

  final String name;

  /// Every place it is declared: more than one in a workspace.
  final List<Declaration> declarations;

  /// The locked version. Without a lockfile, the one `pub get` would pick, or
  /// the lowest one the constraint allows when `pub get` would fail.
  final Version current;
  final Version? compatible;
  final Version? resolvable;
  final Version? latest;
  final bool isDiscontinued;
  final String? replacedBy;

  /// Whether [current] was retracted by its publisher.
  final bool isRetracted;

  /// Whether a security advisory affects [current].
  final bool hasAdvisory;

  /// A dev dependency everywhere it is declared.
  bool get isDev => declarations.every((d) => d.isDev);

  /// Pinned to one exact version, so only upgraded when asked for by name.
  bool get isPinned => declarations.any((d) => d.isPinned);

  /// Newer versions exist, but none that works with the rest of the project.
  bool get isHeldBack =>
      versionFor(Target.resolvable) == null &&
      versionFor(Target.compatible) == null;

  /// The target to start with: the newest one that pub says works.
  Target get bestTarget => [Target.resolvable, Target.compatible]
      .firstWhere((t) => versionFor(t) != null, orElse: () => Target.latest);

  /// The target that should not break code, or null.
  ///
  /// Never [Target.resolvable], even when that version is not breaking: it can
  /// need a breaking version of another package. The compatible versions are
  /// one solution that pub found for today's constraints, so they always work
  /// together.
  Target? get safeTarget => switch (versionFor(Target.compatible)) {
        final version? when !isBreaking(version) => Target.compatible,
        _ => null,
      };

  /// The version [target] means, or null when that is not an upgrade.
  Version? versionFor(Target target) {
    final version = switch (target) {
      Target.compatible => compatible,
      Target.resolvable => resolvable,
      Target.latest => latest,
    };
    if (version == null || version == current) return null;
    // Away from a retracted version can also be down.
    return version > current || isRetracted ? version : null;
  }

  /// Whether going to [version] can break code. In Dart, a new minor version
  /// of a 0.x package can, and a prerelease of the next breaking version can.
  bool isBreaking(Version version) => version >= current
      ? !VersionConstraint.compatibleWith(current).allows(version)
      : !VersionConstraint.compatibleWith(version).allows(current);

  /// `breaking`, `minor`, `patch` or `downgrade`.
  String change(Version version) => switch (version) {
        _ when version < current => 'downgrade',
        _ when isBreaking(version) => 'breaking',
        _
            when version.major == current.major &&
                version.minor == current.minor =>
          'patch',
        _ => 'minor',
      };
}

/// A dependency this app does not upgrade, and why.
typedef Skipped = ({String name, String reason});

/// What `pub outdated` says about a project.
final class Report {
  Report(this.candidates, this.skipped);

  /// Dependencies first, then dev dependencies; sorted by name.
  final List<Candidate> candidates;
  final List<Skipped> skipped;
}

/// Runs `pub outdated` for [project]. It changes no files.
///
/// Throws [AppError] when it fails, with pub's own message.
Future<Report> readReport(
  Project project,
  RunTool run, {
  void Function(String line)? onLine,
  Cancel? cancel,
}) async {
  final tool = sdkTool(project.root, flutter: project.usesFlutter);
  final result = await run(
    tool,
    ['pub', 'outdated', '--json'],
    workingDirectory: project.root,
    onLine: onLine,
    cancel: cancel,
  );
  if (result.exitCode == ExitCode.cancelled || (cancel?.requested ?? false)) {
    throw AppError(ExitCode.cancelled, 'Cancelled. Nothing was changed.');
  }
  Object? json;
  try {
    // flutter can print notices before the JSON.
    final start = RegExp(r'^\{', multiLine: true).firstMatch(result.stdout);
    if (start != null) json = jsonDecode(result.stdout.substring(start.start));
  } on FormatException {
    // Reported below.
  }
  if (json case {'packages': final List<Object?> packages}
      when result.exitCode == 0) {
    return joinReport(project, packages);
  }
  final why = result.lines
      .where((line) => line.trim().isNotEmpty)
      .toList()
      .reversed
      .take(20)
      .toList()
      .reversed
      .join('\n');
  // After a switch to another Flutter version, the lockfile names SDK packages
  // that are gone. Not when pub could not reach or use the server.
  final notAvailable = why
      .split('\n')
      .where((line) => line.contains('Package not available'))
      .join('\n');
  final isStale = notAvailable.isNotEmpty &&
      !RegExp(
        r'socket|network|connection|timed out|\btls\b|\bssl\b|certificate|'
        r'handshake|host lookup|trying to find package|'
        r'badly formatted response|authentication failed|'
        r'authorization failed',
        caseSensitive: false,
      ).hasMatch(why) &&
      !RegExp(r'https?://', caseSensitive: false).hasMatch(notAvailable);
  throw AppError(
      ExitCode.unavailable,
      '`pub outdated` failed (exit code ${result.exitCode}).\n$why'.trim() +
          (isStale
              ? '\n\nRun `${typedTool(project.root, flutter: project.usesFlutter)} pub get` '
                  'and try again.'
              : ''));
}

/// Joins pub's [packages] with the declarations of [project].
Report joinReport(Project project, List<Object?> packages) {
  final pub = {
    for (final package in packages)
      if (package case {'package': final String name}) name: package as Map,
  };
  final byName = <String, List<Declaration>>{};
  for (final pubspec in project.pubspecs) {
    for (final declaration in pubspec.declarations) {
      byName.putIfAbsent(declaration.package, () => []).add(declaration);
    }
  }
  final members = {for (final pubspec in project.pubspecs) pubspec.name};

  final candidates = <Candidate>[];
  final skipped = <Skipped>[];
  for (final name in byName.keys.toList()..sort()) {
    final declarations = byName[name]!;
    final info = pub[name];
    Version? version(String key) => switch (info?[key]) {
          {'version': final String version} => Version.parse(version),
          _ => null,
        };
    final overridden = project.overrides.contains(name) ||
        ['current', 'upgradable', 'resolvable', 'latest'].any((key) =>
            switch (info?[key]) { {'overridden': true} => true, _ => false });
    final discontinued = info?['isDiscontinued'] == true;
    final replacedBy = info?['replacedBy'];

    final source = declarations
        .map((d) => d.source)
        .firstWhere((s) => s != Source.hosted, orElse: () => Source.hosted);
    final reason = switch (source) {
      _ when members.contains(name) => 'is part of this workspace',
      Source.path => 'comes from a path',
      Source.git => 'comes from git',
      Source.sdk => 'comes with the SDK',
      _ when overridden => 'is set by dependency_overrides',
      _ => null,
    };
    if (reason != null) {
      skipped.add((name: name, reason: reason));
      continue;
    }

    // Without a lockfile, a project that does not resolve today has neither.
    final resolvable = version('resolvable');
    final latest = version('latest');
    final current = version('current') ??
        version('upgradable') ??
        declarations.map((d) => _lowest(d.parsed)).nonNulls.firstOrNull ??
        ([resolvable, latest].nonNulls.any((target) => declarations
                .any((d) => d.parsed != null && !d.parsed!.allows(target)))
            ? Version.none
            : null);
    final candidate = current == null
        ? null
        : Candidate(
            name: name,
            declarations: declarations,
            current: current,
            compatible: version('upgradable'),
            resolvable: resolvable,
            latest: latest,
            isDiscontinued: discontinued,
            replacedBy: replacedBy is String ? replacedBy : null,
            isRetracted: info?['isCurrentRetracted'] == true,
            hasAdvisory: info?['isCurrentAffectedByAdvisory'] == true,
          );
    if (candidate == null ||
        Target.values.every((t) => candidate.versionFor(t) == null)) {
      final notes = [
        if (discontinued)
          'is discontinued${replacedBy == null ? '' : ', replaced by $replacedBy'}',
        if (candidate?.isRetracted ?? false)
          'uses a retracted version, and pub found no other one that works',
        if (candidate?.hasAdvisory ?? false)
          'has a security advisory, and pub found no newer version',
      ];
      if (notes.isNotEmpty) {
        skipped.add((name: name, reason: notes.join('; ')));
      }
      continue;
    }
    final locked = declarations.where(
        (d) => d.parsed == null || (!d.parsed!.isAny && d.editable == null));
    if (locked.isNotEmpty) {
      skipped.add((
        name: name,
        reason: 'has a constraint in ${project.shown(locked.first.file.path)} '
            'that cannot be edited safely (YAML anchor, block or invalid text)',
      ));
      continue;
    }
    candidates.add(candidate);
  }
  return Report([
    for (final dev in [false, true])
      ...candidates.where((candidate) => candidate.isDev == dev),
  ], skipped);
}

Version? _lowest(VersionConstraint? constraint) => switch (constraint) {
      final Version version => version,
      VersionRange(:final min) => min,
      _ => null,
    };
