import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;

import 'package:dart_tui/cli.dart';
import 'package:dart_tui/dart_tui.dart'
    show
        ColorProfile,
        Program,
        Style,
        detectColorProfile,
        getWidth,
        renderMarkdown;
import 'package:path/path.dart' as p;

import 'apply.dart';
import 'backup.dart';
import 'changelog.dart';
import 'errors.dart';
import 'outdated.dart';
import 'plan.dart';
import 'pubspec.dart';
import 'tools.dart';
import 'tui.dart';

const _version = '0.1.0';

/// Runs the app with [args] and exits the process.
Future<Never> runApp(List<String> args) {
  // When the reader of a pipe goes away (`pubgrade | head`), the output is lost
  // but the work goes on: an upgrade must never stop halfway.
  io.stdout.done.ignore();
  io.stderr.done.ignore();
  return createRunner().runAndExit(withDefaultCommand(args));
}

/// The runner's flags that can stand before the command.
const _globalFlags = {
  '-v',
  '--verbose',
  '-q',
  '--quiet',
  '--color',
  '--no-color',
  '--plain',
};

/// [args] with `upgrade` in front, unless they name a command or ask for help
/// or the version: `pubgrade --all` means `pubgrade upgrade --all`.
List<String> withDefaultCommand(List<String> args) {
  const own = {
    'upgrade',
    'restore',
    'changelog',
    'help',
    'completion',
    '__complete',
    '-h',
    '--help',
    '--version',
  };
  var i = 0;
  while (i < args.length && _globalFlags.contains(args[i])) {
    i++;
  }
  if (i < args.length && own.contains(args[i])) return args;
  return [...args.take(i), 'upgrade', ...args.skip(i)];
}

/// The command runner. Tests pass their own [logger] and [run], and
/// [isTerminal] instead of looking at stdin and stdout.
CliRunner<int> createRunner({
  Logger? logger,
  RunTool run = runTool,
  bool? isTerminal,
}) =>
    _Runner(
      logger: logger,
      run: run,
      isTerminal: isTerminal,
    );

bool _wantsJson(List<String> args) {
  final beforeSep = args.takeWhile((arg) => arg != '--').toList();
  if (!beforeSep.contains('--json')) return false;
  if (beforeSep.any(const {'-h', '--help', '--version'}.contains)) {
    return false;
  }
  final first = beforeSep.where((a) => !_globalFlags.contains(a)).firstOrNull;
  return first == 'upgrade' || first == 'changelog';
}

void _writeJson(Logger logger, String status, Map<String, Object?> data) =>
    logger.write('${const JsonEncoder.withIndent('  ').convert({
          'version': 1,
          'status': status,
          ...data
        })}\n');

final class _Runner extends CliRunner<int> {
  _Runner({
    super.logger,
    required RunTool run,
    bool? isTerminal,
  }) : super(
          appName,
          'Upgrade the dependencies of a Dart or Flutter project: pick packages, '
          'preview the pubspec diff, apply, test, and roll back when something '
          'breaks.\n\n'
          'Without a command it runs "upgrade".',
          version: _version,
        ) {
    addCommand(_UpgradeCommand(run, isTerminal));
    addCommand(_RestoreCommand());
    addCommand(_ChangelogCommand(run));
  }

  @override
  Future<int?> run(Iterable<String> args) async {
    final list = args.toList();
    if (!_wantsJson(list)) return super.run(list);
    try {
      return await super.run(list);
    } on UsageException catch (e) {
      _writeJson(logger, 'error', {
        'error': {'code': ExitCode.usage, 'message': e.message},
      });
      return ExitCode.usage;
    } on Object catch (e) {
      _writeJson(logger, 'error', {
        'error': {'code': 70, 'message': '$e'},
      });
      return 70;
    }
  }

  @override
  Future<Never> runAndExit(Iterable<String> args) async {
    final list = args.toList();
    if (!_wantsJson(list)) return super.runAndExit(list);
    final code = await run(list) ?? ExitCode.success;
    io.exitCode = code;
    logger.flush();
    for (final sink in [io.stdout, io.stderr]) {
      try {
        await sink.flush();
      } catch (_) {}
    }
    io.exit(code);
  }
}

