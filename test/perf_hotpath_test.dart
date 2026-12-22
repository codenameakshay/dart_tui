import 'dart:math' show min;

import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/src/ansi_state.dart' show tokenizeAnsi;
import 'package:dart_tui/src/renderer.dart';
import 'package:test/test.dart';
import 'package:dart_tui/testing.dart' show CaptureSink;

void main() {
  group('style width/strip fast-path (Task 1)', () {
    test('stripAnsi is identity for strings with no escape', () {
      const plain = 'hello world — no escapes here';
      expect(stripAnsi(plain), plain);
    });

    test('stripAnsi still removes SGR sequences', () {
      expect(stripAnsi('\x1b[1;32mgreen\x1b[0m'), 'green');
    });

    test('getWidth matches for plain, ANSI, and double-width', () {
      expect(getWidth('abc'), 3);
      expect(getWidth('\x1b[31mabc\x1b[0m'), 3);
      expect(getWidth('你好'), 4); // two double-width CJK
      expect(getWidth('a你b'), 4);
    });

    test('truncate preserves ANSI and respects visible width', () {
      expect(truncate('abcdef', 3), 'abc');
      expect(
        truncate('\x1b[31mabcdef\x1b[0m', 3),
        '\x1b[31mabc\x1b[0m',
      );
      expect(truncate('你好世界', 4), '你好'); // 2 cols each
    });

    test('truncateLeft keeps the trailing columns', () {
      expect(truncateLeft('abcdef', 3), 'def');
      expect(truncateLeft('你好世界', 4), '世界');
    });
  });

  group('viewport wrap memoization (Task 2)', () {
    test('soft-wrap splits a long line to width', () {
      final vp = ViewportModel(
          content: 'aaaaaaaaaa', width: 4, height: 10, softWrap: true);
      expect(vp.totalLines, 3); // 4 + 4 + 2
    });

    test('scrolling preserves wrapped content and window', () {
      final content = List.generate(20, (i) => 'line$i').join('\n');
      final vp =
          ViewportModel(content: content, width: 80, height: 5, softWrap: true);
      final scrolled = vp.scrollBy(3);
      expect(scrolled.totalLines, 20);
      expect(scrolled.view().content.split('\n').first, 'line3');
      expect(scrolled.view().content.split('\n').length, 5);
    });

    test('setContent re-wraps', () {
      final vp = ViewportModel(content: 'a', width: 4, height: 10);
      final vp2 = vp.setContent('aaaaaaaa');
      expect(vp2.totalLines, 2);
    });
  });

  group('list filter memoization (Task 5)', () {
    test('filteredItems returns the identical cached list across calls', () {
      final m = ListModel(
        items: [
          const ListItem(title: 'apple'),
          const ListItem(title: 'banana'),
          const ListItem(title: 'apricot'),
        ],
        filter: 'ap',
      );
      expect(identical(m.filteredItems, m.filteredItems), isTrue);
    });

    test('filtering results are unchanged', () {
      final m = ListModel(
        items: [
          const ListItem(title: 'apple'),
          const ListItem(title: 'banana'),
          const ListItem(title: 'apricot'),
        ],
        filter: 'ap',
      );
      expect(m.filteredItems.map((i) => i.title), ['apple', 'apricot']);
    });
  });

  group('tree flatten reuse (Task 6)', () {
    TreeNode sample() =>
        const TreeNode(label: 'root', isExpanded: true, children: [
          TreeNode(label: 'a'),
          TreeNode(label: 'b', isExpanded: true, children: [
            TreeNode(label: 'b1'),
          ]),
        ]);

    test('cursor navigation preserves node count and structure', () {
      final t = TreeModel(root: sample());
      final before = t.nodeCount;
      final (moved, _) =
          t.update(KeyPressMsg(const TeaKey(code: KeyCode.down)));
      expect((moved as TreeModel).nodeCount, before);
      expect(moved.nodeCount, 4);
    });

    test('toggling collapse changes node count', () {
      final t = TreeModel(root: sample());
      final before = t.nodeCount; // root + a + b + b1 = 4
      var m = t;
      m = m.update(KeyPressMsg(const TeaKey(code: KeyCode.down))).$1
          as TreeModel;
      m = m.update(KeyPressMsg(const TeaKey(code: KeyCode.down))).$1
          as TreeModel;
      m = m.update(KeyPressMsg(const TeaKey(code: KeyCode.left))).$1
          as TreeModel;
      expect(m.nodeCount, lessThan(before));
    });
  });

  rendererTests();
}

