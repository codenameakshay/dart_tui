/// A minimal Dart VM service client for `dart_tui dev` and `dart_tui
/// devtools`: JSON-RPC 2.0 over a dart:io WebSocket, with only the calls that
/// a hot reload and the inspector need.
///
/// Internal. Not exported.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../ansi_state.dart' show stripAnsiSequences;

/// An error reply from the VM service.
final class RpcException implements Exception {
  /// Creates the error for the JSON-RPC [code] and [message].
  RpcException(this.code, this.message);

  /// The JSON-RPC error code, such as -32601 for an unknown method.
  final int code;

  /// The error message from the VM service.
  final String message;

  /// The method is not there, for example an extension not registered yet.
  bool get methodNotFound => code == -32601;

  @override
  String toString() => 'RpcException($code): $message';
}

/// The connection is closed, or closed before the reply came.
final class ServiceClosedException implements Exception {
  @override
  String toString() => 'The VM service connection closed.';
}

/// What a `reloadSources` call did.
sealed class ReloadResult {
  const ReloadResult();
}

/// The new code is live.
final class ReloadSuccess extends ReloadResult {
  /// Creates the result.
  const ReloadSuccess();
}

/// The code does not compile. The old code keeps running.
final class ReloadCompileError extends ReloadResult {
  /// Creates the result with the compiler's [message].
  const ReloadCompileError(this.message);

  /// The compiler output, one or more errors.
  final String message;
}

/// The code compiles, but the VM cannot swap it in, for example because a
/// class changed shape. Only a restart applies it.
final class ReloadRejected extends ReloadResult {
  /// Creates the result with the VM's [reason].
  const ReloadRejected(this.reason);

  /// Why the VM cannot swap the code in.
  final String reason;
}

/// The WebSocket URI for the VM service at [serviceUri], the HTTP URI from
/// `--write-service-info` or `Service.getInfo`.
Uri webSocketUri(Uri serviceUri) {
  final path =
      serviceUri.path.endsWith('/') ? serviceUri.path : '${serviceUri.path}/';
  return serviceUri.replace(
    scheme: serviceUri.scheme == 'https' ? 'wss' : 'ws',
    path: '${path}ws',
  );
}

/// An event that the app sent with `postEvent` from dart:developer.
typedef ExtensionEvent = ({String kind, Map<String, Object?> data});

/// A JSON-RPC client for one VM service connection.
final class VmServiceClient {
  /// Creates a client on [_socket]. A call that gets no reply within [timeout]
  /// fails.
  VmServiceClient(this._socket, {this.timeout = const Duration(seconds: 30)}) {
    _socket.listen(
      _onMessage,
      onError: (Object _) => _close(),
      onDone: _close,
      cancelOnError: true,
    );
  }

  /// Connects to the VM service at [serviceUri] (its HTTP or HTTPS URI).
  ///
  /// Calls time out after [timeout] (default 30 s). When [connectTimeout] is
  /// set, opening the socket throws [TimeoutException] after that time.
  static Future<VmServiceClient> connect(
    Uri serviceUri, {
    Duration timeout = const Duration(seconds: 30),
    Duration? connectTimeout,
  }) async {
    final url = '${webSocketUri(serviceUri)}';
    if (connectTimeout == null) {
      return VmServiceClient(await WebSocket.connect(url), timeout: timeout);
    }
    final http = HttpClient()..connectionTimeout = connectTimeout;
    var timedOut = false;
    try {
      final future = WebSocket.connect(url, customClient: http);
      final socket = await future.timeout(connectTimeout, onTimeout: () {
        timedOut = true;
        http.close(force: true);
        unawaited(future.then(
          (ws) => ws.close().catchError((Object _) {}),
          onError: (Object _) {},
        ));
        throw TimeoutException('connect timed out', connectTimeout);
      });
      return VmServiceClient(socket, timeout: timeout);
    } finally {
      if (!timedOut) http.close();
    }
  }

  /// How long a call waits for its reply before it throws
  /// [TimeoutException], for example when the app hangs.
  final Duration timeout;

  final WebSocket _socket;
  final Map<String, Completer<Object?>> _pending = {};
  final Completer<void> _done = Completer<void>();
  final StreamController<ExtensionEvent> _events =
      StreamController<ExtensionEvent>.broadcast();
  var _nextId = 0;

  /// Completes when the connection closes.
  Future<void> get done => _done.future;

  /// Whether the connection has closed.
  bool get isClosed => _done.isCompleted;

