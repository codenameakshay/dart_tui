import 'dart:io';
import 'dart:math';

import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/src/markdown_highlight.dart' show tokenizeCode;
import 'package:dart_tui/src/markdown_parser.dart' show cleanCode;
import 'package:test/test.dart';

/// [code] with every token as `{kind text}`, with kinds cut to 3 letters.
String tokens(String language, String code) {
  final out = StringBuffer();
  var at = 0;
  for (final token in tokenizeCode(code, language)) {
    out
      ..write(code.substring(at, token.start))
      ..write('{${token.kind.name.substring(0, 3)} '
          '${code.substring(token.start, token.end)}}');
    at = token.end;
  }
  out.write(code.substring(at));
  return out.toString();
}

const languages = {'dart', 'json', 'yaml', 'sh', 'diff'};

/// Fails unless the tokens of [code] are in order, not empty, and do not cut
/// a surrogate pair, and unless the colours leave the text as it is.
void check(String code, String language, String reason) {
  var last = 0;
  bool cuts(int at) =>
      at > 0 &&
      at < code.length &&
      code.codeUnitAt(at) & 0xfc00 == 0xdc00 &&
      code.codeUnitAt(at - 1) & 0xfc00 == 0xd800;
  for (final token in tokenizeCode(code, language)) {
    if (token.start < last ||
        token.end <= token.start ||
        token.end > code.length ||
        cuts(token.start) ||
        cuts(token.end)) {
      fail('bad token $token after $last in $language\n$reason');
    }
    last = token.end;
  }
  final out = highlightCode(code, language: language);
  final cleaned = cleanCode(code);
  expect(stripAnsi(out), cleaned, reason: reason);
  expect(cleaned, isNot(matches('[\x00-\x08\x0b\x0c\x0e-\x1f\x7f-\x9f]')),
      reason: reason);
  // Only the styles of the highlighter itself are left.
  expect(out.replaceAll(RegExp('\x1b\\[[0-9;]*m'), ''), cleaned,
      reason: reason);
}

