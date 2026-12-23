// `dart_tui devtools`: the service file, the connection and the command,
// against a fake VM service. tool/pty_dev_test.py runs it on a real app.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:args/command_runner.dart' show UsageException;
import 'package:dart_tui/cli.dart' show CliRunner, Logger;
import 'package:dart_tui/src/create/create.dart';
import 'package:dart_tui/src/dev/dev.dart';
import 'package:dart_tui/src/dev/devtools.dart';
import 'package:dart_tui/src/dev/inspect_log.dart';
import 'package:dart_tui/src/dev/inspector_link.dart';
import 'package:dart_tui/src/dev/service_file.dart';
import 'package:dart_tui/src/dev/vm_service_client.dart';
import 'package:dart_tui/testing.dart';
import 'package:test/test.dart';

/// What a FAT drive says about every file.
final class _OpenToAll implements FileStat {
  @override
  int get mode => 0x81ff; // -rwxrwxrwx

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A WebSocket whose [close] throws, for testing [VmServiceClient.close].
final class _ThrowingSocket implements WebSocket {
  final StreamController<Object?> _incoming = StreamController<Object?>();

  @override
  StreamSubscription<Object?> listen(
    void Function(Object? event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) =>
      _incoming.stream.listen(
        onData,
        onError: onError,
        onDone: onDone,
        cancelOnError: cancelOnError,
      );

  @override
  void add(Object? data) {}

  @override
  Future<void> close([int? code, String? reason]) =>
      Future<void>.error(const SocketException('broken'));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A fake child process whose [exitCode] is controlled by the test.
final class _FakeProcess implements Process {
  final Completer<int> _exit = Completer<int>();
  final List<ProcessSignal> signals = [];

  @override
  int get pid => 1;

  @override
  Future<int> get exitCode => _exit.future;

  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) {
    signals.add(signal);
    return true;
  }

  void exit(int code) {
    if (!_exit.isCompleted) _exit.complete(code);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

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
  bool hasIsolate = true;
  bool hasProgram = true;
  int leaseMs = 90;
  List<Map<String, Object?>> programs = [
    {'id': 1, 'type': 'App\x1b[31m'},
  ];
  Map<String, Object?>? inspectError;
  Map<String, Object?>? reloadReport;
  Future<void> Function(Map<String, Object?> params)? onInspect;

  Uri get uri => Uri.parse('http://127.0.0.1:${_server.port}/token=/');

  List<Map<String, Object?>> inspects(String on) => [
        for (final (method, params) in calls)
          if (method == 'ext.dart_tui.inspect' && params['on'] == on) params,
      ];

  Future<void> _answer(WebSocket socket, String data) async {
    if (_closing) return;
    final message = jsonDecode(data) as Map<String, Object?>;
    final method = message['method']! as String;
    final params = message['params']! as Map<String, Object?>;
    calls.add((method, params));
    if (method == 'ext.dart_tui.inspect' && onInspect != null) {
      await onInspect!(params);
      if (_closing) return;
    }
    final raw = params['raw'] == 'true';
    final Map<String, Object?>? error;
    final Object? result;
    if (method == 'ext.dart_tui.inspect' && inspectError != null) {
      error = inspectError;
      result = null;
    } else {
      error = null;
      result = switch (method) {
        'getVM' => {
            'isolates': [
              if (hasIsolate) {'id': 'isolates/1', 'name': 'main'},
            ],
          },
        'streamListen' => {'type': 'Success'},
        'reloadSources' => reloadReport,
        _ when !hasProgram => null,
        'ext.dart_tui.inspect' => {
            'version': 1,
            'run': 1,
            'leaseMs': leaseMs,
            'programs': programs,
          },
        'ext.dart_tui.model' => {
            'programs': [
              {'id': 1, 'type': 'App', if (raw) 'text': 'App(\x1b[2Jx)'},
            ],
          },
        _ => null,
      };
    }
    socket.add(jsonEncode({
      'jsonrpc': '2.0',
      'id': message['id'],
      if (error != null)
        'error': error
      else if (result == null)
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

  void postMsg(
    String type, {
    int run = 1,
    String kind = 'dart_tui.inspect',
  }) =>
      post(
        {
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
        },
        kind: kind,
      );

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

  /// Reads the service file as [script] says, one step per read. The last
  /// step repeats, and null is a read that misses the file.
  ServiceFile? Function(String root) scripted(List<ServiceFile?> script) =>
      (_) => script.length > 1 ? script.removeAt(0) : script.single;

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

    test('drops access rules that it inherits from the folder', () async {
      final rule = await Process.run('/bin/chmod', [
        '+a',
        'everyone allow read,file_inherit,directory_inherit',
        dir.path,
      ]);
      expect(rule.exitCode, 0);
      final writer = ServiceFileWriter(dir.path);
      await writer.write(Uri.parse('http://127.0.0.1:1/t=/'));
      final list =
          await Process.run('/bin/ls', ['-le', serviceFilePath(dir.path)]);
      expect(list.exitCode, 0);
      expect(list.stdout, isNot(contains('everyone')));
      await writer.close();
    }, testOn: 'mac-os');

    test('does not use a chmod from PATH, which can be the one of GNU',
        () async {
      final bin = Directory('${dir.path}/bin')..createSync();
      final fake = File('${bin.path}/chmod')
        ..writeAsStringSync(
            '#!/bin/sh\necho "\$0: invalid option" >&2\nexit 1\n');
      Process.runSync('/bin/chmod', ['755', fake.path]);
      // A process cannot change its own PATH, so another one writes the file.
      final script = File('${dir.path}/write.dart')..writeAsStringSync('''
import 'dart:io';
import 'package:dart_tui/src/dev/service_file.dart';
Future<void> main(List<String> args) async {
  if (Process.runSync('chmod', ['-N', args[0]]).exitCode == 0) exit(3);
  await ServiceFileWriter(args[0]).write(Uri.parse('http://127.0.0.1:1/t=/'));
}
''');
      final result = await Process.run(Platform.resolvedExecutable, [
        '--packages=.dart_tool/package_config.json',
        script.path,
        dir.path,
      ], environment: {
        'PATH': '${bin.path}:${Platform.environment['PATH']}',
      });
      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(
          readServiceFile(dir.path)!.uri, Uri.parse('http://127.0.0.1:1/t=/'));
      final file = File(serviceFilePath(dir.path));
      expect(file.statSync().modeString(), 'rw-------');
    }, testOn: 'mac-os');

    test('is not written where chmod works but changes nothing', () async {
      // As on a FAT drive on macOS.
      final written = <String>[];
      final writer = ServiceFileWriter(dir.path);
      await IOOverrides.runZoned(
        () => writer.write(Uri.parse('http://127.0.0.1:1/t=/')),
        statSync: (path) {
          written.add(File(path).readAsStringSync());
          return _OpenToAll();
        },
      );
      expect(written, [''], reason: 'checked before the address is written');
      final file = File(serviceFilePath(dir.path));
      expect(file.existsSync(), isFalse);
      expect(file.parent.listSync(), isEmpty, reason: 'no temp files');
      await writer.close();
    }, testOn: '!windows');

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
        '{"session": "x", "uri": "http://127.0.0.1/"}',
        '{"session": "x", "uri": "http://localhost/t=/"}',
        '{"session": "x", "uri": "http://user@127.0.0.1:8181/"}',
        '{"session": "x", "uri": "http://127.0.0.1:8181/?q=1"}',
        '{"session": "x", "uri": "http://127.0.0.1:8181/#frag"}',
      ]) {
        writeRaw(text);
        expect(readServiceFile(dir.path), isNull, reason: text);
      }
      writeRaw('{"session": "x", "uri": "http://[::1]:8181/t=/"}');
      expect(
        readServiceFile(dir.path)!.uri,
        Uri.parse('http://[::1]:8181/t=/'),
      );
    });

    test('two writers created back-to-back have distinct sessions', () async {
      final writers = [
        for (var i = 0; i < 10; i++) ServiceFileWriter(dir.path)
      ];
      final sessions = <String>{};
      for (final writer in writers) {
        await writer.write(Uri.parse('http://127.0.0.1:1/'));
        sessions.add(readServiceFile(dir.path)!.session);
      }
      expect(sessions, hasLength(writers.length));
      for (final writer in writers) {
        await writer.close();
      }
    });

    test('DevSession clears uri before the old child exits on rejected reload',
        () async {
      final lib = Directory('${dir.path}/lib')..createSync();
      Directory('${dir.path}/bin').createSync();
      final source = File('${lib.path}/app.dart')..writeAsStringSync('one');
      final app = await fakeApp()
        ..reloadReport = {'success': true};
      final children = <_FakeProcess>[];
      var stopping = false;

      final session = DevSession(
        root: dir.path,
        file: 'bin/app.dart',
        debounce: const Duration(milliseconds: 15),
        signalStream: (_) => const Stream.empty(),
        processStarter: (executable, args,
            {required workingDirectory, required mode}) async {
          final child = _FakeProcess();
          children.add(child);
          if (children.length == 1) {
            final infoArg = args.singleWhere(
              (arg) => arg.startsWith('--write-service-info='),
            );
            final infoUri = Uri.parse(
              infoArg.substring('--write-service-info='.length),
            );
            File.fromUri(infoUri)
                .writeAsStringSync(jsonEncode({'uri': app.uri.toString()}));
          }
          if (stopping || children.length > 1) child.exit(0);
          return child;
        },
      );
      final running = session.run();
      addTearDown(() async {
        stopping = true;
        for (final child in children) {
          child.exit(0);
        }
        await running.timeout(const Duration(seconds: 5));
      });

      await until(
        () => readServiceFile(dir.path)?.uri == app.uri,
        () => readServiceFile(dir.path),
      );

      app.reloadReport = {
        'success': false,
        'notices': [
          {'message': 'Const class cannot remove fields'},
        ],
      };
      source.writeAsStringSync('two');

      await until(() => children.first.signals.contains(ProcessSignal.sigterm));
      await until(
        () {
          final file = readServiceFile(dir.path);
          return file != null && file.uri == null;
        },
        () => readServiceFile(dir.path),
      );
      expect(readServiceFile(dir.path)!.uri, isNull);
      expect(children, hasLength(1));

      children.first.exit(0);
      expect(await running.timeout(const Duration(seconds: 5)), 0);
      expect(readServiceFile(dir.path), isNull);
    });
  });

