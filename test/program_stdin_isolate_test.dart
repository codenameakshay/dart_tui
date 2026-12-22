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

  test('unrecognized CSI/OSC/DCS after q do not leak on pipe', () async {
    final probe = await _ProbeProcess.start('unrecognized-seq');
    addTearDown(probe.killIfRunning);

    await probe.readUntil('UNREC_READY');
    probe.process.stdin.add(utf8.encode(
      'q\x1b[?62;1;2c\x1b]0;title\x07\x1bP1\$r0m\x1b\\',
    ));
    await probe.process.stdin.flush();
    await probe.process.stdin.close();

    expect(await probe.readUntil('UNREC_NEXT:'), 'UNREC_NEXT:<null>');
    await probe.readUntil('UNREC_DONE');
    expect(await probe.waitForExit(), 0, reason: await probe.errors);
  });

  test('unrecognized CSI/OSC/DCS after q do not leak on regular file',
      () async {
    final dir = Directory.systemTemp.createTempSync('dart_tui_unrec_file');
    addTearDown(() => dir.deleteSync(recursive: true));
    final inputFile = File('${dir.path}/input.bin')
      ..writeAsBytesSync(utf8.encode(
        'q\x1b[?62;1;2c\x1b]0;title\x07\x1bP1\$r0m\x1b\\',
      ));
    final probe = await _ProbeProcess.startFromFile(
      'unrecognized-seq',
      inputFile,
    );
    addTearDown(probe.killIfRunning);

    expect(await probe.readUntil('UNREC_NEXT:'), 'UNREC_NEXT:<null>');
    await probe.readUntil('UNREC_DONE');
    expect(await probe.waitForExit(), 0, reason: await probe.errors);
  }, skip: Platform.isWindows ? 'Uses /bin/sh input redirection.' : false);

  for (final (scenario, bytes, expected) in [
    ('invalid-utf8-esc', [0xc3, 0x1b, 0x5b, 0x41], 'up'),
    ('invalid-utf8-ascii', [0xc3, 0x61], 'a'),
    ('invalid-utf8-lead', [0xc3, 0xc3, 0xa9], '\u00e9'),
  ]) {
    test('$scenario preserves trailing key for next reader', () async {
      final probe = await _ProbeProcess.start(scenario);
      addTearDown(probe.killIfRunning);

      await probe.readUntil('UTF8_READY');
      probe.process.stdin.add(bytes);
      await probe.process.stdin.flush();
      await probe.process.stdin.close();

      expect(await probe.readUntil('UTF8_NEXT:'), 'UTF8_NEXT:$expected');
      await probe.readUntil('UTF8_DONE');
      expect(await probe.waitForExit(), 0, reason: await probe.errors);
    });
  }

  test('kill followed by immediate restart preserves queued keys', () async {
    final probe = await _ProbeProcess.start('kill-restart');
    addTearDown(probe.killIfRunning);

    await probe.readUntil('KILL_RESTART_READY');
    probe.process.stdin.add(utf8.encode('xab'));
    await probe.process.stdin.flush();
    await probe.process.stdin.close();

    expect(
      await probe.readUntil('KILL_RESTART_KEYS:'),
      'KILL_RESTART_KEYS:ab',
    );
    await probe.readUntil('KILL_RESTART_DONE');
    expect(await probe.waitForExit(), 0, reason: await probe.errors);
  });

  test('wait after kill during throttled render waits for unread and flush',
      () async {
    final probe = await _ProbeProcess.start('wait-after-kill');
    addTearDown(probe.killIfRunning);

    await probe.readUntil('WAIT_READY');
    probe.process.stdin.add(utf8.encode('after\n'));
    await probe.process.stdin.flush();
    await probe.process.stdin.close();

    expect(await probe.readUntil('WAIT_BEFORE:'), 'WAIT_BEFORE:false');
    expect(await probe.readUntil('WAIT_AFTER:'), 'WAIT_AFTER:true');
    expect(await probe.readUntil('WAIT_LEFTOVER:'), 'WAIT_LEFTOVER:after');
    await probe.readUntil('WAIT_DONE');
    expect(await probe.waitForExit(), 0, reason: await probe.errors);
  });

  test('unstarted Program.wait returns immediately with delayed stdin helper',
      () async {
    final dir = Directory.systemTemp.createTempSync('dart_tui_stuck_probe');
    addTearDown(() => dir.deleteSync(recursive: true));
    final stuckProbe = '${dir.path}/probe.dill';
    final compiled = await Process.run(Platform.resolvedExecutable, [
      'compile',
      'kernel',
      '-Ddart_tui.test.stdin_delay_ms=5000',
      'tool/pty_stdin_isolate_probe.dart',
      '-o',
      stuckProbe,
    ]);
    if (compiled.exitCode != 0) {
      fail('could not compile delayed probe: ${compiled.stderr}');
    }
    final probe = await _ProbeProcess.startKernel(stuckProbe, 'wait-unstarted');
    addTearDown(probe.killIfRunning);

    final elapsedLine = await probe.readUntil('UNSTARTED_MS:');
    final elapsedMs = int.parse(elapsedLine.split(':').last);
    expect(elapsedMs, lessThan(500));
    await probe.readUntil('UNSTARTED_DONE');
    expect(await probe.waitForExit(), 0, reason: await probe.errors);
  });

  test('late-joining concurrent reader receives unread keys from earlier chunk',
      () async {
    final probe = await _ProbeProcess.start('concurrent-late-join');
    addTearDown(probe.killIfRunning);

    await probe.readUntil('LATE_A_READY');
    probe.process.stdin.add(utf8.encode('qabc'));
    await probe.process.stdin.flush();
    await probe.process.stdin.close();

    expect(await probe.readUntil('LATE_B_KEYS:'), 'LATE_B_KEYS:abc');
    await probe.readUntil('LATE_DONE');
    expect(await probe.waitForExit(), 0, reason: await probe.errors);
  });

  test('withoutRenderer EOF on empty pipe leaves plain checks working',
      () async {
    final probe = await _ProbeProcess.start('eof-empty-plain');
    addTearDown(probe.killIfRunning);
    await probe.process.stdin.close();

    expect(await probe.readUntil('EOF_EMPTY_LOGGER:'), 'EOF_EMPTY_LOGGER:true');
    expect(await probe.readUntil('EOF_EMPTY_ASYNC:'), 'EOF_EMPTY_ASYNC:<null>');
    expect(await probe.readUntil('EOF_EMPTY_SYNC:'), 'EOF_EMPTY_SYNC:<null>');
    await probe.readUntil('EOF_EMPTY_DONE');
    expect(await probe.waitForExit(), 0, reason: await probe.errors);
  });

  test('withoutRenderer EOF on >64KB pipe reads every line accurately',
      () async {
    final pad = 'x' * 90;
    const count = 700;
    final payload = 'q${List.generate(count, (i) => 'line-$i:$pad\n').join()}';
    expect(payload.length, greaterThan(64 * 1024));

    final probe = await _ProbeProcess.start('eof-lines-plain');
    addTearDown(probe.killIfRunning);
    await probe.readUntil('EOF_LINES_READY');
    probe.process.stdin.add(utf8.encode(payload));
    await probe.process.stdin.flush();
    await probe.process.stdin.close();

    expect(await probe.readUntil('EOF_LINES_LOGGER:'), 'EOF_LINES_LOGGER:true');
    expect(await probe.readUntil('EOF_LINES_COUNT:'), 'EOF_LINES_COUNT:$count');
    expect(
      await probe.readUntil('EOF_LINES_FIRST:'),
      'EOF_LINES_FIRST:line-0:$pad',
    );
    expect(
      await probe.readUntil('EOF_LINES_LAST:'),
      'EOF_LINES_LAST:line-${count - 1}:$pad',
    );
    expect(
      await probe.readUntil('EOF_LINES_MISMATCHES:'),
      'EOF_LINES_MISMATCHES:0',
    );
    await probe.readUntil('EOF_LINES_DONE');
    expect(await probe.waitForExit(), 0, reason: await probe.errors);
  });

  test('withoutRenderer EOF on >64KB regular file reads every line accurately',
      () async {
    final pad = 'x' * 90;
    const count = 700;
    final payload = 'q${List.generate(count, (i) => 'line-$i:$pad\n').join()}';
    expect(payload.length, greaterThan(64 * 1024));
    final dir = Directory.systemTemp.createTempSync('dart_tui_eof_file');
    addTearDown(() => dir.deleteSync(recursive: true));
    final inputFile = File('${dir.path}/input.txt')..writeAsStringSync(payload);

    final probe = await _ProbeProcess.startFromFile(
      'eof-lines-plain',
      inputFile,
    );
    addTearDown(probe.killIfRunning);

    expect(await probe.readUntil('EOF_LINES_LOGGER:'), 'EOF_LINES_LOGGER:true');
    expect(await probe.readUntil('EOF_LINES_COUNT:'), 'EOF_LINES_COUNT:$count');
    expect(
      await probe.readUntil('EOF_LINES_FIRST:'),
      'EOF_LINES_FIRST:line-0:$pad',
    );
    expect(
      await probe.readUntil('EOF_LINES_LAST:'),
      'EOF_LINES_LAST:line-${count - 1}:$pad',
    );
    expect(
      await probe.readUntil('EOF_LINES_MISMATCHES:'),
      'EOF_LINES_MISMATCHES:0',
    );
    await probe.readUntil('EOF_LINES_DONE');
    expect(await probe.waitForExit(), 0, reason: await probe.errors);
  }, skip: Platform.isWindows ? 'Uses /bin/sh input redirection.' : false);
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

  static Future<_ProbeProcess> start([String? scenario]) =>
      startKernel(_probe, scenario);

  static Future<_ProbeProcess> startKernel(
    String kernel, [
    String? scenario,
  ]) async {
    final process = await Process.start(
      Platform.resolvedExecutable,
      [kernel, if (scenario != null) scenario],
    );
    return _ProbeProcess(process);
  }

  static Future<_ProbeProcess> startFromFile(
    String scenario,
    File inputFile,
  ) async {
    final process = await Process.start(
      '/bin/sh',
      [
        '-c',
        'exec "\$1" "\$2" "\$3" < "\$4"',
        'sh',
        Platform.resolvedExecutable,
        _probe,
        scenario,
        inputFile.path,
      ],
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
