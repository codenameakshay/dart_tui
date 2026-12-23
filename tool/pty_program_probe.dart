import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:dart_tui/cli.dart';
import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/src/posix_terminal.dart';
import 'package:ffi/ffi.dart';

import '../example/cli_logger.dart' show createProject;

final class _FailingSink implements IOSink {
  @override
  void write(Object? object) {
    if ('$object'.contains('\x1b[?25h')) throw StateError('output closed');
  }

  @override
  void writeln([Object? object = '']) => write('$object\n');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _ThrowingSecretSink implements IOSink {
  @override
  void write(Object? object) {
    if ('$object'.contains('SECRET:')) throw StateError('broken stdout');
  }

  @override
  void writeln([Object? object = '']) => write('$object\n');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _ExecSettleModel implements Model {
  const _ExecSettleModel([this.round = 0]);
  final int round;

  Cmd _spawn() => execProcess(
        '/bin/sh',
        ['-c', r'printf "EXEC_SETTLE_CHILD\n"'],
        onExit: (code) => _ExecDoneMsg(code),
      );

  @override
  Cmd? init() => _spawn();

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is _ExecDoneMsg) {
      return round < 2
          ? (_ExecSettleModel(round + 1), _spawn())
          : (this, () => quit());
    }
    return (this, null);
  }

  @override
  View view() => View(content: 'EXEC_SETTLE_READY', altScreen: true);
}

final class _QuitSoonModel implements Model {
  const _QuitSoonModel(this.delay);
  final Duration delay;

  @override
  Cmd? init() => () async {
        await Future<void>.delayed(delay);
        return QuitMsg();
      };

  @override
  (Model, Cmd?) update(Msg msg) => (this, null);

  @override
  View view() => newView('SETTLE_BYSTANDER');
}

/// Stdout that takes 250 ms to draw a prompt, so a test can type before the
/// prompt reads.
final class _SlowSink implements IOSink {
  @override
  void write(Object? object) {
    stdout.write(object);
    if ('$object'.contains('NEXT')) sleep(const Duration(milliseconds: 250));
  }

  @override
  void writeln([Object? object = '']) => write('$object\n');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Quits on `q`, Esc and Ctrl+C, and throws on `t`.
final class _EndingModel extends Model {
  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is! KeyMsg) return (this, null);
    if (msg.key == 't') throw StateError('model failed');
    return (
      this,
      {'q', 'esc', 'ctrl+c'}.contains(msg.key) ? () => quit() : null
    );
  }

  @override
  View view() => newView('ENDING_READY');
}

/// Runs a program and then [readers], one after the other. Before each one
/// `GAP<n>` is written and nothing reads for 250 ms.
Future<void> _next(List<String> readers) async {
  final program = Program();
  try {
    if (readers.first == 'wait') {
      unawaited(program.run(_EndingModel()));
      await program.wait();
    } else {
      await program.run(_EndingModel());
    }
  } on StateError catch (error) {
    stdout.writeln('ENDED_BY=${error.message}');
  }
  final plain = [withPlainMode(), withEnvironment(const {})];
  for (final (n, reader) in readers.where((r) => r != 'wait').indexed) {
    stdout.writeln('GAP$n');
    await stdout.flush();
    sleep(const Duration(milliseconds: 250));
    final got = switch (reader) {
      'async' => await promptInput('NEXT$n'),
      'sync' => promptInputSync('NEXT$n'),
      'late' => promptInputSync('NEXT$n', options: [withOutput(_SlowSink())]),
      'plain' => await promptInput('NEXT$n', options: plain),
      'syncplain' => promptInputSync('NEXT$n', options: plain),
      'child' => await (await Process.start(
              '/bin/sh', ['-c', 'read line; echo "GOT$n=[\$line]"'],
              mode: ProcessStartMode.inheritStdio))
          .exitCode,
      _ => throw StateError('unknown reader: $reader'),
    };
    if (reader != 'child') stdout.writeln('GOT$n=[$got]');
  }
  stdout.writeln('NEXT_DONE');
}

