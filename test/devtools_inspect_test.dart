// The app side of `dart_tui devtools`: ext.dart_tui.inspect and .model.
import 'dart:async';
import 'dart:convert';
import 'dart:developer';
import 'dart:io';

import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/src/program.dart' show setDevHooksForTesting;
import 'package:dart_tui/testing.dart';
import 'package:test/test.dart';

const _secret = 'hunter2';

final class _GoMsg extends Msg {
  _GoMsg(this.name);
  final String name;
  @override
  String toString() => 'go $name $_secret';
}

final class _DoneMsg extends Msg {}

final class _App extends Model {
  _App({
    this.commands = const {},
    this.initCmd,
    this.onMouse,
    this.onUpdate,
    this.viewPrefix,
  });

  /// The command update() returns for each [_GoMsg] name.
  final Map<String, Cmd?> commands;
  final Cmd? initCmd;
  final Cmd? Function(MouseMsg)? onMouse;
  final void Function(Msg)? onUpdate;
  final String? viewPrefix;
  int updates = 0;

  @override
  Cmd? init() => initCmd;

  @override
  (Model, Cmd?) update(Msg msg) {
    updates++;
    onUpdate?.call(msg);
    return (this, msg is _GoMsg ? commands[msg.name] : null);
  }

  @override
  View view() =>
      View(content: '${viewPrefix ?? 'é'} updates $updates', onMouse: onMouse);

  @override
  String toString() => 'App(password: $_secret)';
}

final class _SecondApp extends Model {
  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) => (this, null);

  @override
  View view() => newView('second');
}

final class _TrackingSink implements IOSink {
  final CaptureSink inner = CaptureSink();
  int flushes = 0;
  bool throwOnNextWrite = false;
  bool threw = false;
  int writesAfterThrow = 0;
  int encodingReadsAfterThrow = 0;

  String get text => inner.text;
  void clear() => inner.clear();

  @override
  Encoding get encoding {
    if (threw) encodingReadsAfterThrow++;
    return inner.encoding;
  }

  @override
  set encoding(Encoding value) => inner.encoding = value;

  @override
  void write(Object? object) {
    if (throwOnNextWrite) {
      throwOnNextWrite = false;
      threw = true;
      throw StateError('write failed');
    }
    if (threw) writesAfterThrow++;
    inner.write(object);
  }

  @override
  void writeln([Object? object = '']) {
    if (threw) writesAfterThrow++;
    inner.writeln(object);
  }

  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) =>
      inner.writeAll(objects, separator);

  @override
  void writeCharCode(int charCode) => inner.writeCharCode(charCode);

  @override
  void add(List<int> data) => inner.add(data);

  @override
  void addError(Object error, [StackTrace? stackTrace]) =>
      inner.addError(error, stackTrace);

  @override
  Future<void> addStream(Stream<List<int>> stream) => inner.addStream(stream);

  @override
  Future<void> flush() async {
    flushes++;
    await inner.flush();
  }

  @override
  Future<void> close() => inner.close();

  @override
  Future<void> get done => inner.done;
}

