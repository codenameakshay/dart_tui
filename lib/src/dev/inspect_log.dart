/// What `dart_tui devtools` knows about the app: the parsed events, bounded,
/// and the state of the connection.
///
/// Everything that comes from the app is cleaned here, so nothing after this
/// file can send the app's escape codes to the inspector's terminal.
///
/// Internal. Not exported.
library;

import 'dart:collection';

import '../ansi_state.dart' show stripAnsiSequences;

/// The lists of the inspector.
enum LogTab {
  /// Messages seen by the app, plus program and connection markers.
  messages,

  /// Commands that the app ran.
  commands,

  /// Rendered frames.
  frames
}

/// One row of a list.
final class LogEntry {
  /// Creates an entry for [tab], at the time [at].
  LogEntry({
    required this.tab,
    required this.at,
    required this.title,
    this.micros,
    this.warn = false,
    this.id,
    this.causeId,
    this.outcome,
    this.fields = const [],
  });

  /// The list the entry belongs to.
  final LogTab tab;

  /// When the event happened.
  final DateTime at;

  /// The row without its time: `KeyPressMsg enter`.
  final String title;

  /// How long the update, command or render took, in microseconds; null when
  /// it does not apply.
  final int? micros;

  /// A failed command, or a frame that took longer than 16 ms.
  final bool warn;

  /// A message's id, or null for other entries.
  final String? id;

  /// The id of the message that caused this command, or null.
  final String? causeId;

  /// The result or error of a command; null for other entries.
  final String? outcome;

  /// Name and value lines for the detail view.
  final List<(String, String)> fields;

  /// What the filter searches.
  late final String searchText = title.toLowerCase();
}

/// The state of the connection to the app.
enum LinkState {
  /// Looking for the app.
  connecting('connecting'),

  /// The app has not started yet.
  starting('waiting for the app to start'),

  /// The app runs, but no Program has registered the inspector extension.
  noProgram('waiting for a Program (the app needs dart_tui 3.6.0 or later)'),

  /// Events are arriving.
  connected('connected'),

  /// Connected, but the app does not answer.
  busy('the app does not answer'),

  /// The app stopped. The link waits for `dart_tui dev` to run again.
  ended('the app ended; waiting for dart_tui dev'),

  /// The app cannot be reached. The link keeps trying.
  unreachable('cannot reach the app; start dart_tui dev again');

  /// Creates a state with its [text] for the inspector.
  const LinkState(this.text);

  /// The text the inspector shows for this state.
  final String text;
}

/// The history of a `dart_tui devtools` session, across restarts of the app.
final class InspectLog {
  /// Creates a log where each list keeps up to [limit] entries (default
  /// 2000), dropping the oldest first. Throws [RangeError] if [limit] is
  /// negative.
  InspectLog({this.limit = 2000}) {
    RangeError.checkNotNegative(limit, 'limit');
  }

  /// How many entries each list keeps; the oldest go first.
  final int limit;
  final Map<LogTab, ListQueue<LogEntry>> _entries = {
    for (final tab in LogTab.values) tab: ListQueue<LogEntry>(),
  };

  /// The state of the connection to the app.
  LinkState state = LinkState.connecting;

  /// The model types of the running programs, or null before the first
  /// answer.
  String? app;

  /// Events that the app did not send because there were too many.
  int dropped = 0;

  /// The entries of [tab], oldest first.
  List<LogEntry> entries(LogTab tab) => _entries[tab]!.toList();

  /// Adds [entry] to its list, and drops the oldest entries past [limit].
  void add(LogEntry entry) {
    final list = _entries[entry.tab]!..add(entry);
    while (list.length > limit) {
      list.removeFirst();
    }
  }

  /// Empties every list, and resets [dropped].
  void clear() {
    dropped = 0;
    for (final list in _entries.values) {
      list.clear();
    }
  }

  /// Adds the events of one `dart_tui.inspect` post and returns them. What it
  /// cannot read, for example from another dart_tui version, it skips.
  List<LogEntry> addBatch(Map<String, Object?> data) {
    final run = data['run'];
    if (data['dropped'] case final int count when count > 0) dropped += count;
    final added = [
      if (data['events'] case final List<Object?> events)
        for (final event in events)
          if (event is Map<String, Object?>)
            if (parseEvent(event, run: '$run') case final entry?) entry,
    ];
    added.forEach(add);
    return added;
  }
}