  group('vm service client', () {
    test(
        'close still completes done and fails pending calls when socket throws',
        () async {
      final client = VmServiceClient(_ThrowingSocket());
      final pending = client.call('getVM');
      final pendingError = expectLater(
        pending,
        throwsA(isA<ServiceClosedException>()),
      );
      await client.close();
      expect(client.isClosed, isTrue);
      await client.done;
      await pendingError;
    });

    test('malformed getVM and non-int RPC error code do not throw TypeError',
        () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      var vmReply = 0;
      server.listen((request) async {
        final socket = await WebSocketTransformer.upgrade(request);
        socket.listen((data) {
          final message = jsonDecode(data as String) as Map<String, Object?>;
          final method = message['method'] as String;
          if (method == 'getVM') {
            final result = vmReply++ == 0 ? 'not-a-map' : {'isolates': 'bad'};
            socket.add(jsonEncode({
              'jsonrpc': '2.0',
              'id': message['id'],
              'result': result,
            }));
          } else {
            socket.add(jsonEncode({
              'jsonrpc': '2.0',
              'id': message['id'],
              'error': {'code': 'not-an-int', 'message': 'oops'},
            }));
          }
        });
      });
      final client = await VmServiceClient.connect(
        Uri.parse('http://127.0.0.1:${server.port}/'),
      );
      addTearDown(client.close);
      expect(await client.mainIsolateId(), isNull);
      expect(await client.mainIsolateId(), isNull);
      await expectLater(
        client.call('bad'),
        throwsA(
          isA<RpcException>()
              .having((error) => error.code, 'code', 0)
              .having((error) => error.message, 'message', 'oops'),
        ),
      );
    });

    test('connectTimeout aborts a stalled TCP handshake promptly', () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final accepted = <Socket>[];
      server.listen(accepted.add);
      addTearDown(() async {
        for (final socket in accepted) {
          socket.destroy();
        }
        await server.close();
      });
      final sw = Stopwatch()..start();
      await expectLater(
        VmServiceClient.connect(
          Uri.parse('http://127.0.0.1:${server.port}/'),
          connectTimeout: const Duration(milliseconds: 100),
        ),
        throwsA(isA<TimeoutException>()),
      );
      expect(sw.elapsed, lessThan(const Duration(seconds: 2)));
    });
  });

  group('link', () {
    (InspectorLink, InspectLog) link({
      Uri? uri,
      bool raw = false,
      ServiceFile? Function(String root) readFile = readServiceFile,
    }) {
      final log = InspectLog();
      final link = InspectorLink(
        log: log,
        root: dir.path,
        uri: uri,
        raw: raw,
        patience: const Duration(milliseconds: 300),
        startPatience: const Duration(milliseconds: 600),
        readFile: readFile,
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

    test('the app ends after three missed reads in a row, not before',
        () async {
      final app = await fakeApp();
      const ServiceFile starting = (session: 's', uri: null);
      final ServiceFile running = (session: 's', uri: app.uri);
      final script = [null, null, starting, null, null, running];
      final (inspector, log) = link(readFile: scripted(script));
      final states = <LinkState>[];
      inspector.onChange = (_) {
        if (states.lastOrNull != log.state) states.add(log.state);
      };
      inspector.start();
      await until(() => log.state == LinkState.connected, () => states);
      expect(states, [LinkState.starting, LinkState.connected]);

      // Two more misses, a good read, and then the file is really gone.
      states.clear();
      script
        ..clear()
        ..addAll([null, null, starting, null, null, null, starting]);
      await app.close();
      await until(() => log.state == LinkState.ended, () => states);
      expect(
          states, [LinkState.connecting, LinkState.starting, LinkState.ended]);
      expect(script, [starting]);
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

    test('separates raw and redacted extension event kinds', () async {
      final app = await fakeApp();
      final (redacted, redactedLog) = link(uri: app.uri);
      final (rawLink, rawLog) = link(uri: app.uri, raw: true);
      redacted.start();
      rawLink.start();
      await until(() => redactedLog.state == LinkState.connected);
      await until(() => rawLog.state == LinkState.connected);

      app.postMsg('SecretMsg', kind: 'dart_tui.inspect.raw');
      app.postMsg('SafeMsg', kind: 'dart_tui.inspect');
      await until(() => messages(redactedLog).isNotEmpty);
      await until(() => messages(rawLog).isNotEmpty);
      expect(messages(redactedLog), ['SafeMsg']);
      expect(messages(rawLog), ['SecretMsg']);
    });

    test(
        'a WebSocket that closes immediately reaches unreachable without spinning',
        () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      var upgrades = 0;
      server.listen((request) async {
        upgrades++;
        final socket = await WebSocketTransformer.upgrade(request);
        await socket.close();
      });
      final (inspector, log) = link(
        uri: Uri.parse('http://127.0.0.1:${server.port}/'),
      );
      inspector.start();
      await until(() => log.state == LinkState.unreachable);
      expect(upgrades, lessThan(10));
    });

    test('empty isolates list reports noProgram and models() returns null',
        () async {
      final app = await fakeApp()
        ..hasIsolate = false;
      final (inspector, log) = link(uri: app.uri);
      inspector.start();
      await until(() => log.state == LinkState.noProgram);
      expect(await inspector.models(), isNull);
      app.hasIsolate = true;
      await until(() => log.state == LinkState.connected);
    });

    test('leaseMs of 0 does not busy-spin', () async {
      final app = await fakeApp()
        ..leaseMs = 0;
      final (inspector, log) = link(uri: app.uri);
      inspector.start();
      await until(() => log.state == LinkState.connected);
      final before = app.inspects('true').length;
      await Future<void>.delayed(const Duration(milliseconds: 120));
      final added = app.inspects('true').length - before;
      expect(added, greaterThanOrEqualTo(2));
      expect(added, lessThan(30));
    });

    test('buffers early events arriving before inspect reply sets run',
        () async {
      final app = await fakeApp();
      final arrived = Completer<void>();
      final release = Completer<void>();
      app.onInspect = (params) async {
        if (params['on'] == 'true' && !arrived.isCompleted) {
          arrived.complete();
          await release.future;
        }
      };
      final (inspector, log) = link(uri: app.uri);
      inspector.start();
      await arrived.future;
      app.postMsg('OldRunMsg', run: 0);
      app.postMsg('EarlyMsg', run: 1);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      release.complete();
      await until(() => log.state == LinkState.connected);
      await until(() => messages(log).isNotEmpty);
      expect(messages(log), ['EarlyMsg']);
      expect(
        log.entries(LogTab.messages).map((entry) => entry.title),
        ['── connected: App ──', 'EarlyMsg'],
      );
    });

    test('close waits for in-flight on=true and sends on=false strictly after',
        () async {
      final app = await fakeApp();
      final arrived = Completer<void>();
      final release = Completer<void>();
      final order = <String>[];
      app.onInspect = (params) async {
        final on = params['on'] as String;
        order.add('start:$on');
        if (on == 'true' && !arrived.isCompleted) {
          arrived.complete();
          await release.future;
        }
        order.add('end:$on');
      };
      final (inspector, _) = link(uri: app.uri);
      inspector.start();
      await arrived.future;
      final closing = inspector.close();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(app.inspects('false'), isEmpty);
      release.complete();
      await closing;
      expect(order, ['start:true', 'end:true', 'start:false', 'end:false']);
    });

    test('non-methodNotFound RpcException does not falsely report noProgram',
        () async {
      final app = await fakeApp();
      final (inspector, log) = link(uri: app.uri);
      inspector.start();
      await until(() => log.state == LinkState.connected);
      final states = <LinkState>[];
      inspector.onChange = (_) => states.add(log.state);
      final before = app.inspects('true').length;
      app.inspectError = {'code': 112, 'message': 'Service disappeared'};
      await until(() => app.inspects('true').length >= before + 2);
      expect(states, isNot(contains(LinkState.noProgram)));
      expect(log.state, LinkState.connected);

      // Before connected, a non-methodNotFound RpcException backs off to
      // unreachable instead of flashing noProgram.
      final (second, secondLog) = link(uri: app.uri);
      final secondStates = <LinkState>[];
      second.onChange = (_) => secondStates.add(secondLog.state);
      second.start();
      await until(() => secondLog.state == LinkState.unreachable);
      expect(secondStates, isNot(contains(LinkState.noProgram)));
    });
  });

  group('command', () {
    late CaptureSink out;
    late CaptureSink err;

    setUp(() {
      out = CaptureSink();
      err = CaptureSink();
    });

    Future<int?> run(
      List<String> args, {
      ServiceFile? Function(String root) readFile = readServiceFile,
    }) async {
      // Not by changing Directory.current: all test files share it.
      final runner = CliRunner<int>('dart_tui', 'Test.',
          logger: Logger(stdout: out, stderr: err))
        ..addCommand(DevtoolsCommand(root: dir.path, readFile: readFile));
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

    test('plain mode goes on after a missed read, and exits at a real end',
        () async {
      final app = await fakeApp();
      const ServiceFile starting = (session: 's', uri: null);
      final ServiceFile running = (session: 's', uri: app.uri);
      // The first check misses once. The link misses once, then twice in a row.
      final script = [null, running, null, starting, null, null, running];
      final code = run([], readFile: scripted(script));
      await until(() => out.text.contains('# connected: App\n'),
          () => '${out.text}${err.text}');
      expect(out.text, isNot(contains('ended')));
      expect(err.text, isEmpty);

      script
        ..clear()
        ..add(null);
      await app.close();
      expect(await code, 0);
      expect('# the app ended\n'.allMatches(out.text), hasLength(1));
      expect(out.text, endsWith('# the app ended\n'));
    });

    test('reads HTTP and WebSocket service URIs', () {
      expect(parseServiceUri('ws://127.0.0.1:8181/t=/ws'),
          Uri.parse('http://127.0.0.1:8181/t=/'));
      expect(parseServiceUri('ws://127.0.0.1:8181/ws'),
          Uri.parse('http://127.0.0.1:8181/'));
      expect(parseServiceUri('ws://127.0.0.1:8181/abcws'),
          Uri.parse('http://127.0.0.1:8181/abcws'));
      expect(parseServiceUri('http://127.0.0.1:8181/t=/ws'),
          Uri.parse('http://127.0.0.1:8181/t=/'));
      expect(parseServiceUri('https://h:1/t=/'), Uri.parse('https://h:1/t=/'));
      expect(parseServiceUri('service.json'), isNull);
      expect(parseServiceUri('ftp://h/'), isNull);
    });

    test('plain mode omits trailing colon when no program types are reported',
        () async {
      final writer = ServiceFileWriter(dir.path);
      final app = await fakeApp()
        ..programs = [];
      await writer.write(app.uri);
      final code = run([]);
      await until(() => out.text.contains('# connected\n'));
      expect(out.text, isNot(contains('# connected:')));
      await writer.close();
      await app.close();
      expect(await code, 0);
    });

    test('plain mode with explicit URI prints ended and exits 0 on close',
        () async {
      final app = await fakeApp();
      final code = run([app.uri.toString()]);
      await until(() => out.text.contains('# connected: App\n'));
      await app.close();
      expect(await code, 0);
      expect(out.text, endsWith('# the app ended\n'));
    });

    test('unreachable error brackets IPv6 hosts', () async {
      expect(await run(['http://[::1]:1/t=/']), 69);
      expect(err.text, contains('Nothing answers at [::1]:1.'));
      expect(err.text, isNot(contains('t=')));
    });

    test('examples parse cleanly with DartTuiRunner', () {
      final runner = DartTuiRunner();
      final examples = DevtoolsCommand().examples;
      expect(examples, isNotEmpty);
      for (final example in examples) {
        final command =
            example.replaceFirst(RegExp(r'\s*(?:\d*>|\|).*$'), '').trim();
        final parts = command.split(RegExp(r'\s+'));
        expect(parts.first, 'dart_tui', reason: example);
        final parsed = runner.parse(parts.sublist(1));
        expect(parsed.command?.name, 'devtools', reason: example);
      }
    });
  });
}
