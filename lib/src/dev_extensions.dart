part of 'program.dart';

// Service extensions for `dart_tui dev` (hot reload) and `dart_tui devtools`
// (the inspector). Each isolate registers them once, and only when its VM
// service is running, so release builds and normal runs never register
// anything.

/// The programs that are running now; `ext.dart_tui.reassemble` redraws them.
final Set<Program> _livePrograms = {};

/// The `ext.dart_tui.devStatus` banner, or null when there is none.
String? _devBanner;

Future<void>? _devExtensions;

Future<Uri?> Function() _devServiceUri = _vmServiceUri;
void Function(String method, ServiceExtensionHandler handler) _devRegister =
    registerExtension;

void Function(String kind, Map<String, Object?> data) _devPost = postEvent;

/// How long an inspector may be silent before the app stops sending events.
const _defaultLease = Duration(seconds: 10);
Duration _devLease = _defaultLease;
Stopwatch? _devFlushClock;

Future<Uri?> _vmServiceUri() async => (await Service.getInfo()).serverUri;

/// Internal, for tests: replaces how programs find the VM service, register
/// extensions and post events, and the inspector [lease]. It forgets an
/// earlier registration, banner and inspector. [flushClock] runs while the
/// inspector builds and posts a batch, for tool/inspect_bench.dart.
void setDevHooksForTesting({
  Future<Uri?> Function()? serviceUri,
  void Function(String method, ServiceExtensionHandler handler)? register,
  void Function(String kind, Map<String, Object?> data)? post,
  Duration lease = _defaultLease,
  Stopwatch? flushClock,
}) {
  _devServiceUri = serviceUri ?? _vmServiceUri;
  _devRegister = register ?? registerExtension;
  _devExtensions = null;
  _devBanner = null;
  _devPost = post ?? postEvent;
  _devLease = lease;
  _devFlushClock = flushClock;
  _inspector?.stop();
}

/// Sent to each live program to redraw it after a reload or a banner change.
final class _DevRedrawMsg extends Msg {
  const _DevRedrawMsg();
}

void _registerDevExtensions() {
  if (const bool.fromEnvironment('dart.vm.product')) return;
  _devExtensions ??= () async {
    try {
      if (await _devServiceUri() == null) return;
      _devRegister('ext.dart_tui.reassemble', (_, __) async {
        final programs = _redrawLivePrograms();
        return ServiceExtensionResponse.result(
            jsonEncode({'programs': programs}));
      });
      _devRegister('ext.dart_tui.devStatus', (_, params) async {
        final text = params['text'];
        _devBanner = text == null || text.isEmpty ? null : text;
        _redrawLivePrograms();
        return ServiceExtensionResponse.result('{}');
      });
      _devRegister('ext.dart_tui.inspect', _inspect);
      _devRegister('ext.dart_tui.model', _inspectModel);
    } catch (_) {
      // No service info (or an embedder without extensions): dev mode is off.
    }
  }();
}

int _redrawLivePrograms() {
  for (final program in [..._livePrograms]) {
    program.send(const _DevRedrawMsg());
  }
  return _livePrograms.length;
}

/// [view] with the dev banner as its last line, or [view] itself without one.
/// In a full alternate screen the banner replaces the bottom row.
View _withDevBanner(View view, {required int width, int? height}) {
  final banner = _devBanner;
  if (banner == null) return view;
  var lines = view.content.split('\n');
  if (height != null && height > 0 && lines.length >= height) {
    lines = lines.sublist(0, height - 1);
  }
  final text = truncate(banner.replaceAll('\n', ' '), width - 2);
  lines.add(const Style(isBold: true, isReverse: true).render(' $text '));
  return View(
    content: lines.join('\n'),
    onMouse: view.onMouse,
    cursor: view.cursor,
    backgroundColor: view.backgroundColor,
    foregroundColor: view.foregroundColor,
    windowTitle: view.windowTitle,
    progressBar: view.progressBar,
    altScreen: view.altScreen,
    reportFocus: view.reportFocus,
    disableBracketedPasteMode: view.disableBracketedPasteMode,
    mouseMode: view.mouseMode,
    keyboardEnhancements: view.keyboardEnhancements,
  );
}

// ── Inspector ────────────────────────────────────────────────────────────────

