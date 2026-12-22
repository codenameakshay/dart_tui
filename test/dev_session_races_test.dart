import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dart_tui/src/dev/dev.dart';
import 'package:dart_tui/src/dev/vm_service_client.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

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
    exit(-signal.signalNumber);
    return true;
  }

  void exit(int code) {
    if (!_exit.isCompleted) _exit.complete(code);
  }

  @override
  IOSink get stdin => throw UnsupportedError('stdin is not used by DevSession');

  @override
  Stream<List<int>> get stdout => const Stream.empty();

  @override
  Stream<List<int>> get stderr => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeVmService {
  _FakeVmService._(
    this.server,
    this.generation,
    this.rejectReload,
    this.holdReload,
    this.holdGetVm,
    this.holdBanner,
    this.bannerMissing,
  );

  static Future<_FakeVmService> start(
    int generation, {
    bool rejectReload = false,
    bool holdReload = false,
    bool holdGetVm = false,
    bool holdBanner = false,
    bool bannerMissing = false,
  }) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final fake = _FakeVmService._(server, generation, rejectReload, holdReload,
        holdGetVm, holdBanner, bannerMissing);
    server.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      fake.connections++;
      socket.listen((data) async {
        final message = jsonDecode(data as String) as Map<String, Object?>;
        final method = message['method'] as String;
        final params = message['params'] as Map<String, Object?>;
        fake.methods.add(method);
        Object result;
        switch (method) {
          case 'getVM':
            fake.getVmCalls++;
            if (!fake.getVmRequested.isCompleted) {
              fake.getVmRequested.complete();
            }
            if (fake.holdGetVm) await fake.releaseGetVm.future;
            result = {
              'isolates': [
                if (!fake.noIsolates) {'id': 'isolates/main', 'name': 'main'},
              ],
            };
          case 'reloadSources':
            fake.reloadCalls++;
            if (!fake.firstReloadRequested.isCompleted) {
              fake.firstReloadRequested.complete();
            }
            if (fake.holdReload) await fake.releaseReload.future;
            result = fake.rejectReload
                ? {
                    'success': false,
                    'notices': [
                      {'message': 'Class shape changed'},
                    ],
                  }
                : {'success': true};
          case 'ext.dart_tui.devStatus':
            fake.bannerTexts.add(params['text'] as String? ?? '');
            if (fake.holdBanner) await fake.releaseBanner.future;
            if (fake.bannerMissing) {
              socket.add(jsonEncode({
                'jsonrpc': '2.0',
                'id': message['id'],
                'error': {'code': -32601, 'message': 'Method not found'},
              }));
              return;
            }
            result = <String, Object?>{};
          case 'ext.dart_tui.reassemble':
            result = <String, Object?>{};
          default:
            result = <String, Object?>{};
        }
        if (socket.readyState == WebSocket.open) {
          socket.add(jsonEncode({
            'jsonrpc': '2.0',
            'id': message['id'],
            'result': result,
          }));
        }
      }, onDone: () {
        fake.closedConnections++;
        if (!fake.connectionClosed.isCompleted) {
          fake.connectionClosed.complete();
        }
      });
    });
    if (!holdGetVm) fake.releaseGetVm.complete();
    if (!holdReload) fake.releaseReload.complete();
    return fake;
  }

  final HttpServer server;
  final int generation;
  final bool rejectReload;
  final bool holdReload;
  final bool holdGetVm;
  final bool holdBanner;
  final bool bannerMissing;
  final Completer<void> releaseBanner = Completer<void>();
  final Completer<void> firstReloadRequested = Completer<void>();
  final Completer<void> releaseReload = Completer<void>();
  final Completer<void> getVmRequested = Completer<void>();
  final Completer<void> releaseGetVm = Completer<void>();
  final Completer<void> connectionClosed = Completer<void>();
  final List<String> methods = [];
  final List<String> bannerTexts = [];
  bool noIsolates = false;
  int connections = 0;
  int getVmCalls = 0;
  int reloadCalls = 0;
  int closedConnections = 0;

  Uri get uri => Uri.parse('http://127.0.0.1:${server.port}/token=/');

  Future<void> close() => server.close(force: true);
}

/// Replaces the watcher of each directory that [watch] returns a stream for.
final class _ScriptedWatches extends IOOverrides {
  _ScriptedWatches(this.watch);

