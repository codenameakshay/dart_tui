/// The connection from `dart_tui devtools` to the app's VM service.
///
/// Internal. Not exported.
library;

import 'dart:async';
import 'dart:io';

import 'inspect_log.dart';
import 'service_file.dart';
import 'vm_service_client.dart';

/// Finds the app, keeps its event stream on and reconnects when it restarts.
final class InspectorLink {
  /// Watches the app that `dart_tui dev` runs in [root], or the one at [uri].
  InspectorLink({
    required this.log,
    this.root = '.',
    this.uri,
    this.raw = false,
    this.onChange = _nothing,
    this.patience = const Duration(seconds: 3),
    this.startPatience = const Duration(seconds: 60),
    this.readFile = readServiceFile,
  });

  static void _nothing(List<LogEntry> added) {}

  /// Receives the app's events, and holds its state and app information.
  final InspectLog log;

  /// The project directory to find the app in. Not read when [uri] is set.
  final String root;

  /// The app's VM service URI, or null to find the app from [root].
  final Uri? uri;

  /// Ask the app for the text it otherwise hides.
  final bool raw;

  /// Called after each change to [log], with the new event entries (empty
  /// for state changes and connection markers).
  void Function(List<LogEntry> added) onChange;

  /// How long connecting may fail before [InspectLog.state] becomes
  /// [LinkState.unreachable] (default 3 s). The link keeps trying after that.
  final Duration patience;

  /// Like [patience], for an app that `dart_tui dev` says is starting
  /// (default 60 s).
  final Duration startPatience;

  /// Reads the service file; tests give their own.
  final ServiceFile? Function(String root) readFile;

  /// How many reads in a row must miss the service file before the app counts
  /// as ended. One can miss it while `dart_tui dev` replaces the file.
  static const _missesToEnd = 3;

  /// Tells this inspector from others that watch the same app.
  late final String _client =
      '$pid-${DateTime.now().microsecondsSinceEpoch}-${identityHashCode(this)}';

  VmServiceClient? _vm;
  bool _closed = false;
  Completer<void>? _wake;
  Completer<void>? _watchDone;
  Future<void>? _running;

  String get _eventKind => raw ? 'dart_tui.inspect.raw' : 'dart_tui.inspect';

  /// Starts, and returns at once.
  void start() => _running ??= _run();

  Future<void> _run() async {
    final failing = Stopwatch();
    Object? waitingFor;
    var misses = 0;
    void fail(Duration patience, LinkState state) {
      failing.start();
      _state(failing.elapsed < patience ? state : LinkState.unreachable);
    }

    while (!_closed) {
      final file = uri == null ? readFile(root) : null;
      if (uri == null && file == null) {
        if (misses < _missesToEnd) misses++;
        if (misses < _missesToEnd) {
          await _sleep(const Duration(milliseconds: 200));
          continue;
        }
      } else {
        misses = 0;
      }
      final target = uri ?? file?.uri;
      // Each address, and each start, gets the whole patience.
      final now = target ?? file?.session;
      if (now != waitingFor) {
        failing
          ..stop()
          ..reset();
      }
      waitingFor = now;
      if (target == null) {
        if (file == null) {
          _state(LinkState.ended);
        } else {
          fail(startPatience, LinkState.starting);
        }
        await _sleep(const Duration(milliseconds: 200));
        continue;
      }
      final VmServiceClient client;
      try {
        client = await VmServiceClient.connect(
          target,
          timeout: const Duration(seconds: 5),
          connectTimeout: const Duration(seconds: 5),
        );
      } on Object {
        // Refused, or the address is not a VM service.
        if (!_closed) fail(patience, LinkState.connecting);
        await _sleep(const Duration(milliseconds: 200));
        continue;
      }
      if (_closed) {
        await client.close();
        break;
      }
      _vm = client;
      final watchDone = _watchDone = Completer<void>();
      var connected = false;
      try {
        connected = await _watch(client);
      } on Object {
        // The connection dropped. The next round finds out why.
      } finally {
        _vm = null;
        await client.close();
        if (identical(_watchDone, watchDone)) _watchDone = null;
        watchDone.complete();
      }
      if (connected) {
        waitingFor = null;
        failing
          ..stop()
          ..reset();
        if (!_closed) _state(LinkState.connecting);
      } else if (!_closed) {
        fail(patience, LinkState.connecting);
        await _sleep(const Duration(milliseconds: 200));
      }
    }
  }

