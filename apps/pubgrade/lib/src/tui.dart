import 'dart:async';
import 'dart:math' as math;

import 'package:dart_tui/dart_tui.dart';
import 'package:pub_semver/pub_semver.dart' show Version;

import 'apply.dart';
import 'changelog.dart';
import 'errors.dart';
import 'outdated.dart';
import 'plan.dart';
import 'pubspec.dart';
import 'tools.dart';

// The terminal's own 16 colours, so it fits light and dark themes. Every
// colour also has a word or a mark next to it, for NO_COLOR.
const _title = Style(foreground256: 5, isBold: true);
const _accent = Style(foreground256: 6, isBold: true);
const _bold = Style(isBold: true);

/// Bright black, the 16-colour grey, is too dark to read in many themes.
/// These are 8:1 on black and 6:1 on white.
const _dim = Style(
  adaptiveForeground: AdaptiveColor(
    light: RgbColor(95, 95, 95),
    dark: RgbColor(160, 160, 160),
  ),
);
const _good = Style(foreground256: 2);
const _warn = Style(foreground256: 3);
const _bad = Style(foreground256: 1);

/// How an interactive run ended.
typedef Ending = ({int exitCode, String message, Upgrade? upgrade});

/// Runs the full-screen upgrader for [project] and returns how it ended.
///
/// Whatever ends the program (a key, a signal, an exception), no half-done
/// upgrade is left behind: an open one is rolled back first.
///
/// [onProgram] gets the running program, so a signal handler can stop it.
Future<Ending> runUpgrader(
  Project project,
  RunTool run, {
  bool runTests = false,
  ColorProfile? colorProfile,
  Cancel? cancel,
  void Function(Program program)? onProgram,
}) async {
  if (cancel?.requested ?? false) {
    return (
      exitCode: ExitCode.cancelled,
      message: 'Cancelled. Nothing was changed.',
      upgrade: null,
    );
  }
  final program = Program(options: [
    withAltScreen(),
    if (colorProfile != null) withColorProfile(colorProfile),
    if (cancel != null) withContext(() => cancel.future),
  ]);
  onProgram?.call(program);
  final model = UpgraderModel(
    project,
    run,
    send: program.send,
    runTests: runTests,
  );
  try {
    await program.run(model);
  } finally {
    await model.close();
  }
  return model.ending;
}

/// Dialogs in the colours of the app, which fit light and dark themes.
const _modalStyles = ModalStyles(
  box: Style(
    border: Border.rounded,
    padding: EdgeInsets.symmetric(horizontal: 1),
  ),
  backdrop: Style(isDim: true),
);
const _dialogStyles = DialogStyles(
  title: _title,
  focusedButton: Style(isBold: true, isReverse: true),
);

enum _Stage {
  loading,
  loadFailed,
  pick,
  review,
  changelog,
  apply,
  failed,
  rollingBack
}

/// An answer for the changelog screen; [cancel] tells which question it is to.
final class _ChangelogRead extends Msg {
  _ChangelogRead(this.cancel, this.result, this.error,
      {this.downloaded = false});
  final Cancel cancel;
  final Changelog? result;
  final AppError? error;
  final bool downloaded;
}

final class _Loaded extends Msg {
  _Loaded(this.report, this.uncommitted);
  final Report report;
  final List<String> uncommitted;
}

final class _LoadFailed extends Msg {
  _LoadFailed(this.error);
  final AppError error;
}

final class _Progress extends Msg {}

final class _Applied extends Msg {
  _Applied(this.status);
  final ApplyStatus status;
}

final class _RolledBack extends Msg {
  _RolledBack(this.error);
  final Object? error;
}

/// A line of the list: a heading, a [candidate] or a [skipped] dependency.
final class _Row {
  _Row.heading(this.heading)
      : candidate = null,
        skipped = null;
  _Row.candidate(Candidate this.candidate)
      : heading = null,
        skipped = null;
  _Row.skipped(Skipped this.skipped)
      : heading = null,
        candidate = null;
  final String? heading;
  final Candidate? candidate;
  final Skipped? skipped;
}

/// The whole interactive app: pick, review, apply, and roll back.
final class UpgraderModel extends Model {
  UpgraderModel(
    this.project,
    this._run, {
    required void Function(Msg msg) send,
    this.runTests = false,
  }) : _send = send;

  final Project project;
  final RunTool _run;
  final void Function(Msg msg) _send;

  /// Whether to run the project's tests after `pub get`.
  bool runTests;

  /// The upgrade must outlive the program, which cancels the timers of its
  /// commands when it ends.
  final _outside = Zone.current;

  var _stage = _Stage.loading;
  int _width = 0, _height = 0;
  var _spinner = SpinnerModel(id: 'spinner');
  String _status = '';

  Cancel _loadCancel = Cancel();
  Future<void>? _load;
  final _loadClock = Stopwatch();
  String _lastLine = '';
  AppError? _loadError;

  Report _report = Report([], []);
  List<String> _uncommitted = const [];
  List<_Row> _rows = const [];
  int _cursor = 0;
  final _selected = <Candidate>{};
  final _targets = <Candidate, Target>{};
  var _filter = TextInputModel(
    placeholder: 'type to filter',
    styles: const InputStyles(placeholder: _dim),
  );
  bool _filtering = false;

  String? _fvmNotice;

  Plan? _plan;
  Upgrade? _upgrade;
  ApplyStatus? _result;
  Future<Object?>? _rollback;
  bool _rolledBack = false;
  var _text = ViewportModel(softWrap: false);
  final _log = <String>[];
  var _modal = ModalModel(styles: _modalStyles);