void main() {
  setUp(() {
    final profile = Style.defaultProfile;
    final dark = Style.hasDarkBackground;
    Style.defaultProfile = ColorProfile.trueColor;
    Style.hasDarkBackground = true;
    addTearDown(() {
      Style.defaultProfile = profile;
      Style.hasDarkBackground = dark;
    });
  });

  final cases = <String, Map<String, String>>{
    'dart': {
      '// a\n/// b\n//// c': '{com // a}\n{doc /// b}\n{com //// c}',
      '/* a /* b */ c */ d': '{com /* a /* b */ c */} d',
      '/** a */ /**/ b': '{doc /** a */} {com /**/} b',
      '#!/usr/bin/env dart\nx': '{com #!/usr/bin/env dart}\nx',
      r"'a $b ${c} d'": r"{str 'a }{var $b}{str  }{var ${}c{var }}{str  d'}",
      r"'${m['k']} ${{1: '}'}[1]}'":
          r"{str '}{var ${}m[{str 'k'}]{var }}{str  }{var ${}{{num 1}: {str '}'}}[{num 1}]{var }}{str '}",
      r"'${a.map((e) => '${e}!')}'":
          r"{str '}{var ${}a.{fun map}((e) => {str '}{var ${}e{var }}{str !'}){var }}{str '}",
      r"r'$a \' b": r"{str r'$a \'} b",
      r"r'''a'b $c''' d": r"{str r'''a'b $c'''} d",
      "'''a\n'b' \$c''' d": "{str '''a\n'b' }{var \$c}{str '''} d",
      r"'\n \u{1F600} \x41 \$a \'' b":
          r"{str '}{esc \n}{str  }{esc \u{1F600}}{str  }{esc \x41}{str  }{esc \$}{str a }{esc \'}{str '} b",
      "'open\nint a;": "{str 'open}\n{typ int} a;",
      '(int, {String name}) f() => (1, name: b);':
          '({typ int}, {{typ String} name}) {fun f}() => ({num 1}, name: b);',
      'Map<String, List<int>> a = b.cast<int>();':
          '{typ Map}<{typ String}, {typ List}<{typ int}>> a = b.{fun cast}<{typ int}>();',
      'a < b && c > (d)': 'a < b && c > (d)',
      '@override @a.B(1)': '{ann @override} {ann @a.B}({num 1})',
      '0xFF 1.5e-3 1_000 .5 1.isEven a..b': //
          '{num 0xFF} {num 1.5e-3} {num 1_000} {num .5} {num 1}.isEven a..b',
      'f() async* {} async(); a.show(); show(); set x(v)':
          '{fun f}() {key async}* {} {fun async}(); a.{fun show}(); {fun show}(); {key set} {fun x}(v)',
      'case A(:final b) when (b) => null;':
          '{key case} {typ A}(:{key final} b) {key when} (b) => {con null};',
      "import 'a.dart' show b;": "{key import} {str 'a.dart'} {key show} b;",
      '_Foo _bar \$Baz': '{typ _Foo} _bar {typ \$Baz}',
      '} a': '} a',
      'for (final part in parts) {}':
          '{key for} ({key final} part {key in} parts) {}',
      'final x = part is A ? base\n    : part as A;':
          '{key final} x = part {key is} {typ A} ? base\n    : part {key as} {typ A};',
      "import 'a.dart' deferred as a;":
          "{key import} {str 'a.dart'} {key deferred} {key as} a;",
      'a\n  ..set\n  ..get; [...const [1]]':
          'a\n  ..set\n  ..get; [...{key const} [{num 1}]]',
      'case A() when !b && -c < 0 => 1;':
          '{key case} {typ A}() {key when} !b && -c < {num 0} => {num 1};',
      'case A() when -x > 0 => when!;':
          '{key case} {typ A}() {key when} -x > {num 0} => when!;',
      'extension type Id(int id) { final type = 1; }':
          '{key extension} {key type} {typ Id}({typ int} id) { {key final} type = {num 1}; }',
      'foo<void Function(int)>(f); bar<(int, String)>();':
          '{fun foo}<{typ void} {typ Function}({typ int})>(f); {fun bar}<({typ int}, {typ String})>();',
    },
    'json': {
      '{"a": "b\\n\\u0041", "c" : [1, -2.5e3, true, null]}':
          '{{pro "a"}: {str "b}{esc \\n\\u0041}{str "}, {pro "c"} : [{num 1}, {num -2.5e3}, {con true}, {con null}]}',
      '{"\\n": 1} // c\n/* d */':
          '{{pro "}{esc \\n}{pro "}: {num 1}} {com // c}\n{com /* d */}',
      '{a: \'b\'}': "{{pro a}: {str 'b'}}",
      '"open\n1': '{str "open}\n{num 1}',
    },
    'yaml': {
      'a: b # c\n#d\ne#f': '{pro a}: {str b} {com # c}\n{com #d}\n{str e#f}',
      'a: https://x.y/#z': '{pro a}: {str https://x.y/#z}',
      '"a b": 1\n\'c\'\'d\': 2.5\ne f: true':
          '{pro "a b"}: {num 1}\n{pro \'c\'\'d\'}: {num 2.5}\n{pro e f}: {con true}',
      'a: 1.2.3\nb: ^2.0.0\nc: don\'t':
          '{pro a}: {str 1.2.3}\n{pro b}: {str ^2.0.0}\n{pro c}: {str don\'t}',
      'a: |\n  b: c # d\n\n   e\nf: g':
          '{pro a}: {key |}{str \n  b: c # d\n\n   e}\n{pro f}: {str g}',
      '- a: >-  # c\n    b\n  d: e':
          '- {pro a}: {key >-}  {com # c}{str \n    b}\n  {pro d}: {str e}',
      '- |\n  a\n- b': '- {key |}{str \n  a}\n- {str b}',
      '--- |\na: b\n---\nc: d':
          '{ann ---} {key |}{str \na: b}\n{ann ---}\n{pro c}: {str d}',
      'a: "b\n  c: d" # e\nf: g':
          '{pro a}: {str "b\n  c: d"} {com # e}\n{pro f}: {str g}',
      'a: {b: 1, "c":2, d: [e f, \'g\']}':
          '{pro a}: {{pro b}: {num 1}, {pro "c"}:{num 2}, {pro d}: [{str e f}, {str \'g\'}]}',
      'a: &b\n  <<: *b\n  c: !!str 5':
          '{pro a}: {var &b}\n  {pro <<}: {var *b}\n  {pro c}: {ann !!str} {num 5}',
      '%YAML 1.2\n---\na: ~\n...':
          '{ann %YAML 1.2}\n{ann ---}\n{pro a}: {con ~}\n{ann ...}',
      'a: "open\nb: c': '{pro a}: {str "open}\n{pro b}: {str c}',
      'a: x | y > z': '{pro a}: {str x | y > z}',
      '&x key: |\n  text: # hi\nnext: 1':
          '{var &x} {pro key}: {key |}{str \n  text: # hi}\n{pro next}: {num 1}',
      '!t key: |\n  text: # hi\nnext: 1':
          '{ann !t} {pro key}: {key |}{str \n  text: # hi}\n{pro next}: {num 1}',
      'a: .nan\nb: .NaN\nc: -.Inf':
          '{pro a}: {num .nan}\n{pro b}: {num .NaN}\n{pro c}: {num -.Inf}',
    },
    'sh': {
      '#!/bin/sh\nls -la # c\necho a#b':
          '{com #!/bin/sh}\n{fun ls} {pro -la} {com # c}\n{fun echo} a#b',
      r'''echo 'a $b' "c $d ${e:-f} \"" $1 $@''':
          r'''{fun echo} {str 'a $b'} {str "c }{var $d}{str  }{var ${e:-f}}{str  }{esc \"}{str "} {var $1} {var $@}''',
      r'echo "$(cat "$a" | wc -l)" b':
          r'{fun echo} {str "}{var $(}{fun cat} {str "}{var $a}{str "} | {fun wc} {pro -l}{var )}{str "} b',
      r'a=`ls $b` c': r'{var a}={var `}{fun ls} {var $b`} c',
      'export A=1 B="c"\nd': //
          '{fun export} {var A}=1 {var B}={str "c"}\n{fun d}',
      'if [ -f a ]; then b; fi': //
          '{key if} {fun [} {pro -f} a ]; {key then} {fun b}; {key fi}',
      'for a in b do; do echo in do; done':
          '{key for} a {key in} b do; {key do} {fun echo} in do; {key done}',
      'case \$a in\n  b|c) d ;;\n  *) e ;;\nesac\nf':
          '{key case} {var \$a} {key in}\n  b|c) {fun d} ;;\n  *) {fun e} ;;\n{key esac}\n{fun f}',
      'f() { a 2>&1 &>b; }':
          '{fun f}() {key {} {fun a} {num 2}>&{num 1} &>b; {key }}',
      'cat <<EOF > a\nb \$c \'d\'\nEOF\ne':
          "{fun cat} <<{str EOF} > a\n{str b }{var \$c}{str  'd'\nEOF}\n{fun e}",
      'cat <<-\'E F\'\n\t\$a\n\tE F\nb':
          "{fun cat} <<-{str 'E F'}\n{str \t\$a\n\tE F}\n{fun b}",
      'cat <<A <<B\na\nA\nb\nB\nc':
          '{fun cat} <<{str A} <<{str B}\n{str a\nA}\n{str b\nB}\n{fun c}',
      'a <<< "b"': '{fun a} <<< {str "b"}',
      r"a $'b\'c' d": r"{fun a} {str $'b\'c'} d",
      r'$ dart pub get': r'{com $} {fun dart} pub get',
      r'a --b=c \$d' '\n  -e': '{fun a} {pro --b}=c \\\$d\n  {fun -e}',
      "echo don't": "{fun echo} don't",
      'echo \$((1 << 20))\nls -la':
          '{fun echo} {var \$((}{num 1} << {num 20}{var ))}\n{fun ls} {pro -la}',
      'echo "\$(( (1 + 2) << 3 ))" \$((-x))':
          '{fun echo} {str "}{var \$((} ({num 1} + {num 2}) << {num 3} {var ))}{str "} {var \$((}-x{var ))}',
      '((x << 2))\necho hi': '((x << {num 2}))\n{fun echo} hi',
      'for ((i=0; i<10; i++)); do echo \$i; done':
          '{key for} ((i=0; i<{num 10}; i++)); {key do} {fun echo} {var \$i}; {key done}',
      'files=(\n  a.txt\n  b.txt\n)\necho ok':
          '{var files}=(\n  a.txt\n  b.txt\n)\n{fun echo} ok',
      'files+=(a.txt "\$a" \$(ls))':
          '{var files}+=(a.txt {str "}{var \$a}{str "} {var \$(}{fun ls}{var )})',
      'if [[ -f a && -d b ]]; then echo ok; fi':
          '{key if} {key [[} {pro -f} a && {pro -d} b {key ]]}; {key then} {fun echo} ok; {key fi}',
      'x="\$(case \$y in a) echo b;; esac)"\nls -l':
          '{var x}={str "}{var \$(}{key case} {var \$y} {key in} a) {fun echo} b;; {key esac}{var )}{str "}\n{fun ls} {pro -l}',
      'case \$x in\n  (a|b) ls ;;\n  c) echo hi ;&\n  *) pwd ;;\nesac':
          '{key case} {var \$x} {key in}\n  (a|b) {fun ls} ;;\n  c) {fun echo} hi ;&\n  *) {fun pwd} ;;\n{key esac}',
      'echo a >| out.txt': '{fun echo} a >| out.txt',
      'function foo { echo hi; }':
          '{key function} {fun foo} {key {} {fun echo} hi; {key }}',
      "echo \$'abc\nls -l": "{fun echo} \$'abc\n{fun ls} {pro -l}",
    },
    'diff': {
      'diff --git a/x b/x\nnew file mode 1\n--- a/x\n+++ b/x\n@@ -1,2 +1,2 @@ f\n a\n--- b\n+++ c\n d\n-e':
          '{hea diff --git a/x b/x}\n{hea new file mode 1}\n{hea --- a/x\n+++ b/x}\n'
              '{hun @@ -1,2 +1,2 @@} f\n a\n{del --- b}\n{ins +++ c}\n d\n{del -e}',
      '@@ -1 +1 @@\n-a\n+b\n--- c\n+++ d\n@@ -1 +1 @@\n-e':
          '{hun @@ -1 +1 @@}\n{del -a}\n{ins +b}\n{hea --- c\n+++ d}\n{hun @@ -1 +1 @@}\n{del -e}',
      '-a\n+b\n c\n--- d': '{del -a}\n{ins +b}\n c\n{del --- d}',
      '+a\n\\ No newline at end of file':
          '{ins +a}\n{com \\ No newline at end of file}',
      '@@ -1,9 +1,9 @@\n-a\n+b\ndiff --git a/y b/y\nindex 1..2\n--- a/y\n+++ b/y\n@@ -1 +1 @@\n-c':
          '{hun @@ -1,9 +1,9 @@}\n{del -a}\n{ins +b}\n{hea diff --git a/y b/y}\n'
              '{hea index 1..2}\n{hea --- a/y\n+++ b/y}\n{hun @@ -1 +1 @@}\n{del -c}',
      'diff --git a/x b/x\n-old\n+new':
          '{hea diff --git a/x b/x}\n{del -old}\n{ins +new}',
    },
  };
  cases.forEach((language, byCode) {
    group(language, () {
      byCode.forEach((code, expected) {
        test(code.replaceAll('\n', '⏎'), () {
          expect(tokens(language, code), expected);
          check(code, language, code);
        });
      });
    });
  });

  group('highlightCode', () {
    test('knows its languages by every name and in any case', () {
      for (final name in [
        'dart', 'JSON', 'jsonc', 'json5', 'yaml', 'yml', 'sh', 'Bash', //
        'shell', 'zsh', 'diff', 'patch',
      ]) {
        expect(highlightCode('+"a" # b', language: name), contains('\x1b['),
            reason: name);
      }
    });

    test('leaves other languages as they are', () {
      const code = 'fn main() {}\t"x"\r\n';
      expect(highlightCode(code, language: 'rust'), code);
      expect(highlightCode(code, language: ''), code);
      expect(highlightCode('', language: 'dart'), '');
    });

    test('removes escape codes and control characters from the code', () {
      const attacks = {
        '\x1b[31mred\x1b[0m': 'red',
        '\x1b]0;title\x07a': 'a',
        '\x1b]8;;https://evil.com\x1b\\a\x1b]8;;\x1b\\': 'a',
        '\x1b]52;c;aGk=\x07a': 'a',
        'a\x1b[2J\x1b[Hb': 'ab',
        '\x1bPq\x1b\\a\x9b31mb': 'a31mb',
        'a\x1b': 'a',
        'a\x00\b\x7fb': 'ab',
        'rm -rf /\recho hi': 'rm -rf /echo hi',
        'a\u202eb\u2066c\ufeff': 'abc',
        '\ta\r\nb\n': '\ta\r\nb\n',
      };
      attacks.forEach((code, expected) {
        for (final language in [...languages, 'rust', '']) {
          // As code, in a string and in a comment.
          for (final (before, after) in [('', ''), ('"', '"'), ('# ', '')]) {
            final out = highlightCode('$before$code$after', language: language);
            expect(out.replaceAll(RegExp('\x1b\\[[0-9;]*m'), ''),
                '$before$expected$after',
                reason: '$language ${code.codeUnits}');
          }
        }
        expect(highlightCode(code, language: ''), expected);
      });
    });

    test('closes the style on each line of a long token', () {
      final out = highlightCode('/* a\n\n b */', language: 'dart');
      final lines = out.split('\n');
      expect(lines[0], allOf(startsWith('\x1b['), endsWith('\x1b[0m')));
      expect(lines[1], isEmpty);
      expect(lines[2], allOf(startsWith('\x1b['), endsWith('\x1b[0m')));
    });

    test('keeps tabs, and ignores layout and transforms in styles', () {
      final styles = SyntaxStyles(
        string: Style(
          isBold: true,
          width: 40,
          padding: const EdgeInsets.all(2),
          border: Border.rounded,
          transform: (s) => 'no',
        ),
      );
      expect(highlightCode('"\ta"', language: 'json', styles: styles),
          '\x1b[1m"\ta"\x1b[0m');
    });

    test('has no colours under NO_COLOR', () {
      Style.defaultProfile = ColorProfile.noColor;
      expect(highlightCode('var a = "b"; // c', language: 'dart'),
          'var a = "b"; \x1b[3m// c\x1b[0m');
    });
  });

  group('SyntaxStyles', () {
    List<Style> values(SyntaxStyles s) => [
          s.comment, s.docComment, s.keyword, s.type, s.function, s.string, //
          s.escape, s.number, s.constant, s.variable, s.property,
          s.annotation, s.inserted, s.deleted, s.hunk, s.header,
        ];

    test('have a contrast of 4.5:1 on white and on black', () {
      for (final style in values(SyntaxStyles.defaults)) {
        final color = style.adaptiveForeground;
        if (color == null) continue; // the colour of the terminal
        expect(contrast(color.light, const RgbColor(255, 255, 255)),
            greaterThan(4.5));
        expect(contrast(color.dark, const RgbColor(0, 0, 0)), greaterThan(4.5));
        expect(
            contrast(color.dark, const RgbColor(40, 42, 54)), greaterThan(4.5));
      }
    });

    test('copyWith replaces each style and keeps the others', () {
      const one = Style(isBlink: true);
      final all = const SyntaxStyles().copyWith(
        comment: one,
        docComment: one,
        keyword: one,
        type: one,
        function: one,
        string: one,
        escape: one,
        number: one,
        constant: one,
        variable: one,
        property: one,
        annotation: one,
        inserted: one,
        deleted: one,
        hunk: one,
        header: one,
      );
      expect(values(all), everyElement(same(one)));
      expect(values(all.copyWith()), everyElement(same(one)));
    });
  });

  group('in markdown', () {
    String render(String source, {int width = 40, bool plain = false}) =>
        renderMarkdown(source, width: width, plain: plain, hyperlinks: false);

    test('fenced code gets the colours of its language', () {
      final out = render('```dart title="x"\nfinal a = 1;\n```');
      expect(out, contains('\x1b[38;2;203;166;247mfinal\x1b[0m'));
      expect(stripAnsi(out), '  final a = 1;');
      expect(
          render('```rust\nfinal a = 1;\n```'), isNot(contains('203;166;247')));
    });

    test('a token over several lines keeps its colour', () {
      final lines = render('```yaml\na: |\n  one\n  two\n```').split('\n');
      expect(lines[1], contains('166;227;161'));
      expect(lines[2], contains('166;227;161'));
      expect(lines.map(stripAnsi), ['  a: |', '    one', '    two']);
    });

    test('text and width are the same as without colours', () {
      const code = "void f() {\n\tprint('寿司 \$x');  // c\n\n}";
      for (var width = 1; width < 40; width++) {
        final lines = render('```dart\n$code\n```', width: width).split('\n');
        expect(lines.map(stripAnsi),
            render('```\n$code\n```', width: width).split('\n').map(stripAnsi));
        for (final line in lines) {
          expect(getWidth(line), lessThanOrEqualTo(width));
        }
      }
    });

    test('plain output has no colours', () {
      expect(
          render('```dart\nfinal a = 1;\n```', plain: true), '  final a = 1;');
    });

    test('takes its colours from MarkdownStyles.syntax', () {
      final out = renderMarkdown('```json\n1\n```',
          styles: const MarkdownStyles(
              syntax: SyntaxStyles(number: Style(isBlink: true))));
      expect(out, '  \x1b[5m1\x1b[0m');
    });

    test('a diff whose last line is a header does not throw', () {
      final out = render('```diff\n+++ a\n--- b\n```');
      expect(stripAnsi(out), '  +++ a\n  --- b');
    });

    test('a tab-indented sh heredoc closes before tabs are expanded', () {
      final out = render('```sh\ncat <<-EOF\n\thello\n\tEOF\necho after\n```');
      expect(out, contains('\x1b[38;2;137;180;250mecho\x1b[0m'));
      expect(
        stripAnsi(out),
        '  cat <<-EOF\n      hello\n      EOF\n  echo after',
      );
    });
  });

  group('example/highlight.dart', () {
    test('missing file exits non-zero with a clean error message', () async {
      final result = await Process.run(
        Platform.resolvedExecutable,
        ['run', 'example/highlight.dart', '.dart_tool/no_such_file.dart'],
      );
      expect(result.exitCode, isNot(0));
      expect(result.stdout, isEmpty);
      expect(result.stderr, isNotEmpty);
      expect(result.stderr, isNot(contains('#0')));
    });
  });

  test('the files of this package keep their text', () {
    for (final (path, language) in [
      ('lib/src/program.dart', 'dart'),
      ('lib/src/markdown_highlight.dart', 'dart'),
      ('pubspec.yaml', 'yaml'),
      ('.github/workflows/ci.yml', 'yaml'),
      ('tool/coverage.sh', 'sh'),
      ('tool/build.sh', 'sh'),
    ]) {
      check(File(path).readAsStringSync(), language, path);
    }
  });

  test('random and mutated code never throws and keeps its text', () {
    const pieces = [
      "'", '"', "'''", '"""', 'r"', '`', r'$', r'${', r'$(', '}', '{', '(', //
      ')', '[', ']', '<', '>', '<<EOF\n', "<<-'E'\n", 'EOF', 'E', '\n', '\n\n',
      ' ', '  ', '\t', '\r\n', '\\', r'\n', r'\u{1F', r'\u0041', r'\x', '//',
      '///', '/*', '*/', '#', ' #', ': ', ':', '- ', '---', '--- a\n+++ b\n',
      '+++', '@@ -1,2 +1 @@', '@@', '+', '-', '|', '|\n ', '>-\n  ', '&a', '*',
      '!', '!!x', '%', ',', ';', ';;', '=', 'a', 'a=', 'if', 'case', 'esac',
      'in', 'async', 'final', 'Foo<int>(', '0x', '1.5e-', '1', '.', '@a.',
      'true', '寿', '👍', '👨‍👩‍👧', '\ud83d', '\udc4d', 'e\u0301', '\x1b[1m',
      '\x1b',
      '\x00', '\r', '\x9b', '\x07', '\u202e', '\x1b]8;;', '\x1b\\', '\x7f',
    ];
    const seeds = [
      r"final s = 'a ${b['c']} $d'; /* e /* f */ */ r'''g'''; // h",
      '{"a": [1, -2.5e3, true], "b\\n": "c"}',
      'a:\n  - b: |\n      c\n    d: {e: "f"}\n# g\n',
      'for a in "\$b"; do cat <<EOF | c \$(d)\n\$e\nEOF\ndone # f\n',
      'diff --git a b\n--- a\n+++ b\n@@ -1,2 +1,2 @@\n c\n-d\n+e\n',
    ];
    final time = Stopwatch()..start();
    var seed = 0;
    for (; seed < 40000 && time.elapsedMilliseconds < 8000; seed++) {
      final random = Random(seed);
      var code = random.nextBool() ? seeds[random.nextInt(seeds.length)] : '';
      for (var i = random.nextInt(30); i >= 0; i--) {
        final at = random.nextInt(code.length + 1);
        code = random.nextInt(4) == 0
            ? code.replaceRange(
                at, min(code.length, at + random.nextInt(8)), '')
            : code.replaceRange(at, at, pieces[random.nextInt(pieces.length)]);
      }
      for (final language in languages) {
        try {
          check(code, language, 'seed $seed');
        } on TestFailure {
          rethrow;
        } catch (error, stack) {
          fail('seed $seed, $language: $error\n$stack\n${code.codeUnits}');
        }
      }
    }
    expect(seed, greaterThan(100));
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('10,000 times the same thing takes no quadratic time', () {
    for (final piece in [
      "'", '"', '`', r"'${", r'"${', r'$(', r'${', r'$((', '(', '{', '[', //
      '/*', '/* */', '<<a ', '<<a\n', "<<'a' ", '|\n', 'a: |\n', '- ', '- |\n ',
      'a: "', "a: '", '"a" ', '"a": ', "'a' ", '"\n', "'\n", 'a<', 'a <b,',
      'Foo<', 'a ', ' ', '\n', '\\', r'\u{', '--- a\n', '--- a\n+++ b\n',
      '@@ -9,9 +9,9 @@\n', 'case a in ', ';;', 'a=', 'a=b ', r"$'", '# ', '&',
      '!',
      '[a, ', '{a: ', 'x', '0', '1.', '@', '@a.', '-', '寿',
    ]) {
      for (final language in languages) {
        final time = Stopwatch()..start();
        check(piece * 10000, language, piece);
        // Each takes a few milliseconds. Allow for a busy machine.
        expect(time.elapsedMilliseconds, lessThan(5000),
            reason: '$language $piece');
      }
    }
  });

  test('a diff that ends in a header line keeps every line', () {
    check('+++ a\n--- b', 'diff', 'eof header check');
    expect(tokens('diff', '+++ a\n--- b'), '{ins +++ a}\n{del --- b}');
    check('+++ a\r\n--- b', 'diff', 'crlf eof header check');
  });

  test('an escape keeps a surrogate pair whole', () {
    check('"\\\uD800\uD83D\uDE00"', 'dart', 'lone high before pair');
    check("'\\\uD800\uD83D\uDE00'", 'dart', 'lone high before pair single');
    expect(tokens('dart', "'\\\uD83D\uDE00'"),
        "{str '}{esc \\\uD83D\uDE00}{str '}");
    check('"\\\uD800\uD83D\uDE00"', 'json', 'lone high before pair json');
    check('\\\uD800\uD83D\uDE00', 'sh', 'shell lone high before pair');
  });

  test('a shell line continuation keeps its newline and CRLF', () {
    expect(
        tokens('sh', 'a \\\uD800\necho hi'), '{fun a} \\\uD800\n{fun echo} hi');
    expect(tokens('sh', 'a \\\r\n  --flag'), '{fun a} \\\r\n  {pro --flag}');
  });

  test('nested backticks in substitutions take linear time', () {
    for (final piece in [r'$(', r'"$(']) {
      check(piece * 1000 + '`' * 1000, 'sh', piece);
      final code = piece * 60000 + '`' * 60000;
      final time = Stopwatch()..start();
      tokenizeCode(code, 'sh');
      expect(time.elapsedMilliseconds, lessThan(1000), reason: piece);
    }
  });
}

double contrast(RgbColor a, RgbColor b) {
  double channel(int v) {
    final c = v / 255;
    return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4).toDouble();
  }

  double luminance(RgbColor c) =>
      0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);
  final (x, y) = (luminance(a) + 0.05, luminance(b) + 0.05);
  return x > y ? x / y : y / x;
}
