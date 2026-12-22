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
  });

  static void _nothing(List<LogEntry> added) {}

  final InspectLog log;
  final String root;
  final Uri? uri;

  /// Ask the app for the text it otherwise hides.
  final bool raw;

  /// Called after each change to [log], with the new entries, if any.
  void Function(List<LogEntry> added) onChange;

  /// How long the app may refuse connections before the link says so. It
  /// keeps trying after that.
  final Duration patience;

  /// The same for an app that `dart_tui dev` says is starting.
  final Duration startPatience;

  /// Tells this inspector from others that watch the same app.
  late final String _client =
      '$pid-${DateTime.now().microsecondsSinceEpoch}-${identityHashCode(this)}';

  VmServiceClient? _vm;
  bool _closed = false;
  Completer<void>? _wake;
  Future<void>? _running;

  /// Starts, and returns at once.
  void start() => _running ??= _run();

  Future<void> _run() async {
    final failing = Stopwatch();
    Object? waitingFor;
    void fail(Duration patience, LinkState state) {
      failing.start();
      _state(failing.elapsed < patience ? state : LinkState.unreachable);
    }

    while (!_closed) {
      final file = uri == null ? readServiceFile(root) : null;
      final target = uri ?? file?.uri;
      // Each address, and each start, gets the whole patience.
      final now = target ?? file?.session;
      if (now != waitingFor) failing.reset();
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
        ).timeout(const Duration(seconds: 5));
      } on Object {
        // Refused, or the address is not a VM service.
        if (!_closed) fail(patience, LinkState.connecting);
        await _sleep(const Duration(milliseconds: 200));
        continue;
      }
      waitingFor = null;
      _vm = client;
      try {
        if (!_closed) await _watch(client);
      } on Object {
        // The connection dropped. The next round finds out why.
      }
      _vm = null;
      await client.close();
      if (!_closed) _state(LinkState.connecting);
    }
  }

  /// Keeps the event stream of [client]'s app on until the connection closes.
  Future<void> _watch(VmServiceClient client) async {
    unawaited(client.done.then((_) => _wakeUp()));
    // The Dart Development Service replays old events to a new listener.
    // Only those of the app's current stream count.
    Object? run;
    client.extensionEvents.listen((event) {
      if (event.kind != 'dart_tui.inspect' || _closed) return;
      if (run != null && event.data['run'] == run) {
        onChange(log.addBatch(event.data));
      }
    });
    await client.streamListen('Extension');
    var noted = false;
    while (!client.isClosed && !_closed) {
      var next = const Duration(milliseconds: 200);
      try {
        final answer =
            await _call(client, 'ext.dart_tui.inspect', {'on': 'true'});
        if (answer != null) {
          final lease = answer['leaseMs'];
          next = Duration(milliseconds: lease is int ? lease ~/ 3 : 3000);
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
          if (app != log.app) {
            log.app = app;
            onChange(const []);
          }
          _state(LinkState.connected);
        }
      } on TimeoutException {
        _state(LinkState.busy);
      } on RpcException {
        // No Program has run yet, or the app's dart_tui has no inspector.
        _state(LinkState.noProgram);
      }
      await _sleep(next);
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
    final client = _vm;
    if (client != null) {
      try {
        await _call(client, 'ext.dart_tui.inspect', {'on': 'false'})
            .timeout(const Duration(seconds: 1));
      } on Object {
        // The lease ends the stream then.
      }
      await client.close();
    }
    _wakeUp();
    // A pending connect can still take its timeout; do not wait for it.
  }
}