  /// The changelog screen: the packages that tab goes through, the one on
  /// show, and its answer, which is null while it loads.
  List<Candidate> _reading = const [];
  int _readingIndex = 0;
  Changelog? _changelog;
  AppError? _changelogError;
  String _changelogLink = '';
  Cancel? _changelogCancel;
  final _changelogLoads = <Future<void>>{};
  _Stage _changelogFrom = _Stage.pick;
  final _changelogs = <(Candidate, Version), Changelog>{};

  /// Why the last download failed, so the next one does not wait as long.
  bool _serverIsSlow = false;

  /// The rows with a breaking change, and the last one that `n` went to.
  List<int> _breakingRows = const [];
  ({int row, int offset})? _jump;

  /// How the app ended; set before it quits.
  Ending ending = (
    exitCode: ExitCode.cancelled,
    message: 'Cancelled. Nothing was changed.',
    upgrade: null,
  );

  /// Stops running tools and rolls back an upgrade that is still open.
  Future<void> close() async {
    _loadCancel.request();
    _changelogCancel?.request();
    await _load;
    await Future.wait([..._changelogLoads]);
    final upgrade = _upgrade;
    if (upgrade == null) return;
    if (_rollback case final rollback?) {
      final error = await rollback;
      if (error != null) {
        ending = (
          exitCode: ExitCode.io,
          message: 'Rolling back failed. $error',
          upgrade: null,
        );
      } else if (_rolledBack &&
          ending.upgrade == null &&
          ending.exitCode == ExitCode.cancelled) {
        ending = (
          exitCode: ExitCode.cancelled,
          message: 'Stopped. Your files are as they were.',
          upgrade: null,
        );
      }
      return;
    }
    if (_result == null) upgrade.cancel();
    await upgrade.run();
    if (!upgrade.isOpen) return;
    await upgrade.rollBack();
    ending = (
      exitCode: ExitCode.cancelled,
      message: 'Stopped. Your files are as they were.',
      upgrade: null,
    );
  }

  // ── Update ────────────────────────────────────────────────────────────────

  @override
  Cmd? init() {
    return _startLoading();
  }

  Cmd? _startLoading() {
    _loadCancel.request();
    _stage = _Stage.loading;
    _loadCancel = Cancel();
    _loadClock
      ..reset()
      ..start();
    _lastLine = '';
    _fvmNotice = fvmNotice(project);
    _buildRows();
    final cancel = _loadCancel;
    _outside.run(() {
      _load = () async {
        final git = uncommittedPubspecs(project, _run, cancel: cancel);
        try {
          final report = await readReport(project, _run,
              cancel: cancel, onLine: (line) => _lastLine = line);
          final uncommitted = await git;
          if (!cancel.requested) _send(_Loaded(report, uncommitted));
        } on AppError catch (e) {
          final wasCancelled = cancel.requested;
          cancel.request();
          await git;
          if (!wasCancelled) _send(_LoadFailed(e));
        } on Object catch (e) {
          final wasCancelled = cancel.requested;
          cancel.request();
          await git;
          if (!wasCancelled) {
            _send(_LoadFailed(AppError(ExitCode.unavailable, '$e')));
          }
        }
      }();
    });
    return _spinner.tick();
  }

  Cmd _quit(int exitCode, String message, [Upgrade? upgrade]) {
    ending = (exitCode: exitCode, message: message, upgrade: upgrade);
    return () => quit();
  }

  @override
  (Model, Cmd?) update(Msg msg) {
    final isForModal = _modal.captures(msg);
    final (modal, cmd) = _modal.update(msg);
    _modal = modal;
    return (this, isForModal ? cmd : batch([cmd, _update(msg)]));
  }

  Cmd? _update(Msg msg) {
    switch (msg) {
      case WindowSizeMsg():
        _width = msg.width;
        _height = msg.height;
        _resizeText();
      case BackgroundColorMsg()
          when _stage == _Stage.changelog &&
              (_changelog?.sections.isNotEmpty ?? false):
        _layoutChangelog();
      case TickMsg() when _isBusy:
        final (next, cmd) = _spinner.update(msg);
        _spinner = next as SpinnerModel;
        return cmd;
      case _Loaded():
        return _loaded(msg);
      case _LoadFailed():
        _loadError = msg.error;
        _stage = _Stage.loadFailed;
      case _Applied():
        return _applied(msg.status);
      case _ChangelogRead():
        // Not an answer to a package the user has left.
        if (!identical(msg.cancel, _changelogCancel)) return null;
        if (msg.result case final result?) {
          final candidate = _reading[_readingIndex];
          _changelogs[(candidate, _versionOf(candidate))] = result;
          if (msg.downloaded) _serverIsSlow = false;
        } else if (msg.error?.exitCode == ExitCode.unavailable) {
          _serverIsSlow = true;
        }
        _showChangelog(msg.result, msg.error);
      case ModalClosedMsg(id: 'keep', value: true) when _stage == _Stage.failed:
        _upgrade!.keep();
        return _quit(ExitCode.failedKept,
            'Kept the changes, although "${_upgrade!.step.label}" failed.');
      case _RolledBack():
        final cancelled = _result == ApplyStatus.cancelled;
        if (msg.error != null) {
          return _quit(ExitCode.io, 'Rolling back failed. ${msg.error}');
        }
        return _quit(
          cancelled ? ExitCode.cancelled : ExitCode.rolledBack,
          '${cancelled ? 'Stopped' : 'Rolled back'}. Your files are as they were.',
        );
      case PasteMsg() when _filtering:
        return _updateFilter(msg);
      case KeyPressMsg():
        return _key(msg);
    }
    return null;
  }

