import 'dart:convert';
import 'dart:io';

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
}
