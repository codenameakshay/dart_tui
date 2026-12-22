import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:dart_tui/cli.dart';
import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/src/program.dart' show PlainSession, SyncPlainSession;

Future<void> main(List<String> arguments) async {
  final scenario = arguments.isEmpty ? null : arguments.single;
  if (scenario == 'concurrent') {
    await _runConcurrentPrograms();
    return;
  }
  if (scenario == 'eof') {
    await _runAfterEof();
    return;
  }
  if (scenario == 'term') {
    await _runSignalLifecycle();
    return;
  }
  if (scenario == 'inherited-pipe') {
    await _runInheritedPipe();
    return;
  }
  if (scenario == 'inherited-overlap-kill' ||
      scenario == 'inherited-overlap-quit') {
    await _runInheritedPipe(interruption: scenario!.split('-').last);
    return;
  }
  if (scenario == 'inherited-wait-child') {
    final stopped = ProcessSignal.sigterm.watch();
    final stop = stopped.first;
    stdout.writeln('PIPE_WAIT_CHILD:$pid');
    await stop;
    return;
  }
  if (scenario == 'inherited-pipe-child') {
    stdout.writeln('PIPE_CHILD_READY');
    await Future<void>.delayed(const Duration(milliseconds: 200));
    stdout.writeln('PIPE_CHILD_GOT:${stdin.readLineSync()}');
    return;
  }
  if (scenario == 'unrecognized-seq') {
    await _runUnrecognizedSeq();
    return;
  }
  if (scenario == 'invalid-utf8-esc' ||
      scenario == 'invalid-utf8-ascii' ||
      scenario == 'invalid-utf8-lead') {
    await _runInvalidUtf8Split();
    return;
  }
  if (scenario == 'kill-restart') {
    await _runKillRestart();
    return;
  }
  if (scenario == 'wait-after-kill') {
    await _runWaitAfterKill();
    return;
  }
  if (scenario == 'wait-unstarted') {
    await _runWaitUnstarted();
    return;
  }
  if (scenario == 'concurrent-late-join') {
    await _runConcurrentLateJoin();
    return;
  }
  if (scenario == 'eof-empty-plain') {
    await _runEofEmptyPlain();
    return;
  }
  if (scenario == 'eof-lines-plain') {
    await _runEofLinesPlain();
    return;
  }

  await _runOtherIsolates();
}

Future<void> _runInheritedPipe({String? interruption}) async {
  final executor = Program(options: [withoutRenderer(), withInput(null)]);
  final reader = Program(options: [withoutRenderer()]);
  void startExec() {
    executor.send(ExecMsg(
      cmd: Platform.resolvedExecutable,
      args: [Platform.script.toFilePath(), 'inherited-pipe-child'],
      onExit: (code) {
        stdout.writeln('PIPE_EXEC_DONE:$code');
        return QuitMsg();
      },
    ));
  }

  final firstExecutor = Program(options: [withoutRenderer(), withInput(null)]);
  var signals = 0;
  final control = interruption == null
      ? null
      : ProcessSignal.sigusr1.watch().listen((_) {
          if (++signals == 1) {
            startExec();
          } else {
            if (interruption == 'kill') {
              firstExecutor.kill();
            } else {
              firstExecutor.quit();
            }
            stdout.writeln('PIPE_A_REQUESTED:$interruption');
          }
        });
  try {
    await Future.wait([
      executor.run(_QuitOnKey(() {})),
      reader.run(_InheritedPipeReader(startExec)),
      if (interruption != null)
        firstExecutor.run(_WaitChild()).then((_) {
          stdout.writeln('PIPE_A_DONE');
        }),
    ]);
  } finally {
    await control?.cancel();
  }
  stdout.writeln('PIPE_DONE');
}

final class _WaitChild extends Model {
  @override
  Cmd? init() => execProcess(
        Platform.resolvedExecutable,
        [Platform.script.toFilePath(), 'inherited-wait-child'],
        onExit: (_) => QuitMsg(),
      );

  @override
  (Model, Cmd?) update(Msg msg) => (this, null);

  @override
  View view() => newView('');
}

final class _InheritedPipeReader extends Model {
  _InheritedPipeReader(this.startExec);
  final void Function() startExec;

  @override
  Cmd? init() => () {
        stdout.writeln('PIPE_READY');
        return null;
      };

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is! KeyMsg) return (this, null);
    if (msg.key == 's') startExec();
    if (msg.key == 'q') return (this, () => QuitMsg());
    if (msg.key != 's') stdout.writeln('PIPE_READER_KEY:${msg.key}');
    return (this, null);
  }

  @override
  View view() => newView('');
}