Future<void> main(List<String> arguments) async {
  if (!Platform.isLinux && !Platform.isMacOS) {
    stderr.writeln('PTY program probe requires a Unix host');
    exitCode = 64;
    return;
  }
  if (arguments.length == 1 && arguments.single.startsWith('next-')) {
    return _next(arguments.single.split('-').sublist(1));
  }
  if (arguments.length != 1 || !_scenarios.contains(arguments.single)) {
    stderr.writeln('usage: pty_program_probe.dart <${_scenarios.join('|')}>');
    exitCode = 64;
    return;
  }

  final scenario = arguments.single;
  if (scenario.contains('-narrow')) {
    await Program(options: [
      if (scenario.startsWith('alt-')) withAltScreen(),
      if (scenario.endsWith('-cell')) withCellRenderer(),
    ]).run(_NarrowModel(80, 24));
    return;
  }
  if (scenario.startsWith('alt-short')) {
    await Program(options: [
      withAltScreen(),
      if (scenario.endsWith('-cell')) withCellRenderer(),
    ]).run(_ShortModel());
    return;
  }
  if (scenario.startsWith('alt-tall')) {
    final cell = scenario.endsWith('-cell');
    await Program(options: [if (cell) withCellRenderer()])
        .run(const _AltTallModel(24));
    return;
  }
  if (scenario.startsWith('inline')) {
    // Normal-screen programs (#18): each draws where the cursor is.
    final cell = scenario.endsWith('-cell');
    final steps = scenario.startsWith('inline-chain')
        ? const ['FIRST', 'SECOND']
        : const ['INLINE'];
    for (final step in steps) {
      await Program(options: [if (cell) withCellRenderer()]).run(
          scenario.startsWith('inline-lifecycle')
              ? _InlineLifecycleModel()
              : _InlineModel(step));
    }
    return;
  }
  if (scenario.startsWith('logger-progress-end-')) {
    final logger = Logger();
    if (scenario == 'logger-progress-end-overlap') {
      final first = logger.progress('FIRST_PROGRESS');
      final second = logger.progress('SECOND_PROGRESS');
      first.complete('FIRST_DONE');
      second.complete('SECOND_DONE');
    } else {
      final progress = logger.progress('ENDING_PROGRESS');
      switch (scenario) {
        case 'logger-progress-end-complete':
          progress.complete('ENDING_COMPLETE');
          break;
        case 'logger-progress-end-fail':
          progress.fail('ENDING_FAILED');
          break;
        case 'logger-progress-end-cancel':
          progress.cancel();
          break;
      }
    }
    return;
  }
  if (scenario == 'logger-interleave') {
    final logger = Logger();
    final progress = logger.progress('INTERLEAVE_WORK');
    logger.info('INTERLEAVE_INFO');
    logger.warn('INTERLEAVE_WARN');
    await Future<void>.delayed(const Duration(milliseconds: 200));
    progress.fail('INTERLEAVE_FAILED');
    logger.info('INTERLEAVE_DONE');
    return;
  }
  if (scenario == 'logger-progress') {
    // A TUI prompt, then a progress that runs until Ctrl+C kills the process.
    final logger = Logger();
    final ok = await logger.confirm('LOGGER_CONFIRM');
    logger.info('LOGGER_ANSWER=$ok');
    logger.progress('LOGGER_WORKING');
    await Completer<void>().future;
  }
  if (scenario == 'logger-tasks') {
    // A live task list that runs until Ctrl+C kills the process.
    await Logger().tasks(concurrency: 2, [
      Task('LOGGER_TASK_DONE', (_) {}),
      for (final name in ['LOGGER_TASK_A', 'LOGGER_TASK_B'])
        Task(name, (task) async {
          task.log('$name started');
          await Completer<void>().future;
        }),
    ]);
  }
  if (scenario == 'logger-cancel') {
    await Logger().confirm('LOGGER_CONFIRM');
    stdout.writeln('LOGGER_NOT_CANCELLED');
    return;
  }
  if (scenario == 'logger-spin') {
    await spin(Future<void>.delayed(const Duration(seconds: 60)),
        label: 'SPIN_LABEL');
    stdout.writeln('SPIN_WENT_ON');
    return;
  }
  if (scenario == 'logger-spin-app') {
    var sigintCount = 0;
    final sub = ProcessSignal.sigint.watch().listen((_) {
      sigintCount++;
      stdout.writeln('APP_GOT_SIGINT');
    });
    final value = await spin(
        Future.delayed(const Duration(seconds: 2), () => 42),
        label: 'SPIN_LABEL');
    stdout.writeln('APP_SIGINT_COUNT=$sigintCount');
    stdout.writeln('SPIN_VALUE=$value');
    await sub.cancel();
    return;
  }
  if (scenario == 'logger-closed-stdin') {
    final input = StreamController<List<int>>();
    Timer(const Duration(milliseconds: 500), () => unawaited(input.close()));
    await Logger(stdin: input.stream).confirm('LOGGER_CONFIRM');
    stdout.writeln('LOGGER_NOT_CANCELLED');
    return;
  }
  if (scenario == 'logger-explicit-stdin') {
    await Program(options: [withInput(stdin)])
        .run(const _ProbeModel('sync-followup'));
    return;
  }
  if (scenario == 'exec-missing') {
    await Program(options: [withAltScreen()]).run(_ExecMissing());
    stdout.writeln('EXEC_MISSING_DONE');
    return;
  }
  if (scenario == 'logger-no-input') {
    final logger = Logger();
    stdout
      ..writeln('SELECT=${await promptSelect(['a', 'b'])}')
      ..writeln('INPUT=${await promptInput('Name?')}')
      ..writeln('SYNC=${promptConfirmSync('Sure?')}')
      ..writeln('CONFIRM=${await logger.confirm('Ok?', defaultValue: true)}')
      ..writeln('CHOICE=${logger.chooseOneSync('Which?', choices: ['x'])}')
      ..writeln('SPIN=${await spin(Future.value(42), label: 'Work')}');
    final form = await Form([
      Group([Field.input(key: 'name', title: 'Name')]),
    ]).run();
    stdout.writeln('FORM=$form');
    return;
  }
  if (scenario.startsWith('alt-no-input')) {
    await Program(options: [
      withAltScreen(),
      withMouseAllMotion(),
      withReportFocus(),
      if (scenario.endsWith('-cell')) withCellRenderer(),
    ]).run(_NoInputModel());
    stdout.writeln('NO_INPUT_DONE');
    return;
  }
  if (scenario == 'logger-flow') {
    await createProject(Logger(), step: const Duration(milliseconds: 50));
    return;
  }
  if (scenario.startsWith('sync-tui-')) {
    await _syncTui(scenario.substring('sync-tui-'.length));
    return;
  }
  if (scenario == 'sync-after-program') {
    // The paused stdin reader of a finished program must not take the keys.
    await Program(options: [withAltScreen(), withHideCursor()])
        .run(const _ProbeModel('sync-followup'));
    stdout.writeln('SYNC_RESULT=${promptConfirmSync('SYNC_PROMPT')}');
    stdout.writeln('SYNC_AFTER_ASYNC=${await promptConfirm('ASYNC_PROMPT')}');
    return;
  }
  if (scenario == 'sync-exit') {
    // Ctrl+C with the real exit: the process ends with code 130.
    promptSelectSync(const ['SYNC_A', 'SYNC_B'], title: 'SYNC_PROMPT');
    stdout.writeln('SYNC_NOT_EXITED');
    return;
  }
  if (scenario == 'sync-worker-pipe') {
    // Sync prompts in a worker isolate read the real piped stdin (#45).
    final answers = await Isolate.run(() {
      final plain = [withPlainMode(), withEnvironment(const {})];
      final logger = Logger(environment: const {'ACCESSIBLE': '1'});
      return [
        promptInputSync('NAME:', options: plain),
        logger.promptSync('ROLE:')
      ];
    });
    stdout.writeln('WORKER_ANSWERS=${answers.join('|')}');
    return;
  }
  if (scenario == 'sync-worker-exit') {
    // Ctrl+C in a worker isolate still exits the process with code 130.
    await Isolate.run(() =>
        promptSelectSync(const ['SYNC_A', 'SYNC_B'], title: 'SYNC_PROMPT'));
    stdout.writeln('SYNC_NOT_EXITED');
    return;
  }
  if (scenario == 'sync-busy') {
    final plain = [withPlainMode(), withEnvironment(const {})];
    final answer = promptInput('ASYNC:', options: plain);
    try {
      promptConfirmSync('SYNC?', options: plain);
    } on StateError catch (error) {
      stdout.writeln('SYNC_BUSY=$error');
    }
    stdout.writeln('ASYNC_ANSWER=${await answer}');
    return;
  }
  if (scenario == 'sync-busy-eof') {
    // After stdin ends, an async prompt draining the held bytes still counts
    // as a reader.
    final plain = [withPlainMode(), withEnvironment(const {})];
    final first = await promptInput('FIRST:', options: plain);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final second = promptInput('SECOND:', options: plain);
    try {
      promptConfirmSync('SYNC?', options: plain);
      stdout.writeln('SYNC_NOT_BUSY');
    } on StateError catch (error) {
      stdout.writeln('SYNC_BUSY=$error');
    }
    stdout.writeln('ANSWERS=$first|${await second}');
    return;
  }
  if (scenario == 'sync-utf8-split') {
    // The async prompt reads a chunk that ends inside a character; the sync
    // prompt gets those bytes back and reads the rest from stdin.
    final first = await promptInput('FIRST:',
        options: [withPlainMode(), withEnvironment(const {})]);
    stdout.writeln('FIRST_DONE');
    final second = promptInputSync('SECOND:',
        options: [withPlainMode(), withEnvironment(const {})]);
    stdout.writeln('ANSWERS=$first|$second');
    return;
  }
  if (scenario == 'sync-plain-chain') {
    // An async plain prompt reads ahead; the sync ones get the rest.
    final plain = [withPlainMode(), withEnvironment(const {})];
    final first = await promptInput('FIRST:', options: plain);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    final second = promptInputSync('SECOND:', options: plain);
    final third = promptInputSync('THIRD:', options: plain);
    final fourth = promptInputSync('FOURTH:', options: plain);
    stdout.writeln('ANSWERS=$first|$second|$third|$fourth');
    return;
  }
  if (scenario == 'sync-cleanup-failure') {
    final plain = [withPlainMode(), withEnvironment(const {})];
    final first = await promptInput('FIRST:', options: plain);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    Style.defaultProfile = ColorProfile.ansi;
    Style.hasDarkBackground = false;
    try {
      promptConfirmSync('FAIL:', options: [
        withPlainMode(false),
        withOutput(_FailingSink()),
        withColorProfile(ColorProfile.trueColor),
        withEnvironment(const {'COLORFGBG': '15;0'}),
      ]);
      throw StateError('expected output failure');
    } on StateError catch (error) {
      if (error.message != 'output closed') rethrow;
    }
    if (Style.defaultProfile != ColorProfile.ansi || Style.hasDarkBackground) {
      throw StateError('style not restored');
    }
    final rest = promptInputSync('REST:', options: plain);
    stdout.writeln('CLEANUP=$first|$rest');
    return;
  }
  if (scenario == 'form-checking') {
    // A form that is cancelled while its check never answers.
    final values = await Form([
      Group([
        Field.input(
          key: 'name',
          title: 'FORM_NAME',
          validateAsync: AsyncCheck<String>((_) => Completer<String?>().future),
        ),
      ]),
    ]).run(options: [withAltScreen()]);
    stdout.writeln('FORM_VALUES=$values');
    return;
  }
  if (scenario == 'plain-chain') {
    final first = await promptInput('FIRST:',
        options: [withPlainMode(), withEnvironment(const {})]);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    final second = await promptInput('SECOND:',
        options: [withPlainMode(), withEnvironment(const {})]);
    final third = await promptInput('THIRD:',
        options: [withPlainMode(), withEnvironment(const {})]);
    stdout.writeln('ANSWERS=$first|$second|$third');
    return;
  }
  if (scenario.startsWith('hidden-')) {
    final plain = [withPlainMode(), withEnvironment(const {})];
    if (scenario == 'hidden-double-stop') {
      final hidden = HiddenPosixInput.start();
      if (hidden == null) throw StateError('expected HiddenPosixInput');
      hidden.stop();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final blocks = [
        for (var i = 0; i < 2048; i++) calloc<Uint8>(1)..value = 0x42,
      ];
      try {
        hidden.stop();
        for (final block in blocks) {
          if (block.value != 0x42) {
            throw StateError(
                'double stop clobbered allocation: ${block.value}');
          }
        }
      } finally {
        for (final block in blocks) {
          calloc.free(block);
        }
      }
      stdout.writeln('DOUBLE_STOP_OK');
      return;
    }
    if (scenario == 'hidden-bare-throw') {
      final hidden = HiddenPosixInput.start();
      if (hidden == null) throw StateError('expected HiddenPosixInput');
      stdout.writeln('BARE_HIDDEN_READY');
      throw StateError('uncaught bare while hidden');
    }
    if (scenario == 'hidden-worker-async') {
      final result = await Isolate.run(() async {
        try {
          await promptInput('SECRET:',
              hidden: true,
              options: [withPlainMode(), withEnvironment(const {})]);
          return 'UNEXPECTED_OK';
        } on StateError catch (error) {
          return 'WORKER_ASYNC_REFUSED=${error.message}';
        }
      });
      stdout.writeln(result);
      return;
    }
    if (scenario == 'hidden-write-throws-async' ||
        scenario == 'hidden-write-throws-sync') {
      final options = [...plain, withOutput(_ThrowingSecretSink())];
      try {
        if (scenario == 'hidden-write-throws-sync') {
          promptInputSync('SECRET:', hidden: true, options: options);
        } else {
          await promptInput('SECRET:', hidden: true, options: options);
        }
        throw StateError('expected broken stdout');
      } on StateError catch (error) {
        if (error.message != 'broken stdout') rethrow;
        stdout.writeln('WRITE_THROW_CAUGHT');
      }
      return;
    }
    if (scenario == 'hidden-two-async' || scenario == 'hidden-two-sync') {
      final first = scenario == 'hidden-two-sync'
          ? promptInputSync('SECRET1:', hidden: true, options: plain)
          : await promptInput('SECRET1:', hidden: true, options: plain);
      stdout.writeln('P1_DONE=[$first]');
      await stdout.flush();
      final second = scenario == 'hidden-two-sync'
          ? promptInputSync('SECRET2:', hidden: true, options: plain)
          : await promptInput('SECRET2:', hidden: true, options: plain);
      stdout.writeln('P2_DONE=[$second]');
      return;
    }
    if (scenario == 'hidden-throw') {
      // When the test has seen the hidden prompt, not after a fixed time.
      ProcessSignal.sigusr1
          .watch()
          .listen((_) => throw StateError('uncaught while hidden'));
    }
    if (scenario == 'hidden-handled-once') {
      unawaited(ProcessSignal.sigint.watch().first.then((_) async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
        exit(7);
      }));
    }
    if (scenario == 'hidden-handled') {
      ProcessSignal.sigint.watch().listen((_) async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
        exit(7);
      });
    }
    final answer = scenario == 'hidden-sync'
        ? promptInputSync('SECRET:', hidden: true, options: plain)
        : await promptInput('SECRET:', hidden: true, options: plain);
    stdout.writeln('HIDDEN_ANSWER=[$answer]');
    return;
  }
  if (scenario == 'exec-settle-race') {
    var done = false;
    RandomAccessFile? held;
    final churn = Timer.periodic(const Duration(milliseconds: 1), (_) {
      final open = held;
      if (open != null) {
        held = null;
        open.closeSync();
        return;
      }
      if (!done) {
        try {
          held = File('/dev/null').openSync();
        } on FileSystemException {
          // Best-effort fd 0 contention.
        }
      }
    });
    final execProgram = Program(options: [withAltScreen(), withHideCursor()]);
    try {
      final execRun = execProgram.run(const _ExecSettleModel());
      await Future.wait([
        for (var i = 0; i < 6; i++)
          () async {
            final bystander = Program(options: [withoutRenderer()]);
            await bystander.run(_QuitSoonModel(Duration(milliseconds: i * 10)));
            if (!stdin.hasTerminal) {
              throw StateError('stdin lost terminal after settle (round $i)');
            }
            if (stdin.echoMode != stdin.echoMode) {
              throw StateError('echoMode changed unexpectedly');
            }
          }(),
      ]);
      await execRun;
    } finally {
      done = true;
      churn.cancel();
      held?.closeSync();
    }
    stdout.writeln('EXEC_SETTLE_RACE_OK');
    return;
  }
  if (scenario == 'plain-password-echo') {
    stdin.echoMode = false;
    try {
      await Form([
        Group([Field.password(key: 'secret', title: 'SECRET')]),
      ]).run(options: [withPlainMode(), withEnvironment(const {})]);
      stdout.writeln('ECHO_RESTORED=${stdin.echoMode}');
    } finally {
      stdin.echoMode = true;
    }
    return;
  }
  if (scenario == 'plain-then-tui') {
    // A plain prompt reads a line through the shared stdin owner, then a full
    // program still gets keys from the same stdin.
    final name = await promptInput('PLAIN_NAME:',
        options: [withPlainMode(), withEnvironment(const {})]);
    stdout.writeln('PLAIN_ANSWER=$name');
    await Program(options: [
      withAltScreen(),
      withHideCursor(),
      withEnvironment(const {}),
    ]).run(const _ProbeModel('plain-then-tui'));
    stdout.writeln('PLAIN_TUI_DONE');
    return;
  }
  if (scenario == 'default-chain') {
    // Sequential programs share the implicit process stdin.
    for (final step in ['chain-one', 'chain-two']) {
      await Program(options: [withAltScreen(), withHideCursor()])
          .run(_ProbeModel(step));
    }
    stdout.writeln('CHAIN_DONE');
    return;
  }
  if (scenario == 'default-exec-chain') {
    final program = Program(options: [withAltScreen(), withHideCursor()]);
    await program.run(_ProbeModel(scenario));
    stdout.writeln('EXEC_FIRST_DONE');
    await stdout.flush();
    // Leave a deterministic cooked-mode observation window before the next
    // Program enters raw mode.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await Program(options: [withAltScreen(), withHideCursor()])
        .run(const _ProbeModel('exec-followup'));
    return;
  }
  if (scenario == 'default-exec-concurrent') {
    // Another program reading stdin must not take input from an exec child.
    await Future.wait([
      Program(options: [withAltScreen(), withHideCursor()])
          .run(const _ProbeModel('default-exec')),
      Program(options: [withoutRenderer()])
          .run(const _ProbeModel('exec-bystander')),
    ]);
    stdout.writeln('CONCURRENT_EXEC_DONE');
    return;
  }
  if (scenario == 'explicit-exec') {
    await Program(options: [
      withInput(stdin),
      withAltScreen(),
      withHideCursor(),
    ]).run(const _ProbeModel('explicit-exec'));
    return;
  }
  if (scenario == 'restart-suspend') {
    late final Program program;
    program = Program(options: [
      withAltScreen(),
      withHideCursor(),
      withFilter((_, msg) {
        if (msg is SuspendMsg) {
          scheduleMicrotask(() {
            program.kill();
            unawaited(program.run(_RestartReadyModel()));
          });
        }
        return msg;
      }),
    ]);
    await program.run(const _ProbeModel('suspend'));
    return;
  }
  // `default-*` scenarios read the implicit process stdin with the default
  // signal handling, like a real application.
  final usesDefaults = scenario.startsWith('default-');
  late final Program program;
  final options = <ProgramOption>[
    if ({'stdin-quit', 'stdin-ctrl-c'}.contains(scenario))
      withInput(stdin)
    else if (!usesDefaults)
      withInput(null),
    withAltScreen(),
    withHideCursor(),
    if (!usesDefaults && !{'resize', 'stdin-ctrl-c'}.contains(scenario))
      withoutSignalHandler(),
    if (scenario == 'cancel')
      withContext(
          () => Future<void>.delayed(const Duration(milliseconds: 250))),
  ];
  program = Program(options: options);

  Timer? killTimer;
  if (scenario == 'kill') {
    killTimer = Timer(const Duration(milliseconds: 250), program.kill);
  }
  await program.run(_ProbeModel(scenario));
  killTimer?.cancel();
}