  bool get _isBusy =>
      _stage == _Stage.loading ||
      _stage == _Stage.apply ||
      _stage == _Stage.rollingBack ||
      _isReading;

  /// Whether a changelog is on its way.
  bool get _isReading =>
      _stage == _Stage.changelog &&
      _changelog == null &&
      _changelogError == null;

  Cmd? _loaded(_Loaded msg) {
    _report = msg.report;
    _uncommitted = msg.uncommitted;
    if (_report.candidates.isEmpty) {
      return _quit(ExitCode.success, nothingToUpgrade(_report));
    }
    _stage = _Stage.pick;
    for (final candidate in _report.candidates) {
      _targets[candidate] = candidate.bestTarget;
    }
    _buildRows();
    _status = _fvmNotice ?? '';
    return null;
  }

  Cmd? _key(KeyPressMsg msg) {
    final key = msg.key;
    if (key == 'ctrl+c') return _interrupt();
    if ((key == '?' || key == 'f1') &&
        !_filtering &&
        (_stage == _Stage.pick || _stage == _Stage.review)) {
      return _open(
        DialogModel<bool>(
          title: 'How $appName works',
          text: _help,
          buttons: const [('Close', true)],
          maxWidth: 66,
          styles: _dialogStyles,
        ),
      );
    }
    switch (_stage) {
      case _Stage.loading:
        if (key == 'q' || key == 'esc') return _interrupt();
      case _Stage.loadFailed:
        if (key == 'r') return _startLoading();
        if (key == 'q' || key == 'esc') {
          return _quit(_loadError!.exitCode, _loadError!.message);
        }
      case _Stage.pick:
        return _filtering ? _updateFilter(msg) : _pickKey(key);
      case _Stage.review:
        switch (key) {
          case 'enter' || 'y':
            return _apply();
          case 't':
            runTests = !runTests;
          case 'c':
            // The breaking ones first: those are the ones to read.
            final targets = _plan!.targets.entries.toList();
            return _openChangelogs([
              for (final breaking in [true, false])
                for (final MapEntry(key: candidate, value: version) in targets)
                  if (candidate.isBreaking(version) == breaking) candidate,
            ], 0);
          case 'esc' || 'backspace':
            _stage = _Stage.pick;
            _text = ViewportModel(softWrap: false);
          case 'q':
            return _interrupt();
          default:
            _scroll(msg);
        }
      case _Stage.changelog:
        return _changelogKey(msg);
      case _Stage.failed:
        switch (key) {
          case 'r' || 'q' || 'esc':
            return _rollBack();
          case 'k':
            // It also means "up" in the list, so ask first.
            return _open(
              DialogModel.confirm(
                '"${_upgrade!.step.label}" failed. The new versions stay in '
                'your files, and the backup is deleted.',
                title: 'Keep the changes?',
                yes: 'Keep',
                no: 'Back',
                styles: _dialogStyles,
              ),
              id: 'keep',
            );
          default:
            _scroll(msg);
        }
      case _Stage.apply || _Stage.rollingBack:
        break;
    }
    return null;
  }

  Cmd? _open(DialogModel<bool> dialog, {String? id}) {
    final (modal, cmd) = _modal.open(dialog, id: id);
    _modal = modal;
    return cmd;
  }

  /// Ctrl+C, or q where nothing is running.
  Cmd? _interrupt() {
    switch (_stage) {
      case _Stage.apply:
        // [_applied] rolls back once everything has stopped.
        _upgrade!.cancel();
        _status = 'Stopping…';
        return null;
      case _Stage.failed:
        return _rollBack();
      case _Stage.rollingBack:
        return null;
      default:
        return _quit(ExitCode.cancelled, 'Cancelled. Nothing was changed.');
    }
  }

  void _pickOnly(Map<Candidate, Target> picked, {bool retarget = false}) {
    for (final row in _rows) {
      if (row.candidate case final candidate?) {
        if (picked[candidate] case final target?) {
          _selected.add(candidate);
          if (retarget) _targets[candidate] = target;
        } else {
          _selected.remove(candidate);
        }
      }
    }
  }

  Cmd? _pickKey(String key) {
    _status = '';
    final candidate = _rows.elementAtOrNull(_cursor)?.candidate;
    final page = math.max(1, _bodyHeight - 1);
    switch (key) {
      case 'up' || 'k':
        _move(-1);
      case 'down' || 'j':
        _move(1);
      case 'pgup' || 'ctrl+b':
        _move(-page);
      case 'pgdown' || 'ctrl+f':
        _move(page);
      case 'home' || 'g':
        _move(-_rows.length);
      case 'end' || 'G':
        _move(_rows.length);
      case 'space' || 'x':
        if (candidate == null) {
          if (_rows.elementAtOrNull(_cursor)?.skipped case final skipped?) {
            _status = '${skipped.name} ${skipped.reason}.';
          }
        } else if (!_selected.remove(candidate)) {
          _selected.add(candidate);
        }
      case 'a':
        final all = _pickable();
        _pickOnly(all.keys.every(_selected.contains) ? const {} : all);
      case 'b':
        final safe = _pickable(safe: true);
        _pickOnly(safe, retarget: true);
        if (safe.isEmpty) {
          _status = 'There is no non-breaking upgrade here.';
        }
      case 't':
        if (candidate == null) break;
        // The next target that means another version.
        final from = _targets[candidate]!.index;
        final next = [
          for (var i = 1; i < Target.values.length; i++)
            Target.values[(from + i) % Target.values.length],
        ].where((target) {
          final version = candidate.versionFor(target);
          return version != null && version != _versionOf(candidate);
        }).firstOrNull;
        if (next == null) {
          _status = 'There is no other version of ${candidate.name} to choose.';
        } else {
          _targets[candidate] = next;
        }
      case 'c':
        if (candidate == null) {
          _status = 'There is no new version here, so no changelog to show.';
          break;
        }
        final shown = _rows.map((row) => row.candidate).nonNulls.toList();
        return _openChangelogs(shown, shown.indexOf(candidate));
      case '/':
        _filtering = true;
      case 'esc':
        if (_filter.value.isEmpty) return _interrupt();
        _setFilter('');
      case 'q':
        return _interrupt();
      case 'enter':
        return _review();
    }
    return null;
  }

