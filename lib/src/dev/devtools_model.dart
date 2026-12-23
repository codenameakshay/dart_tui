/// The full-screen UI of `dart_tui devtools`.
///
/// Internal. Not exported.
library;

import '../bubbles/style.dart';
import '../bubbles/tabs.dart';
import '../bubbles/text_input.dart';
import '../bubbles/viewport.dart';
import '../cmd.dart';
import '../model.dart';
import '../msg.dart';
import '../view.dart';
import 'inspect_log.dart';

/// The log has new entries or a new connection state.
final class LogChangedMsg extends Msg {
  /// Creates the message.
  const LogChangedMsg();
}

/// What `ext.dart_tui.model` answered; [models] is null when the app did not.
final class ModelsMsg extends Msg {
  /// Creates the message with the [models] that were fetched, and the [visit]
  /// they were asked for.
  ModelsMsg(this.models, {this.visit});

  /// The model types, each with an optional description, or null when the app
  /// did not answer.
  final List<(String, String?)>? models;

  /// The visit of the model tab that asked for them, or null to match any
  /// visit. Non-null visits that are no longer current are ignored.
  final int? visit;
}

final class _RefreshModelMsg extends Msg {
  const _RefreshModelMsg(this.visit);
  final int visit;
}

const _muted = Style(foregroundRgb: RgbColor(147, 153, 178));
const _accent = Style(foregroundRgb: RgbColor(203, 166, 247), isBold: true);
const _good = Style(foregroundRgb: RgbColor(166, 227, 161));
const _warn = Style(foregroundRgb: RgbColor(249, 226, 175));
const _bad = Style(foregroundRgb: RgbColor(243, 139, 168));
const _selected = Style(isReverse: true);

/// Tabs for messages, commands, frames and the model, with a filter, pause
/// and a detail view.
final class DevtoolsModel extends Model {
  /// Creates the model over [log]. [fetchModels] asks the app for its models.
  DevtoolsModel({
    required this.log,
    this.raw = false,
    this.fetchModels,
  });

  /// Filled by the connection; this model only reads and clears it.
  final InspectLog log;

  /// Whether the app was asked for its text too.
  final bool raw;

  /// Asks the app for its models as `(type, text)` pairs. When null, nothing
  /// is asked.
  final Future<List<(String, String?)>?> Function()? fetchModels;

  // 0 until the terminal size is known. The first frame comes before that,
  // and one with more rows than the terminal would lose its last row later.
  int _width = 0;
  int _height = 0;

  /// 0 to 2 are [LogTab]s, 3 is the model.
  int _tab = 0;

  /// The selected entry, or null to follow the newest one.
  LogEntry? _selection;
  int _top = 0;
  TextInputModel _filter = TextInputModel();
  bool _editingFilter = false;

  /// The lists as they were when the user paused, or null when live.
  Map<LogTab, List<LogEntry>>? _paused;

  /// The open detail or model text.
  ViewportModel? _text;
  List<(String, String?)>? _models;
  int _modelVisit = 0;

  static const _tabNames = ['Messages', 'Commands', 'Frames', 'Model'];

  bool get _onModel => _tab == 3;
  LogTab get _logTab => LogTab.values[_tab];

  List<LogEntry> _all(LogTab tab) => _paused?[tab] ?? log.entries(tab);

  List<LogEntry> get _rows {
    final query = _filter.value.toLowerCase();
    final all = _all(_logTab);
    return query.isEmpty
        ? all
        : [
            for (final entry in all)
              if (entry.searchText.contains(query)) entry,
          ];
  }

  bool get _showsFilter =>
      !_onModel && (_editingFilter || _filter.value.isNotEmpty);