abstract class _Command extends CliCommand<int> {
  _Command() {
    argParser.addOption('directory',
        abbr: 'C',
        defaultsTo: '.',
        valueHelp: 'dir',
        help: 'The folder with the pubspec.yaml.');
  }

  String get directory => argResults!.option('directory')!;

  /// Runs [body]; an [AppError] becomes its message and exit code.
  Future<int> guarded(Future<int> Function() body,
      {void Function(AppError error)? onError}) async {
    try {
      return await body();
    } on AppError catch (e) {
      onError == null ? logger.err(e.message) : onError(e);
      return e.exitCode;
    } on io.FileSystemException catch (e) {
      final error = AppError(ExitCode.io, '$e');
      onError == null ? logger.err(error.message) : onError(error);
      return error.exitCode;
    }
  }
}

final class _RestoreCommand extends _Command {
  _RestoreCommand() {
    argParser.addFlag('discard',
        negatable: false,
        help: 'Keep the files as they are now and forget the backup.');
  }

  @override
  String get name => 'restore';
  @override
  String get description =>
      'Put the files back after an upgrade that did not finish.';

  @override
  Future<int> run() {
    if (argResults!.rest.isNotEmpty) {
      usageException('Unknown argument "${argResults!.rest.first}".');
    }
    return guarded(() async {
      final backup = Backup.findFor(directory);
      if (backup == null) {
        logger.info('There is nothing to restore.');
      } else {
        await _finish(logger, backup, discard: argResults!.flag('discard'));
      }
      return ExitCode.success;
    });
  }
}

/// Restores [backup], or with [discard] only forgets it.
Future<void> _finish(Logger logger, Backup backup,
    {required bool discard}) async {
  // Another run may still be using it.
  final lock = ProjectLock.acquire(backup.root);
  try {
    await backup.stopLeftoverTool();
    final changed = backup.changed();
    if (discard) {
      backup.discard();
      logger.info('Kept the files as they are, and removed the backup.');
    } else {
      backup.restore();
      logger.success(changed.isEmpty
          ? 'The files were already as they were before the upgrade.'
          : 'Restored ${changed.join(', ')}.');
    }
  } finally {
    lock.release();
  }
}

final class _ChangelogCommand extends _Command {
  _ChangelogCommand(this._run) {
    argParser.addFlag('json',
        negatable: false, help: 'Print one JSON object on stdout.');
  }

  final RunTool _run;

  @override
  String get name => 'changelog';
  @override
  String get description =>
      'Print what changed in a package since the version you use.';
  @override
  String get invocation => '$appName changelog <package>[@target]';

  @override
  Future<int> run() async {
    final json = argResults!.flag('json');
    final rest = argResults!.rest;
    if (rest.length != 1) usageException('Name one package.');
    final cancel = Cancel();
    int? signal;
    void stop(int s) {
      signal ??= 128 + s;
      cancel.request();
    }

    final signals = [
      io.ProcessSignal.sigint.watch().listen((_) => stop(2)),
      if (!io.Platform.isWindows) ...[
        io.ProcessSignal.sigterm.watch().listen((_) => stop(15)),
        io.ProcessSignal.sighup.watch().listen((_) => stop(1)),
      ],
    ];
    try {
      final code = await guarded(() async {
        final project = Project.load(directory);
        if (fvmNotice(project) case final notice? when !json) {
          logger.warn(notice);
        }
        final report = await readReport(project, _run, cancel: cancel);
        final Map<Candidate, Target> picked;
        try {
          picked = pickByName(report, rest);
        } on FormatException catch (e) {
          throw AppError(ExitCode.usage, e.message);
        }
        final candidate = picked.keys.single;
        final target = candidate.versionFor(picked.values.single)!;
        final changelog = await readChangelog(project, candidate, target, _run,
            cancel: cancel);
        final link = packageLink(project, candidate.name, target);
        if (json) {
          _writeJson(logger, 'changelog', {
            'name': candidate.name,
            'from': '${candidate.current}',
            'to': '$target',
            'notice': changelog.notice,
            'notices': [
              if (fvmNotice(project) case final notice?) notice,
            ],
            'link': link,
            'sections': [
              for (final section in changelog.sections)
                {
                  'version': section.version?.toString(),
                  'breakingVersion': section.isBreakingStep,
                  'mentionsBreaking': section.saysBreaking,
                  'text': section.text,
                },
            ],
          });
          return ExitCode.success;
        }
        if (changelog.notice case final notice?) logger.warn(notice);
        if (changelog.sections.isEmpty && link.isNotEmpty) logger.info(link);
        for (final section in changelog.sections) {
          logger.info(
              '${renderMarkdown(withoutNoisyLinks(section.text), plain: true)}\n');
        }
        return ExitCode.success;
      },
          onError: json
              ? (error) {
                  final cancelled = error.exitCode == ExitCode.cancelled;
                  _writeJson(logger, cancelled ? 'cancelled' : 'error', {
                    'error': {
                      'code':
                          cancelled ? signal ?? error.exitCode : error.exitCode,
                      'message': error.message,
                    },
                  });
                }
              : null);
      return code == ExitCode.cancelled ? signal ?? code : code;
    } finally {
      for (final sub in signals) {
        await sub.cancel();
      }
    }
  }
}