  /// What `a` and `b` select: the rows on show, except pinned packages.
  Map<Candidate, Target> _pickable({bool safe = false}) => pickAll(
        Report([
          for (final row in _rows)
            if (row.candidate case final candidate?) candidate,
        ], const []),
        safe: safe,
      );

  Version _versionOf(Candidate candidate) =>
      candidate.versionFor(_targets[candidate]!)!;

  Cmd? _updateFilter(Msg msg) {
    if (msg is KeyPressMsg) {
      switch (msg.key) {
        case 'enter':
          _filtering = false;
          return null;
        case 'esc':
          _filtering = false;
          _setFilter('');
          return null;
        case 'up':
          _move(-1);
          return null;
        case 'down':
          _move(1);
          return null;
      }
    }
    final (next, cmd) = _filter.update(msg);
    _setFilter((next as TextInputModel).value, next);
    return cmd;
  }

  void _setFilter(String value, [TextInputModel? input]) {
    _filter = input ?? _filter.copyWith(value: value, cursorPos: 0);
    _buildRows();
  }

  void _buildRows() {
    final query = _filter.value.trim().toLowerCase();
    bool shows(String name) => name.contains(query);
    final rows = <_Row>[];
    void section(String title, Iterable<_Row> content) {
      if (content.isNotEmpty) {
        rows
          ..add(_Row.heading(title))
          ..addAll(content);
      }
    }

    for (final dev in [false, true]) {
      section(dev ? 'dev_dependencies' : 'dependencies', [
        for (final candidate in _report.candidates)
          if (candidate.isDev == dev && shows(candidate.name))
            _Row.candidate(candidate),
      ]);
    }
    section('not upgraded here', [
      for (final skipped in _report.skipped)
        if (shows(skipped.name)) _Row.skipped(skipped),
    ]);
    _rows = rows;
    _cursor = 0;
    _move(1);
  }

  /// Moves the cursor by [delta] rows, and never onto a heading.
  void _move(int delta) {
    if (_rows.isEmpty) return;
    final step = delta < 0 ? -1 : 1;
    var next = (_cursor + delta).clamp(0, _rows.length - 1);
    while (next > 0 && next < _rows.length && _rows[next].heading != null) {
      next += step;
    }
    // Above the first heading or below the last row: the nearest real row.
    if (_rows[next].heading != null) next = 1;
    _cursor = next;
  }

  Cmd? _review() {
    if (_selected.isEmpty) {
      _status = 'Nothing is selected. Press space to select a package.';
      return null;
    }
    try {
      _plan = Plan(project, {
        for (final candidate in _report.candidates)
          if (_selected.contains(candidate)) candidate: _targets[candidate]!,
      });
    } on AppError catch (e) {
      _status = e.message;
      return null;
    }
    _stage = _Stage.review;
    _showText(_plan!.diff);
    return null;
  }

  Cmd? _apply() {
    _stage = _Stage.apply;
    _status = '';
    _result = null;
    _log.clear();
    final upgrade = _upgrade = Upgrade(
      _plan!,
      _run,
      runTests: runTests,
      onStep: (_) {
        _log.clear();
        _send(_Progress());
      },
      onLine: (line) {
        _log.add(line);
        if (_log.length > 200) _log.removeAt(0);
        _send(_Progress());
      },
    );
    _outside.run(() =>
        unawaited(upgrade.run().then((status) => _send(_Applied(status)))));
    return _spinner.tick();
  }

  Cmd? _applied(ApplyStatus status) {
    _result = status;
    final upgrade = _upgrade!;
    switch (status) {
      case ApplyStatus.success:
        upgrade.keep();
        return _quit(ExitCode.success, '', upgrade);
      case ApplyStatus.cancelled:
        return _rollBack();
      case ApplyStatus.failed:
        if (!upgrade.isOpen) {
          // It failed before it changed anything.
          return _quit(
              upgrade.errorCode ?? ExitCode.busy, upgrade.output.join('\n'));
        }
        _stage = _Stage.failed;
        _showText(upgrade.output.join('\n'),
            wrap: true, atEnd: upgrade.step == ApplyStep.test);
        return null;
    }
  }

  Cmd? _rollBack() {
    final wasBusy = _isBusy;
    _modal = _modal.close();
    _stage = _Stage.rollingBack;
    final upgrade = _upgrade!;
    _outside.run(() {
      _rollback ??= () async {
        try {
          await upgrade.rollBack();
          _rolledBack = true;
          _send(_RolledBack(null));
          return null;
        } on Object catch (e) {
          _send(_RolledBack(e));
          return e;
        }
      }();
    });
    return wasBusy ? null : _spinner.tick();
  }

  // ── The changelog screen ──────────────────────────────────────────────────

