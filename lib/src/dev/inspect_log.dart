/// What `dart_tui devtools` knows about the app: the parsed events, bounded,
/// and the state of the connection.
///
/// Everything that comes from the app is cleaned here, so nothing after this
/// file can send the app's escape codes to the inspector's terminal.
///
/// Internal. Not exported.
library;

import 'dart:collection';

/// The lists of the inspector.
enum LogTab { messages, commands, frames }

/// One row of a list.
final class LogEntry {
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

  final LogTab tab;
  final DateTime at;

  /// The row without its time: `KeyPressMsg enter`.
  final String title;

  /// How long the update, the command or the render took; null when it does
  /// not apply.
  final int? micros;

  /// A failed command, or a frame that took longer than 16 ms.
  final bool warn;

  /// A message's id, and for a command the id of the message that caused it.
  final String? id;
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
  connecting('connecting'),
  starting('waiting for the app to start'),
  noProgram('waiting for a Program (the app needs dart_tui 3.4.0 or later)'),
  connected('connected'),
  busy('the app does not answer'),
  ended('the app ended; waiting for dart_tui dev'),
  unreachable('cannot reach the app; start dart_tui dev again');

  const LinkState(this.text);
  final String text;
}

/// The history of a `dart_tui devtools` session, across restarts of the app.
final class InspectLog {
  /// [limit] is how many entries each list keeps; older ones go first.
  InspectLog({this.limit = 2000}) {
    RangeError.checkNotNegative(limit, 'limit');
  }

  final int limit;
  final Map<LogTab, ListQueue<LogEntry>> _entries = {
    for (final tab in LogTab.values) tab: ListQueue<LogEntry>(),
  };

  LinkState state = LinkState.connecting;

  /// The model types of the running programs, or null before the first
  /// answer.
  String? app;

  /// Events that the app did not send because there were too many.
  int dropped = 0;

  List<LogEntry> entries(LogTab tab) => _entries[tab]!.toList();

  void add(LogEntry entry) {
    final list = _entries[entry.tab]!..add(entry);
    while (list.length > limit) {
      list.removeFirst();
    }
  }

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

/// Like [cleanLine], but keeps the line breaks.
String cleanText(String text) => _stripTerminalSequences(text)
    .replaceAll('\r\n', '\n')
    .replaceAll(_lineSeparators, '\n')
    .replaceAll('\t', '  ')
    .replaceAllMapped(_controls, (match) => match[0] == '\n' ? '\n' : '')
    .replaceAll(_bidi, '');

/// Strips 7-bit (`ESC`) and 8-bit (`C1`) ECMA-48 escape sequences, including
/// CSI, OSC, DCS, SOS, PM, APC, SS3, nF and 2-byte sequences, as well as
/// clipped or aborted ones.
String _stripTerminalSequences(String text) {
  var first = -1;
  for (var i = 0; i < text.length; i++) {
    final unit = text.codeUnitAt(i);
    if (unit == 0x1b || (unit >= 0x80 && unit <= 0x9f)) {
      first = i;
      break;
    }
  }
  if (first < 0) return text;

  final out = StringBuffer()..write(text.substring(0, first));
  var i = first;
  while (i < text.length) {
    final unit = text.codeUnitAt(i);
    if (unit == 0x1b) {
      if (i + 1 >= text.length) {
        i++;
      } else {
        final next = text.codeUnitAt(i + 1);
        switch (next) {
          case 0x5b: // '[' CSI
            i = _skipCsi(text, i + 2);
          case 0x5d: // ']' OSC
            i = _skipString(text, i + 2, allowBel: true);
          case 0x50 || 0x58 || 0x5e || 0x5f: // DCS, SOS, PM, APC
            i = _skipString(text, i + 2, allowBel: false);
          case 0x4f: // 'O' SS3
            i = _skipSs3(text, i + 2);
          default:
            if (next >= 0x20 && next <= 0x2f) {
              var j = i + 1;
              while (j < text.length) {
                final c = text.codeUnitAt(j);
                if (c >= 0x20 && c <= 0x2f) {
                  j++;
                } else {
                  break;
                }
              }
              if (j < text.length) {
                final c = text.codeUnitAt(j);
                if (c >= 0x30 && c <= 0x7e) j++;
              }
              i = j;
            } else if (next >= 0x30 && next <= 0x7e) {
              i += 2;
            } else {
              i++;
            }
        }
      }
    } else if (unit == 0x9b) {
      i = _skipCsi(text, i + 1);
    } else if (unit == 0x9d) {
      i = _skipString(text, i + 1, allowBel: true);
    } else if (unit == 0x90 || unit == 0x98 || unit == 0x9e || unit == 0x9f) {
      i = _skipString(text, i + 1, allowBel: false);
    } else if (unit == 0x8f) {
      i = _skipSs3(text, i + 1);
    } else {
      out.writeCharCode(unit);
      i++;
    }
  }
  return out.toString();
}

int _skipCsi(String text, int start) {
  var j = start;
  while (j < text.length) {
    final u = text.codeUnitAt(j);
    if (u >= 0x30 && u <= 0x3f) {
      j++;
    } else {
      break;
    }
  }
  while (j < text.length) {
    final u = text.codeUnitAt(j);
    if (u >= 0x20 && u <= 0x2f) {
      j++;
    } else {
      break;
    }
  }
  if (j < text.length) {
    final u = text.codeUnitAt(j);
    if (u >= 0x40 && u <= 0x7e) j++;
  }
  return j;
}

int _skipString(String text, int start, {required bool allowBel}) {
  var j = start;
  while (j < text.length) {
    final u = text.codeUnitAt(j);
    if (allowBel && u == 0x07) return j + 1;
    if (u == 0x9c) return j + 1;
    if (u == 0x1b) {
      if (j + 1 < text.length && text.codeUnitAt(j + 1) == 0x5c) {
        return j + 2;
      }
      return j;
    }
    if (u == 0x18 || u == 0x1a) return j;
    j++;
  }
  return j;
}

int _skipSs3(String text, int start) {
  if (start < text.length) {
    final u = text.codeUnitAt(start);
    if (u >= 0x20 && u <= 0x7e) return start + 1;
  }
  return start;
}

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
