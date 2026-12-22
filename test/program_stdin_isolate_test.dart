@Timeout(Duration(minutes: 2)) // For the one compile in setUpAll.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

/// The probe, compiled once. Each process used to compile the package again,
/// up to three per test and one inside the other, so a busy machine ran out of
/// time before the probe had printed anything.
late final String _probe;

void main() {
  setUpAll(() async {
    final dir = Directory.systemTemp.createTempSync('dart_tui_stdin_probe');
    addTearDown(() => dir.deleteSync(recursive: true));
    _probe = '${dir.path}/probe.dill';
    final compiled = await Process.run(Platform.resolvedExecutable, [
      'compile',
      'kernel',
      'tool/pty_stdin_isolate_probe.dart',
      '-o',
      _probe,
    ]);
    if (compiled.exitCode != 0) {
      fail('could not compile the probe: ${compiled.stderr}');
    }
  });

  test('only the main isolate reads default stdin', () async {
    final probe = await _ProbeProcess.start();
    addTearDown(probe.killIfRunning);

    expect(await probe.readUntil('ROOT_ISOLATE:'), 'ROOT_ISOLATE:main');
    final refusal = await probe.readUntil('CHILD_DEFAULT:');
    expect(refusal, contains('refused'));
    expect(refusal, contains('withInput'));
    await probe.readUntil('CHILD_EXPLICIT:ok');
    await probe.readUntil('MAIN_READY');
    probe.process.stdin.write('q');
    await probe.process.stdin.flush();

    await probe.readUntil('MAIN_DONE');
    expect(await probe.waitForExit(), 0, reason: await probe.errors);
  });

  test('concurrent default programs both receive input and exit', () async {
    final probe = await _ProbeProcess.start('concurrent');
    addTearDown(probe.killIfRunning);

    await probe.readUntil('CONCURRENT_READY');
    probe.process.stdin.write('q');
    await probe.process.stdin.flush();
    await probe.process.stdin.close();

    await probe.readUntil('CONCURRENT_DONE');
    expect(await probe.waitForExit(), 0, reason: await probe.errors);
  });

  test('inherited exec pauses another program reading piped stdin', () async {
    final probe = await _ProbeProcess.start('inherited-pipe');
    addTearDown(probe.killIfRunning);

    await probe.readUntil('PIPE_READY');
    probe.process.stdin.write('s');
    await probe.process.stdin.flush();
    await probe.readUntil('PIPE_CHILD_READY');
    probe.process.stdin.writeln('child');
    await probe.process.stdin.flush();
    await probe.readUntil('PIPE_CHILD_GOT:child');
    await probe.readUntil('PIPE_EXEC_DONE:0');
    probe.process.stdin.write('q');
    await probe.process.stdin.flush();
    await probe.readUntil('PIPE_DONE');
    expect(await probe.waitForExit(), 0, reason: await probe.errors);
  },
      skip: Platform.isWindows
          ? 'A paused Windows stdin reader keeps a blocking read pending and '
              'takes the next input.'
          : false);

  for (final interruption in ['kill', 'quit']) {
    test('overlapping inherited exec retains stdin lease after $interruption',
        () async {
      final probe =
          await _ProbeProcess.start('inherited-overlap-$interruption');
      addTearDown(probe.killIfRunning);
      await probe.readUntil('PIPE_READY');
      final child = await probe.readUntil('PIPE_WAIT_CHILD:');
      final childPid =
          int.parse(RegExp(r'PIPE_WAIT_CHILD:(\d+)').firstMatch(child)![1]!);
      addTearDown(() => Process.killPid(childPid, ProcessSignal.sigkill));
      probe.process.kill(ProcessSignal.sigusr1);
      await probe.readUntil('PIPE_CHILD_READY');
      probe.process.kill(ProcessSignal.sigusr1);
      await probe.readUntil('PIPE_A_REQUESTED:$interruption');
      Process.killPid(childPid, ProcessSignal.sigterm);
      await probe.readUntil('PIPE_A_DONE');
      probe.process.stdin.writeln('child');
      await probe.process.stdin.flush();
      await probe.readUntil('PIPE_CHILD_GOT:child');
      await probe.readUntil('PIPE_EXEC_DONE:0');
      probe.process.stdin.write('q');
      await probe.process.stdin.flush();
      await probe.readUntil('PIPE_DONE');
      expect(await probe.waitForExit(), 0, reason: await probe.errors);
    },
        skip: Platform.isWindows
            ? 'Uses POSIX signals to order children.'
            : false);
  }

  test('a fresh default program can quit after stdin reaches EOF', () async {
    final probe = await _ProbeProcess.start('eof');
    addTearDown(probe.killIfRunning);

    await probe.readUntil('EOF_READY');
    probe.process.stdin.write('q');
    await probe.process.stdin.flush();
    await probe.process.stdin.close();

    await probe.readUntil('EOF_CHAIN_DONE');
    expect(await probe.waitForExit(), 0, reason: await probe.errors);
  });

  test('SIGTERM filter can veto then quit and handler removal restores default',
      () async {
    if (!Platform.isLinux && !Platform.isMacOS) return;
    final probe = await _ProbeProcess.start('term');
    addTearDown(probe.killIfRunning);

    await probe.readUntil('TERM_READY');
    probe.process.kill(ProcessSignal.sigterm);
    await probe.readUntil('TERM_VETOED');
    probe.process.kill(ProcessSignal.sigterm);
    await probe.readUntil('TERM_AFTER_READY');

    probe.process.kill(ProcessSignal.sigterm);
    expect(await probe.waitForExit(), -ProcessSignal.sigterm.signalNumber,
        reason: 'the process retained a SIGTERM watcher after Program.run');
  });
}