  final Stream<FileSystemEvent>? Function(String path) watch;

  @override
  Stream<FileSystemEvent> fsWatch(String path, int events, bool recursive) =>
      watch(path) ?? super.fsWatch(path, events, recursive);
}

/// Wraps a stream so cancelling its subscription waits on [onCancel].
Stream<T> _withAsyncCancel<T>(
  Stream<T> source,
  Future<void> Function() onCancel,
) {
  late StreamController<T> controller;
  StreamSubscription<T>? inner;
  controller = StreamController<T>(
    onListen: () {
      inner = source.listen(
        controller.add,
        onError: controller.addError,
        onDone: controller.close,
      );
    },
    onCancel: () async {
      await onCancel();
      await inner?.cancel();
    },
  );
  return controller.stream;
}

/// Tells the session where its fake VM service is.
void _writeServiceInfo(List<String> args, _FakeVmService service) {
  final info =
      args.singleWhere((arg) => arg.startsWith('--write-service-info='));
  File.fromUri(Uri.parse(info.split('=').last))
      .writeAsStringSync(jsonEncode({'uri': service.uri.toString()}));
}

/// A session whose first child rejected a reload, so that a second one runs,
/// with the given fake service. `save` reports a saved source.
Future<
    ({
      List<_FakeProcess> processes,
      List<_FakeVmService> services,
      void Function() save,
    })> _restartedSession({
  bool bannerMissing = false,
  bool holdReload = false,
  bool holdGetVm = false,
}) async {
  final root = Directory.systemTemp.createTempSync('dart_tui_dev_banner');
  addTearDown(() => root.deleteSync(recursive: true));
  final lib = Directory(p.join(root.path, 'lib'))..createSync();
  final events = StreamController<FileSystemEvent>();
  void save() => events
      .add(FileSystemModifyEvent(p.join(lib.path, 'a.dart'), false, true));
  final processes = <_FakeProcess>[];
  final services = <_FakeVmService>[];
  final running = IOOverrides.runWithIOOverrides(
      () => DevSession(
            root: root.path,
            file: 'lib/app.dart',
            debounce: const Duration(milliseconds: 15),
            processStarter: (_, args,
                {required workingDirectory, required mode}) async {
              final first = processes.isEmpty;
              final process = _FakeProcess();
              final service = await _FakeVmService.start(
                processes.length + 1,
                rejectReload: first,
                bannerMissing: !first && bannerMissing,
                holdReload: !first && holdReload,
                holdGetVm: !first && holdGetVm,
              );
              processes.add(process);
              services.add(service);
              _writeServiceInfo(args, service);
              return process;
            },
            vmServiceConnector: holdGetVm
                ? (uri) => VmServiceClient.connect(
                      uri,
                      timeout: const Duration(milliseconds: 200),
                    )
                : null,
          ).run(),
      _ScriptedWatches(
          (path) => path == lib.path ? events.stream : const Stream.empty()));
  addTearDown(() async {
    processes.last.exit(0);
    await running.timeout(const Duration(seconds: 5));
    for (final service in services) {
      if (!service.releaseReload.isCompleted) service.releaseReload.complete();
      if (!service.releaseGetVm.isCompleted) service.releaseGetVm.complete();
      await service.close();
    }
  });
  save();
  await _waitUntil(() => services.length == 2);
  return (processes: processes, services: services, save: save);
}

