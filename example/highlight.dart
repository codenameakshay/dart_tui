// Syntax highlighting for Dart, JSON, YAML, shell scripts and diffs.
//
//   dart run example/highlight.dart                 the samples below
//   dart run example/highlight.dart pubspec.yaml    any file, by its extension

import 'dart:io';

import 'package:dart_tui/dart_tui.dart';

const _samples = {
  'dart': r'''
/// A counter with a [label].
@immutable
final class Counter<T extends num> {
  const Counter(this.label, {this.step = 1});

  final String label;
  final T step; /* nested /* comments */ work */

  (int, String) next(int from) => switch (from + step) {
        final n when n > 0xFF => (0, 'wrapped'),
        final n => (n.toInt(), 'at ${n == 1 ? 'one' : '$label $n'}\n'),
      };

  static final pattern = RegExp(r'^\d+$');
  static const help = """
Raw and multi-line strings
keep their 'quotes'.
""";
}
''',
  'json': r'''
{
  "name": "dart_tui",
  "downloads": 5200,
  "ratio": -1.5e-3,
  "stable": true,
  "homepage": null,
  "tags": ["terminal", "tui", "a \"quoted\" \u2713 tag"]
}
''',
  'yaml': r'''
# .github/workflows/ci.yml
name: ci
on:
  push: { branches: [main] }

jobs:
  test:
    runs-on: ubuntu-latest
    timeout-minutes: 10
    steps:
      - uses: actions/checkout@v4
      - name: Test
        run: |
          dart pub get   # not a YAML comment
          dart test
''',
  'sh': r'''
#!/usr/bin/env bash
set -euo pipefail

NAME="${1:-world}"   # the first argument
for file in $(ls "$HOME"/*.md); do
  if [[ -s "$file" ]]; then
    echo "Found: $file for \"$NAME\""
  fi
done

cat <<EOF > hello.txt
Hello, $NAME! It's $(date).
EOF
''',
  'diff': r'''
diff --git a/lib/greet.dart b/lib/greet.dart
index 83db48f..bf2a1c4 100644
--- a/lib/greet.dart
+++ b/lib/greet.dart
@@ -1,5 +1,5 @@ library greet;
 void main() {
-  print('Hello');
--- an old comment, not a header
+  print('Hello, world');
+  print('Bye');
   exit(0);
 }
''',
};

Future<void> main(List<String> args) async {
  if (args.isNotEmpty) {
    final String code;
    try {
      code = File(args.first).readAsStringSync();
    } on FileSystemException catch (error) {
      stderr.writeln('${error.message}: ${args.first}');
      exitCode = 1;
      return;
    }
    final name = args.first.split(RegExp(r'[/\\]')).last;
    final dot = name.lastIndexOf('.');
    final language = dot > 0 ? name.substring(dot + 1) : '';
    // A pipe gets the cleaned code without colours.
    stdout.write(
        highlightCode(code, language: stdout.hasTerminal ? language : ''));
    return;
  }
  await Program(options: [withAltScreen()]).run(HighlightDemo());
}

final class HighlightDemo extends Model {
  HighlightDemo({this.index = 0, this.width = 80, this.height = 24});

  final int index, width, height;

  HighlightDemo _show(int index) => HighlightDemo(
        index: index % _samples.length,
        width: width,
        height: height,
      );

  @override
  (Model, Cmd?) update(Msg msg) => switch (msg) {
        WindowSizeMsg(:final width, :final height) => (
            HighlightDemo(index: index, width: width, height: height),
            null,
          ),
        KeyMsg(key: 'right' || 'tab' || 'space') => (_show(index + 1), null),
        KeyMsg(key: 'left' || 'shift+tab') => (_show(index - 1), null),
        KeyMsg(key: 'q' || 'ctrl+c' || 'esc') => (this, () => quit()),
        _ => (this, null),
      };

  @override
  View view() {
    final languages = _samples.keys.toList();
    final code = _samples[languages[index]]!;
    final lines = [
      [
        for (var i = 0; i < languages.length; i++)
          Style(isBold: i == index, isReverse: i == index, isDim: i != index)
              .render(' ${languages[i]} '),
      ].join(' '),
      '',
      ...highlightCode(code, language: languages[index]).split('\n'),
      const Style(isDim: true).render('←/→ language · q quit'),
    ];
    return newView([
      for (final line in lines.take(height)) truncate(line, width),
    ].join('\n'));
  }
}
