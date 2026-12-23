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
  'statements': ('class Snippet extends App { onStatements(msg) async {', '}}'),
  'cases': (
    'class Snippet extends App { onCases(msg) { switch (msg) {',
    '} return (this, null); }}'
  ),
  'expression': ('final snippet = ', ';'),
  'members': ('class Snippet extends App {', '}'),
  'command members': ('class Snippet extends AppCommand {', '}'),
};

/// Analyzer warnings that mean a snippet is wrong.
const _alsoWrong = {
  'OVERRIDE_ON_NON_OVERRIDING_MEMBER',
  'UNDEFINED_SHOWN_NAME',
  'UNDEFINED_HIDDEN_NAME',
  'PATTERN_NEVER_MATCHES_VALUE_TYPE',
  'UNNECESSARY_TYPE_CHECK_FALSE',
  'CAST_FROM_NULL_ALWAYS_FAILS',
  'INVALID_USE_OF_INTERNAL_MEMBER',
  'INVALID_USE_OF_PROTECTED_MEMBER',
  'INVALID_USE_OF_VISIBLE_FOR_TESTING_MEMBER',
};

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
final _fence = RegExp(r'^(\s*)(`{3,}|~{3,})\s*(.*)$');

List<Snippet> _fencedSnippets(String file, String source,
    {required bool comments}) {
  final found = <Snippet>[];
  List<String>? open;
  var info = '', indent = 0, start = 0, fenceChar = '', fenceLen = 0;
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
      indent = fence[1]!.length;
      fenceChar = fence[2]![0];
      fenceLen = fence[2]!.length;
      info = fence[3]!.trim();
      start = i + 2;
    } else if (fence != null &&
        fence[3]!.trim().isEmpty &&
        fence[2]![0] == fenceChar &&
        fence[2]!.length >= fenceLen) {
      final [language, ...rest] = info.split(RegExp(r'\s+'));
      final lang = language.toLowerCase();
      // dartdoc shows a block without a language as Dart.
      if (lang == 'dart' || (comments && lang.isEmpty)) {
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
          RegExp(r'\\([\s\S])'),
          (m) => switch (m[1]!) {
            'n' => '\n',
            'r' => '\r',
            't' => '\t',
            final c => c,
          },
        ),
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

final _lineComment = RegExp(r'//.*$');

class _Compiled {
  _Compiled(this.source, this.wrapperLine, this.headerLines);
  final String source;
  final int wrapperLine;
  final int headerLines;

  int sourceLine(Snippet snippet, int generatedLine) {
    if (generatedLine <= 1) return snippet.line;
    if (wrapperLine == 0 || generatedLine < wrapperLine) {
      return snippet.line + generatedLine - 2;
    }
    if (generatedLine == wrapperLine) return snippet.line + headerLines;
    return snippet.line + generatedLine - 3;
  }
}

/// Splits leading import directives (including multiline ones) from [lines].
(List<String> header, List<String> body, bool hasPackageImport) _splitImports(
  List<String> lines,
) {
  final header = <String>[];
  var hasPackageImport = false;
  var i = 0;
  while (i < lines.length) {
    final trimmed = lines[i].trimLeft();
    if (trimmed.isEmpty || trimmed.startsWith('//')) {
      header.add(lines[i]);
      i++;
      continue;
    }
    if (!trimmed.startsWith('import ')) break;
    final directive = <String>[];
    while (i < lines.length) {
      directive.add(lines[i]);
      final withoutComment =
          lines[i].replaceFirst(_lineComment, '').trimRight();
      i++;
      if (withoutComment.endsWith(';')) break;
    }
    final joined = directive.join('\n');
    // The reader's own package: its names are in the context file.
    if (joined.contains('package:my_app/')) {
      for (var k = 0; k < directive.length; k++) {
        header.add('');
      }
    } else {
      if (joined.contains('package:')) hasPackageImport = true;
      header.addAll(directive);
    }
  }
  // Trailing blank or comment lines belong to the body when no imports came
  // before them, or keep them right above the body.
  return (header, lines.sublist(i), hasPackageImport);
}

_Compiled _compile(Snippet snippet, (String, String) shape) {
  final lines = snippet.code.split('\n');
  final (header, body, hasPackageImport) = _splitImports(lines);
  final autoImports = [
    if (!hasPackageImport)
      for (final uri in _usualImports) "import '$uri';",
    "import 'context.dart';",
  ].join(' ');
  final (before, after) = shape;
  if (before.isEmpty) {
    final allLines = [...header, ...body];
    return _Compiled('$autoImports\n${allLines.join('\n')}\n$after\n', 0, 0);
  }
  final wrapperLine = 2 + header.length;
  final out = StringBuffer()..writeln(autoImports);
  for (final line in header) {
    out.writeln(line);
  }
  out.writeln(before);
  for (final line in body) {
    out.writeln(line);
  }
  out.writeln(after);
  return _Compiled('$out', wrapperLine, header.length);
}

/// [snippet] as a library in the shape [before] ... [after].
String libraryOf(Snippet snippet, (String, String) shape) =>
    _compile(snippet, shape).source;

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
    // An override outside a class is a member, not a function; a top-level
    // main() is a library, not a local function; and only a snippet with a
    // clause is reported as one.
    final override = RegExp(r'^@override', multiLine: true);
    final clause = RegExp(r'^(case |default:)', multiLine: true);
    final topMain = RegExp(
      r'^(?:(?:Future<[^>]+>|void)\s+)?main\s*\(',
      multiLine: true,
    );
    bool fits(String shape, String code) {
      if (topMain.hasMatch(code)) return shape == 'library';
      return shape.endsWith('members') ||
          !override.hasMatch(code) &&
              (shape != 'cases' || clause.hasMatch(code));
    }

    final compiled = <String, _Compiled>{};
    for (final (i, snippet) in checked.indexed) {
      for (final (j, shape) in shapes.indexed) {
        final name = 's${i}_$j.dart';
        final unit = _compile(snippet, shape.value);
        compiled[name] = unit;
        File(p.join(dir.path, name)).writeAsStringSync(unit.source);
      }
    }
    final errors = await _analyze(dir.path, compiled);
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
            (
              shapes[j].key,
              compiled['s${i}_$j.dart']!,
              errors['s${i}_$j.dart'] ?? const <_Error>[],
            ),
      ];
      if (byShape.any((shape) => shape.$3.isEmpty)) continue;
      failed++;
      // The shape that fits best has the fewest syntax errors.
      byShape.sort((a, b) {
        int syntax((String, _Compiled, List<_Error>) s) =>
            s.$3.where((error) => error.isSyntax).length;
        final order = syntax(a).compareTo(syntax(b));
        return order != 0 ? order : a.$3.length.compareTo(b.$3.length);
      });
      final (shape, unit, best) = byShape.first;
      print('${snippet.file}:${snippet.line}: checked as $shape');
      for (final error in best.take(5)) {
        print('  line ${unit.sourceLine(snippet, error.line)}: $error');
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
Future<Map<String, List<_Error>>> _analyze(
  String dir,
  Map<String, _Compiled> compiled,
) async {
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
    final file = p.basename(match[4]!.replaceAll(r'\\', r'\'));
    final lineNumber = int.parse(match[5]!);
    // The class around a piece need not be complete. It is not abstract, or
    // `NoSuchModel();` would be an abstract method.
    final wrapperLine = compiled[file]?.wrapperLine ?? 0;
    if (wrapperLine != 0 &&
        lineNumber == wrapperLine &&
        match[3]!.startsWith('NON_ABSTRACT_CLASS')) {
      continue;
    }
    (errors[file] ??= []).add(_Error(match[2]!, lineNumber, match[6]!));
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
