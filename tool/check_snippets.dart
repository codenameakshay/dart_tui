// Analyzes the Dart code of the documentation: the ```dart blocks of
// README.md, example/README.md and the /// comments in lib/, and the
// `lang: "dart"` code of website/content/*.ts.
//
//   dart run tool/check_snippets.dart             # all of them
//   dart run tool/check_snippets.dart README.md   # only these files
//
// Most snippets are pieces. Each one is written in several shapes: a whole
// library, class members, statements, `case` clauses and one expression. It is
// right when one shape has no errors. A snippet without its own package
// imports gets the usual ones. Names it uses but does not declare, such as
// `MyModel` or `longText`, come from tool/snippet_context.dart: add one there
// when a new snippet needs it.
//
// A snippet that is not Dart on purpose is marked in the source, and counted
// in the output: "```dart skip-check" in Markdown and doc comments,
// `lang: "dart", // skip-check` in the website.
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

const _usualImports = [
  'dart:async',
  'dart:convert',
  'dart:io',
  'package:dart_tui/dart_tui.dart',
  'package:dart_tui/cli.dart',
  'package:dart_tui/testing.dart',
  'package:test/test.dart',
];

/// Text before and after a snippet.
const _shapes = {
  'library': ('', ''),
  'statements': (
    'class Snippet extends App { Future<dynamic> onStatements(msg) async {',
    '}}'
  ),
  'cases': (
    'class Snippet extends App { dynamic onCases(msg) { switch (msg) {',
    '}}}'
  ),
  'expression': ('final snippet = ', ';'),
  'members': ('class Snippet extends App {', '}'),
  'command members': ('class Snippet extends AppCommand {', '}'),
};

/// Not errors for the analyzer, but wrong in a snippet: a misspelt override.
const _alsoWrong = {'OVERRIDE_ON_NON_OVERRIDING_MEMBER'};

class Snippet {
  Snippet(this.file, this.line, this.code, {this.marked = false});

  final String file;

  /// The line of the first line of [code] in [file].
  final int line;
  final String code;
  final bool marked;
}

/// The snippets of [source]: fenced blocks, or website code in a `.ts` file.
/// Throws a [FormatException] for a snippet that it cannot read.
List<Snippet> snippetsOf(String file, String source) =>
    p.extension(file) == '.ts'
        ? _websiteSnippets(file, source)
        : _fencedSnippets(file, source, comments: p.extension(file) == '.dart');

final _doc = RegExp(r'^\s*/// ?');
final _fence = RegExp(r'^(\s*)```+\s*(.*)$');

List<Snippet> _fencedSnippets(String file, String source,
    {required bool comments}) {
  final found = <Snippet>[];
  List<String>? open;
  var info = '', indent = 0, start = 0;
  for (final (i, raw) in LineSplitter.split(source).indexed) {
    if (comments && !raw.startsWith(_doc)) {
      if (open != null) throw FormatException('$file:$start: open code block');
      continue;
    }
    final line = comments ? raw.replaceFirst(_doc, '') : raw;
    final fence = _fence.firstMatch(line);
    if (open == null) {
      if (fence == null) continue;
      open = [];
      info = fence[2]!.trim();
      indent = fence[1]!.length;
      start = i + 2;
    } else if (fence != null && fence[2]!.isEmpty) {
      final [language, ...rest] = info.split(RegExp(r'\s+'));
      // dartdoc shows a block without a language as Dart.
      if (language == 'dart' || (comments && language.isEmpty)) {
        found.add(Snippet(file, start, open.join('\n'),
            marked: rest.contains('skip-check')));
      }
      open = null;
    } else {
      open.add(line.length < indent ? line.trimLeft() : line.substring(indent));
    }
  }
  if (open != null) throw FormatException('$file:$start: open code block');
  return found;
}

final _websiteLanguage = RegExp(r'lang:\s*"dart"');
final _websiteCode =
    RegExp(r'lang:\s*"dart",([^\n`]*)\s*code:\s*`((?:[^`\\]|\\[\s\S])*)`');