final class _ProbeProcess {
  _ProbeProcess(this.process)
      : lines = StreamIterator<String>(
          process.stdout
              .transform(utf8.decoder)
              .transform(const LineSplitter()),
        ),
        errors = process.stderr.transform(utf8.decoder).join();

  final Process process;
  final StreamIterator<String> lines;
  final Future<String> errors;

  static Future<_ProbeProcess> start([String? scenario]) async {
    final process = await Process.start(
      Platform.resolvedExecutable,
      [_probe, if (scenario != null) scenario],
    );
    return _ProbeProcess(process);
  }

  /// Lines read while waiting for another marker: two processes write here,
  /// so their lines come in any order.
  final List<String> _skipped = [];

  Future<String> readUntil(String marker) async {
    final earlier = _skipped.indexWhere((line) => line.contains(marker));
    if (earlier >= 0) return _skipped.removeAt(earlier);
    try {
      while (await lines.moveNext().timeout(const Duration(seconds: 12))) {
        if (lines.current.contains(marker)) return lines.current;
        _skipped.add(lines.current);
      }
    } on TimeoutException {
      process.kill(ProcessSignal.sigkill);
      final code = await process.exitCode.timeout(const Duration(seconds: 2));
      fail('timed out waiting for $marker; exitCode=$code; skipped=$_skipped; '
          'stderr=${await errors}');
    }
    final code = await process.exitCode.timeout(
      const Duration(seconds: 2),
      onTimeout: () => -1,
    );
    fail('child exited before $marker; exitCode=$code; stderr=${await errors}');
  }

  Future<int> waitForExit() => process.exitCode.timeout(
        const Duration(seconds: 12),
        onTimeout: () {
          process.kill(ProcessSignal.sigkill);
          throw TimeoutException('stdin probe did not exit');
        },
      );

  Future<void> killIfRunning() async {
    if (process.kill(ProcessSignal.sigkill)) {
      await process.exitCode.timeout(const Duration(seconds: 2));
    }
    await lines.cancel();
  }
}