final _scenarios = {
  'alt-tall',
  'alt-short',
  'alt-short-cell',
  'alt-narrow',
  'alt-narrow-cell',
  'inline-narrow',
  'inline-narrow-cell',
  'alt-tall-cell',
  for (final kind in ['confirm', 'select', 'multi', 'input'])
    for (final suffix in ['', '-ctrl-c']) 'sync-tui-$kind$suffix',
  'sync-exit',
  'sync-worker-pipe',
  'sync-worker-exit',
  'sync-after-program',
  'sync-busy',
  'sync-plain-chain',
  'form-checking',
  'sync-cleanup-failure',
  'sync-busy-eof',
  'sync-utf8-split',
  'logger-interleave',
  'logger-progress-end-complete',
  'logger-progress-end-fail',
  'logger-progress-end-cancel',
  'logger-progress-end-overlap',
  'logger-progress',
  'logger-cancel',
  'logger-no-input',
  'alt-no-input',
  'alt-no-input-cell',
  'logger-spin',
  'logger-spin-app',
  'logger-closed-stdin',
  'logger-explicit-stdin',
  'exec-missing',
  'logger-tasks',
  'logger-flow',
  'plain-then-tui',
  'plain-chain',
  'plain-password-echo',
  'hidden-async',
  'hidden-sync',
  'hidden-double-stop',
  'hidden-two-async',
  'hidden-two-sync',
  'hidden-worker-async',
  'hidden-write-throws-async',
  'hidden-write-throws-sync',
  'hidden-bare-throw',
  'hidden-throw',
  'hidden-handled',
  'hidden-handled-once',
  'exec-settle-race',
  'kill',
  'cancel',
  'resize',
  'suspend',
  'stdin-quit',
  'stdin-ctrl-c',
  'default-quit',
  'default-chain',
  'default-keys',
  'default-suspend',
  'default-term',
  'default-exec',
  'default-exec-chain',
  'default-exec-concurrent',
  'default-init-exec',
  'default-init-exec-reads',
  'explicit-exec',
  'restart-suspend',
  'inline-lifecycle',
  'inline-lifecycle-cell',
  'inline',
  'inline-cell',
  'inline-chain',
  'inline-chain-cell',
};

