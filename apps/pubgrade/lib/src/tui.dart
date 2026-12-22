import 'dart:async';
import 'dart:math' as math;

import 'package:dart_tui/dart_tui.dart';
import 'package:pub_semver/pub_semver.dart' show Version;

import 'apply.dart';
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
const _dim = Style(foreground256: 8);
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

enum _Stage { loading, loadFailed, pick, review, apply, failed, rollingBack }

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

  Plan? _plan;
  Upgrade? _upgrade;
  ApplyStatus? _result;
  Future<Object?>? _rollback;
  bool _rolledBack = false;
  var _text = ViewportModel(softWrap: false);
  final _log = <String>[];

  /// How the app ended; set before it quits.
  Ending ending = (
    exitCode: ExitCode.cancelled,
    message: 'Cancelled. Nothing was changed.',
    upgrade: null,
  );

  /// Stops running tools and rolls back an upgrade that is still open.
  Future<void> close() async {
    _loadCancel.request();
    await _load;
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
  (Model, Cmd?) update(Msg msg) => (this, _update(msg));

  Cmd? _update(Msg msg) {
    switch (msg) {
      case WindowSizeMsg():
        _width = msg.width;
        _height = msg.height;
        _resizeText();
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
      _stage == _Stage.rollingBack;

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
    return null;
  }

  Cmd? _key(KeyPressMsg msg) {
    final key = msg.key;
    if (key == 'ctrl+c') return _interrupt();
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
          case 'esc' || 'backspace':
            _stage = _Stage.pick;
          case 'q':
            return _interrupt();
          default:
            _scroll(msg);
        }
      case _Stage.failed:
        switch (key) {
          case 'r' || 'q' || 'esc':
            return _rollBack();
          case 'k':
            _upgrade!.keep();
            return _quit(ExitCode.failedKept,
                'Kept the changes, although "${_upgrade!.step.label}" failed.');
          default:
            _scroll(msg);
        }
      case _Stage.apply || _Stage.rollingBack:
        break;
    }
    return null;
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
    final resized = ViewportModel(
      content: _text.content,
      softWrap: _text.softWrap,
      lineStyleBuilder: _text.lineStyleBuilder,
      xOffset: _text.xOffset,
      width: math.max(1, _width),
      height: math.max(1, _bodyHeight),
    );
    _text = resized.scrollTo(_text.yOffset);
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
      _Stage.apply || _Stage.rollingBack => _applyView(),
      _Stage.failed => _failedView(),
    };
    return View(
      altScreen: true,
      windowTitle: '$appName: ${project.name}',
      content: Layout.column([
        Layout(
          (w, h) => '${_title.render(appName)}  '
              '${_bold.render(project.name)}  $header',
          size: LayoutSize.fixed(_headerHeight),
        ),
        body,
        Layout((w, h) => status, size: const LayoutSize.fixed(1)),
        Layout((w, h) => _keys(keys, w), size: const LayoutSize.fixed(1)),
      ]).render(_width, _height),
    );
  }

  /// As many of [keys] as fit in [width]; the most important come first.
  static String _keys(List<(String, String)> keys, int width) {
    final out = StringBuffer();
    var used = 0;
    for (final (key, does) in keys) {
      final cells = getWidth(key) + 1 + getWidth(does) + (used == 0 ? 0 : 3);
      if (used + cells > width) break;
      out.write('${used == 0 ? '' : '   '}${_accent.render(key)} '
          '${_dim.render(does)}');
      used += cells;
    }
    return '$out';
  }

  String get _spin => _spinner.view().content;

  static Layout _lines(List<String> lines) => Layout((w, h) => [
        for (final line in lines) _wrap(line, w),
      ].join('\n'));

  static String _wrap(String text, int width) =>
      Style(width: width, wordWrap: true).render(text);

  (String, Layout, String, List<(String, String)>) _loadingView() {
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
      Layout((w, h) => [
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

  (String, Layout, String, List<(String, String)>) _loadFailedView() => (
        _bad.render('could not read the versions'),
        _lines([
          ..._loadError!.message.split('\n'),
          '',
          'Nothing was changed.',
        ]),
        '',
        const [('r', 'try again'), ('q', 'quit')],
      );

  (String, Layout, String, List<(String, String)>) _pickView() {
    final candidates = _report.candidates;
    final breaking =
        candidates.where((c) => c.isBreaking(_versionOf(c))).length;
    return (
      '${_dim.render('${count(candidates.length, 'upgrade')}, '
              '$breaking breaking')}  '
          '${_accent.render('${_selected.length} selected')}',
      _width < 84
          ? Layout(_list)
          : Layout.row(gap: 1, [
              Layout(_list,
                  size: LayoutSize.fixed(math.min(_listWidth, _width - 36))),
              Layout((w, h) => List.filled(h, _dim.render('│')).join('\n'),
                  size: const LayoutSize.fixed(1)),
              Layout(_details),
            ]),
      _filtering
          ? '${_accent.render('/')} ${_filter.view().content}'
          : _status.isNotEmpty
              ? _warn.render(_status)
              : _filter.value.isEmpty
                  ? ''
                  : _dim.render('filter: ${_filter.value}'),
      _filtering
          ? const [('enter', 'keep filter'), ('esc', 'clear filter')]
          : const [
              ('space', 'select'),
              ('enter', 'review'),
              ('a', 'all'),
              ('b', 'non-breaking'),
              ('t', 'target'),
              ('/', 'filter'),
              ('q', 'quit'),
            ],
    );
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

  (String, Layout, String, List<(String, String)>) _reviewView() {
    final plan = _plan!;
    final notes = [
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
          : Layout((w, h) => _text.view().content),
      notes.join('  '),
      [
        const ('enter', 'apply'),
        ('t', 'run tests: ${runTests ? 'on' : 'off'}'),
        const ('esc', 'back'),
        const ('q', 'quit'),
      ],
    );
  }

  (String, Layout, String, List<(String, String)>) _applyView() {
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
      Layout.column(gap: 1, [
        Layout((w, h) => steps.join('\n'),
            size: LayoutSize.fixed(steps.length)),
        Layout((w, h) => _log
            .skip(math.max(0, _log.length - h))
            .map(_dim.render)
            .join('\n')),
      ]),
      _status,
      rollingBack ? const [] : const [('ctrl+c', 'stop and roll back')],
    );
  }

  (String, Layout, String, List<(String, String)>) _failedView() => (
        _bad.render('failed: ${_upgrade!.step.label.toLowerCase()}'),
        Layout((w, h) => _text.view().content),
        'Roll back to put pubspec.yaml and pubspec.lock back as they were.',
        const [
          ('r', 'roll back'),
          ('k', 'keep the changes'),
          ('↑↓', 'scroll'),
        ],
      );
}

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
        'This can break your code. Read its changelog first.',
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