  Cmd? _openChangelogs(List<Candidate> candidates, int index) {
    if (_stage != _Stage.changelog) _changelogFrom = _stage;
    _stage = _Stage.changelog;
    _status = '';
    _reading = candidates;
    _readingIndex = index;
    final candidate = candidates[index];
    final target = _versionOf(candidate);
    _changelogCancel?.request();
    final cancel = _changelogCancel = Cancel();
    if (_changelogs[(candidate, target)] case final known?) {
      _showChangelog(known, null);
      return null;
    }
    _changelog = null;
    _changelogError = null;
    _changelogLink = '';
    _breakingRows = const [];
    _jump = null;
    _text = ViewportModel(softWrap: false);
    _outside.run(() {
      final load = () async {
        Changelog? result;
        AppError? error;
        var downloaded = false;
        try {
          result = await readChangelog(
            project,
            candidate,
            target,
            (exe, args,
                {required workingDirectory, environment, onLine, cancel}) {
              downloaded = true;
              return _run(exe, args,
                  workingDirectory: workingDirectory,
                  environment: environment,
                  onLine: onLine,
                  cancel: cancel);
            },
            cancel: cancel,
            limit: _changelogLimit,
          );
        } on AppError catch (e) {
          error = e;
        } on Object catch (e) {
          error = AppError(ExitCode.unavailable, '$e');
        }
        _send(_ChangelogRead(cancel, result, error, downloaded: downloaded));
      }();
      _changelogLoads.add(load);
      unawaited(load.whenComplete(() => _changelogLoads.remove(load)));
    });
    return _spinner.tick();
  }

  Duration get _changelogLimit => Duration(seconds: _serverIsSlow ? 15 : 60);

  Cmd? _changelogKey(KeyPressMsg msg) {
    final count = _reading.length;
    switch (msg.key) {
      case 'esc' || 'q' || 'c' || 'backspace':
        _changelogCancel?.request();
        _changelogCancel = null;
        _breakingRows = const [];
        _jump = null;
        _stage = _changelogFrom;
        if (_stage == _Stage.review) {
          _showText(_plan!.diff);
        } else {
          _text = ViewportModel(softWrap: false);
        }
      case 'tab' when count > 1:
        return _openChangelogs(_reading, (_readingIndex + 1) % count);
      case 'shift+tab' when count > 1:
        return _openChangelogs(_reading, (_readingIndex - 1) % count);
      case 'r' when _changelogError != null:
        return _openChangelogs(_reading, _readingIndex);
      case 'n' when _changelog != null && _changelog!.sections.isNotEmpty:
        if (_breakingRows.isEmpty) {
          _status = 'No breaking change is marked here. That is no proof.';
          break;
        }
        // The last rows cannot scroll to the top, so remember the jump.
        final jump = _jump;
        final from = jump != null && jump.offset == _text.yOffset
            ? jump.row
            : _text.yOffset;
        final row = _breakingRows.firstWhere((row) => row > from,
            orElse: () => _breakingRows.first);
        _text = _text.scrollTo(row);
        _jump = (row: row, offset: _text.yOffset);
      default:
        if (!_isReading) _scroll(msg);
    }
    return null;
  }

  void _showChangelog(Changelog? changelog, AppError? error) {
    _changelog = changelog;
    _changelogError = error;
    final candidate = _reading[_readingIndex];
    _changelogLink = changelog == null || changelog.sections.isEmpty
        ? packageLink(project, candidate.name, _versionOf(candidate))
        : '';
    _jump = null;
    _text = ViewportModel(softWrap: false);
    _layoutChangelog();
  }

  /// Markdown is drawn for one width, so this runs again after a resize.
  void _layoutChangelog() {
    final width = math.max(1, _width - 2);
    final rows = <String>[];
    final marks = <int>[];
    for (final section in _changelog?.sections ?? const <ChangelogSection>[]) {
      if (rows.isNotEmpty) rows.add('');
      final lines = renderMarkdown(withoutNoisyLinks(section.text),
              width: width, styles: _markdown)
          .split('\n');
      final said = [
        for (final (i, line) in lines.indexed)
          if (mentionsBreaking(stripAnsi(line))) i,
      ];
      if (section.isBreakingStep) {
        final note = 'breaking by its version number'
            '${section.saysBreaking ? '' : '; the text does not say what breaks'}';
        lines.insert(1, _warn.render(truncate(note, width)));
      }
      marks.addAll({
        if (section.isBreakingStep) rows.length,
        // One further down after the note.
        for (final i in said)
          rows.length + i + (i > 0 && section.isBreakingStep ? 1 : 0),
      });
      rows.addAll(lines);
    }
    final marked = marks.toSet();
    final before = _text;
    _jump = null;
    _breakingRows = marks;
    _text = ViewportModel(
      content: rows.join('\n'),
      softWrap: false,
      width: _width,
      height: math.max(1, _bodyHeight),
      gutterBuilder: (row) =>
          marked.contains(row.index) ? _bad.render('! ') : '  ',
    );
    // About the same place as before the resize.
    _text = _text.scrollTo(
        before.yOffset * _text.totalLines ~/ math.max(1, before.totalLines));
  }

  // ── The scrolling text of the review and failure screens ──────────────────

  void _showText(String content, {bool wrap = false, bool atEnd = false}) {
    final lines = content.split('\n');
    _text = ViewportModel(
      content: content,
      softWrap: wrap,
      lineStyleBuilder: wrap
          ? null
          : (index) => diffStyle(lines.elementAtOrNull(index) ?? ''),
    );
    _resizeText();
    if (atEnd) _text = _text.scrollTo(_text.totalLines);
  }