  /// Rows between the header and the help line.
  int get _bodyHeight => (_height - 4 - (_showsFilter ? 1 : 0)).clamp(1, 9999);

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case WindowSizeMsg(:final width, :final height):
        _width = width;
        _height = height;
        final text = _text;
        if (text != null) _text = _viewport(text.content, text.yOffset);
      case LogChangedMsg():
        if (log.state != LinkState.connected && _models != null) {
          _models = null;
          if (_onModel) _text = _viewport(_modelText(), 0);
        }
      case ModelsMsg(:final models, :final visit):
        if (visit != null && visit != _modelVisit) break;
        _models = models;
        if (_onModel) {
          final content = _modelText();
          if (_text?.content != content) {
            _text = _viewport(content, _text?.yOffset ?? 0);
          }
          final current = _modelVisit;
          return (
            this,
            tick(const Duration(seconds: 1), (_) => _RefreshModelMsg(current)),
          );
        }
      case _RefreshModelMsg(:final visit):
        if (_onModel && visit == _modelVisit) return (this, _fetch());
      case PasteMsg(:final content) when _editingFilter:
        _filter =
            _filter.update(PasteMsg(cleanLine(content))).$1 as TextInputModel;
        _selection = null;
      case KeyPressMsg():
        return (this, _key(msg));
    }
    return (this, null);
  }

  Cmd? _key(KeyPressMsg msg) {
    final key = msg.key;
    if (key == 'ctrl+c') return quit;
    if (_editingFilter) {
      switch (key) {
        case 'enter':
          _editingFilter = false;
        case 'esc':
          _editingFilter = false;
          _filter = TextInputModel();
        default:
          _filter = _filter.update(msg).$1 as TextInputModel;
          _selection = null;
      }
      return null;
    }
    switch (key) {
      case 'q':
        return quit;
      case 'tab' || 'right' || 'l':
        return _open((_tab + 1) % 4);
      case 'shift+tab' || 'left' || 'h':
        return _open((_tab + 3) % 4);
      case '1' || '2' || '3' || '4':
        return _open(int.parse(key) - 1);
      case 'c':
        log.clear();
        if (_paused != null) _paused = _snapshot();
        _selection = null;
        if (!_onModel) _text = null;
      case 'p' || 'space' when !_onModel && _text == null:
        _paused = _paused == null ? _snapshot() : null;
      case '/' when !_onModel:
        _editingFilter = true;
        _text = null;
      case 'esc' when !_onModel:
        if (_text != null) {
          _text = null;
        } else if (_filter.value.isNotEmpty) {
          _filter = TextInputModel();
        } else {
          _selection = null;
        }
      case 'enter' when !_onModel:
        _text = _text == null ? _openDetail() : null;
      default:
        final text = _text;
        if (text != null) {
          _text = text.update(msg).$1 as ViewportModel;
        } else {
          _move(key);
        }
    }
    return null;
  }

  Map<LogTab, List<LogEntry>> _snapshot() =>
      {for (final tab in LogTab.values) tab: log.entries(tab)};

  Cmd? _open(int tab) {
    _tab = tab;
    _selection = null;
    _text = null;
    if (!_onModel) return null;
    _modelVisit++;
    _text = _viewport(_modelText(), 0);
    return _fetch();
  }

  Cmd? _fetch() {
    final fetch = fetchModels;
    if (fetch == null) return null;
    final visit = _modelVisit;
    return () async {
      try {
        return ModelsMsg(await fetch(), visit: visit);
      } catch (_) {
        return ModelsMsg(null, visit: visit);
      }
    };
  }

  void _move(String key) {
    final rows = _rows;
    if (rows.isEmpty) return;
    final selection = _selection;
    // An entry that left the bounded history counts as the oldest one.
    final at = selection == null
        ? rows.length - 1
        : rows.indexOf(selection).clamp(0, rows.length - 1);
    final next = switch (key) {
      'up' || 'k' => at - 1,
      'down' || 'j' => at + 1,
      'pgup' || 'ctrl+b' => at - _bodyHeight,
      'pgdown' || 'ctrl+f' => at + _bodyHeight,
      'home' || 'g' => 0,
      'end' || 'G' || 'shift+G' => rows.length,
      _ => null,
    };
    if (next == null) return;
    // At the end, follow new entries again.
    _selection = next >= rows.length - 1 ? null : rows[next < 0 ? 0 : next];
  }

  ViewportModel _viewport(String content, int offset) => ViewportModel(
        content: content,
        width: _width < 1 ? 1 : _width,
        height: _bodyHeight,
      ).scrollTo(offset);

  ViewportModel? _openDetail() {
    final rows = _rows;
    if (rows.isEmpty) return null;
    final selection = _selection;
    final entry = selection == null
        ? rows.last
        : rows[rows.indexOf(selection).clamp(0, rows.length - 1)];
    _selection = entry;
    final lines = [
      for (final (name, value) in entry.fields) '${name.padRight(10)} $value',
    ];
    if (entry.id case final id?) {
      final caused = [
        for (final cmd in _all(LogTab.commands))
          if (cmd.causeId == id) cmd,
      ];
      lines
        ..add('')
        ..add(caused.isEmpty ? 'No finished commands.' : 'Commands:');
      for (final cmd in caused) {
        final arrow = cmd.title.indexOf('→');
        final summary = cmd.outcome != null
            ? '→ ${cmd.outcome}'
            : arrow >= 0
                ? cmd.title.substring(arrow)
                : '→ ${cmd.title}';
        final took = cmd.micros == null ? '' : formatMicros(cmd.micros!);
        lines.add('  ${took.padLeft(8)}  $summary');
      }
    }
    return _viewport(lines.join('\n'), 0);
  }

  String _modelText() {
    final models = _models;
    if (models == null) return 'Waiting for the app…';
    if (models.isEmpty) return 'No program is running.';
    return [
      for (final (type, text) in models)
        text == null
            ? '$type\n\n'
                "The model's text is hidden: it can hold what the user "
                'typed. To see it, run dart_tui devtools --raw. It shows '
                'what toString() returns, so give the model one.'
            : '$type\n\n$text',
    ].join('\n\n');
  }

  @override
  View view() {
    if (_height < 1 || _width < 1) return newView('');
    final lines = [
      _statusLine(),
      _tabLine(),
      _headerLine(),
      ..._body(),
      if (_showsFilter) _filterLine(),
      _muted.render(_help()),
    ];
    // Small terminals: keep the top, never overflow.
    final cut = [
      for (final line in lines.take(_height)) truncate(line, _width),
    ];
    final view = newView(cut.join('\n'));
    if (_editingFilter) {
      final y = lines.length - 2;
      if (y < _height) {
        final x = _filterLabel.length + (_filter.view().cursor?.x ?? 0);
        if (x < _width) {
          view.cursor = Cursor(x: x, y: y, shape: CursorShape.bar);
        }
      }
    }
    return view;
  }

  static const _filterLabel = 'Filter: ';

  String _filterLine() => '${_accent.render(_filterLabel)}${_filter.value}';

  String _statusLine() {
    final state = switch (log.state) {
      LinkState.connected => _good,
      LinkState.unreachable || LinkState.ended => _bad,
      _ => _warn,
    }
        .render('● ${log.state.text}');
    return [
      _accent.render('dart_tui devtools'),
      // Before the state, which can be long, so that they are never cut off.
      if (raw) _bad.render('RAW: shows typed text'),
      if (_paused != null) _warn.render('PAUSED'),
      state,
      if (log.app case final app? when app.isNotEmpty) app,
      if (log.dropped > 0) _warn.render('${log.dropped} dropped'),
    ].join('  ');
  }

  String _tabLine() => TabsModel(
        tabs: [
          for (var i = 0; i < _tabNames.length; i++)
            ('${i + 1} ${_tabNames[i]}', ''),
        ],
        activeTab: _tab,
      ).tabBar();

  String _headerLine() {
    if (_onModel) return '';
    if (_text != null) return _muted.render('Details');
    final header = switch (_logTab) {
      LogTab.messages => _columns('Time', 'Update', 'Message'),
      LogTab.commands => _columns('Time', 'Took', 'Caused by → result'),
      LogTab.frames => _columns('Time', 'Render', 'view() · written'),
    };
    return _muted.render('  $header');
  }

  /// The time goes first on narrow terminals.
  String _columns(String time, String took, String title) => [
        if (_width >= 60) time.padRight(12),
        took.padLeft(8),
        title,
      ].join('  ');

  List<String> _body() {
    final height = _bodyHeight;
    final List<String> body;
    if (_text case final text?) {
      body = text.view().content.split('\n');
    } else {
      final rows = _rows;
      if (rows.isEmpty) {
        body = [_muted.render('  ${_emptyText()}')];
      } else {
        body = _list(rows, height);
      }
    }
    return [...body, for (var i = body.length; i < height; i++) ''];
  }

  List<String> _list(List<LogEntry> rows, int height) {
    final selection = _selection;
    final at = selection == null
        ? rows.length - 1
        : rows.indexOf(selection).clamp(0, rows.length - 1);
    if (at < _top) _top = at;
    if (at >= _top + height) _top = at - height + 1;
    _top = _top.clamp(0, (rows.length - height).clamp(0, rows.length));
    if (selection == null) _top = (rows.length - height).clamp(0, rows.length);
    return [
      for (var i = _top; i < rows.length && i < _top + height; i++)
        _row(rows[i], selected: selection != null && i == at),
    ];
  }

  String _row(LogEntry entry, {required bool selected}) {
    final micros = entry.micros;
    final line = _columns(
      formatTime(entry.at),
      micros == null ? '' : formatMicros(micros),
      entry.title,
    );
    if (selected) return _selected.render('› $line');
    return entry.warn ? _bad.render('  $line') : '  $line';
  }

  String _emptyText() {
    if (_filter.value.isNotEmpty) return 'Nothing matches "${_filter.value}".';
    return switch (_logTab) {
      LogTab.messages => 'No messages yet. Press a key in the app.',
      LogTab.commands => 'No commands yet.',
      LogTab.frames => 'No frames yet. Press a key in the app.',
    };
  }

  String _help() {
    if (_editingFilter) return 'enter keep · esc clear';
    if (_onModel) return 'tab next · ↑↓ scroll · q quit';
    if (_text != null) return 'esc back · ↑↓ scroll · q quit';
    // A narrow terminal cuts the end.
    return 'tab next · ↑↓ select · enter details · q quit · / filter · '
        'p ${_paused == null ? 'pause' : 'resume'} · c clear';
  }
}
