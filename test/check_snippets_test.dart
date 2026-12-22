import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

/// Runs tool/check_snippets.dart on one file named [name] with [text].
Future<ProcessResult> _check(String name, String text) async {
  final dir = Directory.systemTemp.createTempSync('check_snippets_test');
  addTearDown(() => dir.deleteSync(recursive: true));
  final file = File(p.join(dir.path, name))..writeAsStringSync(text);
  return Process.run(Platform.resolvedExecutable,
      [p.absolute('tool', 'check_snippets.dart'), file.path]);
}

String _block(String code, {String info = 'dart'}) => '```$info\n$code\n```\n';

void main() {
  test('accepts whole programs and every kind of piece', () async {
    final result = await _check(
        'a.md',
        [
          'Text.\n',
          _block("import 'package:dart_tui/dart_tui.dart';\n\n"
              'void main() => print(getWidth("a"));'),
          _block("SpinnerModel(prefix: 'Loading ') // no semicolon"),
          _block("final ok = await promptConfirm('Go on?');\nprint(ok);"),
          _block("@override\nView view() => newView('hi');"),
          _block("case KeyPressMsg(key: 'q'):\n  return (this, quit);"),
          _block("import 'package:dart_tui/cli.dart';\n\n"
              "final logger = Logger();\nlogger.info('hi');"),
          _block('not code at all', info: 'bash'),
        ].join('\n'));
    expect(result.stdout, contains('6 snippets: 6 right, 0 wrong, 0 marked'));
    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
  });

  test('refuses wrong names, parameters, members and overrides', () async {
    final result = await _check(
        'b.md',
        [
          _block("SpinerModel(prefix: 'x')"),
          _block("SpinnerModel(prefx: 'x')"),
          _block('print(StopwatchModel().elapsedTime);'),
          _block('@override\nCmd? initt() => null;'),
          _block('Border.doubled;'),
          _block("import 'package:dart_tui/cli.dart';\n\nconst Style();"),
        ].join());
    expect(result.exitCode, 1, reason: '${result.stdout}${result.stderr}');
    expect(result.stdout, contains('6 snippets: 0 right, 6 wrong'));
    expect(result.stdout, contains('b.md:2: '));
    expect(result.stdout, contains("line 2: The function 'SpinerModel'"));
    expect(result.stdout, contains("line 5: The named parameter 'prefx'"));
  });

  test('counts a marked snippet and does not check it', () async {
    final result =
        await _check('c.md', _block('Cmd tick(...)', info: 'dart skip-check'));
    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
    expect(result.stdout, contains('0 right, 0 wrong, 1 marked skip-check ('));
    expect(result.stdout, contains('c.md:2)'));
  });

  test('reads doc comments', () async {
    final result = await _check('d.dart', '''
/// Text.
///
/// ```dart
/// NoSuchModel();
/// ```
class A {
  /// ```
  /// NoSuchFunction();
  /// ```
  /// ```text
  /// not code
  /// ```
  void b() {}
}
''');
    expect(result.exitCode, 1, reason: '${result.stdout}${result.stderr}');
    expect(result.stdout, contains('2 snippets: 0 right, 2 wrong'));
    expect(result.stdout, contains("line 4: The method 'NoSuchModel'"));
    expect(result.stdout, contains("line 8: The method 'NoSuchFunction'"));
  });

  test('reads the website, and says when it cannot', () async {
    final result = await _check('e.ts', r'''
{ lang: "dart",
  code: `print('a\\nb $\{getWidth("x")} \`');
getWidht('x');` },
{ lang: "dart", // skip-check: signatures
  code: `Msg quit()` },
''');
    expect(result.exitCode, 1, reason: '${result.stdout}${result.stderr}');
    expect(result.stdout, contains('0 right, 1 wrong, 1 marked'));
    expect(result.stdout, contains("line 3: The method 'getWidht'"));

    final odd = await _check('f.ts', "{ lang: \"dart\", code: 'quit()' }");
    expect(odd.exitCode, isNot(0));
    expect(odd.stderr, contains('read 0 of 1 Dart snippets'));
  });
}