  void _resizeText() {
    if (_stage == _Stage.changelog) return _layoutChangelog();
    _text = _text.resize(math.max(1, _width), math.max(1, _bodyHeight));
  }

  void _scroll(Msg msg) => _text = _text.update(msg).$1 as ViewportModel;

  // ── View ──────────────────────────────────────────────────────────────────

  /// Short terminals drop the empty line and the header, so that the list
  /// always has room.
  int get _headerHeight => switch (_height) { >= 10 => 2, >= 5 => 1, _ => 0 };
  int get _bodyHeight => math.max(0, _height - _headerHeight - 2);

  @override
  View view() {
    final (header, body, status, keys) = switch (_stage) {
      _Stage.loading => _loadingView(),
      _Stage.loadFailed => _loadFailedView(),
      _Stage.pick => _pickView(),
      _Stage.review => _reviewView(),
      _Stage.changelog => _changelogView(),
      _Stage.apply || _Stage.rollingBack => _applyView(),
      _Stage.failed => _failedView(),
    };
    return _modal.over(View(
      altScreen: true,
      windowTitle: '$appName: ${project.name}',
      content: CellLayout.column([
        CellLayout(
          (w, h) => '${_title.render(appName)}  '
              '${_bold.render(project.name)}  $header',
          size: LayoutSize.fixed(_headerHeight),
        ),
        body,
        CellLayout((w, h) => status, size: const LayoutSize.fixed(1)),
        CellLayout((w, h) => _keys(keys, w), size: const LayoutSize.fixed(1)),
      ]).render(_width, _height),
    ));
  }

  /// As many of [keys] as fit in [width]; the most important come first.
  static String _keys(List<(String, String)> keys, int width) {
    final out = StringBuffer();
    var used = 0;
    for (final (key, does) in keys) {
      final cells = getWidth(key) + 1 + getWidth(does) + (used == 0 ? 0 : 2);
      if (used + cells > width) break;
      out.write('${used == 0 ? '' : '  '}${_accent.render(key)} '
          '$does');
      used += cells;
    }
    return '$out';
  }

  String get _spin => _spinner.view().content;

  static CellLayout _lines(List<String> lines) => CellLayout((w, h) => [
        for (final line in lines) _wrap(line, w),
      ].join('\n'));

  static String _wrap(String text, int width) =>
      Style(width: width, wordWrap: true).render(text);

  (String, CellLayout, String, List<(String, String)>) _loadingView() {
    // Show the project right away; pub needs a moment for the versions.
    final all = [
      for (final pubspec in project.pubspecs)
        for (final d in pubspec.declarations)
          if (d.source == Source.hosted) (d.package, d.constraint),
    ];
    final width = all.fold(0, (w, row) => math.max(w, getWidth(row.$1)));
    final slow = _loadClock.elapsed > const Duration(seconds: 8);
    return (
      '$_spin ${_dim.render('looking for newer versions')}',
      CellLayout((w, h) => [
            for (final (name, constraint) in all.take(h))
              _dim.render('      ${name.padRight(width)}  $constraint'),
          ].join('\n')),
      slow
          ? _warn.render('Still waiting for the package server. '
              '${_lastLine.isEmpty ? 'Check your network.' : _lastLine}')
          : '',
      const [('q', 'quit')],
    );
  }

  (String, CellLayout, String, List<(String, String)>) _loadFailedView() => (
        _bad.render('could not read the versions'),
        _lines([
          ..._loadError!.message.split('\n'),
          '',
          'Nothing was changed.',
        ]),
        _fvmNotice == null ? '' : _warn.render(_fvmNotice!),
        const [('r', 'try again'), ('q', 'quit')],
      );

