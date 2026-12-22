import 'dart:convert';
import 'dart:math' as math;

import 'package:pub_semver/pub_semver.dart';

import 'outdated.dart';
import 'pubspec.dart';

/// [constraint] changed so that it allows [target], in the same style, or
/// null when it can stay as it is.
///
/// `^1.0.0` becomes `^target`, an exact version stays exact, `any` stays, and
/// a range gets a new upper bound and keeps its lower one.
String? bumpConstraint(String constraint, Version target) {
  final parsed = VersionConstraint.parse(constraint);
  if (parsed.isAny) return null;
  if (parsed is Version) return parsed == target ? null : '$target';
  if (constraint.trimLeft().startsWith('^')) {
    final bumped = '^$target';
    return bumped == constraint ? null : bumped;
  }
  if (parsed.allows(target)) return null;
  if (parsed is! VersionRange) return '>=$target <${target.nextBreaking}';
  final range = parsed;
  final below = range.min != null &&
      (target < range.min! || (!range.includeMin && target == range.min!));
  final upper = range.includeMax ? '<=$target' : '<${target.nextBreaking}';
  final bumped = below
      ? constraint.replaceFirst(RegExp(r'>=?\s*[^\s<>]+'), '>=$target')
      : constraint.replaceFirst(RegExp(r'<=?\s*[^\s<>]+'), upper);
  return VersionConstraint.parse(bumped).allows(target)
      ? bumped
      : '>=$target <${target.nextBreaking}';
}

/// One constraint that changes.
typedef ConstraintChange = ({Declaration declaration, String to});

/// The edits for a selection of packages. Making one writes nothing.
final class Plan {
  Plan._(this.project, this.targets, this.changes, this.newTexts, this.unlock);

  /// Throws `AppError` when a pubspec cannot be edited safely.
  factory Plan(Project project, Map<Candidate, Target> picked) {
    final targets = {
      for (final MapEntry(key: candidate, value: target) in picked.entries)
        candidate: candidate.versionFor(target)!,
    };
    final changes = <ConstraintChange>[];
    final unlock = <String>[];
    for (final MapEntry(key: candidate, value: target) in targets.entries) {
      var moves = false;
      for (final declaration in candidate.declarations) {
        final to = bumpConstraint(declaration.constraint, target);
        if (to != null) changes.add((declaration: declaration, to: to));
        final result =
            to == null ? declaration.parsed! : VersionConstraint.parse(to);
        // `pub get` moves a package only when its locked version no longer
        // fits.
        moves |= !result.allows(candidate.current);
      }
      if (!moves) unlock.add(candidate.name);
    }
    return Plan._(
      project,
      targets,
      changes,
      {
        for (final pubspec in project.pubspecs)
          if ({
            for (final change in changes)
              if (identical(change.declaration.file, pubspec))
                change.declaration: change.to,
          }
              case final edits when edits.isNotEmpty)
            pubspec: pubspec.withConstraints(edits),
      },
      unlock,
    );
  }

  final Project project;
  final Map<Candidate, Version> targets;
  final List<ConstraintChange> changes;

  /// The new content of each pubspec that changes.
  final Map<PubspecFile, String> newTexts;

  /// Packages whose constraint already allows the new version. Only
  /// `pub upgrade <name>` moves these.
  final List<String> unlock;

  /// The packages in [targets] whose constraints all stay as they are.
  List<String> get lockOnly => [
        for (final name in unlock)
          if (!changes.any((change) => change.declaration.package == name))
            name,
      ];

  /// The versions pub installed, from the lockfile. A range allows older
  /// versions too, so pub can pick another one than the target.
  Map<Candidate, Version> installed() {
    final locked = project.lockedVersions();
    return {
      for (final MapEntry(key: candidate, value: target) in targets.entries)
        candidate: switch (locked[candidate.name]) {
          final version? => Version.parse(version),
          null => target,
        },
    };
  }

  /// The pub command that installs the plan. `--no-example` keeps pub away
  /// from `example/`, which has a lockfile of its own.
  List<String> get pubArguments => [
        'pub',
        if (unlock.isEmpty) 'get' else ...['upgrade', ...unlock],
        '--no-example',
      ];

