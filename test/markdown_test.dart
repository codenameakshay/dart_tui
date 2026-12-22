import 'dart:io';
import 'dart:math' as math;

import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/testing.dart';
import 'package:test/test.dart';

import '../example/markdown.dart' as example;

/// Escape-free output, which shows the structure as text.
String plain(String source, [int width = 60]) =>
    renderMarkdown(source, width: width, plain: true);

/// Styled output with clickable links.
String styled(String source, {int width = 60, MarkdownStyles? styles}) =>
    renderMarkdown(source,
        width: width,
        hyperlinks: true,
        styles: styles ?? MarkdownStyles.defaults);

/// Marks every style with a different attribute, to read them in the output.
const marks = MarkdownStyles(
  headings: [Style(isReverse: true)],
  strong: Style(isBold: true),
  emphasis: Style(isItalic: true),
  strikethrough: Style(isStrikethrough: true),
  code: Style(isBlink: true),
  link: Style(isUnderline: true),
);

/// [source] with `marks`, and the escape codes as `<b>`, `<i>` and so on.
String marked(String source, [int width = 60]) =>
    styled(source, width: width, styles: marks)
        .replaceAll('\x1b[1m', '<b>')
        .replaceAll('\x1b[3m', '<i>')
        .replaceAll('\x1b[4m', '<u>')
        .replaceAll('\x1b[5m', '<c>')
        .replaceAll('\x1b[7m', '<h>')
        .replaceAll('\x1b[9m', '<s>')
        .replaceAll('\x1b[0m', '</>')
        .replaceAllMapped(RegExp('\x1b]8;;([^\x1b]*)\x1b\\\\'),
            (m) => m[1]!.isEmpty ? '</a>' : '<a ${m[1]}>');