  (String, CellLayout, String, List<(String, String)>) _pickView() {
    final candidates = _report.candidates;
    final breaking =
        candidates.where((c) => c.isBreaking(_versionOf(c))).length;
    return (
      '${_accent.render('${_selected.length} selected')}  '
          '${_dim.render('${count(candidates.length, 'upgrade')}, '
              '$breaking breaking')}',
      !_hasDetails
          ? CellLayout(_list)
          : CellLayout.row(gap: 1, [
              CellLayout(_list,
                  size: LayoutSize.fixed(math.min(_listWidth, _width - 36))),
              CellLayout((w, h) => List.filled(h, _dim.render('│')).join('\n'),
                  size: const LayoutSize.fixed(1)),
              CellLayout(_details),
            ]),
      _filtering
          ? '${_accent.render('/')} ${_filter.view().content}'
          : _status.isNotEmpty
              ? _warn.render(_status)
              : _filter.value.isEmpty
                  ? _hint
                  : _dim.render('filter: ${_filter.value}'),
      _filtering
          ? const [('enter', 'keep filter'), ('esc', 'clear filter')]
          : const [
              ('space', 'select'),
              ('enter', 'review'),
              ('c', 'changelog'),
              ('?', 'help'),
              ('q', 'quit'),
              ('a', 'all'),
              ('b', 'non-breaking'),
              ('t', 'target'),
              ('/', 'filter'),
            ],
    );
  }

  /// The line below the list: how this works, and on narrow terminals, which
  /// have no details, the first note about the package.
  String get _hint {
    final candidate = _rows.elementAtOrNull(_cursor)?.candidate;
    final note = _hasDetails || candidate == null || _cursor <= 1
        ? null
        : notesFor(candidate, _versionOf(candidate)).firstOrNull;
    return note ??
        (_selected.isEmpty
            ? 'Enter shows the diff. Files change only after that.'
            : '');
  }

  /// The columns are as wide as the widest value in the whole report, so they
  /// do not move while scrolling or filtering.
  late final ({int name, int current, int target}) _columns = () {
    int widest(Iterable<Object?> values) =>
        values.fold(0, (w, value) => math.max(w, getWidth('$value')));
    final all = _report.candidates;
    return (
      name: widest(all.map((c) => c.name)),
      current: widest(all.map((c) => c.current)),
      target: widest([
        for (final target in Target.values)
          ...all.map((c) => c.versionFor(target) ?? ''),
      ]),
    );
  }();

  /// Room for every column and one long note, such as "discontinued".
  int get _listWidth => _columns.name + _columns.current + _columns.target + 35;

  /// Whether the details fit next to the list without covering its versions
  /// and the word "breaking".
  bool get _hasDetails => _width >= 84 && _width - 36 >= _listWidth - 14;

  String _list(int width, int height) {
    if (_rows.isEmpty) return _dim.render('  No package matches the filter.');
    // Only the rows on screen are drawn, so long lists stay fast.
    final first = (_cursor - height ~/ 2)
        .clamp(0, math.max(0, _rows.length - height))
        .toInt();
    return [
      for (var i = first; i < math.min(_rows.length, first + height); i++)
        _row(_rows[i], i == _cursor),
    ].join('\n');
  }

  String _row(_Row row, bool isCursor) {
    if (row.heading case final heading?) return _title.render(heading);
    final mark = isCursor ? _accent.render('› ') : '  ';
    if (row.skipped case final skipped?) {
      return '$mark${_dim.render('    ${skipped.name} ${skipped.reason}')}';
    }
    final candidate = row.candidate!;
    final version = _versionOf(candidate);
    final box = _selected.contains(candidate)
        ? _accent.render('[x]')
        : _dim.render('[ ]');
    final name = candidate.name.padRight(_columns.name);
    final change = candidate.change(version);
    final notes = [
      if (candidate.hasAdvisory) _bad.render('advisory'),
      if (candidate.isRetracted) _bad.render('retracted'),
      if (candidate.isDiscontinued) _warn.render('discontinued'),
      if (candidate.isPinned) _dim.render('pinned'),
      if (_targets[candidate] == Target.latest &&
          version != candidate.resolvable)
        _warn.render('held back'),
    ];
    return '$mark$box ${isCursor ? _bold.render(name) : name}  '
        '${_dim.render('${candidate.current}'.padRight(_columns.current))} '
        '→ ${'$version'.padRight(_columns.target)}  '
        '${(change == 'breaking' ? _warn : _good).render(change.padRight(8))}'
        '${notes.isEmpty ? '' : '  ${notes.join(' ')}'}';
  }

  String _details(int width, int height) {
    final row = _rows.elementAtOrNull(_cursor);
    if (row?.skipped case final skipped?) {
      return '${_bold.render(skipped.name)}\n\n'
          '${_wrap('It ${skipped.reason}, so there is nothing to change here.', width)}';
    }
    final candidate = row?.candidate;
    if (candidate == null) return '';
    final target = _versionOf(candidate);
    String version(String label, Version? version, [Target? row]) =>
        '${_dim.render(label.padRight(12))}${version ?? '-'}'
        '${row == _targets[candidate] ? _accent.render('  ← target') : ''}';
    return [
      _bold.render(candidate.name),
      '',
      version('current', candidate.current),
      version('compatible', candidate.compatible, Target.compatible),
      version('resolvable', candidate.resolvable, Target.resolvable),
      version('latest', candidate.latest, Target.latest),
      '',
      for (final declaration in candidate.declarations) ...[
        if (candidate.declarations.length > 1 || project.pubspecs.length > 1)
          _dim.render(project.shown(declaration.file.path)),
        '${declaration.constraint} → '
            '${bumpConstraint(declaration.constraint, target) ?? 'no change'}',
        if (declaration.comment case final comment? when comment.isNotEmpty)
          _wrap('# $comment', width),
      ],
      for (final note in notesFor(candidate, target)) ...[
        '',
        _wrap(note, width),
      ],
    ].join('\n');
  }

  (String, CellLayout, String, List<(String, String)>) _reviewView() {
    final plan = _plan!;
    final notes = [
      if (_fvmNotice case final notice?) _warn.render(notice),
      if (_uncommitted.isNotEmpty)
        _warn.render('${_uncommitted.join(', ')} has uncommitted changes.'),
      if (plan.lockOnly.isNotEmpty)
        _dim.render(
            'Only the lockfile changes for ${plan.lockOnly.join(', ')}.'),
    ];
    return (
      'review ${count(plan.targets.length, 'upgrade')}',
      plan.diff.isEmpty
          ? _lines(['pubspec.yaml stays as it is.'])
          : CellLayout((w, h) => _text.view().content),
      notes.isEmpty
          ? 'Enter writes this. If something fails, you can roll back.'
          : notes.join('  '),
      [
        const ('enter', 'apply'),
        ('t', 'run tests: ${runTests ? 'on' : 'off'}'),
        const ('c', 'changelogs'),
        const ('esc', 'back'),
        const ('q', 'quit'),
      ],
    );
  }

  (String, CellLayout, String, List<(String, String)>) _changelogView() {
    final candidate = _reading[_readingIndex];
    final target = _versionOf(candidate);
    final changelog = _changelog;
    final sections = changelog?.sections ?? const [];
    final link = _changelogLink;
    final fetched = target > candidate.current ? target : candidate.current;
    final versions = sections.where((s) => s.version != null).length;
    final breaking =
        sections.where((s) => s.isBreakingStep || s.saysBreaking).length;
    return (
      '${_bold.render(candidate.name)} ${candidate.current} → $target'
          '${switch (breaking) {
        _ when versions == 0 => '',
        0 => _dim.render('  ${count(versions, 'version')}'),
        _ => _bad.render('  $breaking of $versions marked breaking'),
      }}',
      switch (changelog) {
        _ when _isReading => _lines([
            '$_spin Downloading ${candidate.name} $fetched to read its '
                'changelog. Your project does not change.',
            if (_serverIsSlow)
              'The last download failed, so this one stops after '
                  '${_changelogLimit.inSeconds} seconds.',
          ]),
        null => _lines([
            ..._changelogError!.message.split('\n'),
            if (link.isNotEmpty) ...['', 'Read it online: $link'],
          ]),
        Changelog(sections: []) => _lines([
            changelog.notice!,
            if (link.isNotEmpty) ...['', 'Read about it online: $link'],
          ]),
        _ => CellLayout((w, h) => _text.view().content),
      },
      _status.isNotEmpty
          ? _warn.render(_status)
          : sections.isEmpty
              ? ''
              : _warn.render(changelog?.notice ?? ''),
      [
        ('esc', _isReading ? 'stop' : 'back'),
        if (_changelogError != null) const ('r', 'try again'),
        if (_breakingRows.isNotEmpty) const ('n', 'next breaking'),
        if (_reading.length > 1)
          ('tab', 'next package (${_readingIndex + 1}/${_reading.length})'),
        if (sections.isNotEmpty) const ('↑↓', 'scroll'),
      ],
    );
  }

  (String, CellLayout, String, List<(String, String)>) _applyView() {
    final upgrade = _upgrade!;
    final rollingBack = _stage == _Stage.rollingBack;
    final steps = [
      for (final step in ApplyStep.values)
        if (step != ApplyStep.test || runTests)
          switch (step.index - upgrade.step.index) {
            < 0 => '${_good.render('•')} ${step.label}',
            0 when !rollingBack => '$_spin ${_bold.render(step.label)}',
            _ => _dim.render('· ${step.label}'),
          },
      if (rollingBack) '$_spin ${_bold.render('Roll back')}',
    ];
    return (
      rollingBack
          ? 'rolling back'
          : 'upgrading ${count(upgrade.plan.targets.length, 'package')}',
      CellLayout.column(gap: 1, [
        CellLayout((w, h) => steps.join('\n'),
            size: LayoutSize.fixed(steps.length)),
        CellLayout((w, h) => _log
            .skip(math.max(0, _log.length - h))
            .map(_dim.render)
            .join('\n')),
      ]),
      _status,
      rollingBack ? const [] : const [('ctrl+c', 'stop and roll back')],
    );
  }

  (String, CellLayout, String, List<(String, String)>) _failedView() => (
        _bad.render('failed: ${_upgrade!.step.label.toLowerCase()}'),
        CellLayout((w, h) => _text.view().content),
        'Roll back to put pubspec.yaml and pubspec.lock back as they were.',
        const [
          ('r', 'roll back'),
          ('k', 'keep the changes'),
          ('↑↓', 'scroll'),
        ],
      );
}