/// The entry for one [event] map, or null when it is not one. Message ids
/// start again in each [run] of the app, so they are kept with it.
LogEntry? parseEvent(Map<String, Object?> event, {String run = ''}) {
  final at = event['at'];
  if (at is! int) return null;
  final DateTime time;
  try {
    time = DateTime.fromMicrosecondsSinceEpoch(at);
  } on ArgumentError {
    return null;
  }
  String text(String key) => switch (event[key]) {
        final String value => cleanLine(value),
        _ => '',
      };
  int? number(String key) => switch (event[key]) {
        final int value when value >= 0 => value,
        _ => null,
      };
  String? id(String key) => switch (event[key]) {
        final int value => '$run/$value',
        _ => null,
      };
  final micros = number('us');
  final program = ('Program', '${number('program') ?? '?'}');
  final when = ('Time', formatTime(time));

  switch (event['kind']) {
    case 'program':
      final started = event['what'] == 'start';
      return LogEntry(
        tab: LogTab.messages,
        at: time,
        title: '── program ${started ? 'started' : 'stopped'}: '
            '${text('type')} ──',
        fields: [when, program, ('Model', text('type'))],
      );
    case 'msg':
      final filter = text('filter');
      final summary = '${text('type')} ${text('text')}'.trim();
      return LogEntry(
        tab: LogTab.messages,
        at: time,
        micros: micros,
        id: id('id'),
        title: filter.isEmpty ? summary : '$summary (filter: $filter)',
        fields: [
          ('Message', text('type')),
          if (text('text').isNotEmpty) ('Value', text('text')),
          if (filter.isNotEmpty) ('Filter', filter),
          (
            'Update',
            micros == null
                ? 'not called: the filter or the runtime handled it'
                : formatMicros(micros)
          ),
          when,
          program,
        ],
      );
    case 'cmd':
      final error = text('error');
      final result = text('result');
      final outcome = error.isNotEmpty
          ? 'error: $error'
          : result.isEmpty
              ? 'no message'
              : result;
      final cause = text('by');
      return LogEntry(
        tab: LogTab.commands,
        at: time,
        micros: micros,
        warn: error.isNotEmpty,
        causeId: id('byId'),
        outcome: outcome,
        title: '${cause.isEmpty ? '?' : cause} → $outcome',
        fields: [
          (
            'Caused by',
            cause.isEmpty ? 'a message from before devtools connected' : cause
          ),
          (error.isEmpty ? 'Result' : 'Error', error.isEmpty ? outcome : error),
          if (micros != null) ('Took', formatMicros(micros)),
          ('Ended', formatTime(time)),
          program,
        ],
      );
    case 'frame':
      final view = number('viewUs') ?? 0;
      final bytes = number('bytes') ?? 0;
      return LogEntry(
        tab: LogTab.frames,
        at: time,
        micros: micros,
        warn: view + (micros ?? 0) > 16000,
        title: 'view ${formatMicros(view)} · ${formatBytes(bytes)}',
        fields: [
          ('view()', formatMicros(view)),
          if (micros != null) ('Render', formatMicros(micros)),
          ('Written', formatBytes(bytes)),
          when,
          program,
        ],
      );
  }
  return null;
}

final _controls = RegExp(r'[\x00-\x1f\x7f-\x9f]');

final _lineSeparators = RegExp('[\u2028\u2029]');

/// Characters that change the direction or order of the text around them.
final _bidi = RegExp('[\u200e\u200f\u061c\u202a-\u202e\u2066-\u2069]');

/// [text] from the app, safe to draw as part of one line: no escape codes,
/// control characters or text-direction controls. Line breaks become spaces.
String cleanLine(String text) => cleanText(text).replaceAll('\n', ' ');

/// Like [cleanLine], but keeps the line breaks. A sequence that is cut off or
/// uses 8-bit codes can leave its printable part, which is harmless: without
/// a control character no terminal reads it as a command.
String cleanText(String text) => stripAnsiSequences(text)
    .replaceAll('\r\n', '\n')
    .replaceAll(_lineSeparators, '\n')
    .replaceAll('\t', '  ')
    .replaceAllMapped(_controls, (match) => match[0] == '\n' ? '\n' : '')
    .replaceAll(_bidi, '');

/// `14:03:09.123`.
String formatTime(DateTime time) {
  String pad(int value, [int width = 2]) => '$value'.padLeft(width, '0');
  return '${pad(time.hour)}:${pad(time.minute)}:${pad(time.second)}'
      '.${pad(time.millisecond, 3)}';
}

/// `740 µs`, `12.3 ms` or `4.2 s`.
String formatMicros(int micros) => micros < 1000
    ? '$micros µs'
    : micros < 1000000
        ? '${(micros / 1000).toStringAsFixed(1)} ms'
        : '${(micros / 1000000).toStringAsFixed(1)} s';

/// `512 B` or `3.4 kB`.
String formatBytes(int bytes) =>
    bytes < 1000 ? '$bytes B' : '${(bytes / 1000).toStringAsFixed(1)} kB';