final class _UpgradeCommand extends _Command {
  _UpgradeCommand(this._run, this._isTerminal) {
    argParser
      ..addFlag('all',
          abbr: 'a',
          negatable: false,
          help: 'Upgrade every package that can be, except pinned ones.')
      ..addFlag('safe',
          abbr: 's',
          negatable: false,
          help:
              'Upgrade within the constraints of today, and leave out breaking '
              'versions. This always resolves.')
      ..addMultiOption('package',
          abbr: 'p',
          valueHelp: 'name[@target]',
          help: 'Upgrade only this package. Can be repeated. The target is '
              'compatible (within the constraint), resolvable (the newest '
              'that works, and the default) or latest.')
      ..addMultiOption('exclude',
          abbr: 'x', valueHelp: 'name', help: 'Leave this package out.')
      ..addFlag('latest',
          negatable: false,
          help: 'Go to the latest versions, even when pub says they do not '
              'work together.')
      ..addFlag('test',
          abbr: 't', negatable: false, help: 'Run the tests after pub get.')
      ..addFlag('dry-run',
          abbr: 'n',
          negatable: false,
          help: 'Show the pubspec diff and change nothing.')
      ..addFlag('rollback',
          defaultsTo: true,
          help: 'Restore the files when pub get or the tests fail.')
      ..addFlag('json',
          negatable: false,
          help: 'Print one JSON object on stdout, and never ask anything.');
  }

  final RunTool _run;
  final bool? _isTerminal;

  @override
  String get name => 'upgrade';
  @override
  String get description => 'Choose and apply dependency upgrades.\n\n'
      'On a terminal, and without --all, --safe, --package, --dry-run or '
      '--json, it opens the full-screen picker. Otherwise it asks nothing: '
      'without --all, --safe or --package it only prints what can be upgraded.';
  @override
  String get summary => 'Choose and apply dependency upgrades (the default).';
  @override
  List<String> get examples => const [
        appName,
        '$appName --safe --test',
        '$appName -p http -p lints@latest',
        '$appName --all --dry-run --json',
      ];

  @override
  FutureOr<Iterable<String>> completeValue(String option, String partial) {
    if (option != 'package' && option != 'exclude') return const [];
    // Runs on every Tab, so only the pubspecs are read.
    return {
      for (final pubspec in Project.load('.').pubspecs)
        for (final declaration in pubspec.declarations)
          if (declaration.source == Source.hosted) declaration.package,
    };
  }

  bool get _json => argResults!.flag('json');

  /// 128 + the signal that asked the app to stop.
  int? _signal;
  _PromptMode _promptMode = _PromptMode.none;