void rendererTests() {
  group('strings that never end', () {
    for (final (name, start) in [
      ('OSC', '\x1b]'),
      ('DCS', '\x1bP'),
      ('OSC and DCS', '\x1b]\x1bP'),
      ('OSC after a DCS', '\x1bP\x1b]0;t\x07'),
    ]) {
      for (final (reader, read) in <(String, void Function(String))>[
        ('stripAnsi', stripAnsi),
        ('getWidth', getWidth),
        ('tokenizeAnsi', tokenizeAnsi),
      ]) {
        test('$reader reads many $name starts in linear time', () {
          int time(String text, int times) {
            final stopwatch = Stopwatch()..start();
            for (var i = 0; i < times; i++) {
              read(text);
            }
            return stopwatch.elapsedMicroseconds;
          }

          // The same amount of text, in many short pieces and in one. In turns,
          // and only the fastest runs count, so a busy machine slows both. A
          // few runs can all meet a pause, so a slow result gets more of them.
          const pieces = 60;
          final short = start * 300;
          final long = short * pieces;
          time(short, pieces); // Warm up.
          var shortest = time(short, pieces);
          var longest = time(long, 1);
          for (var i = 0; i < 4 && longest >= shortest * 12; i++) {
            shortest = min(shortest, time(short, pieces));
            longest = min(longest, time(long, 1));
          }
          expect(
            longest / shortest,
            lessThan(12),
            reason: 'about 1 is expected, and about 60 if every start scans '
                'to the end',
          );
        });
      }
    }
  });

  group('CellRenderer identical-frame guard (Task 3)', () {
    test('one long row takes about as long as the same text in short rows', () {
      int render(String row, int times) {
        final stopwatch = Stopwatch()..start();
        for (var i = 0; i < times; i++) {
          CellRenderer(
            output: CaptureSink(StringBuffer()),
            defaultAltScreen: false,
            defaultHideCursor: false,
          ).render(View(content: row));
        }
        return stopwatch.elapsedMicroseconds;
      }

      // Both sides do the same amount of work, in turns, and only their fastest
      // runs count, so a busy machine slows both alike.
      const rows = 60;
      final short = 'x' * 1000;
      final long = short * rows;
      render(short, rows); // Warm up.
      final times = [
        for (var i = 0; i < 3; i++) (render(short, rows), render(long, 1)),
      ];
      final shortest = times.map((time) => time.$1).reduce(min);
      final longest = times.map((time) => time.$2).reduce(min);
      expect(
        longest / shortest,
        lessThan(15),
        reason: 'about 1 is expected; a row that rescans every remaining '
            'suffix takes many times as long',
      );
    });

    test('second identical render emits no new output', () {
      final buf = StringBuffer();
      final r = CellRenderer(
        output: CaptureSink(buf),
        defaultAltScreen: false,
        defaultHideCursor: false,
      );
      r.render(View(content: 'hello\nworld'));
      final afterFirst = buf.length;
      r.render(View(content: 'hello\nworld'));
      expect(buf.length, afterFirst,
          reason: 'identical content must produce no additional bytes');
    });

    test('changed frame still emits', () {
      final buf = StringBuffer();
      final r = CellRenderer(
        output: CaptureSink(buf),
        defaultAltScreen: false,
        defaultHideCursor: false,
      );
      r.render(View(content: 'hello'));
      final afterFirst = buf.length;
      r.render(View(content: 'jello'));
      expect(buf.length, greaterThan(afterFirst));
    });
  });

  group('AnsiRenderer identical-frame guard (Task 4)', () {
    test('second identical render emits no new output', () {
      final buf = StringBuffer();
      final r = AnsiRenderer(
        output: CaptureSink(buf),
        defaultAltScreen: false,
        defaultHideCursor: false,
      );
      r.render(View(content: 'a\nb\nc'));
      final afterFirst = buf.length;
      r.render(View(content: 'a\nb\nc'));
      expect(buf.length, afterFirst);
    });

    test('changed line is re-emitted', () {
      final buf = StringBuffer();
      final r = AnsiRenderer(
        output: CaptureSink(buf),
        defaultAltScreen: false,
        defaultHideCursor: false,
      );
      r.render(View(content: 'a\nb\nc'));
      final afterFirst = buf.length;
      r.render(View(content: 'a\nX\nc'));
      expect(buf.length, greaterThan(afterFirst));
    });
  });
}