/// An alternate-screen view as tall as the terminal, which it takes to have
/// [rows] rows until the first [WindowSizeMsg]. `q` quits.
final class _AltTallModel implements Model {
  const _AltTallModel(this.rows, [this.version = 0]);

  final int rows;
  final int version;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) => switch (msg) {
        WindowSizeMsg(:final height) => (
            _AltTallModel(height, version + 1),
            null,
          ),
        KeyMsg(key: 'q') => (this, () => quit()),
        _ => (this, null),
      };

  @override
  View view() => View(
        altScreen: true,
        content: [
          for (var row = 1; row <= rows; row++) 'ALT_ROW_$row of $rows',
        ].join('\n'),
      );
}

/// A normal-screen view: `g` grows it, `s` shrinks it, `t` makes it taller
/// than the terminal (and redraws it again on every later `t`), `p` prints a
/// line above it, and `q` quits.
final class _InlineModel implements Model {
  const _InlineModel(this.name, [this.rows = 2, this.redraws = 0]);

  final String name;
  final int rows;
  final int redraws;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is! KeyMsg) return (this, null);
    return switch (msg.key) {
      'g' => (_InlineModel(name, rows + 3, redraws), null),
      's' => (_InlineModel(name, 2, redraws), null),
      't' => (_InlineModel(name, 40, redraws + 1), null),
      'p' => (this, println('${name}_PRINTED')),
      'q' => (this, () => quit()),
      _ => (this, null),
    };
  }

  @override
  View view() => newView([
        '${name}_TOP rows=$rows redraws=$redraws',
        for (var row = 1; row < rows - 1; row++)
          '${name}_ROW_${row.toString().padLeft(2, '0')} v$redraws',
        '${name}_LAST rows=$rows',
      ].join('\n'));
}