  @override
  Future<int> run() async {
    final args = argResults!;
    if (args.rest.isNotEmpty) {
      usageException('Unknown argument "${args.rest.first}". '
          'Use --package ${args.rest.first} to upgrade one package.');
    }
    final all = args.flag('all');
    final safe = args.flag('safe');
    final hasPackages = args.multiOption('package').isNotEmpty;
    final selects = all || safe || hasPackages;
    if ([all, safe, hasPackages].where((on) => on).length > 1) {
      usageException('Use --package, --all or --safe, not two of them.');
    }
    if (safe && args.flag('latest')) {
      usageException('Use --safe or --latest, not both.');
    }
    final terminal =
        _isTerminal ?? io.stdin.hasTerminal && io.stdout.hasTerminal;
    final interactive = terminal && !selects && !_json && !args.flag('dry-run');

    // Never die in the middle of an upgrade: every signal ends in a rollback.
    Program? program;
    final cancel = Cancel();
    void stop(int signal) {
      _signal ??= 128 + signal;
      cancel.request();
      program?.quit();
      // Plain prompts block on stdin and do not watch signals; SIGHUP is also
      // not watched by dart_tui's interactive prompt Program. No files have
      // been changed while waiting at a prompt.
      if (_promptMode == _PromptMode.plain ||
          (_promptMode == _PromptMode.tui && signal == 1)) {
        try {
          if (signal == 2) io.stderr.writeln();
        } catch (_) {}
        io.exit(128 + signal);
      }
    }

    final signals = [
      io.ProcessSignal.sigint.watch().listen((_) => stop(2)),
      if (!io.Platform.isWindows) ...[
        io.ProcessSignal.sigterm.watch().listen((_) => stop(15)),
        io.ProcessSignal.sighup.watch().listen((_) => stop(1)),
      ],
    ];
    try {
      final code = await guarded(
        () async {
          if (Backup.findFor(directory) case final backup?) {
            // If another pubgrade holds the lock, it is still running — not
            // an unfinished crash to recover from.
            ProjectLock.acquire(backup.root).release();
            if (!interactive) {
              throw AppError(ExitCode.busy, unfinishedMessage);
            }
            if (!await _recover(backup)) return ExitCode.busy;
          }
          final project = Project.load(directory);
          if (interactive && !logger.isPlain) {
            return _fullScreen(project, cancel, (p) => program = p);
          }
          return _lineByLine(project, cancel,
              selects: selects, asks: interactive);
        },
        onError: _json
            ? (error) {
                final cancelled = error.exitCode == ExitCode.cancelled;
                final code =
                    cancelled ? (_signal ?? error.exitCode) : error.exitCode;
                _printJson(cancelled ? 'cancelled' : 'error', {
                  'error': {
                    'code': code,
                    'message': error.message,
                  },
                });
              }
            : null,
      );
      return code == ExitCode.cancelled ? _signal ?? code : code;
    } finally {
      for (final signal in signals) {
        await signal.cancel();
      }
    }
  }

  Future<T> _prompt<T>(Future<T> Function() ask, {required bool plain}) async {
    if (_signal != null) {
      throw AppError(ExitCode.cancelled, 'Cancelled. Nothing was changed.');
    }
    _promptMode = plain ? _PromptMode.plain : _PromptMode.tui;
    try {
      return await ask();
    } finally {
      _promptMode = _PromptMode.none;
    }
  }

  /// Offers to put back the files of an upgrade that did not finish. Returns
  /// false when the user wants to decide later.
  Future<bool> _recover(Backup backup) async {
    final changed = backup.changed();
    final question = 'An upgrade that started ${_ago(backup.createdAt)} did '
        'not finish. ${changed.isEmpty ? 'It changed no files.' : 'It changed ${changed.join(', ')}.'}';
    const restore = 'Restore the files';
    const keep = 'Keep the files as they are now';
    const later = 'Decide later';
    final answer = await _prompt(
      () => logger.chooseOne(question,
          choices: const [restore, keep, later], defaultValue: restore),
      plain: logger.isPlain,
    );
    if (answer == later) return false;
    await _finish(logger, backup, discard: answer == keep);
    return true;
  }

  Future<int> _fullScreen(
    Project project,
    Cancel cancel,
    void Function(Program) onProgram,
  ) async {
    final ending = await runUpgrader(
      project,
      _run,
      runTests: argResults!.flag('test'),
      colorProfile:
          globalResults!.wasParsed('color') ? Style.defaultProfile : null,
      cancel: cancel,
      onProgram: onProgram,
    );
    if (ending.upgrade case final upgrade?) {
      _printSuccess(upgrade.plan, tested: upgrade.runTests);
    } else if (ending.exitCode == ExitCode.success) {
      if (fvmNotice(project) case final notice?) logger.warn(notice);
      logger.info(ending.message);
    } else {
      logger.err(ending.message);
    }
    return ending.exitCode;
  }