  /// The changes as a unified diff; empty when only the lockfile changes.
  late final String diff = [
    for (final MapEntry(key: pubspec, value: text) in newTexts.entries)
      unifiedDiff(project.shown(pubspec.path), pubspec.text, text),
  ].join('\n');
}

/// The candidates [names] picks with their targets: `http`, or `http@latest`
/// with one of the [Target]s. Throws [FormatException] for a name that is not
/// there.
Map<Candidate, Target> pickByName(
  Report report,
  Iterable<String> names, {
  bool latest = false,
}) {
  final picked = <Candidate, Target>{};
  for (final entry in names) {
    final at = entry.indexOf('@');
    final name = at < 0 ? entry : entry.substring(0, at);
    final wanted = at < 0
        ? null
        : Target.values.asNameMap()[entry.substring(at + 1)] ??
            (throw FormatException('"$entry": use $name@compatible, '
                '$name@resolvable or $name@latest.'));
    final candidate =
        report.candidates.where((c) => c.name == name).firstOrNull;
    if (candidate == null) {
      final skipped = report.skipped.where((s) => s.name == name).firstOrNull;
      throw FormatException(skipped == null
          ? '"$name" is not a dependency with a newer version.'
          : '"$name" ${skipped.reason}.');
    }
    final target = wanted ??
        (latest
            ? Target.latest
            : candidate.isHeldBack
                ? Target.resolvable
                : candidate.bestTarget);
    if (candidate.versionFor(target) == null) {
      final latestVersion = candidate.versionFor(Target.latest);
      throw FormatException(target == Target.latest || latestVersion == null
          ? '"$name" has no newer '
              '${target == Target.latest ? '' : '${target.name} '}version.'
          : '"$name" has no newer ${target.name} version. '
              'Use $name@latest to try $latestVersion.');
    }
    picked[candidate] = target;
  }
  return picked;
}

/// Every package that can be upgraded, except pinned and held back ones. With
/// [safe], to the newest version that should not break code; with [latest],
/// to the latest one, held back or not.
Map<Candidate, Target> pickAll(
  Report report, {
  bool latest = false,
  bool safe = false,
}) =>
    {
      for (final candidate in report.candidates)
        if (!candidate.isPinned)
          if (switch (candidate) {
            _ when safe => candidate.safeTarget,
            _ when latest => Target.latest,
            _ when candidate.isHeldBack => null,
            _ => candidate.bestTarget,
          }
              case final target? when candidate.versionFor(target) != null)
            candidate: target,
    };

/// A unified diff between two texts with the same number of lines, which is
/// all this app ever writes.
String unifiedDiff(String path, String before, String after,
    {int context = 2}) {
  final old = const LineSplitter().convert(before);
  final now = const LineSplitter().convert(after);
  final changed = [
    for (var i = 0; i < old.length; i++)
      if (old[i] != now[i]) i,
  ];
  final out = ['--- a/$path', '+++ b/$path'];
  for (var i = 0; i < changed.length;) {
    // Changes whose context touches share a hunk.
    var last = i;
    while (last + 1 < changed.length &&
        changed[last + 1] - changed[last] <= 2 * context) {
      last++;
    }
    final from = math.max(0, changed[i] - context);
    final to = math.min(old.length, changed[last] + context + 1);
    out.add('@@ -${from + 1},${to - from} +${from + 1},${to - from} @@');
    for (var line = from; line < to; line++) {
      if (old[line] == now[line]) {
        out.add(' ${old[line]}');
        continue;
      }
      // A run of changed lines: all the old ones, then all the new ones.
      var end = line;
      while (end < to && old[end] != now[end]) {
        end++;
      }
      out
        ..addAll([for (var n = line; n < end; n++) '-${old[n]}'])
        ..addAll([for (var n = line; n < end; n++) '+${now[n]}']);
      line = end - 1;
    }
    i = last + 1;
  }
  return out.join('\n');
}