final class _InlineLifecycleModel extends Model {
  _InlineLifecycleModel({this.altScreen = false, this.revision = 0});

  final bool altScreen;
  final int revision;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is _InlineExecDoneMsg) {
      return (
        _InlineLifecycleModel(altScreen: altScreen, revision: revision + 1),
        null,
      );
    }
    if (msg is! KeyMsg) return (this, null);
    return switch (msg.key) {
      'a' => (
          _InlineLifecycleModel(altScreen: !altScreen, revision: revision + 1),
          null
        ),
      'c' => (
          _InlineLifecycleModel(altScreen: altScreen, revision: revision + 1),
          clearScrollArea
        ),
      'x' => (
          this,
          execProcess('/bin/sh', ['-c', r'printf "INLINE_CHILD\n"'],
              onExit: (_) => _InlineExecDoneMsg())
        ),
      'q' => (this, () => quit()),
      _ => (this, null),
    };
  }

  @override
  View view() => View(
        content: 'LIFECYCLE_TOP v$revision\nLIFECYCLE_LAST v$revision',
        altScreen: altScreen,
      );
}

final class _InlineExecDoneMsg extends Msg {}

final class _ProbeModel implements Model {
  const _ProbeModel(this.scenario, [this.state]);

  final String scenario;
  final String? state;