  Future<int> _lineByLine(
    Project project,
    Cancel cancel, {
    required bool selects,
    required bool asks,
  }) async {
    final args = argResults!;
    if (fvmNotice(project) case final notice? when !_json) {
      logger.warn(notice);
    }
    final report = await _working('Looking for newer versions',
        () => readReport(project, _run, cancel: cancel));
    if (!selects && !asks) {
      _json
          ? _printJson('report', _reportJson(project, report))
          : _printReport(report, hint: true);
      return ExitCode.success;
    }

    final latest = args.flag('latest');
    final Map<Candidate, Target> targets;
    if (asks) {
      if (report.candidates.isEmpty) {
        logger.info(nothingToUpgrade(report));
        return ExitCode.success;
      }
      targets = await _ask(report, latest: latest);
    } else {
      final exclude = args.multiOption('exclude').toSet();
      try {
        final names = args.multiOption('package');
        targets = names.isEmpty
            ? pickAll(report, latest: latest, safe: args.flag('safe'))
            : pickByName(report, names, latest: latest);
      } on FormatException catch (e) {
        throw AppError(ExitCode.usage, e.message);
      }
      targets.removeWhere((candidate, _) => exclude.contains(candidate.name));
    }

    final plan = Plan(project, targets);
    final json = {
      ..._reportJson(project, report),
      'changes': [
        for (final MapEntry(key: candidate, value: version)
            in plan.targets.entries)
          {
            'name': candidate.name,
            'from': '${candidate.current}',
            'to': '$version',
            'breaking': candidate.isBreaking(version),
          },
      ],
      'diff': plan.diff,
    };
    if (targets.isEmpty) {
      _json
          ? _printJson('nothing', json)
          : logger.info(report.candidates.isEmpty
              ? nothingToUpgrade(report)
              : args.flag('safe')
                  ? 'Every newer version is breaking, pinned or held back. '
                      'Nothing was changed.'
                  : 'Nothing was selected, so nothing was changed.');
      return ExitCode.success;
    }

    final uncommitted =
        await uncommittedPubspecs(project, _run, cancel: cancel);
    json['uncommitted'] = uncommitted;
    if (!_json) {
      if (uncommitted.isNotEmpty) {
        logger.warn('${uncommitted.join(', ')} has uncommitted changes.');
      }
      if (plan.diff.isNotEmpty) {
        logger.info(plan.diff,
            style: (diff) => _usesColor
                ? diff!
                    .split('\n')
                    .map((line) => diffStyle(line).render(line))
                    .join('\n')
                : diff);
      }
      if (plan.lockOnly.isNotEmpty) {
        logger
            .info('Only the lockfile changes for ${plan.lockOnly.join(', ')}.');
      }
    }
    if (args.flag('dry-run')) {
      _json
          ? _printJson('dry-run', json)
          : logger.info('Dry run: nothing was changed.');
      return ExitCode.success;
    }
    if (asks &&
        !await _prompt(() => logger.confirm('Apply these changes?'),
            plain: true)) {
      logger.info('Nothing was changed.');
      return ExitCode.success;
    }
    return _apply(plan, cancel, json);
  }

  Future<Map<Candidate, Target>> _ask(Report report,
      {required bool latest}) async {
    Target targetOf(Candidate candidate) =>
        latest && candidate.versionFor(Target.latest) != null
            ? Target.latest
            : candidate.bestTarget;
    final chosen = await _prompt(
      () => logger.chooseAny<Candidate>(
        'Which packages do you want to upgrade?',
        choices: report.candidates,
        display: (candidate) {
          final version = candidate.versionFor(targetOf(candidate))!;
          return '${candidate.name} ${candidate.current} to $version '
              '(${candidate.change(version)}'
              '${candidate.isPinned ? ', pinned' : ''}'
              '${candidate.isHeldBack ? ', held back' : ''})';
        },
      ),
      plain: true,
    );
    return {for (final candidate in chosen) candidate: targetOf(candidate)};
  }