void main() {
  test('restart banner and reload share one connection for the new child',
      () async {
    final root = Directory.systemTemp.createTempSync('dart_tui_dev_race');
    addTearDown(() => root.deleteSync(recursive: true));
    final lib = Directory(p.join(root.path, 'lib'))..createSync();
    Directory(p.join(root.path, 'bin')).createSync();
    final source = File(p.join(lib.path, 'source.dart'))
      ..writeAsStringSync('one');
    final processes = <_FakeProcess>[];
    final services = <_FakeVmService>[];

    Future<Process> startChild(
      String _,
      List<String> args, {
      required String workingDirectory,
      required ProcessStartMode mode,
    }) async {
      final generation = processes.length + 1;
      final process = _FakeProcess();
      final service = await _FakeVmService.start(
        generation,
        rejectReload: generation == 1,
        holdGetVm: generation == 2,
      );
      processes.add(process);
      services.add(service);
      final infoArg =
          args.singleWhere((arg) => arg.startsWith('--write-service-info='));
      final info = File.fromUri(Uri.parse(infoArg.split('=').last));
      info.writeAsStringSync(jsonEncode({'uri': service.uri.toString()}));
      return process;
    }

    final session = DevSession(
      root: root.path,
      file: 'bin/app.dart',
      debounce: const Duration(milliseconds: 15),
      processStarter: startChild,
    );
    final running = session.run();
    addTearDown(() async {
      if (processes.isNotEmpty) processes.last.exit(0);
      await running.timeout(const Duration(seconds: 5));
      for (final service in services) {
        await service.close();
      }
    });

    source.writeAsStringSync('two');
    await _waitUntil(() => processes.length == 2);
    final firstRestart = services.first;
    await firstRestart.getVmRequested.future
        .timeout(const Duration(seconds: 5));
    await _waitUntil(() => firstRestart.methods.contains('reloadSources'));

    final nextChild = services.last;
    await nextChild.getVmRequested.future.timeout(const Duration(seconds: 5));
    expect(nextChild.connections, 1);

    source.writeAsStringSync('three');
    await Future<void>.delayed(const Duration(milliseconds: 80));
    nextChild.releaseGetVm.complete();

    await _waitUntil(() =>
        nextChild.bannerTexts.contains('restarted: Class shape changed') &&
        nextChild.methods.contains('reloadSources'));
    expect(nextChild.connections, 1);
    expect(nextChild.getVmCalls, 1);
    expect(firstRestart.bannerTexts, isEmpty);

    processes.last.exit(0);
    expect(await running.timeout(const Duration(seconds: 5)), 0);
  });

  for (final stage in ['getVM', 'reloadSources', 'devStatus']) {
    test('a timeout in $stage during reload restarts the app', () async {
      final root = Directory.systemTemp.createTempSync('dart_tui_dev_hang');
      addTearDown(() => root.deleteSync(recursive: true));
      final lib = Directory(p.join(root.path, 'lib'))..createSync();
      Directory(p.join(root.path, 'bin')).createSync();
      final source = File(p.join(lib.path, 'source.dart'))
        ..writeAsStringSync('one');
      final processes = <_FakeProcess>[];
      final services = <_FakeVmService>[];

      Future<Process> startChild(
        String _,
        List<String> args, {
        required String workingDirectory,
        required ProcessStartMode mode,
      }) async {
        final process = _FakeProcess();
        final service = await _FakeVmService.start(
          processes.length + 1,
          holdReload: processes.isEmpty && stage == 'reloadSources',
          holdGetVm: processes.isEmpty && stage == 'getVM',
          holdBanner: processes.isEmpty && stage == 'devStatus',
        );
        processes.add(process);
        services.add(service);
        final infoArg =
            args.singleWhere((arg) => arg.startsWith('--write-service-info='));
        File.fromUri(Uri.parse(infoArg.split('=').last))
            .writeAsStringSync(jsonEncode({'uri': service.uri.toString()}));
        return process;
      }

      final running = DevSession(
        root: root.path,
        file: 'bin/app.dart',
        debounce: const Duration(milliseconds: 15),
        processStarter: startChild,
        vmServiceConnector: (uri) => VmServiceClient.connect(
          uri,
          timeout: const Duration(milliseconds: 100),
        ),
      ).run();
      addTearDown(() async {
        processes.last.exit(0);
        await running.timeout(const Duration(seconds: 5));
        for (final service in services) {
          await service.close();
        }
      });

      source.writeAsStringSync('two');
      await _waitUntil(() =>
          services.length == 2 &&
          services.last.bannerTexts.contains('restarted: reload timed out'));
      expect(processes.first.signals, [ProcessSignal.sigterm]);
    });
  }

  test('a banner timeout does not cancel a pending reload timeout', () async {
    final root =
        Directory.systemTemp.createTempSync('dart_tui_dev_banner_hang');
    addTearDown(() => root.deleteSync(recursive: true));
    final lib = Directory(p.join(root.path, 'lib'))..createSync();
    final source = File(p.join(lib.path, 'source.dart'))
      ..writeAsStringSync('one');
    final processes = <_FakeProcess>[];
    final services = <_FakeVmService>[];
    final running = DevSession(
      root: root.path,
      file: 'bin/app.dart',
      debounce: const Duration(milliseconds: 15),
      processStarter: (_, args,
          {required workingDirectory, required mode}) async {
        final generation = processes.length + 1;
        final process = _FakeProcess();
        final service = await _FakeVmService.start(
          generation,
          rejectReload: generation == 1,
          holdReload: generation == 2,
          holdBanner: generation == 2,
        );
        processes.add(process);
        services.add(service);
        final infoArg = args.singleWhere(
          (arg) => arg.startsWith('--write-service-info='),
        );
        File.fromUri(Uri.parse(infoArg.split('=').last))
            .writeAsStringSync(jsonEncode({'uri': service.uri.toString()}));
        return process;
      },
      vmServiceConnector: (uri) => VmServiceClient.connect(
        uri,
        timeout: const Duration(milliseconds: 250),
      ),
    ).run();
    addTearDown(() async {
      processes.last.exit(0);
      await running.timeout(const Duration(seconds: 5));
      for (final service in services) {
        if (!service.releaseBanner.isCompleted) {
          service.releaseBanner.complete();
        }
        if (!service.releaseReload.isCompleted) {
          service.releaseReload.complete();
        }
        await service.close();
      }
    });

    source.writeAsStringSync('two');
    await _waitUntil(
        () => services.length == 2 && services.last.bannerTexts.isNotEmpty);
    final hanging = services.last;
    source.writeAsStringSync('three');
    await hanging.firstReloadRequested.future
        .timeout(const Duration(seconds: 5));
    await _waitUntil(() =>
        services.length == 3 &&
        services.last.bannerTexts.contains('restarted: reload timed out'));
    expect(processes[1].signals, [ProcessSignal.sigterm]);
  });

  test('a save during a pending reload causes one follow-up reload', () async {
    final root =
        Directory.systemTemp.createTempSync('dart_tui_dev_reload_race');
    addTearDown(() => root.deleteSync(recursive: true));
    final lib = Directory(p.join(root.path, 'lib'))..createSync();
    Directory(p.join(root.path, 'bin')).createSync();
    final source = File(p.join(lib.path, 'source.dart'))
      ..writeAsStringSync('one');
    final child = _FakeProcess();
    final serviceReady = Completer<_FakeVmService>();
    late _FakeVmService service;

    Future<Process> startChild(
      String _,
      List<String> args, {
      required String workingDirectory,
      required ProcessStartMode mode,
    }) async {
      service = await _FakeVmService.start(
        1,
        holdReload: true,
      );
      serviceReady.complete(service);
      final infoArg = args.singleWhere(
        (arg) => arg.startsWith('--write-service-info='),
      );
      File.fromUri(Uri.parse(infoArg.split('=').last))
          .writeAsStringSync(jsonEncode({'uri': service.uri.toString()}));
      return child;
    }

    final session = DevSession(
      root: root.path,
      file: 'bin/app.dart',
      debounce: const Duration(milliseconds: 15),
      processStarter: startChild,
    );
    final running = session.run();
    addTearDown(() async {
      child.exit(0);
      await running.timeout(const Duration(seconds: 5));
      if (serviceReady.isCompleted) await service.close();
    });

    source.writeAsStringSync('two');
    await serviceReady.future.timeout(const Duration(seconds: 5));
    await service.firstReloadRequested.future.timeout(
      const Duration(seconds: 5),
    );
    source.writeAsStringSync('three');
    await Future<void>.delayed(const Duration(milliseconds: 80));
    service.releaseReload.complete();

    await _waitUntil(() => service.reloadCalls == 2);
    expect(service.connections, 1);
    child.exit(0);
    expect(await running.timeout(const Duration(seconds: 5)), 0);
  });

  for (final name in ['lib', 'bin']) {
    test('saves in $name/ reload after its watcher ended', () async {
      final root = Directory.systemTemp.createTempSync('dart_tui_dev_ended');
      addTearDown(() => root.deleteSync(recursive: true));
      Directory(p.join(root.path, 'lib')).createSync();
      Directory(p.join(root.path, 'bin')).createSync();
      final source = File(p.join(root.path, name, 'source.dart'))
        ..writeAsStringSync('one');
      final events = StreamController<FileSystemEvent>();
      final child = _FakeProcess();
      final service = await _FakeVmService.start(1);
      var watches = 0;
      final running = IOOverrides.runWithIOOverrides(
        () => DevSession(
          root: root.path,
          file: 'bin/app.dart',
          debounce: const Duration(milliseconds: 15),
          processStarter: (_, args,
              {required workingDirectory, required mode}) async {
            _writeServiceInfo(args, service);
            return child;
          },
        ).run(),
        _ScriptedWatches((path) {
          if (p.basename(path) != name) return const Stream.empty();
          // As macOS does for a directory that was just renamed.
          return ++watches < 3
              ? Stream.value(FileSystemDeleteEvent(path, false))
              : events.stream;
        }),
      );
      addTearDown(() async {
        child.exit(0);
        await running.timeout(const Duration(seconds: 5));
        await service.close();
      });

      // No watcher sees this save: the first ended, the next is not there yet.
      await _waitUntil(() => watches == 1);
      source.writeAsStringSync('two');
      await _waitUntil(() => service.reloadCalls == 1);
      // A new watcher alone is no reason to reload.
      await _waitUntil(() => watches == 3);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(service.reloadCalls, 1);

      events.add(FileSystemModifyEvent(source.path, false, true));
      await _waitUntil(() => service.reloadCalls == 2);
    });
  }

  test('a watcher that failed is not tried again and again', () async {
    final root = Directory.systemTemp.createTempSync('dart_tui_dev_failed');
    addTearDown(() => root.deleteSync(recursive: true));
    Directory(p.join(root.path, 'lib')).createSync();
    final child = _FakeProcess();
    var watches = 0;
    final running = IOOverrides.runWithIOOverrides(
      () => DevSession(
        root: root.path,
        file: 'lib/app.dart',
        processStarter:
            (_, __, {required workingDirectory, required mode}) async => child,
      ).run(),
      _ScriptedWatches((path) {
        if (p.basename(path) != 'lib') return const Stream.empty();
        watches++;
        return Stream.error(const FileSystemException('no watches left'));
      }),
    );
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(watches, 1);
    child.exit(0);
    expect(await running.timeout(const Duration(seconds: 5)), 0);
  });

  test('a banner the app cannot show yet leaves a running reload alone',
      () async {
    final (:processes, :services, :save) =
        await _restartedSession(bannerMissing: true, holdReload: true);
    save();
    final restarted = services.last;
    await restarted.firstReloadRequested.future
        .timeout(const Duration(seconds: 5));
    final banners = restarted.bannerTexts.length;
    await _waitUntil(() => restarted.bannerTexts.length >= banners + 2);
    restarted.releaseReload.complete();
    await _waitUntil(
        () => restarted.methods.contains('ext.dart_tui.reassemble'));
    expect(restarted.connections, 1);
    expect(processes, hasLength(2));
  });

  test('banner retry keeps the reload connection when getVM returns no isolate',
      () async {
    final (:processes, :services, :save) =
        await _restartedSession(bannerMissing: true, holdReload: true);
    save();
    final restarted = services.last;
    await restarted.firstReloadRequested.future
        .timeout(const Duration(seconds: 5));
    restarted.noIsolates = true;
    final vmCalls = restarted.getVmCalls;
    await _waitUntil(() => restarted.getVmCalls >= vmCalls + 2);
    restarted.noIsolates = false;
    restarted.releaseReload.complete();
    await _waitUntil(
        () => restarted.methods.contains('ext.dart_tui.reassemble'));
    expect(restarted.connections, 1);
    expect(restarted.closedConnections, 0);
    expect(processes, hasLength(2));
  });

  test('watcher events during shutdown cannot corrupt _subs iteration',
      () async {
    final root = Directory.systemTemp.createTempSync('dart_tui_dev_subs');
    addTearDown(() => root.deleteSync(recursive: true));
    final lib = Directory(p.join(root.path, 'lib'))..createSync();
    Directory(p.join(root.path, 'bin')).createSync();
    final child = _FakeProcess();
    final rootEvents = StreamController<FileSystemEvent>.broadcast();
    final cancelStarted = Completer<void>();
    final releaseCancel = Completer<void>();
    var activeLibSubs = 0;

    final overrides = _ScriptedWatches((path) {
      final normalized = p.normalize(p.absolute(path));
      if (normalized == p.normalize(p.absolute(root.path))) {
        return rootEvents.stream;
      }
      if (normalized == p.normalize(p.absolute(lib.path))) {
        final controller = StreamController<FileSystemEvent>(
          onListen: () => activeLibSubs++,
          onCancel: () => activeLibSubs--,
        );
        return controller.stream;
      }
      return null;
    });

    final signals = StreamController<ProcessSignal>.broadcast();
    final running = IOOverrides.runWithIOOverrides(
      () => DevSession(
        root: root.path,
        file: 'bin/app.dart',
        signalStream: (_) => _withAsyncCancel(
          signals.stream,
          () async {
            if (!cancelStarted.isCompleted) cancelStarted.complete();
            await releaseCancel.future;
          },
        ),
        processStarter: (_, __, {required workingDirectory, required mode}) =>
            Future.value(child),
      ).run(),
      overrides,
    );
    addTearDown(() async {
      if (!releaseCancel.isCompleted) releaseCancel.complete();
      child.exit(0);
      await signals.close();
      await rootEvents.close();
    });

    await _waitUntil(() => activeLibSubs == 1);
    child.exit(0);
    await cancelStarted.future.timeout(const Duration(seconds: 5));
    // Delete lib/ while finally is mid-way through cancelling _subs.
    lib.deleteSync(recursive: true);
    rootEvents.add(FileSystemDeleteEvent(lib.path, true));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    releaseCancel.complete();

    expect(await running.timeout(const Duration(seconds: 5)), 0);
    expect(activeLibSubs, 0);
  });

  test('a slow first answer after a restart does not lose the banner',
      () async {
    final (processes: _, :services, save: _) =
        await _restartedSession(holdGetVm: true);
    final restarted = services.last;
    await _waitUntil(() => restarted.getVmCalls > 1);
    restarted.releaseGetVm.complete();
    await _waitUntil(
        () => restarted.bannerTexts.contains('restarted: Class shape changed'));
  });

  test('a reload covers the changes reported before it reads', () async {
    final root = Directory.systemTemp.createTempSync('dart_tui_dev_covered');
    addTearDown(() => root.deleteSync(recursive: true));
    final lib = Directory(p.join(root.path, 'lib'))..createSync();
    final events = StreamController<FileSystemEvent>();
    void save() => events
        .add(FileSystemModifyEvent(p.join(lib.path, 'a.dart'), false, true));
    final child = _FakeProcess();
    final service = await _FakeVmService.start(1, holdReload: true);
    final running = IOOverrides.runWithIOOverrides(
      () => DevSession(
        root: root.path,
        file: 'lib/app.dart',
        debounce: const Duration(milliseconds: 300),
        processStarter: (_, args,
            {required workingDirectory, required mode}) async {
          _writeServiceInfo(args, service);
          return child;
        },
      ).run(),
      _ScriptedWatches(
          (path) => path == lib.path ? events.stream : const Stream.empty()),
    );
    addTearDown(() async {
      child.exit(0);
      await running.timeout(const Duration(seconds: 5));
      await service.close();
      unawaited(events.close());
    });

    save();
    await service.firstReloadRequested.future
        .timeout(const Duration(seconds: 5));
    save(); // Asks for a second reload once the debounce ends.
    await Future<void>.delayed(const Duration(milliseconds: 600));
    save(); // Its debounce still runs when the second reload starts.
    service.releaseReload.complete();
    await _waitUntil(() => service.reloadCalls == 2);
    await Future<void>.delayed(const Duration(milliseconds: 700));
    expect(service.reloadCalls, 2);

    save();
    await _waitUntil(() => service.reloadCalls == 3);
  });

  for (final timesOut in [false, true]) {
    test(
        'a late VM handshake ${timesOut ? 'timeout' : 'reply'} cannot affect a stopped child',
        () async {
      final root = Directory.systemTemp.createTempSync('dart_tui_dev_stale');
      addTearDown(() => root.deleteSync(recursive: true));
      final lib = Directory(p.join(root.path, 'lib'))..createSync();
      Directory(p.join(root.path, 'bin')).createSync();
      final source = File(p.join(lib.path, 'source.dart'))
        ..writeAsStringSync('one');
      final serviceReady = Completer<_FakeVmService>();
      final signals = StreamController<ProcessSignal>.broadcast();
      final child = _FakeProcess();

      Future<Process> startChild(
        String _,
        List<String> args, {
        required String workingDirectory,
        required ProcessStartMode mode,
      }) async {
        final service = await _FakeVmService.start(1, holdGetVm: true);
        serviceReady.complete(service);
        final infoArg = args.singleWhere(
          (arg) => arg.startsWith('--write-service-info='),
        );
        File.fromUri(Uri.parse(infoArg.split('=').last))
            .writeAsStringSync(jsonEncode({'uri': service.uri.toString()}));
        return child;
      }

      final session = DevSession(
        root: root.path,
        file: 'bin/app.dart',
        debounce: const Duration(milliseconds: 15),
        processStarter: startChild,
        vmServiceConnector: (uri) => VmServiceClient.connect(
          uri,
          timeout: const Duration(milliseconds: 250),
        ),
        signalStream: (signal) =>
            signals.stream.where((actual) => actual == signal),
      );
      final running = session.run();
      addTearDown(() async {
        child.exit(0);
        await running.timeout(const Duration(seconds: 5));
        if (serviceReady.isCompleted) {
          final service = await serviceReady.future;
          if (!service.releaseGetVm.isCompleted) {
            service.releaseGetVm.complete();
          }
          await service.close();
        }
        await signals.close();
      });

      source.writeAsStringSync('two');
      final service = await serviceReady.future.timeout(
        const Duration(seconds: 5),
      );
      await service.getVmRequested.future.timeout(const Duration(seconds: 5));
      final signalObserved = Completer<void>();
      signals.stream.listen((signal) {
        if (signal == ProcessSignal.sighup && !signalObserved.isCompleted) {
          signalObserved.complete();
        }
      });
      signals.add(ProcessSignal.sighup);
      await signalObserved.future;
      expect(child.signals, [ProcessSignal.sigterm]);
      expect(await running.timeout(const Duration(seconds: 5)), 143);

      if (!timesOut) service.releaseGetVm.complete();
      await service.connectionClosed.future.timeout(const Duration(seconds: 5));
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(child.signals, [ProcessSignal.sigterm]);
      expect(service.closedConnections, 1);
      expect(service.methods, contains('getVM'));
      expect(service.methods, isNot(contains('reloadSources')));
    }, skip: Platform.isWindows ? 'SIGHUP is not supported on Windows' : false);
  }

  test(
    'a signal during child startup is forwarded to that child',
    () async {
      final root = Directory.systemTemp.createTempSync('dart_tui_dev_signal');
      addTearDown(() => root.deleteSync(recursive: true));
      Directory(p.join(root.path, 'lib')).createSync();
      Directory(p.join(root.path, 'bin')).createSync();
      final starting = Completer<Process>();
      final started = Completer<void>();
      final signals = StreamController<ProcessSignal>.broadcast();
      final child = _FakeProcess();
      final session = DevSession(
        root: root.path,
        file: 'bin/app.dart',
        processStarter: (_, __, {required workingDirectory, required mode}) {
          started.complete();
          return starting.future;
        },
        signalStream: (signal) =>
            signals.stream.where((actual) => actual == signal),
      );
      final running = session.run();
      addTearDown(() async {
        if (!starting.isCompleted) starting.complete(child);
        child.exit(0);
        await running.timeout(const Duration(seconds: 5));
        await signals.close();
      });
      await started.future;
      final signalObserved = Completer<void>();
      signals.stream.listen((signal) {
        if (signal == ProcessSignal.sighup && !signalObserved.isCompleted) {
          signalObserved.complete();
        }
      });

      signals.add(ProcessSignal.sighup);
      await signalObserved.future;
      expect(child.signals, isEmpty);
      starting.complete(child);
      await _waitUntil(() => child.signals.isNotEmpty);
      expect(child.signals, [ProcessSignal.sigterm]);
      child.exit(0);
      expect(await running.timeout(const Duration(seconds: 5)), 143);
    },
    skip: Platform.isWindows ? 'SIGHUP is not supported on Windows' : false,
  );
}

Future<void> _waitUntil(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (DateTime.now().isBefore(deadline)) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(condition(), isTrue);
}