int _lastProgramId = 0;
int _lastRun = 0;

int _nextRun() {
  final now = DateTime.now().microsecondsSinceEpoch;
  return _lastRun = now > _lastRun ? now : _lastRun + 1;
}

/// Set while a `dart_tui devtools` watches. While it is null the event loop
/// does nothing for the inspector but check that.
_Inspector? _inspector;

/// `ext.dart_tui.inspect`: `on=true` starts the event stream, or keeps it
/// going for one more lease; `on=false` ends it. `client` tells inspectors
/// apart, so one that quits does not stop another. `raw=true` also posts on
/// `dart_tui.inspect.raw` with the text that [describeMsg] hides.
Future<ServiceExtensionResponse> _inspect(
  String method,
  Map<String, String> params,
) async {
  final client = params['client'] ?? '';
  final raw = params['raw'] == 'true';
  final int? run;
  switch (params['on']) {
    case 'true':
      _inspector?._checkLeases();
      (_inspector ??= _Inspector()).renew(client, raw: raw);
      run = raw ? _inspector?._rawRun : _inspector?._run;
    case 'false':
      _inspector?.release(client);
      run = _inspector?._run;
    default:
      return ServiceExtensionResponse.error(
        ServiceExtensionResponse.invalidParams,
        'on must be true or false',
      );
  }
  return ServiceExtensionResponse.result(jsonEncode({
    'version': 1,
    'run': run,
    'leaseMs': _devLease.inMilliseconds,
    'programs': [
      for (final program in _livePrograms)
        {'id': program._inspectId, 'type': _modelType(program)},
    ],
  }));
}

/// `ext.dart_tui.model`: the type of each running program's model, and with
/// `raw=true` its text. A model's text can hold what the user typed, and
/// nothing here can tell, so it is never sent without `raw`.
Future<ServiceExtensionResponse> _inspectModel(
  String method,
  Map<String, String> params,
) async {
  final raw = params['raw'] == 'true';
  return ServiceExtensionResponse.result(jsonEncode({
    'programs': [
      for (final program in _livePrograms)
        {
          'id': program._inspectId,
          'type': _modelType(program),
          if (raw)
            if (program._inspectedModel case final model?)
              'text': clip(safeToString(model), maxModelText),
        },
    ],
  }));
}

String _modelType(Program program) =>
    '${program._inspectedModel?.runtimeType ?? 'none'}';

extension on Program {
  /// The app's model, without a test harness around it.
  Model? get _inspectedModel => switch (_runningModel) {
        final model? => _testHook?.unwrap(model) ?? model,
        null => null,
      };
}

/// The message whose command did something, or `init()` without one.
final class _Cause {
  const _Cause(Msg this._msg, int this.id, int this._run);
  const _Cause.init()
      : _msg = null,
        id = null,
        _run = null;

  final Msg? _msg;
  final int? id;
  final int? _run;

  /// Never raw text: a slow command can outlive the inspector that asked for
  /// it.
  String get label => switch (_msg) {
        final msg? => _Inspector._label(msg, false),
        null => 'init()',
      };
}

/// A message event that still waits for its update time.
final class _InspectedMsg {
  _InspectedMsg(this.cause);
  final _Cause cause;
  int? updateMicros;
}

typedef _Event = (
  String kind,
  DateTime at,
  int program,
  bool allowRaw,
  Map<String, Object?> Function(bool raw) fields,
);

/// Collects events and posts them in batches on the VM service `Extension`
/// stream, as `dart_tui.inspect` (redacted) and `dart_tui.inspect.raw`.
///
/// Every inspector holds a lease and renews it. One that dies stops doing so,
/// and the first event after its lease ends turns the stream off.
final class _Inspector {
  static const _flushEvery = Duration(milliseconds: 100);

  /// Events in one batch. More than this in 100 ms are counted, not sent.
  static const _maxBatch = 500;

  final Stopwatch _clock = Stopwatch()..start();
  final Map<String, ({int until, bool raw})> _leases = {};
  int _nextExpiry = 0;
  bool _plain = false;
  bool _raw = false;

  /// Tells the message ids of this inspector from those of the next one,
  /// which start at 1 again.
  final int _run = _nextRun();
  int _rawRun = 0;