Future<void> _runOtherIsolates() async {
  stdout.writeln('ROOT_ISOLATE:${Isolate.current.debugName}');
  // Only the main isolate reads default stdin; other isolates must say where
  // their input comes from.
  final refused = await Isolate.run(() async {
    try {
      await Program(options: [withoutRenderer()]).run(_QuitImmediately());
      return 'ran';
    } on StateError catch (error) {
      return 'refused ${error.message}';
    }
  });
  stdout.writeln('CHILD_DEFAULT:$refused');
  final explicit = await Isolate.run(() async {
    await Program(options: [withoutRenderer(), withInput(null)])
        .run(_QuitImmediately());
    await Program(options: [
      withoutRenderer(),
      withInput(Stream<List<int>>.value([113])),
    ]).run(_QuitOnKey(() {}));
    return 'ok';
  });
  stdout.writeln('CHILD_EXPLICIT:$explicit');
  await Program(options: [withoutRenderer()]).run(_QuitOnKey(
    () => stdout.writeln('MAIN_READY'),
  ));
  stdout.writeln('MAIN_DONE');
}

Future<void> _runConcurrentPrograms() async {
  var readyPrograms = 0;
  void ready() {
    readyPrograms++;
    if (readyPrograms == 2) stdout.writeln('CONCURRENT_READY');
  }

  await Future.wait([
    Program(options: [withoutRenderer()]).run(_QuitOnKey(ready)),
    Program(options: [withoutRenderer()]).run(_QuitOnKey(ready)),
  ]);
  stdout.writeln('CONCURRENT_DONE');
}

Future<void> _runAfterEof() async {
  await Program(options: [withoutRenderer()]).run(_QuitOnKey(
    () => stdout.writeln('EOF_READY'),
  ));
  stdout.writeln('EOF_FIRST_DONE');
  await Program(options: [withoutRenderer()]).run(_QuitImmediately());
  stdout.writeln('EOF_CHAIN_DONE');
}

Future<void> _runSignalLifecycle() async {
  var vetoFirstQuit = true;
  final program = Program(options: [
    withoutRenderer(),
    withFilter((_, msg) {
      if (msg is QuitMsg && vetoFirstQuit) {
        vetoFirstQuit = false;
        stdout.writeln('TERM_VETOED');
        return null;
      }
      return msg;
    }),
  ]);
  await program.run(_SignalReadyModel());
  stdout.writeln('TERM_PROGRAM_DONE');
  Timer.periodic(const Duration(days: 1), (_) {});
  stdout.writeln('TERM_AFTER_READY');
}

final class _QuitImmediately extends Model {
  @override
  Cmd? init() => () => QuitMsg();

  @override
  (Model, Cmd?) update(Msg msg) => (this, null);

  @override
  View view() => newView('');
}

final class _QuitOnKey extends Model {
  _QuitOnKey(this.onReady);
  final void Function() onReady;

  @override
  Cmd? init() => () {
        onReady();
        return null;
      };

  @override
  (Model, Cmd?) update(Msg msg) =>
      msg is KeyMsg && msg.key == 'q' ? (this, () => QuitMsg()) : (this, null);

  @override
  View view() => newView('');
}

final class _SignalReadyModel extends Model {
  @override
  Cmd? init() => () {
        stdout.writeln('TERM_READY');
        return null;
      };

  @override
  (Model, Cmd?) update(Msg msg) => (this, null);

  @override
  View view() => newView('');
}

Future<void> _runUnrecognizedSeq() async {
  await Program(options: [withoutRenderer()]).run(_QuitOnKey(
    () => stdout.writeln('UNREC_READY'),
  ));
  final sink = _DiscardSink();
  final session = PlainSession.open(
    Program(options: [withPlainMode(), withOutput(sink)]),
  )!;
  final line = await session.run((s) => s.readLine());
  await sink.close();
  stdout.writeln('UNREC_NEXT:${line == null ? '<null>' : jsonEncode(line)}');
  stdout.writeln('UNREC_DONE');
}

Future<void> _runInvalidUtf8Split() async {
  await Program(options: [withoutRenderer()]).run(_QuitOnUnknown(
    () => stdout.writeln('UTF8_READY'),
  ));
  final keys = <String>[];
  await Program(options: [withoutRenderer()]).run(_CollectKeysModel(
    1,
    keys,
  ));
  stdout.writeln('UTF8_NEXT:${keys.join(',')}');
  stdout.writeln('UTF8_DONE');
}

