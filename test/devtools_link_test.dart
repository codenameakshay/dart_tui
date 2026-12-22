// `dart_tui devtools`: the service file, the connection and the command,
// against a fake VM service. tool/pty_dev_test.py runs it on a real app.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:args/command_runner.dart' show UsageException;
import 'package:dart_tui/cli.dart' show Logger;
import 'package:dart_tui/src/create/create.dart';
import 'package:dart_tui/src/dev/devtools.dart';
import 'package:dart_tui/src/dev/inspect_log.dart';
import 'package:dart_tui/src/dev/inspector_link.dart';
import 'package:dart_tui/src/dev/service_file.dart';
import 'package:dart_tui/testing.dart';
import 'package:test/test.dart';

/// An app with the inspector extensions.
final class _FakeApp {
  _FakeApp._(this._server);

  static Future<_FakeApp> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final app = _FakeApp._(server);
    server.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      app._sockets.add(socket);
      socket.listen((data) => app._answer(socket, data as String));
    });
    return app;
  }

  final HttpServer _server;
  final List<WebSocket> _sockets = [];

  /// Each call as (method, params).
  final List<(String, Map<String, Object?>)> calls = [];
  bool _closing = false;
  bool hasProgram = true;
  int leaseMs = 90;

  Uri get uri => Uri.parse('http://127.0.0.1:${_server.port}/token=/');

  List<Map<String, Object?>> inspects(String on) => [
        for (final (method, params) in calls)
          if (method == 'ext.dart_tui.inspect' && params['on'] == on) params,
      ];

  void _answer(WebSocket socket, String data) {
    if (_closing) return;
    final message = jsonDecode(data) as Map<String, Object?>;
    final method = message['method']! as String;
    calls.add((method, message['params']! as Map<String, Object?>));
    final raw = calls.last.$2['raw'] == 'true';
    final Object? result = switch (method) {
      'getVM' => {
          'isolates': [
            {'id': 'isolates/1', 'name': 'main'},
          ],
        },
      'streamListen' => {'type': 'Success'},
      _ when !hasProgram => null,
      'ext.dart_tui.inspect' => {
          'version': 1,
          'run': 1,
          'leaseMs': leaseMs,
          'programs': [
            {'id': 1, 'type': 'App\x1b[31m'},
          ],
        },
      'ext.dart_tui.model' => {
          'programs': [
            {'id': 1, 'type': 'App', if (raw) 'text': 'App(\x1b[2Jx)'},
          ],
        },
      _ => null,
    };
    socket.add(jsonEncode({
      'jsonrpc': '2.0',
      'id': message['id'],
      if (result == null)
        'error': {'code': -32601, 'message': 'Method not found'}
      else
        'result': result,
    }));
  }

  void post(Map<String, Object?> data, {String kind = 'dart_tui.inspect'}) {
    for (final socket in _sockets) {
      socket.add(jsonEncode({
        'jsonrpc': '2.0',
        'method': 'streamNotify',
        'params': {
          'streamId': 'Extension',
          'event': {
            'type': 'Event',
            'kind': 'Extension',
            'extensionKind': kind,
            'extensionData': data,
          },
        },
      }));
    }
  }

  void postMsg(String type, {int run = 1}) => post({
        'version': 1,
        'run': run,
        'dropped': 0,
        'events': [
          {
            'kind': 'msg',
            'at': 0,
            'program': 1,
            'id': 1,
            'type': type,
            'text': '',
          },
        ],
      });

  Future<void> close() async {
    _closing = true;
    for (final socket in _sockets) {
      await socket.close();
    }
    await _server.close(force: true);
  }
}