  Future<int> _apply(
      Plan plan, Cancel cancel, Map<String, Object?> json) async {
    Progress? progress;
    final upgrade = Upgrade(
      plan,
      _run,
      runTests: argResults!.flag('test'),
      onStep: (step) {
        progress?.complete();
        progress = _json ? null : logger.progress(step.label);
      },
    );
    unawaited(cancel.future.then((_) => upgrade.cancel()));
    if (cancel.requested) upgrade.cancel();
    final status = await upgrade.run();
    status == ApplyStatus.success ? progress?.complete() : progress?.fail();

    if (status == ApplyStatus.success) {
      upgrade.keep();
      if (_json) {
        _printJson('upgraded', {
          ...json,
          'installed': {
            for (final MapEntry(:key, :value) in plan.installed().entries)
              key.name: '$value',
          },
        });
      } else {
        _printSuccess(plan, tested: upgrade.runTests);
      }
      return ExitCode.success;
    }

    final changed = upgrade.isOpen;
    final cancelled = status == ApplyStatus.cancelled;
    final keeps = !cancelled && !argResults!.flag('rollback');
    if (!_json && !cancelled) logger.err(upgrade.output.join('\n'));
    if (keeps) {
      upgrade.keep();
    } else {
      await upgrade.rollBack();
    }
    final (exitCode, name, message) = switch (status) {
      _ when cancelled => (
          _signal ?? ExitCode.cancelled,
          'cancelled',
          'Stopped. Your files are as they were.'
        ),
      _ when !changed => (
          upgrade.errorCode ?? ExitCode.busy,
          'error',
          'Nothing was changed.'
        ),
      _ when keeps => (
          ExitCode.failedKept,
          'failed',
          'Kept the changes, although "${upgrade.step.label}" failed.'
        ),
      _ => (
          ExitCode.rolledBack,
          'rolled-back',
          'Rolled back. Your files are as they were.'
        ),
    };
    if (_json) {
      _printJson(name, {
        ...json,
        'error': {
          'code': exitCode,
          'step': upgrade.step.name,
          'message': message,
          'output': upgrade.output.join('\n'),
        },
      });
    } else {
      logger.err(message);
    }
    return exitCode;
  }

  Future<T> _working<T>(String message, Future<T> Function() body) async {
    if (_json) return body();
    final progress = logger.progress(message);
    try {
      final result = await body();
      progress.complete();
      return result;
    } catch (_) {
      progress.fail();
      rethrow;
    }
  }

  // ── Output ────────────────────────────────────────────────────────────────

  bool get _usesColor => globalResults!.wasParsed('color')
      ? globalResults!.flag('color')
      : !logger.isPlain && detectColorProfile() != ColorProfile.noColor;

  void _printSuccess(Plan plan, {required bool tested}) {
    final installed = plan.installed();
    final moved = {
      for (final MapEntry(:key, :value) in installed.entries)
        if (value != key.current) key: value,
    };
    logger.success('Upgraded ${count(moved.length, 'package')}.');
    for (final MapEntry(key: candidate, value: version) in moved.entries) {
      logger.info('  ${candidate.name} ${candidate.current} → $version');
    }
    for (final MapEntry(key: candidate, value: target)
        in plan.targets.entries) {
      if (installed[candidate]! < target) {
        logger.warn('${candidate.name} is at ${installed[candidate]}, not '
            '$target: another package or the SDK holds it back.');
      }
    }
    if (tested || moved.isEmpty) return;
    final withTests = [
      for (final pubspec in plan.project.pubspecs)
        if (io.Directory(p.join(pubspec.directory, 'test')).existsSync())
          pubspec,
    ];
    if (withTests.isEmpty) return;
    String command(String tool, List<PubspecFile> pubspecs) {
      final places = [
        for (final pubspec in pubspecs) plan.project.shown(pubspec.directory),
      ];
      final onlyRoot = withTests.length == 1 && places.first == '.';
      return '$tool test${onlyRoot ? '' : ' in ${places.join(', ')}'}';
    }

    final dart = [
      for (final pubspec in withTests)
        if (!pubspec.usesFlutter) pubspec,
    ];
    final flutter = [
      for (final pubspec in withTests)
        if (pubspec.usesFlutter) pubspec,
    ];
    final next = [
      if (dart.isNotEmpty) command('dart', dart),
      if (flutter.isNotEmpty)
        command(typedTool(plan.project.root, flutter: true), flutter),
    ];
    logger.info('Tests were not run. Next: ${next.join('; ')}');
  }