  /// Calls [method] and returns its `result`. Throws [RpcException] for an
  /// error reply, [ServiceClosedException] when the connection is closed or
  /// drops, and [TimeoutException] when no reply comes within [timeout].
  Future<Object?> call(String method,
      [Map<String, Object?> params = const {}]) {
    if (isClosed) return Future.error(ServiceClosedException());
    final id = '${++_nextId}';
    final reply = _pending[id] = Completer<Object?>();
    try {
      _socket.add(jsonEncode({
        'jsonrpc': '2.0',
        'id': id,
        'method': method,
        'params': params,
      }));
    } on Object catch (error, stackTrace) {
      _pending.remove(id);
      reply.completeError(error, stackTrace);
    }
    return reply.future.timeout(timeout, onTimeout: () {
      _pending.remove(id);
      throw TimeoutException('$method had no reply', timeout);
    });
  }

  /// The id of the isolate named `main`, or of the first one that is not a
  /// system isolate. Null when there is none.
  Future<String?> mainIsolateId() async {
    final vm = await call('getVM');
    if (vm is! Map) return null;
    final rawIsolates = vm['isolates'];
    if (rawIsolates is! List) return null;
    final isolates = [
      for (final isolate in rawIsolates)
        if (isolate is Map &&
            isolate['id'] is String &&
            isolate['isSystemIsolate'] != true)
          isolate,
    ];
    final main = isolates.where((isolate) => isolate['name'] == 'main');
    final chosen = main.isNotEmpty ? main.first : isolates.firstOrNull;
    return chosen?['id'] as String?;
  }

  /// Reloads the sources of [isolateId] and says what happened.
  Future<ReloadResult> reloadSources(String isolateId) async {
    final report = await call('reloadSources', {'isolateId': isolateId});
    if (report case {'success': true}) return const ReloadSuccess();
    final notices = [
      if (report case {'notices': final List<Object?> notices})
        for (final notice in notices)
          if (notice case {'message': final String message}) message,
    ];
    // With a terminal attached, the compiler colours its errors.
    final message = stripAnsiSequences(
      notices.isEmpty ? 'reload failed' : notices.join('\n'),
    );
    // The kernel compiler reports errors as `file:line:col: Error: ...`;
    // the VM's own refusals (class shape, enums, const classes) do not.
    if (RegExp(r'^.*:\d+:\d+: Error: ', multiLine: true).hasMatch(message)) {
      return ReloadCompileError(message);
    }
    return ReloadRejected(shortReason(message));
  }

  /// Calls the service extension [method] on [isolateId].
  Future<Object?> callExtension(
    String method,
    String isolateId, [
    Map<String, String> params = const {},
  ]) =>
      call(method, {'isolateId': isolateId, ...params});

  /// The events of the `Extension` stream, once [streamListen] asked for
  /// them. Ends when the connection closes.
  Stream<ExtensionEvent> get extensionEvents => _events.stream;

  /// Subscribes this connection to the VM service stream [streamId], such as
  /// `Extension`.
  Future<void> streamListen(String streamId) =>
      call('streamListen', {'streamId': streamId});

  /// Closes the connection. Closing it again does nothing.
  Future<void> close() async {
    try {
      await _socket.close();
    } on Object {
      // Already closed or broken.
    } finally {
      _close();
    }
  }

  void _onMessage(Object? data) {
    if (data is! String) return;
    final Object? message;
    try {
      message = jsonDecode(data);
    } on FormatException {
      return;
    }
    if (message
        case {
          'method': 'streamNotify',
          'params': {
            'event': {
              'extensionKind': final String kind,
              'extensionData': final Map<String, Object?> data,
            },
          },
        } when !_events.isClosed) {
      _events.add((kind: kind, data: data));
      return;
    }
    if (message is! Map || message['id'] == null) return; // another event
    final reply = _pending.remove('${message['id']}');
    if (reply == null) return;
    if (message['error'] case final Map<Object?, Object?> error) {
      final code = error['code'];
      reply.completeError(RpcException(
        code is int ? code : 0,
        '${error['message'] ?? 'unknown error'}',
      ));
    } else {
      reply.complete(message['result']);
    }
  }

  void _close() {
    if (_done.isCompleted) return;
    _done.complete();
    unawaited(_events.close());
    final pending = [..._pending.values];
    _pending.clear();
    for (final reply in pending) {
      reply.completeError(ServiceClosedException());
    }
  }
}

/// The first line of a VM reload refusal, without the library URI it names:
/// `Const class cannot remove fields: Library:'file:///…' Class: Pt` becomes
/// `Const class cannot remove fields (Pt)`.
String shortReason(String message) {
  final line = message.split('\n').first;
  final match =
      RegExp(r"^(.*?):? Library:'[^']*'(?: Class: (\S+))?").firstMatch(
    line,
  );
  if (match == null) return line;
  final name = match[2];
  return name == null ? match[1]! : '${match[1]} ($name)';
}
