import 'dart:convert';
import 'dart:io';

import 'package:dart_tui/cli.dart';
import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/testing.dart';
import 'package:test/test.dart';

/// Runs the script with its output in a pipe. Only [env] is set, apart from
/// what the Dart VM needs.
Future<(String out, String err)> _run(
  List<String> args, [
  Map<String, String> env = const {},
]) async {
  final keep = {'PATH', 'HOME', 'SYSTEMROOT', 'TEMP', 'TMP', 'LOCALAPPDATA'};
  final process = await Process.start(
    Platform.resolvedExecutable,
    ['test/color_pipe_script.dart', ...args],
    environment: {
      for (final MapEntry(:key, :value) in Platform.environment.entries)
        if (keep.contains(key.toUpperCase())) key: value,
      ...env,
    },
    includeParentEnvironment: false,
  );
  await process.stdin.close();
  final (out, err) = await (
    process.stdout.transform(utf8.decoder).join(),
    process.stderr.transform(utf8.decoder).join(),
  ).wait;
  final time = RegExp(r'(?<=\()[\d.]+m?s(?=\))');
  return (out.replaceAll(time, 'T'), err.replaceAll(time, 'T'));
}

final _sgr = RegExp('\x1b\\[[0-9;]*m');

void main() {
  test('without a wish for colour, a pipe gets no escapes', () async {
    final results = await Future.wait([
      _run(['go']),
      _run(['go'], {'TERM': 'dumb'}),
      _run(['go'], {'ACCESSIBLE': '1', 'TERM': 'xterm-256color'}),
      _run(['--no-color', 'go'], {'FORCE_COLOR': '3'}),
      _run(['go'], {'NO_COLOR': '1', 'CLICOLOR_FORCE': '1'}),
      _run(['--help']),
    ]);
    for (final (out, err) in results) {
      expect('$out$err', isNot(contains('\x1b')));
    }
    expect(results.first.$1, startsWith('hello\nraw\nwork...\n✓ work (T)\n'));
  });

  test('a wish for colour colours messages and help in a pipe', () async {
    final results = await Future.wait([
      _run(['go']),
      _run(['--color', 'go']),
      _run(['go'], {'FORCE_COLOR': '3'}),
      _run(['go'], {'CLICOLOR_FORCE': '1'}),
      _run(['--plain', '--color', 'go']),
      _run(['go'], {'FORCE_COLOR': '1', 'ACCESSIBLE': '1'}),
      _run(['go'], {'FORCE_COLOR': '1', 'TERM': 'dumb'}),
    ]);
    final (plainOut, plainErr) = results.first;
    for (final (out, err) in results.skip(1)) {
      expect(out, startsWith('\x1b['));
      expect(out, contains('\x1b[31mraw\x1b[0m\n'));
      expect(err, startsWith('\x1b['));
      // Nothing but colour is added: no cursor moves, no live output.
      expect(out.replaceAll(_sgr, ''), plainOut);
      expect(err.replaceAll(_sgr, ''), plainErr);
    }
    final [(plainHelp, _), (help, _)] = await Future.wait([
      _run(['--help']),
      _run(['--color', '--help']),
    ]);
    expect(help, contains('\x1b['));
    expect(help.replaceAll(_sgr, ''), plainHelp);
  });

  test('option parse errors respect --no-color and --color in a pipe',
      () async {
    final [(_, plainErr), (_, noColorErr), (_, colorErr)] = await Future.wait([
      _run(['go', '--mode', 'bad']),
      _run(['--no-color', 'go', '--mode', 'bad'], {'FORCE_COLOR': '3'}),
      _run(['--color', 'go', '--mode', 'bad']),
    ]);
    expect(plainErr, isNot(contains('\x1b')));
    expect(noColorErr, isNot(contains('\x1b')));
    expect(noColorErr, plainErr);
    expect(colorErr, contains('\x1b['));
    expect(colorErr.replaceAll(_sgr, ''), plainErr);
  });

  test('option values and user options are not misread on parse errors',
      () async {
    final savedProfile = Style.defaultProfile;
    addTearDown(() {
      Style.defaultProfile = savedProfile;
      exitCode = 0;
    });

    Future<String> runErr(
      List<String> args, {
      Map<String, String> env = const {},
      bool customColor = false,
    }) async {
      final out = CaptureSink();
      final err = CaptureSink();
      final runner = CliRunner<int>(
        'tool',
        'Test.',
        logger: Logger(
          stdout: out,
          stderr: err,
          environment: env,
          exit: (code) => throw _Exit(code),
        ),
      )
        ..argParser.addOption('opt', abbr: 'o')
        ..addCommand(_ModeCommand());
      if (customColor) runner.argParser.addFlag('color');
      try {
        await runner.runAndExit(args);
      } on _Exit catch (e) {
        expect(e.code, 64);
      }
      return err.text;
    }

    const forced = {'FORCE_COLOR': '3'};
    // Option values that look like --no-color do not turn colour off.
    expect(
      await runErr(['--opt', '--no-color', 'go', '--mode', 'bad'], env: forced),
      contains('\x1b['),
    );
    expect(
      await runErr(['-o', '--no-color', 'go', '--mode', 'bad'], env: forced),
      contains('\x1b['),
    );
    // A flag after an option value still applies.
    expect(
      await runErr(
        ['--opt', 'val', '--no-color', 'go', '--mode', 'bad'],
        env: forced,
      ),
      isNot(contains('\x1b')),
    );
    // A user-defined --color flag is not treated as the runner's flag.
    expect(
      await runErr(
        ['--no-color', 'go', '--mode', 'bad'],
        env: forced,
        customColor: true,
      ),
      contains('\x1b['),
    );
    expect(Style.defaultProfile, savedProfile);
  });
}

final class _Exit implements Exception {
  _Exit(this.code);
  final int code;
}

final class _ModeCommand extends CliCommand<int> {
  _ModeCommand() {
    argParser.addOption('mode', allowed: ['fast']);
  }

  @override
  String get name => 'go';
  @override
  String get description => 'Checks mode.';
  @override
  int run() => 0;
}