  @override
  Cmd? init() {
    if (scenario == 'default-init-exec-reads') {
      // The child reads its input in cbreak mode, as an editor would, and
      // reports what it got: replies to the startup queries must not be there.
      return execProcess(
        'python3',
        [
          '-c',
          'import os, select, termios, tty\n'
              'old = termios.tcgetattr(0)\n'
              'tty.setcbreak(0, termios.TCSANOW)\n'
              'ready, _, _ = select.select([0], [], [], 0.5)\n'
              'data = os.read(0, 256) if ready else b""\n'
              'termios.tcsetattr(0, termios.TCSADRAIN, old)\n'
              'print("CHILD_GOT:" + data.hex(), flush=True)\n',
        ],
        onExit: (_) => quit(),
      );
    }
    if (scenario == 'default-init-exec') {
      return execProcess(
        '/bin/sh',
        ['-c', r'printf "INIT_EXEC_CHILD\n"'],
        onExit: (_) => quit(),
      );
    }
    if (scenario != 'suspend') return null;
    return () async {
      await Future<void>.delayed(const Duration(milliseconds: 150));
      return SuspendMsg();
    };
  }

  @override
  (Model, Cmd?) update(Msg msg) {
    if ((scenario == 'stdin-quit' || scenario == 'stdin-ctrl-c') &&
        msg is KeyMsg &&
        (msg.key == 'q' || msg.key == 'ctrl+c')) {
      return (this, () => quit());
    }
    if ((scenario == 'default-quit' ||
            scenario == 'explicit-exec' ||
            scenario == 'exec-followup' ||
            scenario == 'plain-then-tui' ||
            scenario == 'sync-followup' ||
            scenario.startsWith('chain-')) &&
        msg is KeyMsg &&
        msg.key == 'q') {
      return (this, () => quit());
    }
    if (scenario == 'default-keys' &&
        msg is KeyMsg &&
        (msg.key == 'ctrl+z' || msg.key == 'ctrl+c')) {
      return (
        _ProbeModel(scenario, 'KEY:${msg.key}'),
        msg.key == 'ctrl+c' ? _delayedQuit() : null,
      );
    }
    if (scenario == 'exec-bystander' && msg is KeyMsg && msg.key == 'q') {
      return (this, () => quit());
    }
    if (scenario == 'default-suspend' && msg is KeyMsg) {
      if (msg.key == 'ctrl+z') return (this, suspend);
      if (msg.key == 'q') return (this, () => quit());
    }
    if ((scenario == 'default-exec' ||
            scenario == 'default-exec-chain' ||
            scenario == 'explicit-exec') &&
        msg is KeyMsg) {
      if (msg.key == 'q') return (this, () => quit());
      if (msg.key == 'x') {
        return (
          this,
          execProcess(
            '/bin/sh',
            ['-c', r'read line; echo "CHILD:$line"'],
            onExit: (code) => _ExecDoneMsg(code),
          ),
        );
      }
    }
    if (msg is _ExecDoneMsg) {
      if (scenario == 'explicit-exec') stdout.writeln('EXPLICIT_EXEC_DONE');
      return (_ProbeModel(scenario, 'EXEC_DONE:${msg.code}'), null);
    }
    if (scenario == 'default-suspend' && msg is ResumeMsg) {
      return (_ProbeModel(scenario, 'RESUMED'), null);
    }
    if (scenario == 'resize' &&
        msg is WindowSizeMsg &&
        msg.width == 101 &&
        msg.height == 37) {
      return (
        _ProbeModel(scenario, 'RESIZED:101x37'),
        _delayedQuit(),
      );
    }
    if (scenario == 'suspend' && msg is ResumeMsg) {
      return (_ProbeModel(scenario, 'RESUMED'), _delayedQuit());
    }
    return (this, null);
  }

