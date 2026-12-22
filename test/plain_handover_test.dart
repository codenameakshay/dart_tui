@Timeout(Duration(minutes: 2)) // For the compile in setUpAll.
library;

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
}
