import 'dart:io';

import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/testing.dart';
import 'package:test/test.dart';

void main() {
  test('execProcess with inheritStdio=false delivers exit code via onExit',
      () async {
    // Note: Full integration test requires a running Program. This tests the
    // ExecMsg object is constructed correctly.
    final cmd = execProcess(
      'echo',
      ['hello'],
      inheritStdio: false,
      onExit: (exitCode) {
        expect(exitCode, 0);
        return null;
      },
    );
    final msg = await cmd();
    expect(msg, isA<ExecMsg>());
    final execMsg = msg as ExecMsg;
    expect(execMsg.cmd, 'echo');
    expect(execMsg.args, ['hello']);
    expect(execMsg.inheritStdio, false);
    expect(execMsg.onExit, isNotNull);
  });

  test('execProcess defaults to inheritStdio=true', () async {
    final cmd = execProcess('echo', ['test']);
    final msg = await cmd();
    expect(msg, isA<ExecMsg>());
    expect((msg as ExecMsg).inheritStdio, true);
  });

  test('a process that cannot start gives 127 or 126 to onExit', () async {
    final dir = Directory.systemTemp.createTempSync('exec_cmd_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final notExecutable = File('${dir.path}/data.txt')..writeAsStringSync('x');
    // The system cannot run a file like this. Older Dart SDKs give it to a
    // shell then, which ends with the same code.
    final badBinary = File('${dir.path}/bad-binary')
      ..writeAsStringSync('exit 126\n');
    if (!Platform.isWindows) {
      final chmod = Process.runSync('chmod', ['+x', badBinary.path]);
      expect(chmod.exitCode, 0);
    }
    // Windows has a code of its own for each kind of damage.
    final badExe = File('${dir.path}/bad.exe')..writeAsStringSync('MZ');
    final loopA = Link('${dir.path}/loop-a.exe');
    final loopB = Link('${dir.path}/loop-b.exe');
    var hasSymlinks = true;
    try {
      loopA.createSync(loopB.path);
      loopB.createSync(loopA.path);
    } on FileSystemException {
      hasSymlinks = false;
    }
    for (final (executable, code) in [
      ('', 127),
      ('${dir.path}/no-such-program', 127),
      if (hasSymlinks) (loopA.path, 127),
      if (Platform.isWindows) ('${dir.path}/no-such-folder/a.exe', 127),
      if (Platform.isWindows) (badExe.path, 126),
      if (Platform.isWindows) (notExecutable.path, 126),
      if (Platform.isWindows) (dir.path, 126),
      // Windows does not know execute permission.
      if (!Platform.isWindows) (notExecutable.path, 126),
      if (!Platform.isWindows) (badBinary.path, 126),
      if (!Platform.isWindows) (dir.path, 126),
    ]) {
      final t = TuiTester(_Exec(executable));
      addTearDown(t.dispose);
      await t.waitFor(
        (screen) => screen.startsWith('exit ') && screen != 'exit null',
      );
      expect(t.screen, 'exit $code', reason: executable);
      // The program goes on, and takes keys.
      await t.press('q');
      expect((await t.done()).screen, 'exit $code');
    }
  });

  test('a missing program without onExit does not end the run', () async {
    final t = TuiTester(_Exec('no-such-program-anywhere', silent: true));
    addTearDown(t.dispose);
    await t.press('x');
    expect(t.isRunning, isTrue);
    await t.quit();
  });
}

final class _Exited extends Msg {
  _Exited(this.code);
  final int code;
}

final class _Exec extends Model {
  _Exec(this.executable, {this.code, this.silent = false});
  final String executable;
  final int? code;
  final bool silent;

  @override
  Cmd? init() => execProcess(executable, const [],
      inheritStdio: false, onExit: silent ? null : _Exited.new);

  @override
  (Model, Cmd?) update(Msg msg) => switch (msg) {
        _Exited(:final code) => (_Exec(executable, code: code), null),
        KeyPressMsg(key: 'q') => (this, quit),
        _ => (this, null),
      };

  @override
  View view() => newView('exit $code');
}