void main() {
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('dart_tui_devtools');
    addTearDown(() => dir.deleteSync(recursive: true));
  });

  Future<void> until(bool Function() test, [Object? Function()? why]) async {
    for (var i = 0; i < 1000 && !test(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(test(), isTrue, reason: '${why?.call()}');
  }

  /// The messages of the app, without the "connected" separators.
  List<String> messages(InspectLog log) => [
        for (final entry in log.entries(LogTab.messages))
          if (!entry.title.startsWith('──')) entry.title,
      ];

  void writeRaw(String text) => File(serviceFilePath(dir.path))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  Future<_FakeApp> fakeApp() async {
    final app = await _FakeApp.start();
    addTearDown(app.close);
    return app;
  }

  group('service file', () {
    test('is private, replaced in place and deleted at the end', () async {
      final writer = ServiceFileWriter(dir.path);
      final file = File(serviceFilePath(dir.path));
      await writer.write(null);
      expect(readServiceFile(dir.path)!.uri, isNull);
      await writer.write(Uri.parse('http://127.0.0.1:1/t=/'));
      expect(
          readServiceFile(dir.path)!.uri, Uri.parse('http://127.0.0.1:1/t=/'));
      if (!Platform.isWindows) {
        expect(file.statSync().modeString(), 'rw-------');
      }
      expect(file.parent.listSync(), hasLength(1), reason: 'no temp files');
      await writer.close();
      expect(file.existsSync(), isFalse);
      await writer.write(null);
      expect(file.existsSync(), isFalse, reason: 'closed');
    });

    test('a write that is still running at close leaves no file', () async {
      final writer = ServiceFileWriter(dir.path);
      unawaited(writer.write(Uri.parse('http://127.0.0.1:1/')));
      await Future<void>.delayed(Duration.zero); // it runs chmod now
      await writer.close();
      expect(File(serviceFilePath(dir.path)).parent.listSync(), isEmpty);
    });

    test("the first of two sessions does not delete the second's file",
        () async {
      final first = ServiceFileWriter(dir.path);
      final second = ServiceFileWriter(dir.path);
      await first.write(Uri.parse('http://127.0.0.1:1/'));
      await second.write(Uri.parse('http://127.0.0.1:2/'));
      await first.close();
      expect(readServiceFile(dir.path)!.uri!.port, 2);
      await second.close();
      expect(readServiceFile(dir.path), isNull);
    });

    test('a directory that cannot be written is ignored', () async {
      File('${dir.path}/.dart_tool').writeAsStringSync('in the way');
      final writer = ServiceFileWriter(dir.path);
      await writer.write(null);
      await writer.close();
    });

    test('only valid files with a loopback address count', () {
      expect(readServiceFile(dir.path), isNull);
      for (final text in [
        '',
        '[]',
        '{"session": "x"}',
        '{"session": "x", "uri": 3}',
        '{"session": "x", "uri": "http://example.com:80/"}',
        '{"session": "x", "uri": "file:///etc/passwd"}',
      ]) {
        writeRaw(text);
        expect(readServiceFile(dir.path), isNull, reason: text);
      }
    });
  });

  group('link', () {
    (InspectorLink, InspectLog) link({Uri? uri, bool raw = false}) {
      final log = InspectLog();
      final link = InspectorLink(
        log: log,
        root: dir.path,
        uri: uri,
        raw: raw,
        patience: const Duration(milliseconds: 300),
        startPatience: const Duration(milliseconds: 600),
      );
      addTearDown(link.close);
      return (link, log);
    }

    test('connects, renews, reads events, and says goodbye', () async {
      final app = await fakeApp();
      final (inspector, log) = link(uri: app.uri);
      inspector.start();
      await until(() => log.state == LinkState.connected);
      expect(log.app, 'App');
      await until(() => app.inspects('true').length >= 3);
      expect(app.inspects('true').first, isNot(contains('raw')));
      app.post({'events': <Object?>[]}, kind: 'Flutter.Frame');
      app.postMsg('OldMsg', run: 0); // replayed from an earlier stream
      app.postMsg('HelloMsg');
      await until(() => messages(log).isNotEmpty);
      expect(messages(log), ['HelloMsg']);
      expect(await inspector.models(), [('App', null)]);
      await inspector.close();
      expect(app.inspects('false').single['client'],
          app.inspects('true').first['client']);
    });

    test('raw asks for text, and cleans it', () async {
      final app = await fakeApp();
      final (inspector, log) = link(uri: app.uri, raw: true);
      expect(await inspector.models(), isNull);
      inspector.start();
      await until(() => log.state == LinkState.connected);
      expect(app.inspects('true').first['raw'], 'true');
      expect(await inspector.models(), [('App', 'App(x)')]);
    });

    test('waits for a Program', () async {
      final app = await fakeApp()
        ..hasProgram = false;
      final (inspector, log) = link(uri: app.uri);
      inspector.start();
      await until(() => log.state == LinkState.noProgram);
      app.hasProgram = true;
      await until(() => log.state == LinkState.connected);
    });

    test('follows a restart to the new address and keeps the history',
        () async {
      final writer = ServiceFileWriter(dir.path);
      final first = await fakeApp();
      await writer.write(first.uri);
      final (inspector, log) = link();
      inspector.start();
      await until(() => log.state == LinkState.connected);
      first.postMsg('BeforeMsg');
      await until(() => messages(log).isNotEmpty);

      await writer.write(null);
      await first.close();
      await until(() => log.state == LinkState.starting, () => log.state);
      final second = await fakeApp();
      await writer.write(second.uri);
      await until(() => log.state == LinkState.connected);
      expect(second.inspects('true'), isNotEmpty);
      second.postMsg('AfterMsg');
      await until(() => messages(log).length == 2);
      expect(messages(log), ['BeforeMsg', 'AfterMsg']);
      expect(log.entries(LogTab.messages).map((entry) => entry.title), [
        '── connected: App ──',
        'BeforeMsg',
        '── connected: App ──',
        'AfterMsg',
      ]);

      await writer.close();
      await second.close();
      await until(() => log.state == LinkState.ended);
    });

    test('a dead address and a start that never ends are reported', () async {
      writeRaw('{"session": "x", "uri": "http://127.0.0.1:1/"}');
      final (inspector, log) = link();
      inspector.start();
      await until(() => log.state == LinkState.unreachable);
      final states = <LinkState>[];
      inspector.onChange = (_) => states.add(log.state);
      writeRaw('{"session": "x", "uri": null}');
      await until(() => log.state == LinkState.starting);
      await until(() => log.state == LinkState.unreachable);
      expect(states, [LinkState.starting, LinkState.unreachable]);
    });
  });

  group('command', () {
    late CaptureSink out;
    late CaptureSink err;

    setUp(() {
      out = CaptureSink();
      err = CaptureSink();
      final previous = Directory.current;
      Directory.current = dir;
      addTearDown(() => Directory.current = previous);
    });

    Future<int?> run(List<String> args) async {
      final runner = DartTuiRunner(logger: Logger(stdout: out, stderr: err));
      try {
        return await runner.run(['--plain', 'devtools', ...args]);
      } on UsageException catch (error) {
        err.write(error.message);
        return 64;
      }
    }

    test('without an app, says how to start one', () async {
      expect(await run([]), 64);
      expect(err.text, contains('dart_tui dev'));
      expect(err.text, contains('service.json'));
    });

    test('refuses bad arguments', () async {
      expect(await run(['nope']), 64);
      expect(err.text, contains('not a VM service URI'));
      expect(await run(['http://a/', 'http://b/']), 64);
      expect(err.text, contains('Give one URI, not 2'));
    });

    test('a file left by a killed dev is an error, not a hang', () async {
      writeRaw('{"session": "x", "uri": "http://127.0.0.1:1/token=/"}');
      expect(await run([]), 69);
      expect(err.text, contains('was killed'));
      expect(await run(['http://127.0.0.1:1/token=/']), 69);
      expect(err.text, contains('Nothing answers at 127.0.0.1:1.'));
      expect(err.text, isNot(contains('token=')));
    });

    test('plain mode prints lines and exits when the app ends', () async {
      final writer = ServiceFileWriter(dir.path);
      final app = await fakeApp();
      await writer.write(app.uri);
      final code = run([]);
      await until(() => out.text.contains('# connected: App\n'));
      app.postMsg('HelloMsg');
      app.post({'run': 1, 'dropped': 4, 'events': <Object?>[]});
      await until(() => out.text.contains('# 4 events dropped\n'));
      expect(out.text, matches(RegExp(r'\d msg   HelloMsg\n')));
      await writer.close();
      await app.close();
      expect(await code, 0);
      expect(out.text, endsWith('# the app ended\n'));
      expect(out.text, isNot(contains('\x1b')));
    });

    test('reads HTTP and WebSocket service URIs', () {
      expect(parseServiceUri('ws://127.0.0.1:8181/t=/ws'),
          Uri.parse('http://127.0.0.1:8181/t=/'));
      expect(parseServiceUri('https://h:1/t=/'), Uri.parse('https://h:1/t=/'));
      expect(parseServiceUri('service.json'), isNull);
      expect(parseServiceUri('ftp://h/'), isNull);
    });
  });
}
