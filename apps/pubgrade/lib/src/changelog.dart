import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:path/path.dart' as p;
import 'package:pub_semver/pub_semver.dart';

import 'errors.dart';
import 'outdated.dart';
import 'pubspec.dart';
import 'tools.dart';

/// The part of a changelog about one [version], or all of it when [version]
/// is null.
final class ChangelogSection {
  ChangelogSection(this.version, this.text, {required this.isBreakingStep});
  final Version? version;

  /// Markdown, with its heading.
  final String text;

  /// Whether the step to [version] from the one before it is a breaking one.
  final bool isBreakingStep;

  late final bool saysBreaking = text.split('\n').any(mentionsBreaking);
}

/// What changed in a package between two versions.
final class Changelog {
  Changelog(this.sections, {this.notice});

  /// Newest first; empty when the package has no changelog.
  final List<ChangelogSection> sections;

  /// What the reader must know about [sections], such as that they could not
  /// be told apart.
  final String? notice;
}

/// Whether a line of a changelog says that something breaks: "breaking
/// change", "BREAKING", or a line that starts with "Breaking". Not "no
/// breaking changes" or "line breaking".
bool mentionsBreaking(String line) =>
    _breaking.hasMatch(line) && !_notBreaking.hasMatch(line);

final _breaking = RegExp(
    r'\b[Bb]reaking[ -][Cc]hanges?\b|\bBREAKING\b|^[^A-Za-z0-9]*(?:Breaking\b|breaking:)');
final _notBreaking = RegExp(
    r"\b(no|not|non|without|isn't|aren't)[ -](a |any )?breaking\b",
    caseSensitive: false);

final _fence = RegExp(r'^ {0,3}(`{3,}|~{3,})(.*)$');
final _twoPart = RegExp(r'^\d+\.\d+(?!\.?\d)');
final _majorMinor = RegExp(r'^\d+\.\d+');
final _bareRest =
    RegExp(r'^[\])*_`:]*(?:\s*(?:[-–(]+\s*)?\d[\d./-]*\)?[*_:]*)?$');
final _setext = RegExp(r'^(=+|-+)\s*$');
final _validPackage = RegExp(r'^[A-Za-z0-9_]+$');

/// The sections of [text] for the versions after [from], up to and including
/// [to]; newest first. The whole text, with a notice, when there are none.
Changelog parseChangelog(
  String text, {
  required String package,
  required Version from,
  required Version to,
}) {
  final heading = RegExp(
    r'^(#{1,6}(?=[ \t\[v\d]))?[ \t]*[\[(*_`]*'
    '(?:(?:version|release|${RegExp.escape(package)})[ \\t:@-]*|\\w+-(?=v))?'
    r'v?(\d+\.\d+(?:\.\d+)?(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?)'
    r'(?![\w.]*\w)(.*)$',
    caseSensitive: false,
  );
  final found = <(Version, List<String>)>[];
  var level = 0;
  String? fence;
  final lines = text.split('\n');
  for (final (i, line) in lines.indexed) {
    if (_fence.firstMatch(line) case final open?) {
      final mark = open.group(1)!;
      final rest = open.group(2)!;
      if (fence == null) {
        if (mark.startsWith('~') || !rest.contains('`')) fence = mark;
      } else if (mark[0] == fence[0] &&
          mark.length >= fence.length &&
          rest.trim().isEmpty) {
        fence = null;
      }
    }
    final match =
        fence == null && line.length < 300 ? heading.firstMatch(line) : null;
    final version = match == null ? null : _version(match.group(2)!);
    final depth = match?.group(1)?.length ?? 0;
    if (version != null &&
        (depth > 0 || _isBareHeading(lines, i, match!.group(3)!)) &&
        // "### 5.1.0" below "## 2.0.0" is about something else.
        !(found.isNotEmpty && depth > level && version > found.last.$1)) {
      found.add((version, [line]));
      level = depth == 0 ? 2 : depth;
    } else if (found.isNotEmpty) {
      found.last.$2.add(line);
    }
  }
  if (found.isEmpty) {
    return Changelog(
      [ChangelogSection(null, text, isBreakingStep: false)],
      notice: 'No version headings found, so this is the whole file.',
    );
  }
  // A file can be oldest first, or repeat a heading.
  final byVersion = <Version, List<String>>{};
  for (final (version, section) in found) {
    if (version <= from || version > to) continue;
    final existing = byVersion[version];
    if (existing == null) {
      byVersion[version] = [...section];
    } else {
      while (existing.isNotEmpty && existing.last.trim().isEmpty) {
        existing.removeLast();
      }
      existing
        ..add('')
        ..addAll(section);
    }
  }
  final picked = byVersion.entries.toList()
    ..sort((a, b) => b.key.compareTo(a.key));
  if (picked.isEmpty) {
    return Changelog(
      [ChangelogSection(null, text, isBreakingStep: false)],
      notice: 'Nothing between $from and $to, so this is the whole file.',
    );
  }
  return Changelog([
    for (final (i, MapEntry(key: version, value: lines)) in picked.indexed)
      ChangelogSection(
        version,
        lines.join('\n').trimRight(),
        isBreakingStep: !VersionConstraint.compatibleWith(
                i + 1 < picked.length ? picked[i + 1].key : from)
            .allows(version),
      ),
  ]);
}