  @override
  View view() => View(
        content: state ??
            switch (scenario) {
              'kill' => 'KILL_READY',
              'cancel' => 'CANCEL_READY',
              'resize' => 'RESIZE_READY',
              'suspend' => 'SUSPEND_READY',
              'stdin-quit' => 'STDIN_QUIT_READY',
              'stdin-ctrl-c' => 'STDIN_CTRL_C_READY',
              'default-quit' => 'DEFAULT_QUIT_READY',
              'plain-then-tui' => 'PLAIN_TUI_READY',
              'chain-one' => 'CHAIN_ONE_READY',
              'chain-two' => 'CHAIN_TWO_READY',
              'default-keys' => 'DEFAULT_KEYS_READY',
              'default-suspend' => 'DEFAULT_SUSPEND_READY',
              'default-term' => 'DEFAULT_TERM_READY',
              'default-exec' => 'DEFAULT_EXEC_READY',
              'default-exec-chain' => 'DEFAULT_EXEC_READY',
              'exec-bystander' => 'BYSTANDER',
              'default-init-exec' => 'DEFAULT_INIT_EXEC_READY',
              'default-init-exec-reads' => 'DEFAULT_INIT_EXEC_READY',
              'explicit-exec' => 'EXPLICIT_EXEC_READY',
              'exec-followup' => 'EXEC_FOLLOWUP_READY',
              'sync-followup' => 'SYNC_FOLLOWUP_READY',
              _ => throw StateError('unsupported probe scenario: $scenario'),
            },
        altScreen: true,
      );
}

final class _ExecDoneMsg extends Msg {
  _ExecDoneMsg(this.code);
  final int code;
}

