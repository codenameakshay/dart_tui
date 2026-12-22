import 'dart:io';

import 'package:path/path.dart' as p;

import 'backup.dart';
import 'errors.dart';
import 'plan.dart';
import 'pubspec.dart';
import 'tools.dart';

/// The steps of an upgrade, in order.
enum ApplyStep {
  write('Back up and write pubspec.yaml'),
  get('Get packages'),
  test('Run the tests');

  const ApplyStep(this.label);
  final String label;
}

enum ApplyStatus { success, failed, cancelled }

/// One upgrade of a project: write, `pub get`, tests.
///
/// After [run], the changes are on disk and so is the backup, until [keep] or
/// [rollBack] ends it. A run that stops anywhere in between leaves the backup
/// for the next run to find.
final class Upgrade {
  Upgrade(this.plan, this._run,
      {this.runTests = false, this.onStep, this.onLine});

  final Plan plan;
  final RunTool _run;
  final bool runTests;

  /// Called when a step starts.
  final void Function(ApplyStep step)? onStep;

  /// Called for each line of output.
  final void Function(String line)? onLine;

  late final _cancel = Cancel(
    onStart: (pid) => _backup?.toolStarted(
      pid,
      _arguments.join(' '),
      tool: _toolName,
    ),
  );
  String? _toolName;
  List<String> _arguments = const [];
  ProjectLock? _lock;
  Backup? _backup;
  Future<ApplyStatus>? _running;
  Future<void>? _rollingBack;

  /// The step that is running, or the one that failed.
  ApplyStep step = ApplyStep.write;

  /// What the failed step printed, or the reason it could not run.
  List<String> output = const [];

  /// The exit code for an error that happened before the upgrade could finish.
  int? errorCode;

  /// Whether files may have changed and neither [keep] nor [rollBack] has
  /// ended the upgrade yet.
  bool get isOpen => _backup != null;

  /// Runs every step. Never throws: a failure is [ApplyStatus.failed], with
  /// [step] and [output].
  Future<ApplyStatus> run() => _running ??= _steps();

  /// Stops the running step. [run] then ends with [ApplyStatus.cancelled].
  void cancel() => _cancel.request();

  Future<ApplyStatus> _steps() async {
    try {
      onStep?.call(step);
      _write();
      if (_cancel.requested) return ApplyStatus.cancelled;

      _start(ApplyStep.get);
      final project = plan.project;
      if (!await _tool(
        sdkTool(project.root, flutter: project.usesFlutter),
        plan.pubArguments,
        project.root,
      )) {
        return _stopped;
      }

      if (runTests) {
        _start(ApplyStep.test);
        var ran = false;
        for (final pubspec in project.pubspecs) {
          final directory = pubspec.directory;
          if (!Directory(p.join(directory, 'test')).existsSync()) continue;
          ran = true;
          if (!await _tool(
            sdkTool(project.root, flutter: pubspec.usesFlutter),
            ['test'],
            directory,
          )) {
            return _stopped;
          }
        }
        if (!ran) onLine?.call('No test folder, so no tests to run.');
      }
      return _cancel.requested ? ApplyStatus.cancelled : ApplyStatus.success;
    } on AppError catch (e) {
      errorCode = e.exitCode;
      output = [e.message];
    } on FileSystemException catch (e) {
      errorCode = ExitCode.io;
      output = ['$e'];
    }
    return _stopped;
  }

  ApplyStatus get _stopped =>
      _cancel.requested ? ApplyStatus.cancelled : ApplyStatus.failed;

  void _start(ApplyStep next) {
    step = next;
    onStep?.call(next);
  }

  Future<bool> _tool(String tool, List<String> arguments, String cwd) async {
    _toolName = p.basenameWithoutExtension(tool);
    _arguments = arguments;
    final result = await _run(tool, arguments,
        workingDirectory: cwd, onLine: onLine, cancel: _cancel);
    output = result.lines;
    return result.exitCode == 0 && !_cancel.requested;
  }

  void _write() {
    final project = plan.project;
    _lock = ProjectLock.acquire(project.root);
    try {
      if (Backup.find(project.root) != null) {
        throw AppError(ExitCode.busy, unfinishedMessage);
      }
      for (final pubspec in project.pubspecs) {
        final PubspecFile now;
        try {
          now = PubspecFile.read(pubspec.path);
        } on AppError catch (e) {
          if (e.exitCode == ExitCode.io) rethrow;
          throw _changedOnDisk(pubspec);
        }
        if (now.text != pubspec.text ||
            now.bytes.length != pubspec.bytes.length) {
          throw _changedOnDisk(pubspec);
        }
      }
      _backup = Backup.create(project.root, filesToBackUp(project));
    } catch (_) {
      if (_backup == null) _close();
      rethrow;
    }
    try {
      for (final MapEntry(key: pubspec, value: text) in plan.newTexts.entries) {
        File(pubspec.path).writeAsBytesSync(pubspec.encode(text), flush: true);
      }
    } on FileSystemException {
      // A read-only or locked pubspec: nothing changed, so there is nothing to
      // roll back.
      try {
        if (_backup!.changed().isEmpty) {
          _backup!.discard();
          _close();
        }
      } on FileSystemException {
        // Could not check or remove the backup; leave it open for rollBack.
      }
      rethrow;
    }
  }

  AppError _changedOnDisk(PubspecFile pubspec) => AppError(
      ExitCode.busy,
      '${plan.project.shown(pubspec.path)} changed on disk while you were '
      'choosing. Nothing was written. Run $appName again.');

  /// Ends the upgrade and keeps the changes.
  void keep() {
    try {
      _backup?.discard();
    } finally {
      _close();
    }
  }

  /// Stops whatever still runs, then puts every file back as it was. Throws
  /// when that fails; the backup then stays.
  Future<void> rollBack() => _rollingBack ??= _doRollBack();

  Future<void> _doRollBack() async {
    _cancel.request();
    await _running;
    try {
      _backup?.restore();
      _backup = null;
    } finally {
      _lock?.release();
      _lock = null;
      _rollingBack = null;
    }
  }

  void _close() {
    _backup = null;
    _lock?.release();
    _lock = null;
  }
}

const unfinishedMessage = 'An earlier upgrade did not finish. '
    'Run "$appName restore" to put the files back, or '
    '"$appName restore --discard" to keep them as they are now.';

/// The pubspecs of [project] with uncommitted changes, relative to its root.
/// Empty outside a git repository. Only reads: `--no-optional-locks` keeps
/// git from refreshing its index.
Future<List<String>> uncommittedPubspecs(
  Project project,
  RunTool run, {
  Cancel? cancel,
}) async {
  try {
    final result = await run(
      'git',
      [
        '--no-optional-locks',
        'status',
        '--porcelain',
        '--',
        for (final pubspec in project.pubspecs) project.shown(pubspec.path),
      ],
      workingDirectory: project.root,
      cancel: cancel,
    );
    if (result.exitCode != 0) return const [];
    return [
      for (final line in result.stdout.split('\n'))
        if (line.length > 3) line.substring(3).trim(),
    ];
  } on AppError {
    return const []; // No git.
  }
}