Version? _version(String text) {
  try {
    return Version.parse(_twoPart.hasMatch(text)
        ? text.replaceFirstMapped(_majorMinor, (m) => '${m[0]}.0')
        : text);
  } on FormatException {
    return null;
  }
}

/// Whether line [i], a version without a `#`, is a heading: only a date can
/// follow the version, and the line stands on its own.
bool _isBareHeading(List<String> lines, int i, String rest) =>
    _bareRest.hasMatch(rest.trim()) &&
    (i == 0 ||
        lines[i - 1].trim().isEmpty ||
        (i + 1 < lines.length && _setext.hasMatch(lines[i + 1])));

/// [markdown] without the addresses of links to issues, commits and versions.
/// They are longer than the text around them.
String withoutNoisyLinks(String markdown) => markdown.replaceAllMapped(
    RegExp(r'\[(\w*#\d+|[0-9a-f]{7,40}|v?\d+\.\d[^\]\n]{0,40})\]\([^)\s]+\)'),
    (link) => link[1]!);

/// The largest part of a changelog that is read. The longest one in a cache
/// of 1500 real packages has 256 KB.
const maxChangelogBytes = 512 * 1024;

// Not dart_tui's stripAnsi: it needs seconds for a file full of sequences that
// never end.
final _escapes = RegExp(r'\x1B\[[0-?]*[ -/]*[@-~]'
    r'|\x1B[\]PX^_][^\x07\x1B\n]{0,4096}(?:\x07|\x1B\\)?'
    r'|\x1B[ -/]*[0-~]'
    r'|\x1B[^\n]?');
final _lineEnds = RegExp(r'\r\n?|[\u2028\u2029]');
final _unsafe =
    RegExp(r'[\x00-\x08\x0B-\x1F\x7F-\x9F\u202A-\u202E\u2066-\u2069\uFEFF]');

/// [bytes] as text with `\n` line ends, and without escape sequences, control
/// characters and bidirectional overrides: changelogs are written by
/// strangers. [isCut] tells that the last character can be cut in two.
String decodeChangelog(List<int> bytes, {bool isCut = false}) {
  String utf16(int high, int low) => String.fromCharCodes([
        for (var i = 2; i + 1 < bytes.length; i += 2)
          bytes[i + high] << 8 | bytes[i + low],
      ]);
  final String text;
  if (bytes case [0xFF, 0xFE, ...]) {
    text = utf16(1, 0);
  } else if (bytes case [0xFE, 0xFF, ...]) {
    text = utf16(0, 1);
  } else {
    String decoded;
    try {
      decoded = utf8.decode(bytes);
    } on FormatException catch (e) {
      decoded = isCut && (e.offset ?? 0) >= bytes.length - 4
          ? utf8.decode(bytes, allowMalformed: true)
          : latin1.decode(bytes);
    }
    text = decoded;
  }
  return text
      .replaceAll(_lineEnds, '\n')
      .replaceAll(_escapes, '')
      .replaceAll(_unsafe, '');
}

/// The changelog in the package folder [folder], cut to [maxChangelogBytes];
/// null when it has none.
({String text, bool isCut})? readChangelogFile(String folder) {
  // Links are not followed: an archive can hold one to any file.
  for (final entry in Directory(folder).listSync(followLinks: false)) {
    if (entry is! File ||
        !const {'changelog.md', 'changelog', 'changelog.txt'}
            .contains(p.basename(entry.path).toLowerCase())) {
      continue;
    }
    final file = entry.openSync();
    try {
      final size = file.lengthSync();
      final isCut = size > maxChangelogBytes;
      return (
        text: decodeChangelog(file.readSync(math.min(size, maxChangelogBytes)),
            isCut: isCut),
        isCut: isCut,
      );
    } finally {
      file.closeSync();
    }
  }
  return null;
}

/// Where to read about [version] of [package] in a browser.
String packageLink(Project project, String package, Version version) {
  final server = Uri.tryParse(project.serverOf(package) ?? 'https://pub.dev');
  if (server == null ||
      (!server.isScheme('http') && !server.isScheme('https')) ||
      server.host.isEmpty) {
    return '';
  }
  final clean = Uri(
    scheme: server.scheme,
    host: server.host,
    port: server.hasPort ? server.port : null,
    path: server.path.replaceFirst(RegExp(r'/+$'), ''),
  );
  final name = Uri.encodeComponent(package);
  return server.host == 'pub.dev' && clean.path.isEmpty
      ? '$clean/packages/$name/versions/$version/changelog'
      : '$clean/packages/$name';
}