void main() {
  late Map<String, ServiceExtensionHandler> handlers;
  late List<Map<String, Object?>> batches;

  List<Map<String, Object?>> plainBatches() => [
        for (final batch in batches)
          if (batch['kind'] == 'dart_tui.inspect') batch,
      ];

  List<Map<String, Object?>> rawBatches() => [
        for (final batch in batches)
          if (batch['kind'] == 'dart_tui.inspect.raw') batch,
      ];

  List<Map<String, Object?>> eventsFrom(
    List<Map<String, Object?>> source, [
    String? kind,
  ]) =>
      [
        for (final batch in source)
          for (final event in batch['events']! as List<Map<String, Object?>>)
            if (kind == null || event['kind'] == kind) event,
      ];

  List<Map<String, Object?>> events([String? kind]) =>
      eventsFrom(batches, kind);

  void hooks({
    Duration lease = const Duration(seconds: 10),
    void Function(String kind, Map<String, Object?> data)? onPost,
  }) {
    handlers = {};
    batches = [];
    setDevHooksForTesting(
      serviceUri: () async => Uri.parse('http://127.0.0.1:1/'),
      register: (method, handler) => handlers[method] = handler,
      post: onPost ??
          (kind, data) {
            // Runs in the root zone, where expect does not work.
            if (kind != 'dart_tui.inspect' && kind != 'dart_tui.inspect.raw') {
              throw StateError(kind);
            }
            // What the tool gets, and proof that every event can be encoded.
            final decoded =
                jsonDecode(jsonEncode(data)) as Map<String, Object?>;
            batches.add({
              ...decoded,
              'kind': kind,
              'events': [
                for (final event in decoded['events']! as List)
                  event as Map<String, Object?>,
              ],
            });
          },
      lease: lease,
    );
  }

  Future<ServiceExtensionResponse> call(String method,
          [Map<String, String> params = const {}]) =>
      handlers['ext.dart_tui.$method']!('ext.dart_tui.$method', params);

  Future<Map<String, Object?>> inspect(Map<String, String> params) async =>
      jsonDecode((await call('inspect', params)).result!)
          as Map<String, Object?>;

  Future<void> until(bool Function() test) async {
    for (var i = 0; i < 400 && !test(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(test(), isTrue, reason: 'events: ${events()}');
  }

  Future<(Program, CaptureSink, Future<Model>)> start(
    _App app, {
    List<ProgramOption> options = const [],
    bool watch = true,
    bool raw = false,
  }) async {
    final out = CaptureSink();
    final program = Program(options: [
      withInput(null),
      withOutput(out),
      withWindowSize(60, 10),
      withColorProfile(ColorProfile.noColor),
      withEnvironment(const {'API_TOKEN': _secret}),
      withoutSignalHandler(),
      ...options,
    ]);
    final done = program.run(app);
    await until(() => handlers.length == 4);
    if (watch) await inspect({'on': 'true', if (raw) 'raw': 'true'});
    addTearDown(() async {
      program.kill();
      await done;
    });
    return (program, out, done);
  }

  setUp(() {
    hooks();
    final profile = Style.defaultProfile;
    final dark = Style.hasDarkBackground;
    addTearDown(() {
      Style.defaultProfile = profile;
      Style.hasDarkBackground = dark;
      setDevHooksForTesting();
    });
  });

  test('off by default; on and off again', () async {
    final (program, _, _) = await start(_App(), watch: false);
    program.send(_DoneMsg());
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(batches, isEmpty);

    final answer = await inspect({'on': 'true'});
    expect(answer['version'], 1);
    expect(answer['leaseMs'], 10000);
    expect((answer['programs']! as List).single, containsPair('type', '_App'));
    program.send(_DoneMsg());
    await until(() => events('msg').isNotEmpty);

    await inspect({'on': 'false'});
    batches.clear();
    program.send(_DoneMsg());
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(batches, isEmpty);
  });

  test('on must be true or false', () async {
    await start(_App(), watch: false);
    expect((await call('inspect')).errorCode,
        ServiceExtensionResponse.invalidParams);
  });

  test('a message has its type, summary and update time', () async {
    final (program, _, _) = await start(_App());
    program.send(keyPressFor('enter'));
    program.send(PrintLineMsg(_secret));
    await until(() => events('msg').length == 2);
    final [enter, print] = events('msg');
    expect(enter['type'], 'KeyPressMsg');
    expect(enter['text'], 'enter');
    expect(enter['us'], isA<int>());
    expect(enter, isNot(contains('filter')));
    // The runtime handles it before update.
    expect(print['type'], 'PrintLineMsg');
    expect(print, isNot(contains('us')));
  });

  test('a filter shows what it dropped and replaced', () async {
    final (program, _, _) = await start(_App(), options: [
      withFilter((_, msg) => switch (msg) {
            FocusMsg() => null,
            BlurMsg() => _DoneMsg(),
            _ => msg,
          }),
    ]);
    program.send(FocusMsg());
    program.send(BlurMsg());
    await until(() => events('msg').length == 2);
    final [dropped, replaced] = events('msg');
    expect(dropped['filter'], 'dropped');
    expect(dropped, isNot(contains('us')));
    expect(replaced['type'], 'BlurMsg');
    expect(replaced['filter'], 'replaced by _DoneMsg');
    expect(replaced['us'], isA<int>());
  });

  test('every command knows its message: plain, batch, sequence, nested',
      () async {
    Msg done() => _DoneMsg();
    Msg fail() => throw StateError(_secret);
    final (program, _, _) = await start(
        _App(commands: {
          'plain': done,
          'batch': batch([
            done,
            sequence([
              done,
              batch([done, done]),
            ]),
          ]),
          'slow': () async {
            await Future<void>.delayed(const Duration(milliseconds: 30));
            return null;
          },
          'fail': fail,
        }),
        options: [withoutCatchPanics()]);

    program.send(_GoMsg('plain'));
    await until(() => events('cmd').length == 1);
    final plain = events('cmd').single;
    expect(plain['by'], '_GoMsg');
    expect(plain['byId'], events('msg').first['id']);
    expect(plain['result'], '_DoneMsg');

    // batch, done, sequence, done, batch, done, done.
    batches.clear();
    program.send(_GoMsg('batch'));
    await until(() => events('cmd').length == 7);
    final id =
        events('msg').firstWhere((event) => event['type'] == '_GoMsg')['id'];
    for (final cmd in events('cmd')) {
      expect(cmd['by'], '_GoMsg', reason: '$cmd');
      expect(cmd['byId'], id);
    }
    expect(events('cmd').map((cmd) => cmd['result']),
        containsAll(['BatchMsg 2 commands', 'SequenceMsg 2 commands']));

    batches.clear();
    program.send(_GoMsg('slow'));
    await until(() => events('cmd').length == 1);
    expect(events('cmd').single['us'], greaterThan(25000));
    expect(events('cmd').single, isNot(contains('result')));

    batches.clear();
    program.send(_GoMsg('fail'));
    await until(() => events('cmd').length == 1);
    expect(events('cmd').single['error'], 'StateError [hidden]');
  });

  test('a filter that replaces a batch keeps the cause', () async {
    Msg done() => _DoneMsg();
    final (program, _, _) = await start(
      _App(commands: {
        'batch': batch([done, done])
      }),
      options: [
        withFilter((_, msg) => msg is BatchMsg ? BatchMsg([...msg.cmds]) : msg),
      ],
    );
    program.send(_GoMsg('batch'));
    await until(() => events('cmd').length == 3);
    expect(events('cmd').map((cmd) => cmd['by']).toSet(), {'_GoMsg'});
  });

  test('init and mouse handler commands have a cause', () async {
    final gate = Completer<void>();
    final (program, _, _) = await start(_App(
      // Runs its command after the inspector attached.
      initCmd: () async {
        await gate.future;
        return BatchMsg([() => _DoneMsg()]);
      },
      onMouse: (_) => () => _DoneMsg(),
    ));
    gate.complete();
    await until(() => events('cmd').length == 1);
    expect(events('cmd').single['by'], 'init()');

    batches.clear();
    program
        .send(MouseClickMsg(const Mouse(x: 1, y: 2, button: MouseButton.left)));
    await until(() => events('cmd').length == 1);
    expect(events('cmd').single['by'], 'MouseClickMsg left at 1,2');
  });

  test("an exec's follow-up batch keeps the cause", () async {
    final (program, _, _) = await start(_App(commands: {
      'exec': execProcess(
        'dart',
        ['--version', _secret],
        inheritStdio: false,
        onExit: (_) => BatchMsg([() => _DoneMsg()]),
      ),
    }));
    program.send(_GoMsg('exec'));
    await until(() => events('cmd').length == 2);
    expect(events('cmd').map((cmd) => cmd['by']), ['_GoMsg', '_GoMsg']);
    expect(events('msg').map((msg) => msg['type']), contains('ExecMsg'));
    expect(jsonEncode(batches), isNot(contains(_secret)));
  });

  for (final cell in [false, true]) {
    test('a frame has its times and UTF-8 bytes (cell renderer: $cell)',
        () async {
      final (program, out, _) = await start(_App(), options: [
        withAltScreen(),
        withFps(10), // 100 ms between frames
        if (cell) withCellRenderer(),
      ]);
      await Future<void>.delayed(const Duration(milliseconds: 150));
      out.clear();
      batches.clear();
      program.send(_DoneMsg());
      await until(() => events('frame').isNotEmpty);
      final frame = events('frame').first;
      expect(frame['bytes'], utf8.encode(out.text).length);
      expect(frame['bytes'], greaterThan(0));
      expect(frame['viewUs'], isA<int>());

      // The next frame waits for the frame rate; the wait does not count.
      batches.clear();
      program.send(_DoneMsg());
      await until(() => events('frame').isNotEmpty);
      expect(events('frame').first['us'], lessThan(80000));
    });
  }

  test('the output is the same with and without an inspector', () async {
    Future<String> run({required bool watch}) async {
      hooks();
      final (program, out, done) =
          await start(_App(), watch: watch, options: [withAltScreen()]);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      program.send(_DoneMsg());
      await Future<void>.delayed(const Duration(milliseconds: 30));
      program.quit();
      await done;
      return out.text;
    }

    expect(await run(watch: true), await run(watch: false));
  });

  test('start and stop; the last events go out before run returns', () async {
    final (first, _, firstDone) = await start(_App());
    final (program, _, done) = await start(_App());
    await until(() => events('program').isNotEmpty);
    expect(events('program').single['what'], 'start');
    program.quit();
    await done;
    await until(() => events('program').length == 2);
    expect(events('program').last['what'], 'stop');

    // The last program: nothing is left to a timer.
    first.quit();
    await firstDone;
    expect(events('program').last['what'], 'stop');
    expect(events('msg').last['type'], 'QuitMsg');
  });

  test('a storm is capped and the rest is counted', () async {
    final (program, _, _) = await start(_App());
    for (var i = 0; i < 2000; i++) {
      program.send(_DoneMsg());
    }
    await until(() => batches.isNotEmpty);
    expect(events().length, lessThanOrEqualTo(500));
    expect(batches.first['dropped'], greaterThan(1000));
    program.send(_DoneMsg());
    await until(() => batches.length > 1);
    expect(batches.last['dropped'], 0);
  });

  test('the stream ends when the inspector stops renewing', () async {
    hooks(lease: const Duration(milliseconds: 400));
    final (program, _, _) = await start(_App());
    await Future<void>.delayed(const Duration(milliseconds: 450));
    batches.clear();
    program.send(_DoneMsg());
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(batches, isEmpty);
    // It can come back.
    await inspect({'on': 'true'});
    program.send(_DoneMsg());
    await until(() => batches.isNotEmpty);
  });

  test('one inspector leaving does not stop another; raw ends with its owner',
      () async {
    final (program, _, _) = await start(_App(), watch: false);
    final plainAnswer = await inspect({'on': 'true', 'client': 'a'});
    final rawAnswer =
        await inspect({'on': 'true', 'client': 'b', 'raw': 'true'});
    expect(plainAnswer['run'], isA<int>());
    expect(rawAnswer['run'], isA<int>());
    expect(rawAnswer['run'], isNot(plainAnswer['run']));

    program.send(keyPressFor('x'));
    await until(() =>
        eventsFrom(plainBatches(), 'msg').isNotEmpty &&
        eventsFrom(rawBatches(), 'msg').isNotEmpty);
    expect(plainBatches().single['run'], plainAnswer['run']);
    expect(rawBatches().single['run'], rawAnswer['run']);
    expect(eventsFrom(plainBatches(), 'msg').single['text'], '[hidden]');
    expect(eventsFrom(rawBatches(), 'msg').single['text'], 'x');

    await inspect({'on': 'false', 'client': 'b'});
    batches.clear();
    program.send(keyPressFor('x'));
    await until(() => eventsFrom(plainBatches(), 'msg').isNotEmpty);
    expect(eventsFrom(plainBatches(), 'msg').single['text'], '[hidden]');
    expect(rawBatches(), isEmpty);
  });

  test('a dangling raw lease never leaks raw text onto dart_tui.inspect',
      () async {
    final (program, _, _) = await start(_App(), watch: false);
    // Client 'raw' attaches and never calls on=false.
    await inspect({'on': 'true', 'client': 'raw', 'raw': 'true'});
    await inspect({'on': 'true', 'client': 'plain'});

    program.send(PasteMsg(_secret));
    program.send(keyPressFor('h'));
    await until(() => eventsFrom(plainBatches(), 'msg').length == 2);

    expect(jsonEncode(plainBatches()), isNot(contains(_secret)));
    expect(
      [for (final event in eventsFrom(plainBatches(), 'msg')) event['text']],
      ['[hidden]', '[hidden]'],
    );
  });

  test('enabling raw mid-batch does not retroactively expose buffered secrets',
      () async {
    final pasted = Completer<void>();
    final (program, _, _) = await start(
      _App(onUpdate: (msg) {
        if (msg is PasteMsg && !pasted.isCompleted) pasted.complete();
      }),
      watch: false,
    );
    await inspect({'on': 'true', 'client': 'a'});

    program.send(PasteMsg(_secret));
    await pasted.future;
    // Buffered in _events, not flushed yet.
    expect(batches, isEmpty);

    await inspect({'on': 'true', 'client': 'b', 'raw': 'true'});
    program.send(PasteMsg('after'));
    await until(() => eventsFrom(rawBatches(), 'msg').length >= 2);

    expect(jsonEncode(batches), isNot(contains(_secret)));
    final rawMsgs = eventsFrom(rawBatches(), 'msg');
    expect(rawMsgs[0]['text'], '[hidden]');
    expect(rawMsgs[1]['text'], 'after');
    for (final msg in eventsFrom(plainBatches(), 'msg')) {
      expect(msg['text'], '[hidden]');
    }
  });

  test('an expired inspector is not resurrected by a new on=true call',
      () async {
    hooks(lease: const Duration(milliseconds: 40));
    final ready = Completer<void>();
    final staleSeen = Completer<void>();
    final (program, _, done) = await start(
      _App(onUpdate: (msg) {
        if (msg is EnvMsg && !ready.isCompleted) ready.complete();
        if (msg is PasteMsg && !staleSeen.isCompleted) staleSeen.complete();
      }),
      watch: false,
    );
    await ready.future;

    // Without any event checking _watched, expiry still starts a fresh run.
    final first = await inspect({'on': 'true', 'client': 'a'});
    await Future<void>.delayed(const Duration(milliseconds: 80));
    final second = await inspect({'on': 'true', 'client': 'b'});
    expect(second['run'], greaterThan(first['run']! as int));

    // Pre-expiry buffered events are discarded, not delivered under the new run.
    program.send(PasteMsg('stale'));
    await staleSeen.future;
    await Future<void>.delayed(const Duration(milliseconds: 55));
    expect(batches, isEmpty);
    final third = await inspect({'on': 'true', 'client': 'c'});
    expect(third['run'], greaterThan(second['run']! as int));

    // Quit flushes synchronously before the 40 ms lease expires.
    program.send(_DoneMsg());
    program.quit();
    await done;
    expect(batches.single['run'], third['run']);
    expect(
        events('msg').map((event) => event['type']), ['_DoneMsg', 'QuitMsg']);
  });

  test('a slow command finishing under a later inspector run omits byId',
      () async {
    final finishCmd = Completer<void>();
    final (program, _, _) = await start(
      _App(commands: {
        'slow': () async {
          await finishCmd.future;
          return _DoneMsg();
        },
      }),
      watch: false,
    );

    final run1 = await inspect({'on': 'true', 'client': 'a'});
    program.send(_GoMsg('slow'));
    await until(() => events('msg').isNotEmpty);
    expect(events('msg').single['id'], 1);

    await inspect({'on': 'false', 'client': 'a'});
    batches.clear();

    final run2 = await inspect({'on': 'true', 'client': 'b'});
    expect(run2['run'], greaterThan(run1['run']! as int));
    program.send(FocusMsg());
    await until(() => events('msg').isNotEmpty);
    expect(events('msg').single['id'], 1);
    expect(events('msg').single['type'], 'FocusMsg');

    finishCmd.complete();
    await until(() => events('cmd').length == 1);
    final cmd = events('cmd').single;
    expect(cmd['by'], '_GoMsg');
    expect(cmd['result'], '_DoneMsg');
    expect(cmd, isNot(contains('byId')));
  });

  test('a throwing _devPost does not crash the app or abort cleanup', () async {
    var postCalls = 0;
    hooks(onPost: (_, __) {
      postCalls++;
      throw StateError('post failed');
    });
    final sink = _TrackingSink();
    final program = Program(options: [
      withInput(null),
      withOutput(sink),
      withWindowSize(60, 10),
      withColorProfile(ColorProfile.noColor),
      withoutSignalHandler(),
    ]);
    final done = program.run(_App());
    addTearDown(program.kill);
    await until(() => handlers.length == 4);
    await inspect({'on': 'true'});

    program.send(_DoneMsg());
    await until(() => postCalls > 0);
    final callsBeforeQuit = postCalls;

    program.quit();
    final model = await done;
    expect(model, isA<_App>());
    expect(postCalls, greaterThan(callsBeforeQuit));
    expect(sink.flushes, greaterThan(0));
    expect(sink.text, isNotEmpty);
  });

  test('killing run 1 and starting run 2 keeps run 2 in live programs',
      () async {
    final program = Program(options: [
      withInput(null),
      withOutput(CaptureSink()),
      withWindowSize(60, 10),
      withColorProfile(ColorProfile.noColor),
      withoutSignalHandler(),
    ]);
    addTearDown(program.kill);

    final run1 = program.run(_App());
    await until(() => handlers.length == 4);
    final before =
        jsonDecode((await call('model')).result!) as Map<String, Object?>;
    expect((before['programs']! as List).single, containsPair('type', '_App'));

    program.kill();
    final run2 = program.run(_SecondApp());
    await run1;
    await Future<void>.delayed(const Duration(milliseconds: 20));

    final during =
        jsonDecode((await call('model')).result!) as Map<String, Object?>;
    expect(
      (during['programs']! as List).single,
      containsPair('type', '_SecondApp'),
    );

    program.quit();
    await run2;
    final after =
        jsonDecode((await call('model')).result!) as Map<String, Object?>;
    expect(after['programs'], isEmpty);
  });

  test('frame bytes count unpaired surrogates and non-UTF-8 encodings',
      () async {
    final (program, out, done) = await start(
      _App(viewPrefix: 'a\uD83Db\uDE00c\uD83D\uDE00\uDE00\uD83D'),
      options: [withAltScreen(), withFps(10)],
    );
    await Future<void>.delayed(const Duration(milliseconds: 150));
    out.clear();
    batches.clear();
    program.send(_DoneMsg());
    await until(() => events('frame').isNotEmpty);
    expect(out.text, contains('\uD83D'));
    expect(events('frame').first['bytes'], utf8.encode(out.text).length);
    program.quit();
    await done;

    // Non-UTF-8 encoding counts using the sink's encoding.
    final (latinProgram, latinOut, _) = await start(
      _App(),
      options: [withAltScreen(), withFps(10)],
    );
    latinOut.encoding = latin1;
    await Future<void>.delayed(const Duration(milliseconds: 150));
    latinOut.clear();
    batches.clear();
    latinProgram.send(_DoneMsg());
    await until(() => events('frame').isNotEmpty);
    final latinBytes = latin1.encode(latinOut.text).length;
    expect(latinBytes, lessThan(utf8.encode(latinOut.text).length));
    expect(events('frame').first['bytes'], latinBytes);
  });

  test('frame byte counting stops when rendering throws', () async {
    final sink = _TrackingSink();
    final program = Program(options: [
      withInput(null),
      withOutput(sink),
      withAltScreen(),
      withWindowSize(60, 10),
      withColorProfile(ColorProfile.noColor),
      withoutSignalHandler(),
    ]);
    final done = program.run(_App());
    addTearDown(program.kill);
    await until(() => handlers.length == 4);
    await inspect({'on': 'true'});

    // Let startup and one inspected frame complete and flush before faulting.
    program.send(_DoneMsg());
    await until(() => events('frame').isNotEmpty);
    batches.clear();

    sink.throwOnNextWrite = true;
    program.send(_DoneMsg());
    await expectLater(done, throwsA(isA<StateError>()));
    expect(sink.threw, isTrue);
    expect(sink.writesAfterThrow, greaterThan(0));
    expect(sink.encodingReadsAfterThrow, 0);
    expect(events('msg').map((event) => event['type']), contains('_DoneMsg'));
    expect(events('frame'), isEmpty);
  });

  test('no text of the app leaves it without raw', () async {
    final (program, _, _) = await start(
      _App(commands: {
        'clip': setClipboard(_secret),
        'title': setWindowTitle(_secret),
        'print': println(_secret),
        'own': () => _GoMsg('none'),
        'batch': batch([setClipboard(_secret), raw(_secret)]),
      }),
      options: [
        withFilter((_, msg) => msg is FocusMsg ? PasteMsg(_secret) : msg)
      ],
    );
    for (final name in ['clip', 'title', 'print', 'own', 'batch']) {
      program.send(_GoMsg(name));
    }
    program.send(FocusMsg());
    program.send(EnvMsg(const {'API_TOKEN': _secret}));
    program.send(ClipboardMsg(content: _secret, selection: 99));
    program.send(ValidationFailedMsg(_secret));
    for (final rune in _secret.runes) {
      program.send(keyPressFor(String.fromCharCode(rune)));
    }
    await until(() => events('msg').length >= 20 && events('cmd').length >= 7);
    final sent = jsonEncode(batches);
    expect(sent, isNot(contains(_secret)));
    expect(
      [
        for (final event in events('msg'))
          if (event['type'] == 'KeyPressMsg') event['text'],
      ],
      List.filled(_secret.length, '[hidden]'),
    );
  });

  test('the model shows its type, and its text only with raw', () async {
    final (_, _, _) = await start(_App(), watch: false);
    final safe = (await call('model')).result!;
    expect(safe, isNot(contains(_secret)));
    expect((jsonDecode(safe) as Map)['programs'], [
      {'id': isA<int>(), 'type': '_App'},
    ]);
    final raw = (await call('model', {'raw': 'true'})).result!;
    expect((jsonDecode(raw) as Map)['programs'], [
      {'id': isA<int>(), 'type': '_App', 'text': 'App(password: $_secret)'},
    ]);
  });
}