/// The app's colours for markdown, so changelogs fit light and dark themes.
const _markdown = MarkdownStyles(
  headings: [_title, _title, _accent],
  strong: _bold,
  emphasis: Style(isItalic: true),
  strikethrough: Style(isStrikethrough: true),
  code: _accent,
  link: Style(isUnderline: true),
  linkUrl: _dim,
  image: _dim,
  quoteBar: _dim,
  listMarker: _dim,
  rule: _dim,
  tableHeader: _bold,
  tableBorder: _dim,
);

const _help = '''
space selects, c shows what changed, enter shows the diff, and enter again applies it.

Nothing is written before that. A backup comes first: if pub or your tests fail, r puts every file back. ctrl+c does too.

b selects only what should not break your code. t changes the target: compatible fits your constraints, resolvable works together, latest is the newest.''';

/// `1 file`, `2 files`.
String count(int n, String noun) => '$n $noun${n == 1 ? '' : 's'}';

/// The style for a [line] of a unified diff.
Style diffStyle(String line) => switch (line) {
      _ when line.startsWith('+++') || line.startsWith('---') => _bold,
      _ when line.startsWith('+') => _good,
      _ when line.startsWith('-') => _bad,
      _ when line.startsWith('@@') => _accent,
      _ => const Style(),
    };

/// What to know before moving [candidate] to [target].
List<String> notesFor(Candidate candidate, Version target) => [
      if (candidate.hasAdvisory)
        'A security advisory affects ${candidate.current}.',
      if (candidate.isRetracted) '${candidate.current} was retracted.',
      if (candidate.isDiscontinued)
        'This package is discontinued.'
            '${candidate.replacedBy == null ? '' : ' Use ${candidate.replacedBy} instead.'}',
      if (candidate.isPinned) 'Pinned to one version, so "all" leaves it out.',
      if (candidate.isBreaking(target))
        'This can break your code. Press c to read what changed.',
      if (candidate.latest != null &&
          candidate.latest != candidate.resolvable &&
          candidate.versionFor(Target.latest) != null)
        target == candidate.latest
            ? 'pub says $target does not work with your other packages or SDK.'
            : 'Another package or the SDK holds back ${candidate.latest}.',
    ];

/// The line to show when [report] has no candidates.
String nothingToUpgrade(Report report) => [
      'Everything is up to date.',
      for (final skipped in report.skipped)
        '${skipped.name} ${skipped.reason}.',
    ].join('\n');