/// Finds what changed in [candidate] on the way to [target].
///
/// Looks in pub's cache first, which needs no process and no network. When
/// the version is not there, `pub cache add` downloads it: the same archive
/// that the upgrade needs, with pub's own servers and tokens. It changes
/// nothing in the project.
///
/// Throws [AppError] when it is cancelled, takes longer than [limit], or
/// fails. A timeout also requests [cancel].
Future<Changelog> readChangelog(
  Project project,
  Candidate candidate,
  Version target,
  RunTool run, {
  required Cancel cancel,
  Duration limit = const Duration(minutes: 1),
}) async {
  final name = candidate.name;
  if (!_validPackage.hasMatch(name)) {
    throw AppError(ExitCode.usage, 'Invalid package name "$name".');
  }
  if (cancel.requested) throw AppError(ExitCode.cancelled, 'Cancelled.');
  // After a retracted version the way can also go down.
  final up = target > candidate.current;
  final (from, to) =
      up ? (candidate.current, target) : (target, candidate.current);
  final folder = _besideCurrent(project, name, to) ??
      await _download(project, name, to, run, cancel, limit);
  if (cancel.requested) throw AppError(ExitCode.cancelled, 'Cancelled.');
  final ({String text, bool isCut})? file;
  try {
    file = readChangelogFile(folder);
  } on FileSystemException catch (e) {
    throw AppError(ExitCode.io, 'Cannot read the changelog: ${e.message}.');
  }
  if (file == null || file.text.trim().isEmpty) {
    return Changelog(const [], notice: '$name $to has no changelog.');
  }
  final changelog =
      parseChangelog(file.text, package: name, from: from, to: to);
  final notes = [
    if (!up) 'You go back to $target, so these changes go away.',
    if (changelog.notice case final notice?)
      notice
    else if (changelog.sections.first.version != to)
      'It has no entry for $to.',
    if (file.isCut) 'It is very long, so the end is cut off.',
  ];
  return Changelog(changelog.sections,
      notice: notes.isEmpty ? null : notes.join(' '));
}

/// The folder of [version] in pub's cache, next to the one the project uses
/// now, or null.
String? _besideCurrent(Project project, String package, Version version) {
  final config =
      File(p.join(project.root, '.dart_tool', 'package_config.json'));
  try {
    final json = jsonDecode(config.readAsStringSync());
    if (json case {'packages': final List<Object?> packages}) {
      for (final entry in packages) {
        if (entry case {'name': final String name, 'rootUri': final String uri}
            when name == package) {
          final resolved = config.absolute.uri.resolve(uri);
          if (!resolved.isScheme('file')) return null;
          final current = p.fromUri(resolved);
          final folder = p.join(p.dirname(current), '$package-$version');
          // pub writes the pubspec with the rest of the archive.
          return File(p.join(folder, 'pubspec.yaml')).existsSync()
              ? folder
              : null;
        }
      }
    }
  } on Exception {
    // Not there, or not readable: ask pub.
  }
  return null;
}

Future<String> _download(Project project, String package, Version version,
    RunTool run, Cancel cancel, Duration limit) async {
  var isLate = false;
  final timer = Timer(limit, () {
    if (cancel.requested) return;
    isLate = true;
    cancel.request();
  });
  Future<ToolResult> pub(List<String> arguments) async {
    final result = await run(
      sdkTool(project.root, flutter: project.usesFlutter),
      ['pub', 'cache', ...arguments],
      workingDirectory: project.root,
      // `cache add` has no option for the server.
      environment: {
        if (project.serverOf(package) case final server?)
          'PUB_HOSTED_URL': server,
      },
      cancel: cancel,
    );
    if (isLate) {
      throw AppError(ExitCode.unavailable,
          'The package server did not answer within ${limit.inSeconds} seconds.');
    }
    if (cancel.requested) throw AppError(ExitCode.cancelled, 'Cancelled.');
    if (result.exitCode != 0) {
      final lines = result.lines.where((line) => line.trim().isNotEmpty);
      throw AppError(
          ExitCode.unavailable,
          'pub could not download $package $version.\n'
          '${lines.skip(math.max(0, lines.length - 10)).join('\n')}');
    }
    return result;
  }

  try {
    await pub(['add', package, '--version', '$version']);
    if (_besideCurrent(project, package, version) case final folder?) {
      return folder;
    }
    // Without a package config, or with another cache than `pub get` had.
    final list = await pub(['list']);
    final start = RegExp(r'^\{', multiLine: true).firstMatch(list.stdout);
    final json =
        start == null ? null : jsonDecode(list.stdout.substring(start.start));
    if (json case {'packages': final Map<String, Object?> packages}) {
      if (packages[package] case final Map<String, Object?> versions) {
        if (versions['$version'] case {'location': final String location}) {
          return location;
        }
      }
    }
  } on FormatException {
    // Reported below.
  } finally {
    timer.cancel();
  }
  throw AppError(ExitCode.unavailable,
      'pub downloaded $package $version, but it is not in its cache.');
}