final class _RestartReadyModel extends Model {
  @override
  Cmd? init() => () {
        stdout.writeln('SECOND_RUN_READY');
        return null;
      };

  @override
  (Model, Cmd?) update(Msg msg) =>
      msg is KeyMsg && msg.key == 'q' ? (this, () => quit()) : (this, null);

  @override
  View view() => newView('Second run ready. Press q.');
}

final class _ProbeExit implements Exception {
  _ProbeExit(this.code);
  final int code;
}

/// A sync prompt, a cooked-mode window, then an async program that must
/// still get input. With `-ctrl-c` the Logger twin runs with an exit that
/// throws, so the process lives on after Ctrl+C.
Future<void> _syncTui(String kind) async {
  final logger = Logger(exit: (code) => throw _ProbeExit(code));
  Object? result;
  try {
    result = switch (kind) {
      'confirm' => promptConfirmSync('SYNC_PROMPT'),
      'select' =>
        promptSelectSync(const ['SYNC_A', 'SYNC_B'], title: 'SYNC_PROMPT'),
      'multi' =>
        promptMultiSelectSync(const ['SYNC_A', 'SYNC_B'], title: 'SYNC_PROMPT'),
      'input' => promptInputSync('SYNC_PROMPT', hidden: true),
      'confirm-ctrl-c' => logger.confirmSync('SYNC_PROMPT'),
      'select-ctrl-c' =>
        logger.chooseOneSync('SYNC_PROMPT', choices: const ['SYNC_A']),
      'multi-ctrl-c' =>
        logger.chooseAnySync('SYNC_PROMPT', choices: const ['SYNC_A']),
      'input-ctrl-c' => logger.promptSync('SYNC_PROMPT', hidden: true),
      _ => throw StateError('unsupported sync scenario: $kind'),
    };
  } on _ProbeExit catch (exit) {
    result = 'exit${exit.code}';
  }
  stdout.writeln('SYNC_RESULT=$result');
  // The test checks the terminal is cooked during this window.
  await Future<void>.delayed(const Duration(milliseconds: 600));
  await Program(options: [withAltScreen(), withHideCursor()])
      .run(const _ProbeModel('sync-followup'));
  stdout.writeln('SYNC_FOLLOWUP_DONE');
}

Cmd _delayedQuit() => () async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      return QuitMsg();
    };

/// Runs a program that does not exist, and quits on q after that.
final class _ExecMissing extends Model {
  _ExecMissing([this.code]);
  final int? code;
  @override
  Cmd? init() => execProcess('/no/such/program', const [],
      onExit: (code) => _ExecDoneMsg(code));
  @override
  (Model, Cmd?) update(Msg msg) => switch (msg) {
        _ExecDoneMsg(:final code) => (_ExecMissing(code), null),
        KeyPressMsg(key: 'q') => (this, quit),
        _ => (this, null),
      };
  @override
  View view() => newView('EXEC_CODE=$code');
}

/// Fills the window, and assumes 80 x 24 until it knows its size.
final class _NarrowModel extends Model {
  _NarrowModel(this.width, this.height);
  final int width, height;

  @override
  (Model, Cmd?) update(Msg msg) => switch (msg) {
        WindowSizeMsg(:final width, :final height) => (
            _NarrowModel(width, height),
            null
          ),
        KeyPressMsg(key: 'q') => (this, quit),
        _ => (this, null),
      };

  @override
  View view() => newView([
        'NARROW_TITLE',
        '-' * width,
        for (var i = 0; i < height - 4; i++) 'row $i'.padRight(width, '.'),
        'NARROW_END $width x $height',
      ].join('\n'));
}

/// Twenty short lines until it knows the size of the window, then three.
final class _ShortModel extends Model {
  _ShortModel([this.isSized = false]);
  final bool isSized;

  @override
  (Model, Cmd?) update(Msg msg) => switch (msg) {
        WindowSizeMsg() => (_ShortModel(true), null),
        KeyPressMsg(key: 'q') => (this, quit),
        _ => (this, null),
      };

  @override
  View view() => newView([
        if (isSized) ...['SHORT_TOP', 'middle', 'SHORT_END'] else
          for (var i = 0; i < 20; i++) 'OLD_ROW $i',
      ].join('\n'));
}

/// Asks the terminal everything, and shows how many answers came.
final class _NoInputModel extends Model {
  _NoInputModel([this.answers = 0]);
  final int answers;

  @override
  Cmd? init() => batch([
        requestForegroundColor,
        requestBackgroundColor,
        requestCursorColor,
        requestCursorPosition,
        requestTerminalVersion,
        requestCapability('Tc'),
        readClipboard,
        readPrimaryClipboard,
      ]);

  @override
  (Model, Cmd?) update(Msg msg) => switch (msg) {
        ForegroundColorMsg() ||
        BackgroundColorMsg() ||
        CursorColorMsg() ||
        CursorPositionMsg() ||
        TerminalVersionMsg() ||
        CapabilityMsg() =>
          (_NoInputModel(answers + 1), null),
        _ => (this, null),
      };

  @override
  View view() => newView('ANSWERS=$answers');
}