  List<_Event> _events = [];
  int _dropped = 0;
  int _lastId = 0;
  Timer? _timer;

  void renew(String client, {required bool raw}) {
    _leases[client] = (
      until: _clock.elapsedMicroseconds + _devLease.inMicroseconds,
      raw: raw,
    );
    _checkLeases();
  }

  void release(String client) {
    _leases.remove(client);
    _checkLeases();
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _events = [];
    _leases.clear();
    _plain = false;
    _raw = false;
    if (identical(_inspector, this)) _inspector = null;
  }

  void _checkLeases() {
    final now = _clock.elapsedMicroseconds;
    _leases.removeWhere((_, lease) => lease.until <= now);
    if (_leases.isEmpty) return stop();
    final wasRaw = _raw;
    _plain = _leases.values.any((lease) => !lease.raw);
    _raw = _leases.values.any((lease) => lease.raw);
    if (_raw && !wasRaw) _rawRun = _nextRun();
    _nextExpiry = _leases.values
        .map((lease) => lease.until)
        .reduce((a, b) => a < b ? a : b);
  }

  /// Whether someone still watches. Checked before anything is described, so
  /// raw text ends with the lease that asked for it.
  bool get _watched {
    if (_clock.elapsedMicroseconds >= _nextExpiry) _checkLeases();
    return _leases.isNotEmpty;
  }

  void program(Program program, String what) {
    if (!_watched) return;
    final type = _modelType(program);
    _add('program', program, (_) => {'what': what, 'type': type});
    // Send the last events now: a timer would keep a finished app alive.
    if (_livePrograms.isEmpty) _flush();
  }

  /// [passed] is what the filter made of [msg]: itself, another message, or
  /// null when it dropped [msg].
  _InspectedMsg? message(Program program, Msg msg, Msg? passed) {
    if (!_watched) return null;
    final id = ++_lastId;
    final inspected = _InspectedMsg(_Cause(passed ?? msg, id, _run));
    _add('msg', program, (raw) {
      final text = describeMsg(msg, raw: raw);
      return {
        'id': id,
        'type': _typeName(msg),
        'text': text,
        if (inspected.updateMicros case final micros?) 'us': micros,
        if (passed == null)
          'filter': 'dropped'
        else if (!identical(msg, passed))
          'filter': 'replaced by ${_label(passed, raw)}',
      };
    });
    return inspected;
  }

  /// The clock for a command that starts now, or null when nobody watches.
  Stopwatch? startCmd() => _watched ? (Stopwatch()..start()) : null;

  void endCmd(
    Program program,
    Stopwatch clock,
    _Cause? cause, {
    Msg? result,
    Object? error,
  }) {
    if (!_watched) return;
    final micros = clock.elapsedMicroseconds;
    _add('cmd', program, (raw) {
      return {
        'us': micros,
        if (cause != null) 'by': cause.label,
        if (cause != null && cause._run == _run && cause.id != null)
          'byId': cause.id,
        if (error != null)
          'error': '${error.runtimeType} '
              '${raw ? clip(safeToString(error), maxSummary) : hiddenText}'
        else if (result != null)
          'result': _label(result, raw),
      };
    });
  }

  void frame(Program program, int viewMicros, int renderMicros, int bytes) {
    if (!_watched) return;
    _add('frame', program,
        (_) => {'viewUs': viewMicros, 'us': renderMicros, 'bytes': bytes});
  }

  static String _label(Msg msg, bool raw) {
    final text = describeMsg(msg, raw: raw);
    return text.isEmpty ? _typeName(msg) : '${_typeName(msg)} $text';
  }

  /// A type's name takes longer to make than the rest of an event.
  static final Map<Type, String> _typeNames = {};
  static String _typeName(Msg msg) =>
      _typeNames[msg.runtimeType] ??= '${msg.runtimeType}';

  /// Keeps [fields] for the next [_flush]. They are made there, between two
  /// frames, so a frame pays only for a few objects.
  void _add(
    String kind,
    Program program,
    Map<String, Object?> Function(bool raw) fields,
  ) {
    if (_events.length < _maxBatch) {
      _events.add((kind, DateTime.now(), program._inspectId, _raw, fields));
    } else {
      _dropped++;
    }
    // In the root zone, so the app's zones and fake clocks do not see it.
    _timer ??= Zone.root.createTimer(_flushEvery, _flush);
  }