  void _printReport(Report report, {required bool hint}) {
    if (report.candidates.isEmpty) {
      logger.info(nothingToUpgrade(report));
      return;
    }
    final rows = [
      ['package', 'current', 'resolvable', 'latest', 'change'],
      for (final candidate in report.candidates)
        [
          candidate.name,
          '${candidate.current}',
          '${candidate.resolvable ?? '-'}',
          '${candidate.latest ?? '-'}',
          [
            if (candidate.isHeldBack)
              'held back'
            else
              candidate.change(candidate.versionFor(candidate.bestTarget)!),
            if (candidate.isDev) 'dev',
            if (candidate.isPinned) 'pinned',
            if (candidate.hasAdvisory) 'security advisory',
            if (candidate.isRetracted) 'retracted',
            if (candidate.isDiscontinued)
              'discontinued${candidate.replacedBy == null ? '' : ', use ${candidate.replacedBy}'}',
          ].join(', '),
        ],
    ];
    final widths = [
      for (var column = 0; column < rows.first.length; column++)
        rows.fold(0, (w, row) {
          final cell = getWidth(row[column]);
          return cell > w ? cell : w;
        }),
    ];
    for (final row in rows) {
      logger.info([
        for (final (column, cell) in row.indexed) cell.padRight(widths[column]),
      ].join('  ').trimRight());
    }
    for (final skipped in report.skipped) {
      logger.info('${skipped.name} ${skipped.reason}.');
    }
    if (hint) {
      logger.info('\nNothing was changed. Upgrade with --safe, --all or '
          '--package <name>. Add --dry-run to see the diff first.');
    }
  }

  Map<String, Object?> _reportJson(Project project, Report report) => {
        'project': project.name,
        'flutter': project.usesFlutter,
        'notices': [
          if (fvmNotice(project) case final notice?) notice,
        ],
        'pubspecs': [
          for (final pubspec in project.pubspecs) project.shown(pubspec.path),
        ],
        'packages': [
          for (final candidate in report.candidates)
            {
              'name': candidate.name,
              'kind': candidate.isDev ? 'dev' : 'direct',
              'current': '${candidate.current}',
              'compatible': candidate.compatible?.toString(),
              'resolvable': candidate.resolvable?.toString(),
              'latest': candidate.latest?.toString(),
              'change': candidate.isHeldBack
                  ? 'held-back'
                  : candidate
                      .change(candidate.versionFor(candidate.bestTarget)!),
              'breaking': candidate
                  .isBreaking(candidate.versionFor(candidate.bestTarget)!),
              'pinned': candidate.isPinned,
              'discontinued': candidate.isDiscontinued,
              'replacedBy': candidate.replacedBy,
              'retracted': candidate.isRetracted,
              'advisory': candidate.hasAdvisory,
              'constraints': [
                for (final declaration in candidate.declarations)
                  {
                    'file': project.shown(declaration.file.path),
                    'constraint': declaration.constraint,
                  },
              ],
            },
        ],
        'skipped': [
          for (final skipped in report.skipped)
            {'name': skipped.name, 'reason': skipped.reason},
        ],
      };

  void _printJson(String status, Map<String, Object?> data) =>
      _writeJson(logger, status, data);
}

enum _PromptMode { none, plain, tui }

String _ago(DateTime time) {
  final age = DateTime.now().difference(time);
  return switch (age) {
    _ when age.inMinutes < 1 => 'less than a minute ago',
    _ when age.inHours < 1 => '${count(age.inMinutes, 'minute')} ago',
    _ when age.inDays < 1 => '${count(age.inHours, 'hour')} ago',
    _ => '${count(age.inDays, 'day')} ago',
  };
}