const sample = '''
# Release *notes*

Some **bold**, *italic*, ~~old~~ and `code`, with a [link](https://dart.dev)
and an ![architecture diagram](arch.png).

Setext heading
--------------

- first item, long enough that it has to wrap at sixty cells wide
- second
  - nested
    1. deep
    2. deeper
       ```dart
       void main() {
       	print('hi');
       }
       ```
- [ ] open task
- [x] finished task

9. nine
10. ten

> A quote with **bold** text
> over two lines.
>
> > Nested.

| Name | Qty | State |
|:-----|----:|:-----:|
| Apple | 3 | ok |
| 寿司 | 1200 | none |

---

    indented code

Last\\
line &copy; 2026
''';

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

  group('goldens', () {
    for (final width in [60, 24, 10]) {
      test('plain at $width', () {
        expectScreen(
            plain(sample, width), 'test/goldens/markdown/plain_$width.txt');
      });
    }

    test('styled, without its codes', () {
      final out = stripAnsi(styled(sample));
      expectScreen(out, 'test/goldens/markdown/styled_60.txt');
    });
  });

  group('inline', () {
    final cases = {
      '**b** __b__': '<b>b</> <b>b</>',
      '*i* _i_': '<i>i</> <i>i</>',
      '***x***': '<b><i>x</>',
      '**a *b* c**': '<b>a </><b><i>b</><b> c</>',
      '*a **b***': '<i>a </><b><i>b</>',
      '*foo**bar**baz*': '<i>foo</><b><i>bar</><i>baz</>',
      '*a**b*': '<i>a**b</>',
      '~~x~~ ~y~': '<s>x</> ~y~',
      'snake_case_word 2 * 3 * 4': 'snake_case_word 2 * 3 * 4',
      '** not** *not *': '** not** *not *',
      '`a *b* \\`': '<c>a *b* \\</>',
      '``a ` b``': '<c>a ` b</>',
      '`` ` ``': '<c>`</>',
      '`open': '`open',
      '\\`a`': '`a`',
      '\\*a\\* \\q \\\\': '*a* \\q \\',
      '&lt;b&gt; &amp;&nope; &#65;&#x42;': '<b> &&nope; AB',
      '*[a*](https://x.y)': '*<a https://x.y><u>a*</></a>',
      '**[a](https://x.y)**': '<a https://x.y><b><u>a</></a>',
      '[a `b`](https://x.y)':
          '<a https://x.y><u>a </></a><a https://x.y><u><c>b</></a>',
      '[a [b](https://x.y) c](https://z.w)':
          '[a <a https://x.y><u>b</></a> c](<a https://z.w><u>https://z.w</></a>)',
      '[x](<https://x.y/a b> "title")': '<a https://x.y/a%20b><u>x</></a>',
      '[x](https://x.y/a_(b))': '<a https://x.y/a_(b)><u>x</></a>',
      '[x](https://x.y/?a=1&amp;b=é)':
          '<a https://x.y/?a=1&b=%C3%A9><u>x</></a>',
      '<https://x.y> <me@x.y>':
          '<a https://x.y><u>https://x.y</></a> <a mailto:me@x.y><u>me@x.y</></a>',
      'see https://x.y/a_b_c, (https://x.y/z).':
          'see <a https://x.y/a_b_c><u>https://x.y/a_b_c</></a>, '
              '(<a https://x.y/z><u>https://x.y/z</></a>).',
      '![alt *t*](x.png)![](y.png)': 'alt <i>t</>',
      '[![badge](b.svg)](https://x.y)': '<a https://x.y><u>badge</></a>',
      '[a][R] [r][] [r] [no]\n\n[r]: https://x.y "t"':
          '<a https://x.y><u>a</></a> <a https://x.y><u>r</></a> '
              '<a https://x.y><u>r</></a> [no]',
      'a  \nb\\\nc\nd': 'a\nb\nc d',
      'Map<String, List<int>> a<br>b <b>c</b><!-- d -->':
          'Map<String, List<int>> a\nb c',
    };
    cases.forEach((source, expected) {
      test(
          source.replaceAll('\n', '⏎'), () => expect(marked(source), expected));
    });

    test('type parameters are not HTML tags', () {
      const code = 'Box<A> Map<B extends num, C> F<P>(P p) List<List<S>>';
      expect(plain(code), code);
      expect(plain('<b>x</b> <BR>y'), 'x\ny');
    });

    test('an entity cannot start markup', () {
      expect(
          marked('&#42;a&#42; &#91;x](https://x.y)'), startsWith('*a* [x](<a'));
    });

    test('empty HTML comment <!--> does not swallow following text', () {
      expect(
        plain('Before <!--> Middle <!-- end --> After'),
        'Before Middle After',
      );
      expect(plain('a <!-- b --> <!-- open'), 'a <!-- open');
    });

    test('empty HTML comment <!---> does not swallow following text', () {
      expect(
        plain('Before <!---> Middle <!-- end --> After'),
        'Before Middle After',
      );
    });

    test('HTML table cells are separated by a space', () {
      expect(
        plain('<table><tr><td>One</td><td>Two</td></tr></table>'),
        'One Two',
      );
    });
  });

  group('blocks', () {
    final cases = {
      '# a #\n## b ##x\n####### c': '# a\n\n## b ##x\n\n####### c',
      '#no': '#no',
      'a\n===\nb\n---': '# a\n\n## b',
      'a\n- b\n- c': 'a\n\n• b\n• c',
      '- a\n+ b': '• a\n\n• b',
      '- a\n\n- b': '• a\n\n• b',
      '- a\n\n  b\n- c': '• a\n\n  b\n\n• c',
      '- a\n  - b\n\n  - c\n- d': '• a\n  ◦ b\n\n  ◦ c\n• d',
      '- a\nlazy': '• a lazy',
      '-\n- a': '•\n• a',
      '1) a\n2) b': '1. a\n2. b',
      '9. a\n1. b': ' 9. a\n10. b',
      'in\n1998. It': 'in 1998. It',
      '3. [x] a': '3. [x] a',
      '- - a': '• ◦ a',
      '-\ta\n\n\tb': '• a\n\n  b',
      '* * *\n- - -\n__': '${'─' * 60}\n\n${'─' * 60}\n\n__',
      '> a\nb\n\nc': '│ a b\n\nc',
      '> - a\n> - b': '│ • a\n│ • b',
      '>': '',
      '```\na\n\n  b\n```\nc': '  a\n\n    b\n\nc',
      '~~~~ x\n```\n~~~\n~~~~': '  ```\n  ~~~',
      '```\nopen': '  open',
      '```a`b```': '`a`b`',
      '    a\n\n      b\n\nc': '  a\n\n    b\n\nc',
      'a\n    b': 'a b',
      '<!-- a\n\nb --> c\n\nd': 'c\n\nd',
      '<!-- open\n\nb': '<!-- open\n\nb',
      '<!-->\nKeep this!\n<!-- end -->\nAfter': 'Keep this!\n\nAfter',
      '<!--->\nKeep this!\n<!-- end -->': 'Keep this!',
      '<p align="center">\n  <b>a</b>\n</p>\n<p>b</p>': 'a\nb',
      'a | b\n--|--\n1 | 2': 'a │ b\n──┼──\n1 │ 2',
      '| a |\n|---|': 'a\n─',
      'x\n| a | b |\n|--:|---|\n| 1 |\n| 1 | 2 | 3 |':
          'x\n\na │ b\n──┼──\n1 │\n1 │ 2',
      '| a\\|b | `c\\|d` |\n|-|-|\n| \\\\ | e |':
          'a|b │ `c|d`\n────┼──────\n\\   │ e',
      '| | |\n|-|-|\n| a | b |': 'a │ b',
      'a | b\n---': '## a | b',
      '[a]: https://x.y\ntext [a]': 'text a (https://x.y)',
      '[^1]: note': '[^1]: note',
      'a\r\nb\r\rc': 'a b\n\nc',
      '': '',
      ' \n\t\n': '',
      '#': '',
    };
    cases.forEach((source, expected) {
      test(source.replaceAll('\n', '⏎'), () => expect(plain(source), expected));
    });

    test('fenced code block ending with blank lines has no trailing newline',
        () {
      expect(plain('```\na\n\n```'), '  a');
      expect(styled('```\na\n\n```'), isNot(endsWith('\n')));
    });

    test('consecutive HTML comments with an unclosed tail', () {
      expect(plain('<!--> <!-- open'), '<!-- open');
      expect(plain('<!-- a --> <!-- open'), '<!-- open');
    });

    test('lazy continuation does not continue fenced code blocks', () {
      expect(plain('> ```\n> code\noutside'), '│   code\n\noutside');
      expect(plain('- ```\n  code\noutside'), '•   code\n\noutside');
      expect(plain('> > ```\n> > code\noutside'), '│ │   code\n\noutside');
    });

    test('lazy continuation does not continue setext headings', () {
      expect(plain('> Heading\n> ===\noutside'), '│ # Heading\n\noutside');
      expect(plain('- Heading\n  ===\noutside'), '• # Heading\n\noutside');
    });

    test('lazy continuation does not continue tables', () {
      expect(
        plain('> | a | b |\n> |-|-|\n> | 1 | 2 |\noutside'),
        '│ a │ b\n│ ──┼──\n│ 1 │ 2\n\noutside',
      );
      expect(
        plain('- | a | b |\n  |-|-\n  | 1 | 2 |\noutside'),
        '• a │ b\n  ──┼──\n  1 │ 2\n\noutside',
      );
    });

    test('lazy continuation does not continue link definitions', () {
      expect(plain('> [a]: https://x.y\noutside'), 'outside');
    });

    test('lazy continuation does not continue HTML comments', () {
      expect(plain('> <!-- comment -->\noutside'), 'outside');
    });

    test('lazy continuation still joins nested quotes and post-comment text',
        () {
      expect(plain('> > nested\nlazy'), '│ │ nested lazy');
      expect(plain('> <!-- a --> hi\nlazy'), '│ hi lazy');
    });
  });

  group('links', () {
    const link = 'see [the docs](https://dart.dev/x) now';
    test('hide the URL when they are clickable', () {
      expect(stripAnsi(styled(link)), 'see the docs now');
    });

    test('show the URL when they are not', () {
      final out = renderMarkdown(link, hyperlinks: false);
      expect(stripAnsi(out), 'see the docs (https://dart.dev/x) now');
      expect(out, isNot(contains('\x1b]')));
      expect(plain(link), 'see the docs (https://dart.dev/x) now');
    });

    test('do not repeat a URL that is the text', () {
      expect(plain('[dart.dev](https://dart.dev/) <https://a.b> <c@d.e>'),
          'dart.dev https://a.b c@d.e');
    });

    test('show the URL when the text claims another one', () {
      expect(stripAnsi(styled('[https://bank.com](https://evil.com)')),
          'https://bank.com (https://evil.com)');
      expect(stripAnsi(styled('[www.bank.com](https://evil.com)')),
          'www.bank.com (https://evil.com)');
    });

    test('show the URL on scheme downgrade', () {
      const source = '[https://bank.com](http://bank.com)';
      const expected = 'https://bank.com (http://bank.com)';
      expect(stripAnsi(styled(source)), expected);
      expect(stripAnsi(renderMarkdown(source, hyperlinks: false)), expected);
      expect(plain(source), expected);
    });

    test('show the URL when mailto text claims another target', () {
      expect(stripAnsi(styled('[mailto:a@bank.com](mailto:evil@x.y)')),
          'mailto:a@bank.com (mailto:evil@x.y)');
      expect(stripAnsi(styled('[mailto:a@bank.com](https://evil.com)')),
          'mailto:a@bank.com (https://evil.com)');
    });

    test('show the URL when not clickable even with hyperlinks on', () {
      for (final (source, expected) in [
        ('[guide](doc/guide.md)', 'guide (doc/guide.md)'),
        ('[x](ssh://host)', 'x (ssh://host)'),
      ]) {
        final out = styled(source);
        expect(out, isNot(contains('\x1b]8')), reason: source);
        expect(stripAnsi(out), expected, reason: source);
      }
    });

    test('are not clickable for mailto with a leading space', () {
      expect(styled('[a](<mailto: a@b>)'), isNot(contains('\x1b]8')));
    });

    test('are clickable for http, https and mailto only', () {
      for (final url in [
        'javascript:alert(1)',
        'file:///etc/passwd',
        'ssh://host',
        'vscode://file/x',
        'data:text/html,x',
        'java&#115;cript:x',
        'https:',
        'https://',
        'doc/guide.md',
        '//host/x',
        '#anchor',
      ]) {
        expect(styled('[a]($url)'), isNot(contains('\x1b]8')), reason: url);
        expect(styled('[a][r]\n\n[r]: $url'), isNot(contains('\x1b]8')),
            reason: url);
      }
      expect(styled('[a](HTTP://x.y)'), contains('\x1b]8;;HTTP://x.y\x1b'));
      expect(styled('[a](mailto:x@y.z)'), contains('\x1b]8;;mailto:x@y.z'));
    });

    test('in the document are shown as text, anchors are not', () {
      expect(plain('[a](doc/guide.md) [b](#anchor) [c]()'),
          'a (doc/guide.md) b c');
    });

    test('wrap with a link on every line', () {
      final lines =
          styled('[one two three](https://x.y)', width: 5).split('\n');
      expect(lines.map(stripAnsi), ['one', 'two', 'three']);
      for (final line in lines) {
        expect(line, startsWith('\x1b]8;;https://x.y\x1b\\'));
        expect(line, endsWith('\x1b]8;;\x1b\\'));
      }
    });

    test('accept an inline destination of exact length 2000', () {
      final url = 'https://${'a' * 1992}';
      expect(url.length, 2000);
      expect(styled('[ok]($url)'), contains('\x1b]8;;$url\x1b\\'));
      expect(stripAnsi(styled('[ok]($url)')), 'ok');
    });

    test('undefined full reference link does not fall back to shortcut', () {
      expect(
          plain('[foo]: https://x.y\n\n[foo][undefined]'), '[foo][undefined]');
    });

    test('whitespace-only label does not define a reference link', () {
      expect(
        plain('[   ]: https://x.y\n\n[a][   ]'),
        '[ ]: https://x.y\n\n[a][ ]',
      );
    });

    test('escaped bracket in reference link label', () {
      expect(
        plain('[a\\]b]: https://x.y\n\n[text][a\\]b]'),
        'text (https://x.y)',
      );
    });

    test('escaped quotes in reference definition title', () {
      expect(
        plain('[a]: https://x.y "say \\"hi\\""\n\n[a]'),
        'a (https://x.y)',
      );
    });

    test('escaped angle bracket in angle-bracket reference definition', () {
      expect(
        plain('[a]: <https://x.y/a\\>b>\n\n[a]'),
        'a (https://x.y/a>b)',
      );
    });

    test('inline destination decodes escapes and entities in a single pass',
        () {
      expect(
        plain(r'[a](https://x.y/?a=\&amp;b=1)'),
        'a (https://x.y/?a=&amp;b=1)',
      );
    });

    test('backslash before newline in angle-bracket destination is not a link',
        () {
      expect(plain('[a](<x\\\ny>)'), '[a](<x\ny>)');
    });

    test('backslash before space in bare destination is not a link', () {
      expect(plain(r'[a](x\ y)'), r'[a](x\ y)');
    });
  });

  group('detectHyperlinks', () {
    final cases = <Map<String, String>, bool>{
      {}: false,
      {'TERM': 'xterm-256color'}: false,
      {'TERM': 'xterm-256color', 'TERM_PROGRAM': 'Apple_Terminal'}: false,
      {'TERM': 'xterm-256color', 'TERM_PROGRAM': 'iTerm.app'}: true,
      {'TERM': 'xterm-kitty'}: true,
      {'TERM': 'xterm-ghostty'}: true,
      {'WT_SESSION': 'id'}: true,
      {'VTE_VERSION': '4602'}: false,
      {'VTE_VERSION': '7200'}: true,
      {'VTE_VERSION': 'x'}: false,
      {'TERM': 'dumb', 'TERM_PROGRAM': 'vscode'}: false,
      {'FORCE_HYPERLINK': '1'}: true,
      {'FORCE_HYPERLINK': '', 'TERM': 'foot'}: true,
      {'FORCE_HYPERLINK': '0', 'TERM': 'foot'}: false,
      {'FORCE_HYPERLINK': 'false', 'TERM': 'foot'}: false,
      {'TERM': 'XTERM-KITTY'}: true,
      {'TERM': 'DUMB', 'TERM_PROGRAM': 'iTerm.app'}: false,
      {'FORCE_HYPERLINK': ' 0 ', 'TERM': 'foot'}: false,
      {'FORCE_HYPERLINK': ' false ', 'TERM': 'foot'}: false,
      {'FORCE_HYPERLINK': '   '}: false,
    };
    cases.forEach((env, expected) {
      test('$env', () => expect(detectHyperlinks(environment: env), expected));
    });
  });

  group('hostile input', () {
    test('escape sequences and control characters are removed', () {
      const attacks = [
        '\x1b[31mred\x1b[0m',
        '\x1b]0;title\x07red',
        '\x1b]52;c;aGk=\x1b\\red',
        '\x9b31mred',
        '\x1bPq\x1b\\red\x07\b\x7f',
        'red\x1b',
        '\x1b[2J\x1b[Hred',
      ];
      for (final attack in attacks) {
        for (final source in [
          attack,
          '`$attack`',
          '```\n$attack\n```',
          '[a](https://x.y/$attack)',
          '[$attack](x)',
          '# $attack',
          '|$attack|b|\n|-|-|\n|$attack|c|',
          '![$attack](x)',
          '[r]\n\n[r]: https://x.y/$attack',
        ]) {
          final out = stripOwnCodes(styled(source));
          expect(out, isNot(matches('[\x00-\x09\x0b-\x1f\x7f-\x9f]')),
              reason: source.codeUnits.toString());
          expect(plain(source), isNot(contains('\x1b')));
        }
      }
      expect(plain('\x1b[31mred\x1b[0m'), 'red');
      expect(plain('a\x1b]8;;https://evil.com\x07b\x1b]8;;\x07'), 'ab');
    });

    test('entities do not decode to control characters', () {
      expect(plain('&#27;[31m &#x9b; &#0; &#7; &#x202e; &#xd800; &#9999999;'),
          '\ufffd[31m \ufffd \ufffd \ufffd \ufffd \ufffd \ufffd');
      expect(styled('[a](https://x.y/&#27;]0;x&#7;)'),
          contains('https://x.y/%EF%BF%BD]0;x%EF%BF%BD\x1b\\'));
    });

    test('bidirectional overrides are removed', () {
      expect(plain('a\u202eb\u2066c'), 'abc');
    });

    test('a very long URL is not made clickable', () {
      final out = styled('[a](https://x.y/${'é' * 900})');
      expect(out, isNot(contains('\x1b]8')));
    });

    test('long link reference definitions do not multiply across references',
        () {
      final source = '[a]: ${'x' * 3000}\n\n${'[a]' * 1000}';
      expect(plain(source).length, lessThan(20000));
    });

    test('tabs in angle-bracket link destinations do not leak or overflow', () {
      const inline = '[a](<https://x.y/a\tb>)';
      const ref = '[r]\n\n[r]: <x\t\t\ty>';
      const spoofed = '[https://bank.com](<https://evil.com/a\tb>)';
      for (final source in [inline, ref]) {
        expect(plain(source), isNot(contains('\t')), reason: source);
      }
      for (final width in [5, 10, 20]) {
        for (final out in [
          renderMarkdown(inline, width: width, hyperlinks: false),
          renderMarkdown(ref, width: width, hyperlinks: false),
          styled(spoofed, width: width),
        ]) {
          for (final line in out.split('\n')) {
            expect(getWidth(line), lessThanOrEqualTo(width),
                reason: 'width $width: $line');
          }
        }
      }
    });
  });

  group('width', () {
    test('no line is wider at any width', () {
      for (var width = 1; width <= 90; width++) {
        for (final out in [
          plain(sample, width),
          styled(sample, width: width)
        ]) {
          for (final line in out.split('\n')) {
            expect(getWidth(line), lessThanOrEqualTo(width), reason: line);
          }
        }
      }
    });

    test('no text is lost at any width', () {
      String letters(String s) => stripAnsi(s).replaceAll(RegExp('[^a-z]'), '');
      // Without the table: its narrow form repeats the headers.
      final source = sample.split('| Name').first;
      final all = letters(plain(source, 200));
      for (var width = 1; width <= 80; width++) {
        expect(letters(plain(source, width)), all, reason: '$width');
      }
    });

    test('0 and less give nothing', () {
      expect(renderMarkdown('# a', width: 0), '');
      expect(renderMarkdown('# a', width: -5), '');
    });

    test('a huge width does not make a huge rule', () {
      expect(plain('---', 1 << 40).length, 500);
    });

    test('wide characters break between cells', () {
      expect(plain('寿司が好き', 4), '寿司\nが好\nき');
      expect(plain('寿司が好き', 3), '寿\n司\nが\n好\nき');
      expect(plain('a 寿 b', 1), 'a\n?\nb');
      expect(plain('👨‍👩‍👧 family', 2).split('\n').first, '👨‍👩‍👧');
    });

    test('width-1 fallback keeps style and link', () {
      expect(
        styled('**寿司**', width: 1, styles: marks),
        '\x1b[1m?\x1b[0m\n\x1b[1m?\x1b[0m',
      );
      const linked = '\x1b]8;;https://x.y\x1b\\\x1b[4m?\x1b[0m\x1b]8;;\x1b\\';
      expect(
        styled('[寿司](https://x.y)', width: 1, styles: marks),
        '$linked\n$linked',
      );
    });

    test('a grapheme that crosses styles is measured as one', () {
      // The keycap mark makes the character before it two cells wide.
      final out = styled('ab1*\u20e3c*', width: 3);
      for (final line in out.split('\n')) {
        expect(getWidth(line), lessThanOrEqualTo(3));
      }
      // A mark at the start cannot join the bullet or the border before it.
      for (final line in styled('- \ufe0fabc', width: 5).split('\n')) {
        expect(getWidth(line), lessThanOrEqualTo(5));
      }
    });

    test('deep nesting keeps room for text', () {
      final source = [
        for (var i = 0; i < 12; i++) '${'  ' * i}- level $i',
      ].join('\n');
      for (final line in plain(source, 12).split('\n')) {
        expect(getWidth(line), lessThanOrEqualTo(12));
      }
      expect(plain('${'>' * 40} x', 20), endsWith('x'));
    });

    test('hard breaks at exact line width do not add a blank line', () {
      expect(plain('ab  \nc', 2), 'ab\nc');
      expect(marked('**ab**  \nc', 2), '<b>ab</>\nc');
      expect(marked('**ab  \nc**', 2), '<b>ab</>\n<b>c</>');
    });
  });

  group('tables', () {
    const table = '| Name | Description |\n|---|--:|\n'
        '| a | some longer words here |\n| b | short |';

    test('keep their natural size when they fit', () {
      expect(
          plain(table, 80).split('\n').first, 'Name │            Description');
    });

    test('shrink the widest column and wrap its cells', () {
      expect(
        plain(table, 20),
        'Name │   Description\n'
        '─────┼──────────────\n'
        'a    │   some longer\n'
        '     │    words here\n'
        'b    │         short',
      );
    });

    test('become lists when a column gets too narrow', () {
      expect(
        plain(table, 12),
        'Name: a\nDescription:\nsome longer\nwords here\n\n'
        'Name: b\nDescription:\nshort',
      );
      expect(plain('| Only | Header |\n|-|-|', 8), 'Only\nHeader');
    });

    test('with thousands of columns do not multiply', () {
      final source = '${'|a' * 5000}\n${'|-' * 5000}\n${'|x\n' * 5000}';
      expect(plain(source).length, lessThan(100000));
    });

    test('collapse <br> in list-form header labels', () {
      final out = plain('| a<br>b | c |\n|-|-|\n| 1 | 2 |', 4);
      expect(out, startsWith('a b:'));
      expect(out, isNot(startsWith('a\nb:')));
    });

    test('omit a zero-width-only header row in grid form', () {
      expect(plain('| \u20e3 | |\n|-|-|\n| 1 | 2 |', 20), '1 │ 2');
    });

    test('omit a zero-width-only header label in list form', () {
      final out = plain('| \u20e3 | |\n|-|-|\n| 1 | 2 |', 1);
      expect(out, plain('| | |\n|-|-|\n| 1 | 2 |', 1));
      expect(out, isNot(contains(':')));
    });

    test('do not multiply list-form labels with <br>', () {
      final brTable =
          '| x${'<br>' * 500}x | b | c | d |\n|-|-|-|-|\n${'| 1 |\n' * 500}';
      expect(plain(brTable, 10).length, lessThan(50000));
    });

    test('do not multiply list-form labels with combining marks', () {
      final markTable =
          '| x${'\u0301' * 500} | b | c | d |\n|-|-|-|-|\n${'| 1 |\n' * 500}';
      expect(plain(markTable, 10).length, lessThan(50000));
    });

    test('with many columns do not multiply at huge widths', () {
      final wideTable = '${'|a' * 500}\n${'|-' * 500}\n${'|x\n' * 500}';
      expect(plain(wideTable, 100000).length, lessThan(50000));
    });

    test('with wide headers do not multiply padding at huge widths', () {
      final paddedTable = '| ${'a' * 2000} |\n|-:|\n${'| x |\n' * 2000}';
      expect(plain(paddedTable, 100000).length, lessThan(1500000));
    });
  });

  group('styles', () {
    test('every line closes the styles it opens', () {
      for (final line in styled(sample, width: 30).split('\n')) {
        expect(balanceAnsi(line), isTrue, reason: line);
      }
    });

    test('adapt to the background', () {
      final dark = styled('# a `b` [c](https://x.y)');
      Style.hasDarkBackground = false;
      expect(styled('# a `b` [c](https://x.y)'), isNot(dark));
    });

    test('text colours have a contrast of 4.5:1 on white and on black', () {
      const s = MarkdownStyles.defaults;
      final colors = [
        for (final style in [
          ...s.headings,
          s.code,
          s.codeBlock,
          s.link,
          s.linkUrl,
          s.image,
          s.quote,
          s.listMarker,
          s.taskDone,
          s.taskOpen,
        ])
          style.adaptiveForeground!,
      ];
      for (final color in colors) {
        expect(contrast(color.light, const RgbColor(255, 255, 255)),
            greaterThan(4.5));
        expect(contrast(color.dark, const RgbColor(0, 0, 0)), greaterThan(4.5));
        expect(
            contrast(color.dark, const RgbColor(40, 42, 54)), greaterThan(4.5));
      }
    });

    test('NO_COLOR keeps the structure visible, without colours', () {
      Style.defaultProfile = ColorProfile.noColor;
      final out = styled('# a\n\n## b\n\n`c` **d** ~~e~~ [f](https://x.y)');
      expect(out, isNot(matches('\x1b\\[[34]8')));
      expect(out, contains('\x1b[1m\x1b[4ma\x1b[0m'));
      expect(out, contains('\x1b[1m## \x1b[0m\x1b[1mb\x1b[0m'));
      expect(out, contains('`c` \x1b[1md\x1b[0m \x1b[9me\x1b[0m'));
      expect(out, contains('\x1b[4mf\x1b[0m'));
    });

    test('ignore layout, and any colour replaces the one below', () {
      final styles = MarkdownStyles.defaults.copyWith(
        text: const Style(padding: EdgeInsets.all(3), width: 90),
        link: Style(
          foreground256: 9,
          border: Border.rounded,
          transform: (s) => 'x' * 99,
        ),
      );
      expect(styled('# [a](#b)', styles: styles),
          '\x1b[1m\x1b[4m\x1b[38;5;9ma\x1b[0m');
    });

    test('unstyled output has no codes, and no headings style is needed', () {
      expect(
        renderMarkdown('# a\n\n## b **c**',
            styles: const MarkdownStyles(headings: []), hyperlinks: false),
        'a\n\n## b c',
      );
    });

    test('copyWith replaces each style and keeps the others', () {
      const one = Style(isBlink: true);
      const oneSyntax = SyntaxStyles(keyword: one);
      final all = const MarkdownStyles().copyWith(
        text: one,
        headings: [one],
        strong: one,
        emphasis: one,
        strikethrough: one,
        code: one,
        codeBlock: one,
        link: one,
        linkUrl: one,
        image: one,
        quote: one,
        quoteBar: one,
        listMarker: one,
        taskDone: one,
        taskOpen: one,
        rule: one,
        tableHeader: one,
        tableBorder: one,
        syntax: oneSyntax,
      );
      List<Object> values(MarkdownStyles s) => [
            s.text, ...s.headings, s.strong, s.emphasis, s.strikethrough, //
            s.code, s.codeBlock, s.link, s.linkUrl, s.image, s.quote,
            s.quoteBar, s.listMarker, s.taskDone, s.taskOpen, s.rule,
            s.tableHeader, s.tableBorder,
          ];
      expect(values(all), everyElement(same(one)));
      expect(values(all.copyWith()), everyElement(same(one)));
      expect(all.syntax, same(oneSyntax));
      expect(all.copyWith().syntax, same(oneSyntax));
    });
  });

  test('fits a ViewportModel of the same width, also after a resize', () async {
    final t = TuiTester(_Viewer(), width: 40, height: 8);
    addTearDown(t.dispose);
    await t.waitFor((screen) => screen.startsWith('Release notes'));
    for (final (width, height) in [(24, 6), (3, 2), (1, 1), (60, 20)]) {
      await t.resize(width, height);
      await t.press('down');
      final lines = t.screen.split('\n');
      expect(lines.length, lessThanOrEqualTo(height));
      for (final line in lines) {
        expect(getWidth(line), lessThanOrEqualTo(width));
      }
    }
    await t.press('q');
    await t.done();
  });

  group('format', () {
    test('writes styled text to another output', () {
      final out = StringBuffer();
      format('# Hi', output: out);
      expect(out.toString(), '${styled('# Hi')}\n');
    });

    test('takes a width, styles and plain mode', () {
      final out = StringBuffer();
      format('a b **c**', output: out, width: 3, styles: marks);
      format('a b **c**', output: out, width: 3, plain: true);
      expect(out.toString(), 'a b\n\x1b[1mc\x1b[0m\na b\nc\n');
    });

    test('writes no escape codes to a pipe', () async {
      final result = await Process.run(
        Platform.resolvedExecutable,
        ['run', 'example/markdown.dart'],
        environment: {'FORCE_COLOR': '3', 'FORCE_HYPERLINK': '1'},
      );
      expect(result.stderr, isEmpty);
      expect(result.stdout, startsWith('# '));
      expect(result.stdout, isNot(contains('\x1b')));
    });

    test('treats explicit output: stdout like default stdout', () {
      final fake = _FakeStdout();
      IOOverrides.runZoned(() {
        format('# Hi', output: stdout);
      }, stdout: () => fake);
      expect(fake.text, '# Hi\n');
      expect(fake.text, isNot(contains('\x1b')));
    });

    test('falls back to width 80 when terminalColumns throws StdoutException',
        () {
      final fake = _FakeStdout(
        terminal: true,
        columnsError: const StdoutException('no size'),
      );
      IOOverrides.runZoned(() {
        format('# Hi');
        format('---');
      }, stdout: () => fake);
      final lines = stripAnsi(fake.text).trimRight().split('\n');
      expect(lines, hasLength(2));
      expect(lines.first, anyOf('Hi', '# Hi'));
      expect(lines.last, '─' * 80);
    });

    test('explicit width does not probe stdout terminal size', () {
      final fake = _FakeStdout(
        terminalError: StateError('should not probe'),
        columnsError: StateError('should not probe'),
      );
      final out = StringBuffer();
      IOOverrides.runZoned(() {
        format('# Hi', output: out, width: 40);
      }, stdout: () => fake);
      expect(out.toString(), '${styled('# Hi', width: 40)}\n');
    });

    test('restores Style.defaultProfile when writing throws', () {
      expect(() => format('# Hi', output: _ThrowingSink()), throwsStateError);
      expect(Style.defaultProfile, ColorProfile.trueColor);

      ColorProfile? profileDuringWrite;
      final fake = _FakeStdout(
        onWrite: () {
          profileDuringWrite = Style.defaultProfile;
          throw StateError('stdout write failed');
        },
      );
      IOOverrides.runZoned(() {
        expect(() => format('# Hi'), throwsStateError);
      }, stdout: () => fake);
      expect(profileDuringWrite, ColorProfile.noColor);
      expect(Style.defaultProfile, ColorProfile.trueColor);
    });
  });

  group('example/markdown.dart', () {
    test('BackgroundColorMsg before WindowSizeMsg does not lay out', () {
      final initial = example.MarkdownViewer(sample);
      expect(initial.page.width, 0);
      final (next, _) = initial.update(BackgroundColorMsg(0x000000));
      final viewer = next as example.MarkdownViewer;
      expect(viewer.page.width, 0);
      expect(initial.view().content, '');
      expect(viewer.view().content, '');
    });

    test('tiny terminal does not overflow width or height', () {
      for (final (width, height) in const [(1, 1), (3, 2)]) {
        final (viewer, _) =
            example.MarkdownViewer(sample).update(WindowSizeMsg(width, height));
        final lines = viewer.view().content.split('\n');
        expect(lines.length, lessThanOrEqualTo(height),
            reason: '${width}x$height');
        for (final line in lines) {
          expect(getWidth(line), lessThanOrEqualTo(width),
              reason: '${width}x$height: $line');
        }
      }
    });

    test('missing file exits non-zero with a clean error message', () async {
      final result = await Process.run(
        Platform.resolvedExecutable,
        ['run', 'example/markdown.dart', '.dart_tool/no_such_markdown_file.md'],
      );
      expect(result.exitCode, isNot(0));
      expect(result.stdout, isEmpty);
      expect(result.stderr, isNotEmpty);
      expect(result.stderr, isNot(contains('#0')));
    });
  });
}

final class _FakeStdout implements Stdout {
  _FakeStdout({
    this.terminal = false,
    this.terminalError,
    this.columnsError,
    this.onWrite,
  });

  final bool terminal;
  final Object? terminalError;
  final Object? columnsError;
  final void Function()? onWrite;
  final _buffer = StringBuffer();

  String get text => _buffer.toString();

  @override
  bool get hasTerminal {
    final error = terminalError;
    if (error != null) throw error;
    return terminal;
  }

  @override
  int get terminalColumns {
    final error = columnsError;
    if (error != null) throw error;
    return 80;
  }

  @override
  void write(Object? object) {
    onWrite?.call();
    _buffer.write(object);
  }

  @override
  void writeln([Object? object = '']) {
    onWrite?.call();
    _buffer.writeln(object);
  }

  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) {
    onWrite?.call();
    _buffer.writeAll(objects, separator);
  }

  @override
  void writeCharCode(int charCode) {
    onWrite?.call();
    _buffer.writeCharCode(charCode);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _ThrowingSink implements StringSink {
  @override
  void write(Object? object) => throw StateError('write failed');
  @override
  void writeln([Object? object = '']) => throw StateError('write failed');
  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) =>
      throw StateError('write failed');
  @override
  void writeCharCode(int charCode) => throw StateError('write failed');
}

final class _Viewer extends Model {
  _Viewer([ViewportModel? viewport])
      : viewport = viewport ?? ViewportModel(width: 0, height: 0);

  final ViewportModel viewport;

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is WindowSizeMsg) {
      return (
        _Viewer(ViewportModel(
          content: renderMarkdown(sample, width: msg.width),
          width: msg.width,
          height: msg.height,
        )),
        null,
      );
    }
    if (msg is KeyMsg && msg.key == 'q') return (this, () => quit());
    return (_Viewer(viewport.update(msg).$1 as ViewportModel), null);
  }

  @override
  View view() => viewport.view();
}

/// [text] without the codes that the renderer itself writes.
String stripOwnCodes(String text) => text.replaceAll(
    RegExp('\x1b\\[[0-9;:]*m|\x1b]8;;(?:(?:https?://|mailto:)[\x21-\x7e]*)?'
        '\x1b\\\\'),
    '');

/// Whether [line] ends without an open style or link.
bool balanceAnsi(String line) {
  final sgr = RegExp('\x1b\\[([0-9;:]*)m').allMatches(line);
  final links = RegExp('\x1b]8;;([^\x1b]*)\x1b').allMatches(line);
  return (sgr.isEmpty || sgr.last[1] == '0') &&
      (links.isEmpty || links.last[1] == '');
}

double contrast(RgbColor a, RgbColor b) {
  double channel(int v) {
    final c = v / 255;
    return c <= 0.03928
        ? c / 12.92
        : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
  }

  double luminance(RgbColor c) =>
      0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);
  final (x, y) = (luminance(a) + 0.05, luminance(b) + 0.05);
  return x > y ? x / y : y / x;
}
