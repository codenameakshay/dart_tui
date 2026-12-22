import 'dart:convert';
import 'dart:io';

import 'package:dart_tui/cli.dart';
import 'package:dart_tui/testing.dart';
import 'package:path/path.dart' as p;
import 'package:pubgrade/src/cli.dart';
import 'package:pubgrade/src/tools.dart';
import 'package:test/test.dart';

/// A project in a temporary folder with [files]: path → content.
String makeProject(Map<String, String> files) {
  // Resolved, because macOS puts temporary files behind a symlink.
  final root = Directory.systemTemp
      .createTempSync('pubgrade_test_')
      .resolveSymbolicLinksSync();
  addTearDown(() => Directory(root).deleteSync(recursive: true));
  for (final MapEntry(key: path, value: text) in files.entries) {
    File(p.join(root, path))
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(utf8.encode(text));
  }
  return root;
}

/// Every file below [root] with its bytes, except this app's own folder and
/// pub's cache of compiled executables.
Map<String, List<int>> snapshot(String root) => {
      for (final entry in Directory(root).listSync(recursive: true))
        if (entry is File)
          if (p.posix.joinAll(p.split(p.relative(entry.path, from: root)))
              case final path
              when !path.startsWith('.dart_tool/pubgrade/') &&
                  // Where `dart test` keeps its compiled runner; the second one
                  // is newer (seen in Dart 3.14.5).
                  !path.startsWith('.dart_tool/pub/') &&
                  !path.startsWith('.dart_tool/dartdev/'))
            path: entry.readAsBytesSync(),
    };

/// A package in the output of `pub outdated --json`.
Map<String, Object?> pub(
  String name,
  String? current, {
  String? upgradable,
  String? resolvable,
  String? latest,
  String kind = 'direct',
  bool discontinued = false,
  String? replacedBy,
  bool retracted = false,
  bool advisory = false,
  bool overridden = false,
}) {
  Map<String, Object?>? version(String? version) => version == null
      ? null
      : {'version': version, if (overridden) 'overridden': true};
  return {
    'package': name,
    'kind': kind,
    'isDiscontinued': discontinued,
    'replacedBy': replacedBy,
    'isCurrentRetracted': retracted,
    'isCurrentAffectedByAdvisory': advisory,
    'current': version(current),
    'upgradable': version(upgradable ?? current),
    'resolvable': version(resolvable),
    'latest': version(latest ?? resolvable),
  };
}

/// Stands in for `dart`, `flutter` and `git`.
final class FakeTools {
  FakeTools(this.outdated, {this.onGet, this.onTest, this.gitStatus = ''});

  final List<Map<String, Object?>> outdated;

  /// What `pub get` and `pub upgrade` do in the project; returns the exit
  /// code and the output.
  final Future<(int, String)> Function(String root, Cancel? cancel)? onGet;
  final (int, String) Function(String directory)? onTest;
  final String gitStatus;

  /// Every command, such as `dart pub get --no-example`.
  final calls = <String>[];

  Future<ToolResult> run(
    String executable,
    List<String> arguments, {
    required String workingDirectory,
    Map<String, String>? environment,
    void Function(String line)? onLine,
    Cancel? cancel,
  }) async {
    final tool = p.basenameWithoutExtension(executable);
    calls.add([tool, ...arguments].join(' '));
    final (code, output) = switch (arguments) {
      _ when tool == 'git' => (0, gitStatus),
      ['pub', 'outdated', ...] => (0, jsonEncode({'packages': outdated})),
      ['test'] => onTest?.call(workingDirectory) ?? (0, 'All tests passed!'),
      _ when onGet != null => await onGet!(workingDirectory, cancel),
      _ => () {
          File(p.join(workingDirectory, 'pubspec.lock'))
              .writeAsStringSync('# new lock\n');
          return (0, 'Got dependencies!');
        }(),
    };
    final lines = const LineSplitter().convert(output);
    lines.forEach(onLine ?? (_) {});
    return ToolResult(code, output, lines);
  }
}

typedef CliResult = ({int code, String out, String err});

/// Runs the app's command line in this process.
Future<CliResult> runCli(List<String> args, RunTool tools) async {
  final out = CaptureSink();
  final err = CaptureSink();
  final logger = Logger(stdout: out, stderr: err, environment: const {});
  final code = await createRunner(logger: logger, run: tools, isTerminal: false)
      .run(withDefaultCommand(args));
  return (
    code: code ?? 0,
    out: plainScreen(out.text),
    err: plainScreen(err.text)
  );
}