Future<void> _runKillRestart() async {
  final program = Program(options: [withoutRenderer()]);
  final keys = <String>[];
  Future<Model>? secondRun;
  await program.run(_TriggerModel(
    onReady: () => stdout.writeln('KILL_RESTART_READY'),
    triggerKey: 'x',
    onTrigger: () {
      program.kill();
      secondRun = program.run(_CollectKeysModel(2, keys));
    },
  ));
  await secondRun!;
  stdout.writeln('KILL_RESTART_KEYS:${keys.join()}');
  stdout.writeln('KILL_RESTART_DONE');
}

Future<void> _runWaitAfterKill() async {
  final sink = _DelayedFlushSink(const Duration(milliseconds: 150));
  final program = Program(options: [
    withOutput(sink),
    withFps(1),
    withWindowSize(40, 10),
    withoutSignalHandler(),
  ]);
  final ready = Completer<void>();
  final run = program.run(_ThrottledModel(ready));
  await ready.future;
  program.send(_BumpMsg());
  await Future<void>.delayed(const Duration(milliseconds: 50));
  program.kill();
  final beforeWait = sink.flushed;
  await program.wait();
  final afterWait = sink.flushed;
  await run;
  final plainSink = _DiscardSink();
  final session = PlainSession.open(
    Program(options: [withPlainMode(), withOutput(plainSink)]),
  )!;
  final leftover = await session.run((s) => s.readLine());
  await plainSink.close();
  await sink.close();
  stdout.writeln('WAIT_BEFORE:$beforeWait');
  stdout.writeln('WAIT_AFTER:$afterWait');
  stdout.writeln('WAIT_LEFTOVER:${leftover ?? '<null>'}');
  stdout.writeln('WAIT_DONE');
}

Future<void> _runWaitUnstarted() async {
  final ready = Completer<void>();
  final program = Program(options: [withoutRenderer()]);
  final run = program.run(_ReadyOnlyModel(() {
    if (!ready.isCompleted) ready.complete();
  }));
  await ready.future;
  final sw = Stopwatch()..start();
  await Program().wait();
  sw.stop();
  stdout.writeln('UNSTARTED_MS:${sw.elapsedMilliseconds}');
  program.kill();
  await run;
  stdout.writeln('UNSTARTED_DONE');
}

Future<void> _runConcurrentLateJoin() async {
  final bKeys = <String>[];
  Future<Model>? bRun;
  final programA = Program(options: [
    withoutRenderer(),
    withFilter((_, msg) {
      if (msg is KeyMsg && msg.key == 'q' && bRun == null) {
        bRun = Program(options: [withoutRenderer()])
            .run(_CollectKeysModel(3, bKeys));
        return QuitMsg();
      }
      return msg;
    }),
  ]);
  await programA.run(_ReadyOnlyModel(
    () => stdout.writeln('LATE_A_READY'),
  ));
  await bRun!;
  stdout.writeln('LATE_B_KEYS:${bKeys.join()}');
  stdout.writeln('LATE_DONE');
}

Future<void> _runEofEmptyPlain() async {
  await Program(options: [withoutRenderer()]).run(_DelayedQuitModel(
    const Duration(milliseconds: 150),
  ));
  final loggerPlain = Logger(environment: const {}).isPlain;
  final asyncSession = PlainSession.open(
    Program(options: [withEnvironment(const {})]),
  );
  final asyncLine = asyncSession == null
      ? '<not-plain>'
      : await asyncSession.run((s) => s.readLine());
  final syncSession = SyncPlainSession.open(
    Program(options: [withEnvironment(const {})]),
    'eofSync',
  );
  final syncLine = syncSession == null
      ? '<not-plain>'
      : syncSession.run((s) => s.askText(''));
  stdout.writeln('EOF_EMPTY_LOGGER:$loggerPlain');
  stdout.writeln('EOF_EMPTY_ASYNC:${asyncLine ?? '<null>'}');
  stdout.writeln('EOF_EMPTY_SYNC:${syncLine ?? '<null>'}');
  stdout.writeln('EOF_EMPTY_DONE');
}