List<Snippet> _websiteSnippets(String file, String source) {
  final found = [
    for (final match in _websiteCode.allMatches(source))
      Snippet(
        file,
        '\n'
                .allMatches(
                    source.substring(0, match.end - match[2]!.length - 1))
                .length +
            1,
        match[2]!.replaceAllMapped(
            RegExp(r'\\([\s\S])'), (m) => m[1] == 'n' ? '\n' : m[1]!),
        marked: match[1]!.contains('skip-check'),
      ),
  ];
  final all = _websiteLanguage.allMatches(source).length;
  if (all != found.length) {
    throw FormatException('$file: read ${found.length} of $all Dart snippets. '
        'Write them as lang: "dart", code: `...`');
  }
  return found;
}

/// [snippet] as a library in the shape [before] ... [after]. The code keeps
/// its lines, so line n of the snippet is line n + 1 here.
String libraryOf(Snippet snippet, (String, String) shape) {
  final imports = <String>[];
  final body = [
    for (final line in snippet.code.split('\n'))
      if (line.startsWith('import '))
        () {
          // The reader's own package: its names are in the context file.
          if (!line.contains('package:my_app/')) imports.add(line);
          return '';
        }()
      else
        line,
  ];
  if (!imports.any((line) => line.contains('package:'))) {
    imports.addAll([for (final uri in _usualImports) "import '$uri';"]);
  }
  final (before, after) = shape;
  imports.addAll([
    "import 'context.dart';",
  ]);
  return "${imports.join(' ')} $before\n"
      '${body.join('\n')}\n$after\n';
}

Future<int> check(List<Snippet> snippets) async {
  final root = p.dirname(p.dirname(p.fromUri(Platform.script)));
  // The real path: the analyzer reports files by it.
  final dir = Directory(Directory.systemTemp
      .createTempSync('dart_tui_snippets')
      .resolveSymbolicLinksSync());
  try {
    _writePackageConfig(root, dir.path);
    File(p.join(root, 'tool', 'snippet_context.dart'))
        .copySync(p.join(dir.path, 'context.dart'));
    final checked = [
      for (final snippet in snippets)
        if (!snippet.marked) snippet,
    ];
    final shapes = _shapes.entries.toList();
    // An override outside a class is a member, not a function, and only a
    // snippet with a clause is reported as one.
    final override = RegExp(r'^@override', multiLine: true);
    final clause = RegExp(r'^(case |default:)', multiLine: true);
    bool fits(String shape, String code) =>
        shape.endsWith('members') ||
        !override.hasMatch(code) && (shape != 'cases' || clause.hasMatch(code));
    for (final (i, snippet) in checked.indexed) {
      for (final (j, shape) in shapes.indexed) {
        File(p.join(dir.path, 's${i}_$j.dart'))
            .writeAsStringSync(libraryOf(snippet, shape.value));
      }
    }
    final errors = await _analyze(dir.path);
    if (errors['context.dart'] case final broken?) {
      stderr.writeln('tool/snippet_context.dart does not compile:');
      broken.forEach(stderr.writeln);
      return 2;
    }

    var failed = 0;
    for (final (i, snippet) in checked.indexed) {
      final byShape = [
        for (var j = 0; j < shapes.length; j++)
          if (fits(shapes[j].key, snippet.code))
            (shapes[j].key, errors['s${i}_$j.dart'] ?? const <_Error>[]),
      ];
      if (byShape.any((shape) => shape.$2.isEmpty)) continue;
      failed++;
      // The shape that fits best has the fewest syntax errors.
      byShape.sort((a, b) {
        int syntax((String, List<_Error>) s) =>
            s.$2.where((error) => error.isSyntax).length;
        final order = syntax(a).compareTo(syntax(b));
        return order != 0 ? order : a.$2.length.compareTo(b.$2.length);
      });
      final (shape, best) = byShape.first;
      print('${snippet.file}:${snippet.line}: checked as $shape');
      for (final error in best.take(5)) {
        print('  line ${snippet.line + error.line - 2}: $error');
      }
      if (best.length > 5) print('  and ${best.length - 5} more');
    }
    final marked = [
      for (final snippet in snippets)
        if (snippet.marked) '${snippet.file}:${snippet.line}',
    ];
    print('${snippets.length} snippets: ${checked.length - failed} right, '
        '$failed wrong, ${marked.length} marked skip-check'
        '${marked.isEmpty ? '' : ' (${marked.join(', ')})'}');
    return failed == 0 ? 0 : 1;
  } finally {
    dir.deleteSync(recursive: true);
  }
}

