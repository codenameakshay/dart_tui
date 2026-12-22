// The app side of `dart_tui devtools`: ext.dart_tui.inspect and .model.
import 'dart:async';
import 'dart:convert';
import 'dart:developer';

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
  _App({this.commands = const {}, this.initCmd, this.onMouse});

  /// The command update() returns for each [_GoMsg] name.
  final Map<String, Cmd?> commands;
  final Cmd? initCmd;
  final Cmd? Function(MouseMsg)? onMouse;
  int updates = 0;

  @override
  Cmd? init() => initCmd;

  @override
  (Model, Cmd?) update(Msg msg) {
    updates++;
    return (this, msg is _GoMsg ? commands[msg.name] : null);
  }

  @override
  View view() => View(content: 'é updates $updates', onMouse: onMouse);

  @override
  String toString() => 'App(password: $_secret)';
}

void main() {
  late Map<String, ServiceExtensionHandler> handlers;
  late List<Map<String, Object?>> batches;

  List<Map<String, Object?>> events([String? kind]) => [
        for (final batch in batches)
          for (final event in batch['events']! as List<Map<String, Object?>>)
            if (kind == null || event['kind'] == kind) event,
      ];

  void hooks({Duration lease = const Duration(seconds: 10)}) {
    handlers = {};
    batches = [];
    setDevHooksForTesting(
      serviceUri: () async => Uri.parse('http://127.0.0.1:1/'),
      register: (method, handler) => handlers[method] = handler,
      post: (kind, data) {
        // Runs in the root zone, where expect does not work.
        if (kind != 'dart_tui.inspect') throw StateError(kind);
        // What the tool gets, and proof that every event can be encoded.
        final decoded = jsonDecode(jsonEncode(data)) as Map<String, Object?>;
        batches.add({
          ...decoded,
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
    await inspect({'on': 'true', 'client': 'a'});
    await inspect({'on': 'true', 'client': 'b', 'raw': 'true'});
    program.send(keyPressFor('x'));
    await until(() => events('msg').isNotEmpty);
    expect(events('msg').single['text'], 'x');

    await inspect({'on': 'false', 'client': 'b'});
    batches.clear();
    program.send(keyPressFor('x'));
    await until(() => events('msg').isNotEmpty);
    expect(events('msg').single['text'], '[hidden]');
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