Future<void> _runEofLinesPlain() async {
  await Program(options: [
    withoutRenderer(),
    withFilter((_, msg) => msg is KeyMsg && msg.key == 'q' ? QuitMsg() : msg),
  ]).run(_ReadyOnlyModel(
    () => stdout.writeln('EOF_LINES_READY'),
  ));
  final loggerPlain = Logger(environment: const {}).isPlain;
  final asyncPlainDetected =
      PlainSession.open(Program(options: [withEnvironment(const {})])) != null;
  final syncCheck = SyncPlainSession.open(
    Program(options: [withEnvironment(const {})]),
    'eofLinesCheck',
  );
  final syncPlainDetected = syncCheck != null;
  syncCheck?.run((_) {});
  final sink = _DiscardSink();
  final asyncSession = PlainSession.open(
    Program(options: [withPlainMode(), withOutput(sink)]),
  )!;
  final lines = <String>[];
  await asyncSession.run((s) async {
    for (var i = 0; i < 350; i++) {
      final line = await s.readLine();
      if (line == null) break;
      lines.add(line);
    }
  });
  final syncSession = SyncPlainSession.open(
    Program(options: [withPlainMode(), withOutput(sink)]),
    'eofLinesSync',
  )!;
  syncSession.run((s) {
    while (true) {
      final line = s.askText('');
      if (line == null) break;
      lines.add(line);
    }
  });
  await sink.close();
  final first = lines.isEmpty ? '<none>' : lines.first;
  final last = lines.isEmpty ? '<none>' : lines.last;
  var mismatches = 0;
  for (var i = 0; i < lines.length; i++) {
    if (!lines[i].startsWith('line-$i:')) mismatches++;
  }
  stdout.writeln(
    'EOF_LINES_LOGGER:${loggerPlain && asyncPlainDetected && syncPlainDetected}',
  );
  stdout.writeln('EOF_LINES_COUNT:${lines.length}');
  stdout.writeln('EOF_LINES_FIRST:$first');
  stdout.writeln('EOF_LINES_LAST:$last');
  stdout.writeln('EOF_LINES_MISMATCHES:$mismatches');
  stdout.writeln('EOF_LINES_DONE');
}

final class _QuitOnUnknown extends Model {
  _QuitOnUnknown(this.onReady);
  final void Function() onReady;

  @override
  Cmd? init() => () {
        onReady();
        return null;
      };

  @override
  (Model, Cmd?) update(Msg msg) =>
      msg is KeyMsg && msg.keyEvent.code == KeyCode.unknown
          ? (this, () => QuitMsg())
          : (this, null);

  @override
  View view() => newView('');
}

final class _CollectKeysModel extends Model {
  _CollectKeysModel(this.target, this.keys);
  final int target;
  final List<String> keys;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is KeyMsg) {
      keys.add(msg.key);
      if (keys.length >= target) return (this, () => QuitMsg());
    }
    return (this, null);
  }

  @override
  View view() => newView('');
}

final class _TriggerModel extends Model {
  _TriggerModel({
    required this.onReady,
    required this.triggerKey,
    required this.onTrigger,
  });

  final void Function() onReady;
  final String triggerKey;
  final void Function() onTrigger;

  @override
  Cmd? init() => () {
        onReady();
        return null;
      };

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is KeyMsg && msg.key == triggerKey) {
      onTrigger();
    }
    return (this, null);
  }

  @override
  View view() => newView('');
}

final class _ReadyOnlyModel extends Model {
  _ReadyOnlyModel(this.onReady);
  final void Function() onReady;

  @override
  Cmd? init() => () {
        onReady();
        return null;
      };

  @override
  (Model, Cmd?) update(Msg msg) => (this, null);

  @override
  View view() => newView('');
}

final class _DelayedQuitModel extends Model {
  _DelayedQuitModel(this.delay);
  final Duration delay;

  @override
  Cmd? init() => () async {
        await Future<void>.delayed(delay);
        return QuitMsg();
      };

  @override
  (Model, Cmd?) update(Msg msg) => (this, null);

  @override
  View view() => newView('');
}

final class _BumpMsg extends Msg {}

final class _ThrottledModel extends Model {
  _ThrottledModel(this.ready, [this.count = 0]);
  final Completer<void> ready;
  final int count;

  @override
  Cmd? init() => () {
        if (!ready.isCompleted) ready.complete();
        stdout.writeln('WAIT_READY');
        return null;
      };

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is _BumpMsg) return (_ThrottledModel(ready, count + 1), null);
    return (this, null);
  }

  @override
  View view() => newView('count=$count');
}

final class _DiscardSink implements IOSink {
  final Completer<void> _done = Completer<void>();

  @override
  Encoding encoding = utf8;

  @override
  void add(List<int> data) {}

  @override
  void addError(Object error, [StackTrace? stackTrace]) {}

  @override
  Future<void> addStream(Stream<List<int>> stream) => stream.drain<void>();

  @override
  Future<void> close() async {
    if (!_done.isCompleted) _done.complete();
  }

  @override
  Future<void> get done => _done.future;

  @override
  Future<void> flush() async {}

  @override
  void write(Object? object) {}

  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) {}

  @override
  void writeCharCode(int charCode) {}

  @override
  void writeln([Object? object = '']) {}
}

final class _DelayedFlushSink extends _DiscardSink {
  _DelayedFlushSink(this.delay);
  final Duration delay;
  bool flushed = false;

  @override
  Future<void> flush() async {
    await Future<void>.delayed(delay);
    flushed = true;
  }
}