  /// Keeps the event stream of [client]'s app on until the connection closes.
  /// Returns whether the inspector reached [LinkState.connected].
  Future<bool> _watch(VmServiceClient client) async {
    unawaited(client.done.then((_) => _wakeUp()));
    // The Dart Development Service replays old events to a new listener.
    // Only those of the app's current stream count.
    Object? run;
    final early = <Map<String, Object?>>[];
    final sub = client.extensionEvents.listen((event) {
      if (event.kind != _eventKind || _closed) return;
      if (run == null) {
        if (early.length == 32) early.removeAt(0);
        early.add(event.data);
        return;
      }
      if (event.data['run'] == run) {
        onChange(log.addBatch(event.data));
      }
    });
    var noted = false;
    try {
      await client.streamListen('Extension');
      while (!client.isClosed && !_closed) {
        var next = const Duration(milliseconds: 200);
        try {
          final answer =
              await _call(client, 'ext.dart_tui.inspect', {'on': 'true'});
          if (_closed) break;
          if (answer == null) {
            _state(LinkState.noProgram);
          } else {
            final lease = answer['leaseMs'];
            final ms =
                lease is int ? (lease ~/ 3).clamp(10, 60000).toInt() : 3000;
            next = Duration(milliseconds: ms);
            run = answer['run'];
            final app = _types(answer);
            if (!noted) {
              // Separates the runs of the app in the history.
              noted = true;
              log.add(LogEntry(
                tab: LogTab.messages,
                at: DateTime.now(),
                title: '── connected${app.isEmpty ? '' : ': $app'} ──',
                fields: [('Model', app)],
              ));
            }
            final wasConnected = log.state == LinkState.connected;
            final appChanged = app != log.app;
            log.app = app;
            _state(LinkState.connected);
            if (wasConnected && appChanged && !_closed) {
              onChange(const []);
            }
            if (run != null && early.isNotEmpty) {
              final pending = List<Map<String, Object?>>.of(early);
              early.clear();
              for (final batch in pending) {
                if (_closed) break;
                if (batch['run'] == run) {
                  onChange(log.addBatch(batch));
                }
              }
            }
          }
        } on TimeoutException {
          _state(LinkState.busy);
        } on RpcException catch (error) {
          if (error.methodNotFound) {
            // No Program has run yet, or the app's dart_tui has no inspector.
            _state(LinkState.noProgram);
          } else if (!noted) {
            rethrow;
          }
        }
        if (!client.isClosed && !_closed) await _sleep(next);
      }
      return noted;
    } finally {
      unawaited(sub.cancel());
      if (_closed && !client.isClosed) {
        try {
          await _call(client, 'ext.dart_tui.inspect', {'on': 'false'})
              .timeout(const Duration(seconds: 1));
        } on Object {
          // The lease ends the stream then.
        }
      }
    }
  }

  Future<Map<String, Object?>?> _call(
    VmServiceClient client,
    String method,
    Map<String, String> params,
  ) async {
    final isolate = await client.mainIsolateId();
    if (isolate == null) return null;
    final answer = await client.callExtension(method, isolate, {
      'client': _client,
      if (raw) 'raw': 'true',
      ...params,
    });
    return answer is Map<String, Object?> ? answer : null;
  }

  /// The running programs' models, as (type, text) pairs; the text is null
  /// without [raw]. Null when the app does not answer.
  Future<List<(String, String?)>?> models() async {
    final client = _vm;
    if (client == null) return null;
    try {
      final answer = await _call(client, 'ext.dart_tui.model', const {});
      if (answer == null) return null;
      return [
        for (final program in _programs(answer))
          (
            cleanLine('${program['type']}'),
            switch (program['text']) {
              final String text => cleanText(text),
              _ => null,
            }
          ),
      ];
    } on Object {
      return null;
    }
  }

  static Iterable<Map<String, Object?>> _programs(
          Map<String, Object?>? answer) =>
      switch (answer?['programs']) {
        final List<Object?> programs =>
          programs.whereType<Map<String, Object?>>(),
        _ => const [],
      };

  static String _types(Map<String, Object?> answer) => [
        for (final program in _programs(answer))
          cleanLine('${program['type']}'),
      ].join(', ');

  void _state(LinkState state) {
    if (log.state == state || _closed) return;
    log.state = state;
    onChange(const []);
  }

  Future<void> _sleep(Duration duration) async {
    if (_closed || (_vm?.isClosed ?? false)) return;
    final wake = _wake = Completer<void>();
    final timer = Timer(duration, _wakeUp);
    await wake.future;
    timer.cancel();
  }

  void _wakeUp() {
    final wake = _wake;
    if (wake != null && !wake.isCompleted) wake.complete();
  }

  /// Turns this inspector's event stream off and disconnects.
  Future<void> close() async {
    _closed = true;
    _wakeUp();
    final watch = _watchDone;
    if (watch != null) {
      try {
        await watch.future.timeout(const Duration(seconds: 1));
      } on TimeoutException {
        await _vm?.close();
        try {
          await watch.future.timeout(const Duration(milliseconds: 200));
        } on Object {
          // Best effort.
        }
      }
    }
    await _vm?.close();
  }
}
