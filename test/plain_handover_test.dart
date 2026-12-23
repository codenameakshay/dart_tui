@Timeout(Duration(minutes: 2)) // For the compile in setUpAll.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import 'compiled_probe.dart';

void main() {
  late final String script;
  setUpAll(() async {
    script = await compileProbe('test/plain_handover_script.dart');
  });

  Future<String> run(String input, {required bool close}) async {
    final process = await Process.start(
      Platform.resolvedExecutable,
      [script],
    );
    addTearDown(() => process.kill(ProcessSignal.sigkill));
    final output = process.stdout.transform(utf8.decoder).join();
    final errors = process.stderr.transform(utf8.decoder).join();
    process.stdin.write(input);
    await process.stdin.flush();
    if (close) await process.stdin.close();
    expect(await process.exitCode.timeout(const Duration(seconds: 30)), 0,
        reason: await errors);
    return output;
  }

  // The async prompt must not end while a line it read ahead is on its way:
  // the sync prompt after it cannot receive messages.
  test('two lines in one write answer an async and then a sync prompt',
      () async {
    expect(
        await run('Ada\nGrace\n', close: false), contains('ANSWERS=Ada|Grace'));
  });

  test('the same when the pipe has closed', () async {
    expect(
        await run('Ada\nGrace\n', close: true), contains('ANSWERS=Ada|Grace'));
    expect(await run('Ada\n', close: true), contains('ANSWERS=Ada|null'));
    expect(await run('', close: true), contains('ANSWERS=null|null'));
  });

  // When the second line arrives while the async prompt is still handing over
  // stdin, the stdin helper must settle before the sync prompt starts;
  // otherwise the helper consumes the second line and leaves the sync prompt
  // blocked on an open pipe.
  test('second line arriving during handover reaches the sync prompt',
      () async {
    final process = await Process.start(
      Platform.resolvedExecutable,
      [script],
    );
    addTearDown(() => process.kill(ProcessSignal.sigkill));

    final output = StringBuffer();
    final firstPrompt = Completer<void>();
    final firstEcho = Completer<void>();
    final outputDone = Completer<void>();
    final stdoutSub = process.stdout.transform(utf8.decoder).listen(
      (chunk) {
        output.write(chunk);
        final text = output.toString();
        if (!firstPrompt.isCompleted && text.contains('FIRST:')) {
          firstPrompt.complete();
        }
        if (!firstEcho.isCompleted && text.contains('Ada')) {
          firstEcho.complete();
        }
      },
      onDone: () {
        if (!firstPrompt.isCompleted) {
          firstPrompt.completeError(
            StateError('stdout closed before FIRST:: $output'),
          );
        }
        if (!firstEcho.isCompleted) {
          firstEcho.completeError(
            StateError('stdout closed before first answer echo: $output'),
          );
        }
        if (!outputDone.isCompleted) outputDone.complete();
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!firstPrompt.isCompleted) {
          firstPrompt.completeError(error, stackTrace);
        }
        if (!firstEcho.isCompleted) {
          firstEcho.completeError(error, stackTrace);
        }
        if (!outputDone.isCompleted) {
          outputDone.completeError(error, stackTrace);
        }
      },
    );
    addTearDown(stdoutSub.cancel);
    final errors = process.stderr.transform(utf8.decoder).join();

    await firstPrompt.future.timeout(const Duration(seconds: 30));
    process.stdin.write('Ada\n');
    await process.stdin.flush();

    // Wait for the echo of the first answer so the stdin helper isolate has
    // spawned, read 'Ada\n' as its own chunk, and begun handing over stdin.
    await firstEcho.future.timeout(const Duration(seconds: 30));
    process.stdin.write('Grace\n');
    await process.stdin.flush();

    expect(
      await process.exitCode.timeout(const Duration(seconds: 30)),
      0,
      reason: await errors,
    );
    await outputDone.future.timeout(const Duration(seconds: 5));
    expect(output.toString(), contains('ANSWERS=Ada|Grace'));
  });
}