  void _flush() {
    _timer?.cancel();
    _timer = null;
    if (_events.isEmpty || !_watched) return;
    _devFlushClock?.start();
    final events = _events;
    final dropped = _dropped;
    _events = [];
    _dropped = 0;
    try {
      void post(String stream, int run, {required bool raw}) {
        _devPost(stream, {
          'version': 1,
          'run': run,
          'dropped': dropped,
          'events': [
            for (final (kind, at, program, allowRaw, fields) in events)
              {
                'kind': kind,
                'at': at.microsecondsSinceEpoch,
                'program': program,
                ...fields(raw && allowRaw),
              },
          ],
        });
      }

      if (_plain) post('dart_tui.inspect', _run, raw: false);
      if (_raw) post('dart_tui.inspect.raw', _rawRun, raw: true);
    } catch (_) {
      // Never break the app or terminal cleanup if posting fails.
    } finally {
      _devFlushClock?.stop();
    }
  }
}

/// Passes the renderer's writes on to the program's output, and counts the
/// bytes of one frame between [start] and [stop].
final class _FrameBytes implements IOSink {
  _FrameBytes(this._output);
  final IOSink _output;
  bool _counting = false;
  int _bytes = 0;

  void start() {
    _bytes = 0;
    _counting = true;
  }

  int stop() {
    _counting = false;
    return _bytes;
  }

  // The renderers compare their output with stdout to find the size of the
  // terminal. They see this sink instead, so it answers for them.
  int columns() => identical(_output, stdout) && stdout.hasTerminal
      ? stdout.terminalColumns
      : 0;
  int lines() => identical(_output, stdout) && stdout.hasTerminal
      ? stdout.terminalLines
      : 0;

  void _count(String text) {
    if (_output.encoding != utf8) {
      _bytes += _output.encoding.encode(text).length;
      return;
    }
    for (var i = 0; i < text.length; i++) {
      final unit = text.codeUnitAt(i);
      if (unit < 0x80) {
        _bytes += 1;
      } else if (unit < 0x800) {
        _bytes += 2;
      } else if (unit >= 0xd800 &&
          unit <= 0xdbff &&
          i + 1 < text.length &&
          (text.codeUnitAt(i + 1) & 0xfc00) == 0xdc00) {
        _bytes += 4;
        i++;
      } else {
        // BMP >= 0x800, or a lone/reversed surrogate encoded as U+FFFD.
        _bytes += 3;
      }
    }
  }

  @override
  void write(Object? object) {
    if (!_counting) {
      _output.write(object);
      return;
    }
    final text = '$object';
    _count(text);
    _output.write(text);
  }

  @override
  void writeln([Object? object = '']) {
    if (!_counting) {
      _output.writeln(object);
      return;
    }
    final text = '$object';
    _count(text);
    _count('\n');
    _output.writeln(text);
  }

  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) {
    if (!_counting) {
      _output.writeAll(objects, separator);
      return;
    }
    var first = true;
    for (final object in objects) {
      if (!first && separator.isNotEmpty) {
        _count(separator);
        _output.write(separator);
      }
      first = false;
      final text = '$object';
      _count(text);
      _output.write(text);
    }
  }

  @override
  void writeCharCode(int charCode) {
    if (!_counting) {
      _output.writeCharCode(charCode);
      return;
    }
    _count(String.fromCharCode(charCode));
    _output.writeCharCode(charCode);
  }

  @override
  void add(List<int> data) {
    if (_counting) _bytes += data.length;
    _output.add(data);
  }

  @override
  Encoding get encoding => _output.encoding;
  @override
  set encoding(Encoding value) => _output.encoding = value;
  @override
  void addError(Object error, [StackTrace? stackTrace]) =>
      _output.addError(error, stackTrace);
  @override
  Future<void> addStream(Stream<List<int>> stream) => _output.addStream(
        _counting
            ? stream.map((chunk) {
                if (_counting) _bytes += chunk.length;
                return chunk;
              })
            : stream,
      );
  @override
  Future<void> flush() => _output.flush();
  @override
  Future<void> close() => _output.close();
  @override
  Future<void> get done => _output.done;
}