/// Lets the snippets in [dir] use the packages of this repository, with the
/// language version of its SDK floor.
void _writePackageConfig(String root, String dir) {
  final source = File(p.join(root, '.dart_tool', 'package_config.json'));
  final config = jsonDecode(source.readAsStringSync()) as Map<String, dynamic>;
  final packages = (config['packages'] as List).cast<Map<String, dynamic>>();
  for (final package in packages) {
    package['rootUri'] =
        source.absolute.uri.resolve(package['rootUri'] as String).toString();
  }
  packages.add({
    'name': 'snippets',
    'rootUri': Directory(dir).uri.toString(),
    'packageUri': 'lib/',
    'languageVersion': packages.firstWhere(
        (package) => package['name'] == 'dart_tui')['languageVersion'],
  });
  File(p.join(dir, '.dart_tool', 'package_config.json'))
    ..createSync(recursive: true)
    ..writeAsStringSync(jsonEncode(config));
}

class _Error {
  _Error(this.type, this.line, this.message);
  final String type;
  final int line;
  final String message;

  bool get isSyntax => type == 'SYNTACTIC_ERROR';
  @override
  String toString() => message;
}

/// The errors of the files in [dir], by file name.
Future<Map<String, List<_Error>>> _analyze(String dir) async {
  final result = await Process.run(
      Platform.resolvedExecutable, ['analyze', '--format=machine', dir],
      stdoutEncoding: utf8, stderrEncoding: utf8);
  final errors = <String, List<_Error>>{};
  // SEVERITY|TYPE|CODE|FILE|LINE|COLUMN|LENGTH|MESSAGE, with \ before a \ or |.
  final row = RegExp(
      r'^(\w+)\|(\w+)\|(\w+)\|((?:[^|\\]|\\.)*)\|(\d+)\|\d+\|\d+\|(.*)$');
  var rows = 0;
  for (final line in LineSplitter.split('${result.stdout}\n${result.stderr}')) {
    final match = row.firstMatch(line);
    if (match == null) continue;
    rows++;
    if (match[1] != 'ERROR' && !_alsoWrong.contains(match[3])) continue;
    // The class around a piece, on line 1, need not be complete. It is not
    // abstract, or `NoSuchModel();` would be an abstract method.
    if (match[5] == '1' && match[3]!.startsWith('NON_ABSTRACT_CLASS')) continue;
    final file = p.basename(match[4]!.replaceAll(r'\\', r'\'));
    (errors[file] ??= [])
        .add(_Error(match[2]!, int.parse(match[5]!), match[6]!));
  }
  if (rows == 0 && result.exitCode != 0) {
    throw StateError('dart analyze failed:\n${result.stdout}${result.stderr}');
  }
  return errors;
}

Future<void> main(List<String> args) async {
  final root = p.dirname(p.dirname(p.fromUri(Platform.script)));
  final files = args.isNotEmpty
      ? args
      : [
          'README.md',
          'example/README.md',
          for (final (dir, extension) in [
            ('website/content', '.ts'),
            ('lib', '.dart')
          ])
            ...Directory(p.join(root, dir))
                .listSync(recursive: true)
                .whereType<File>()
                .map((file) => p.relative(file.path, from: root))
                .where((file) =>
                    file.endsWith(extension) && !file.endsWith('.g.dart'))
                .toList()
              ..sort(),
        ];
  final snippets = [
    for (final file in files)
      ...snippetsOf(file, File(p.join(root, file)).readAsStringSync()),
  ];
  exitCode = await check(snippets);
}
