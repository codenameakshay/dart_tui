import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dart_tui/src/renderer.dart';
import 'package:dart_tui/src/view.dart';
import 'package:test/test.dart';
import 'package:dart_tui/testing.dart' show CaptureSink;

void main() {
  for (final cellRenderer in [false, true]) {
    test(
        '${cellRenderer ? 'CellRenderer' : 'AnsiRenderer'} preserves '
        '3a78df5 alternate-screen bytes', () {
      final buf = StringBuffer();
      final TeaRenderer renderer = cellRenderer
          ? CellRenderer(
              output: CaptureSink(buf),
              defaultAltScreen: true,
              defaultHideCursor: true,
            )
          : AnsiRenderer(
              output: CaptureSink(buf),
              defaultAltScreen: true,
              defaultHideCursor: true,
            );
      renderer.render(View(
        content: 'one\ntwo\nthree',
        cursor: const Cursor(x: 1, y: 1),
      ));
      renderer.render(View(
        content: 'onX\n\x1b[41mtwo\x1b[0m\nthree',
        cursor: const Cursor(x: 2, y: 0),
      ));
      renderer.render(newView('a'));
      renderer.insertAbove('log');
      renderer.render(newView('four'));
      renderer.scroll(2);
      renderer.render(newView('five'));
      renderer.clearScreen();
      renderer.render(newView('六a'));
      renderer.release();

      const prefix = '\x1b[?1049h\x1b[?2004h'
          '\x1b[>4;2m\x1b[=1;1u\x1b[?u';
      const suffix = '\x1b[>4m\x1b[=0;1u\x1b[?25h\x1b[?1049l'
          '\x1b[?1000l\x1b[?1002l\x1b[?1003l\x1b[?1006l'
          '\x1b[?1004l\x1b[?2004l';
      const ansi = '\x1b[1;1H\x1b[Kone\x1b[2;1H\x1b[Ktwo'
          '\x1b[3;1H\x1b[Kthree\x1b[1 q\x1b[2;2H'
          '\x1b[1;1HonX\x1b[2;1H\x1b[41mtwo\x1b[0m\x1b[1;3H'
          '\x1b[?25l\x1b[1;1Ha\x1b[K\x1b[2;1H\x1b[K'
          '\x1b[3;1H\x1b[K\x1b[0 q'
          '\x1b[s\x1b[1;1H\x1b[S\x1b[1;1H\x1b[Klog\x1b[u'
          '\x1b[1;1H\x1b[Kfour\x1b[2S\x1b[1;1H\x1b[Kfive'
          '\x1b[H\x1b[2J\x1b[1;1H\x1b[K六a';
      const cell = '\x1b[1;1H\x1b[K\x1b[2;1H\x1b[K'
          '\x1b[3;1H\x1b[K\x1b[1;1Hone\x1b[2;1Htwo\x1b[3;1Hthree'
          '\x1b[1 q\x1b[2;2H\x1b[1;3HX\x1b[2;1H'
          '\x1b[41mtwo\x1b[0m\x1b[1;3H\x1b[?25l'
          '\x1b[1;1Ha  \x1b[2;1H   \x1b[3;1H     \x1b[0 q'
          '\x1b[s\x1b[1;1H\x1b[S\x1b[1;1H\x1b[Klog\x1b[u'
          '\x1b[1;1H\x1b[K\x1b[1;1Hfour\x1b[2S'
          '\x1b[1;1H\x1b[K\x1b[1;1Hfive\x1b[H\x1b[2J'
          '\x1b[1;1H\x1b[K\x1b[1;1H六a';
      expect(buf.toString(), '$prefix${cellRenderer ? cell : ansi}$suffix');
    });

    for (final up in [true, false]) {
      test(
          '${cellRenderer ? 'CellRenderer' : 'AnsiRenderer'} scroll '
          '${up ? 'up' : 'down'} invalidates an unchanged alternate frame', () {
        final buf = StringBuffer();
        final TeaRenderer renderer = cellRenderer
            ? CellRenderer(
                output: CaptureSink(buf),
                defaultAltScreen: true,
                defaultHideCursor: true,
              )
            : AnsiRenderer(
                output: CaptureSink(buf),
                defaultAltScreen: true,
                defaultHideCursor: true,
              );
        renderer.render(newView('ab'));
        buf.clear();
        renderer.scroll(0, up: up);
        renderer.scroll(-2, up: up);
        renderer.render(newView('ab'));
        expect(buf.toString(), isEmpty);

        renderer.scroll(2, up: up);
        expect(buf.toString(), up ? '\x1b[2S' : '\x1b[2T');
        buf.clear();
        renderer.render(newView('ab'));
        expect(buf.toString(),
            cellRenderer ? '\x1b[1;1H\x1b[K\x1b[1;1Hab' : '\x1b[1;1H\x1b[Kab');
        buf.clear();
        renderer.render(newView('ab'));
        expect(buf.toString(), isEmpty);
      });
    }

    group(
      '${cellRenderer ? 'CellRenderer' : 'AnsiRenderer'} cursor caching',
      () {
        late StringBuffer buf;
        late TeaRenderer renderer;
        const cursor = Cursor(x: 3, y: 2, shape: CursorShape.bar);

        setUp(() {
          buf = StringBuffer();
          // Absolute cursor positioning is an alternate-screen behavior;
          // inline cursor placement is covered by the inline groups below.
          renderer = cellRenderer
              ? CellRenderer(
                  output: CaptureSink(buf),
                  defaultAltScreen: true,
                  defaultHideCursor: true,
                )
              : AnsiRenderer(
                  output: CaptureSink(buf),
                  defaultAltScreen: true,
                  defaultHideCursor: true,
                );
          renderer.render(View(content: 'value', cursor: cursor));
          buf.clear();
        });

        test(
          'equivalent cursors on repeated unchanged frames emit nothing',
          () {
            for (var frame = 0; frame < 10; frame++) {
              renderer.render(
                View(
                  content: 'value',
                  cursor: Cursor(
                    x: cursor.x,
                    y: cursor.y,
                    shape: cursor.shape,
                  ),
                ),
              );
            }
            expect(buf.toString(), isEmpty);
          },
        );

        test('a position-only change emits one move', () {
          renderer.render(
            View(
              content: 'value',
              cursor: const Cursor(x: 4, y: 1, shape: CursorShape.bar),
            ),
          );
          expect(buf.toString(), '\x1b[2;5H');
          buf.clear();
          renderer.render(
            View(
              content: 'value',
              cursor: const Cursor(x: 4, y: 1, shape: CursorShape.bar),
            ),
          );
          expect(buf.toString(), isEmpty);
        });

        test('style-only changes do not reposition the cursor', () {
          renderer.render(
            View(
              content: 'value',
              cursor: const Cursor(x: 3, y: 2, shape: CursorShape.underline),
            ),
          );
          expect(buf.toString(), '\x1b[3 q');
          buf.clear();
          renderer.render(
            View(
              content: 'value',
              cursor: const Cursor(
                x: 3,
                y: 2,
                shape: CursorShape.underline,
                blink: false,
              ),
            ),
          );
          expect(buf.toString(), '\x1b[4 q');
        });

        test('color-only changes do not reposition the cursor', () {
          renderer.render(
            View(
              content: 'value',
              cursor: const Cursor(
                x: 3,
                y: 2,
                shape: CursorShape.bar,
                color: 0x123456,
              ),
            ),
          );
          expect(buf.toString(), '\x1b]12;#123456\x07');
          buf.clear();
          renderer.render(View(content: 'value', cursor: cursor));
          expect(buf.toString(), '\x1b]112\x07');
        });

        test('redrawing content restores the unchanged cursor position', () {
          renderer.render(View(content: 'VALUE', cursor: cursor));
          expect(buf.toString(), contains('VALUE'));
          expect(buf.toString(), endsWith('\x1b[3;4H'));
          buf.clear();
          renderer.render(View(content: 'VALUE', cursor: cursor));
          expect(buf.toString(), isEmpty);
        });

        test('removing and reintroducing the cursor restores it', () {
          renderer.render(newView('value'));
          expect(buf.toString(), '\x1b[?25l\x1b[0 q');
          buf.clear();
          renderer.render(newView('value'));
          expect(buf.toString(), isEmpty);

          renderer.render(View(content: 'value', cursor: cursor));
          expect(buf.toString(), '\x1b[?25h\x1b[5 q\x1b[3;4H');
        });

        for (final operation in <String, void Function(TeaRenderer)>{
          'clearScreen': (r) => r.clearScreen(),
          'scroll': (r) => r.scroll(1),
          'insertAbove in alt screen': (r) => r.insertAbove('log'),
          'setAltScreen': (r) => r.setAltScreen(false),
          'release': (r) => r.release(),
          'release with reset': (r) => r.release(reset: true),
        }.entries) {
          test('${operation.key} restores position on the next frame', () {
            operation.value(renderer);
            buf.clear();
            renderer.restore(View(content: 'value', cursor: cursor));
            expect(buf.toString(), contains('value'));
            expect(buf.toString(), endsWith('\x1b[3;4H'));
            buf.clear();
            renderer.render(View(content: 'value', cursor: cursor));
            expect(buf.toString(), isEmpty);
          });
        }

        test('a declarative screen change restores cursor position', () {
          final inline = cellRenderer
              ? CellRenderer(
                  output: CaptureSink(buf),
                  defaultAltScreen: false,
                  defaultHideCursor: true,
                )
              : AnsiRenderer(
                  output: CaptureSink(buf),
                  defaultAltScreen: false,
                  defaultHideCursor: true,
                );
          inline.render(View(content: 'value', cursor: cursor));
          buf.clear();
          inline.render(
            View(content: 'value', cursor: cursor, altScreen: true),
          );
          expect(buf.toString(), contains('\x1b[?1049h'));
          expect(buf.toString(), endsWith('\x1b[3;4H'));
        });

        test('empty frames still position the cursor once', () {
          renderer.render(View(cursor: cursor));
          expect(buf.toString(), endsWith('\x1b[3;4H'));
          buf.clear();
          renderer.render(View(cursor: cursor));
          expect(buf.toString(), isEmpty);
        });
      },
    );
  }

  test('AnsiRenderer clears unknown initial row content before writing', () {
    final buf = StringBuffer();
    final renderer = AnsiRenderer(
      output: CaptureSink(buf),
      defaultAltScreen: false,
      defaultHideCursor: false,
    );

    renderer.render(newView('short'));

    expect(buf.toString(), contains('\r\x1b[Kshort'));
    expect(buf.toString(), isNot(contains(RegExp(r'\x1b\[\d+;\d+H'))));
  });

  test('AnsiRenderer strips controls from window titles', () {
    final buf = StringBuffer();
    final renderer = AnsiRenderer(
      output: CaptureSink(buf),
      defaultAltScreen: false,
      defaultHideCursor: true,
    );

    renderer.render(View(
      content: 'value',
      windowTitle: 'safe\x07\x1b]2;owned\x07\x9c\x7fevil',
    ));

    expect(buf.toString(), contains('\x1b]0;safe]2;ownedevil\x07'));
    expect(buf.toString(), isNot(contains('\x1b]2;owned')));
  });

  test('AnsiRenderer applies cursor position, shape, blink, and color', () {
    final buf = StringBuffer();
    final renderer = AnsiRenderer(
      output: CaptureSink(buf),
      defaultAltScreen: false,
      defaultHideCursor: true,
    );

    renderer.render(View(
      content: 'a\nb\nvalue',
      cursor: const Cursor(
        x: 4,
        y: 0,
        color: 0x12abef,
        shape: CursorShape.underline,
        blink: false,
      ),
    ));

    final output = buf.toString();
    expect(output, contains('\x1b[4 q'));
    expect(output, contains('\x1b]12;#12abef\x07'));
    expect(output, endsWith('\r\x1b[2A\x1b[5G'));
  });

  test('AnsiRenderer updates cursor state when frame content is unchanged', () {
    final buf = StringBuffer();
    final renderer = AnsiRenderer(
      output: CaptureSink(buf),
      defaultAltScreen: false,
      defaultHideCursor: true,
    );
    renderer.render(View(
      content: 'value\nmore',
      cursor: const Cursor(
        x: 0,
        y: 0,
        color: 0xffffff,
        shape: CursorShape.underline,
        blink: false,
      ),
    ));
    buf.clear();

    renderer.render(View(
      content: 'value\nmore',
      cursor: const Cursor(
        x: 2,
        y: 1,
        shape: CursorShape.bar,
      ),
    ));

    expect(buf.toString(), equals('\x1b[5 q\x1b]112\x07\r\x1b[1B\x1b[3G'));
  });

  test('AnsiRenderer applies and resets terminal colors and progress', () {
    final buf = StringBuffer();
    final renderer = AnsiRenderer(
      output: CaptureSink(buf),
      defaultAltScreen: false,
      defaultHideCursor: false,
    );
    final active = View(
      content: 'value',
      foregroundColor: 0x123456,
      backgroundColor: 0xabcdef,
      progressBar: const ProgressBar(
        state: ProgressBarState.normal,
        value: 150,
      ),
    );

    renderer.render(active);

    expect(buf.toString(), contains('\x1b]10;#123456\x07'));
    expect(buf.toString(), contains('\x1b]11;#abcdef\x07'));
    expect(buf.toString(), contains('\x1b]9;4;1;100\x07'));

    buf.clear();
    renderer.render(active);
    expect(buf.toString(), isEmpty);

    renderer.render(newView('value'));
    expect(
      buf.toString(),
      equals('\x1b]110\x07\x1b]111\x07\x1b]9;4;0\x07'),
    );
  });

  test('AnsiRenderer release resets active terminal colors and progress', () {
    final buf = StringBuffer();
    final renderer = AnsiRenderer(
      output: CaptureSink(buf),
      defaultAltScreen: false,
      defaultHideCursor: false,
    );
    renderer.render(View(
      content: 'value',
      foregroundColor: 0x123456,
      backgroundColor: 0xabcdef,
      progressBar: const ProgressBar(
        state: ProgressBarState.indeterminate,
        value: 0,
      ),
    ));
    buf.clear();

    renderer.release();

    final output = buf.toString();
    expect(output, startsWith('\x1b]110\x07\x1b]111\x07\x1b]9;4;0\x07'));
  });

  test('AnsiRenderer negotiates and resets keyboard enhancements', () {
    final buf = StringBuffer();
    final renderer = AnsiRenderer(
      output: CaptureSink(buf),
      defaultAltScreen: false,
      defaultHideCursor: false,
    );
    final enhanced = View(
      content: 'value',
      keyboardEnhancements: const KeyboardEnhancements(
        reportEventTypes: true,
        reportAlternateKeys: true,
        reportAllKeysAsEscapeCodes: true,
        reportAssociatedText: true,
      ),
    );

    renderer.render(enhanced);

    expect(buf.toString(), contains('\x1b[>4;2m\x1b[=31;1u\x1b[?u'));

    buf.clear();
    renderer.render(enhanced);
    expect(buf.toString(), isEmpty);

    renderer.render(View(
      content: 'value',
      keyboardEnhancements: const KeyboardEnhancements(
        reportEventTypes: true,
      ),
    ));
    expect(buf.toString(), equals('\x1b[>4;2m\x1b[=3;1u\x1b[?u'));

    buf.clear();
    renderer.release();
    expect(buf.toString(), startsWith('\x1b[>4m\x1b[=0;1u'));
  });

  test('AnsiRenderer resets keyboard state before changing screen registry',
      () {
    final buf = StringBuffer();
    final renderer = AnsiRenderer(
      output: CaptureSink(buf),
      defaultAltScreen: false,
      defaultHideCursor: false,
    );
    const keyboard = KeyboardEnhancements(reportEventTypes: true);
    renderer.render(View(
      content: 'value',
      keyboardEnhancements: keyboard,
    ));
    buf.clear();

    renderer.render(View(
      content: 'value',
      altScreen: true,
      keyboardEnhancements: keyboard,
    ));

    expect(
      buf.toString(),
      startsWith(
        '\x1b[>4m\x1b[=0;1u'
        '\x1b[?1049h'
        '\x1b[>4;2m\x1b[=3;1u\x1b[?u',
      ),
    );
  });

  test('renderer skips identical frame content', () async {
    final chunks = <String>[];
    final controller = StreamController<List<int>>();
    controller.stream.listen((data) => chunks.add(utf8.decode(data)));
    final sink = IOSink(controller.sink);

    final r = AnsiRenderer(
      output: sink,
      defaultAltScreen: false,
      defaultHideCursor: true,
    );

    r.render(newView('hello'));
    await sink.flush();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    final first = chunks.join();
    expect(first, contains('hello'));

    chunks.clear();
    r.render(newView('hello'));
    await sink.flush();
    expect(chunks.join(), isEmpty);

    r.close();
    await sink.close();
    await controller.close();
  });

  test('AnsiRenderer repaints unchanged content after a screen change', () {
    final buf = StringBuffer();
    final renderer = AnsiRenderer(
      output: CaptureSink(buf),
      defaultAltScreen: false,
      defaultHideCursor: false,
    );
    renderer.render(newView('same'));
    buf.clear();

    renderer.render(View(content: 'same', altScreen: true));

    expect(buf.toString(), contains('\x1b[?1049h'));
    expect(buf.toString(), contains('\x1b[1;1H\x1b[Ksame'));
  });

  group('insertAbove in alt-screen mode', () {
    test('emits save-cursor, scroll-up, and restore-cursor escape sequences',
        () {
      final buf = StringBuffer();
      final sink = CaptureSink(buf);
      final renderer = AnsiRenderer(
        output: sink,
        logSink: null,
        defaultAltScreen: false,
        defaultHideCursor: false,
      );
      // Enable alt screen by rendering a view with altScreen: true
      renderer.render(View(content: 'initial', altScreen: true));
      buf.clear();
      renderer.insertAbove('test line');
      final output = buf.toString();
      expect(output, contains('\x1b[s')); // save cursor
      expect(output, contains('\x1b[S')); // scroll up
      expect(output, contains('\x1b[u')); // restore cursor
    });
  });

  group('cursor parking on exit', () {
    late StringBuffer buf;
    late AnsiRenderer renderer;

    setUp(() {
      buf = StringBuffer();
      renderer = AnsiRenderer(
        output: CaptureSink(buf),
        defaultAltScreen: false,
        defaultHideCursor: false,
      );
    });

    test('close parks on the last row after a partial update', () {
      renderer.render(newView('one\ntwo\nthree'));
      renderer.render(newView('ONE\ntwo\nthree'));
      buf.clear();

      renderer.close();

      expect(buf.toString(), endsWith('\r\x1b[2B'));
    });

    test('parking follows a view that shrinks', () {
      renderer.render(newView('one\ntwo\nthree'));
      renderer.render(newView('one'));
      buf.clear();

      renderer.close();

      expect(buf.toString(), endsWith('\r\x1b[1A'));
    });

    test('a trailing newline ends the last row instead of adding one', () {
      renderer.render(newView('one\ntwo\n'));
      buf.clear();

      renderer.close();

      expect(buf.toString(), endsWith('\r\x1b[1A'));
    });

    test('a line wider than the terminal is truncated, so it never wraps', () {
      final wrapping = AnsiRenderer(
        output: CaptureSink(buf),
        defaultAltScreen: false,
        defaultHideCursor: false,
        terminalColumns: () => 10,
      );
      wrapping.render(newView('title\n${'x' * 25}'));
      expect(buf.toString(), contains('x' * 10));
      expect(buf.toString(), isNot(contains('x' * 11)));
      buf.clear();

      wrapping.close();

      expect(buf.toString(), endsWith('\x1b[?2004l\r'));
    });

    test('release(reset: true) erases only the inline frame', () {
      renderer.render(newView('one\ntwo'));
      buf.clear();

      renderer.release(reset: true);

      expect(buf.toString(), isNot(contains('\x1b[2J')));
      expect(buf.toString(), endsWith('\r\x1b[1A\x1b[J'));
    });

    test('close does not park in the alternate screen', () {
      renderer.render(View(content: 'alt\nscreen', altScreen: true));
      buf.clear();

      renderer.close();

      expect(buf.toString(), contains('\x1b[?1049l'));
      expect(buf.toString(), isNot(contains(';1H')));
    });

    test('close does not park before the first frame', () {
      renderer.close();

      expect(buf.toString(), isNot(contains(';1H')));
    });
  });

  group('an alternate-screen frame taller than the terminal', () {
    for (final cellRenderer in [false, true]) {
      final name = cellRenderer ? 'CellRenderer' : 'AnsiRenderer';
      late StringBuffer buf;
      late int rows;

      TeaRenderer create({bool knowsSize = true}) {
        final lines = knowsSize ? () => rows : null;
        return cellRenderer
            ? CellRenderer(
                output: CaptureSink(buf),
                defaultAltScreen: true,
                defaultHideCursor: false,
                terminalLines: lines,
              )
            : AnsiRenderer(
                output: CaptureSink(buf),
                defaultAltScreen: true,
                defaultHideCursor: false,
                terminalLines: lines,
              );
      }

      setUp(() {
        buf = StringBuffer();
        rows = 3;
      });

      test('$name shows its first rows and never moves below the last one', () {
        final renderer = create();
        renderer.render(newView('a\nb\nc\nd\ne'));
        renderer.render(newView('a\nb\nz'));
        final out = buf.toString();
        expect(out, isNot(contains('\x1b[4;1H')));
        expect(out, isNot(contains('\x1b[5;1H')));
        expect(out, contains('c'));
        expect(out, endsWith('\x1b[3;1Hz'));
      });

      test('$name does not erase rows of a terminal that shrank', () {
        rows = 5;
        final renderer = create()..render(newView('a\nb\nc\nd\ne'));
        rows = 3;
        buf.clear();
        renderer.render(newView('a\nb\nz'));
        expect(buf.toString(), '\x1b[3;1Hz');
      });

      test('$name shows the rows left out once the terminal grows', () {
        final renderer = create()..render(newView('a\nb\nc\nd\ne'));
        rows = 4;
        buf.clear();
        renderer.render(newView('a\nb\nc\nd\ne'));
        expect(buf.toString(), '\x1b[4;1Hd');
        rows = 9;
        buf.clear();
        renderer
          ..render(newView('a\nb\nc\nd\ne'))
          ..render(newView('a\nb\nc\nd\ne'));
        expect(buf.toString(), '\x1b[5;1He');
      });

      test('$name closes a style that ends in the rows left out', () {
        create().render(newView('a\nb\n\x1b[31mc\nd\x1b[0m'));
        expect(buf.toString(), endsWith('\x1b[31mc\x1b[0m'));
      });

      test('$name writes the same bytes for a frame that fits', () {
        void frames(TeaRenderer renderer) => renderer
          ..render(newView('\x1b[31ma\nb\x1b[0m\nc'))
          ..render(newView('a\nb'))
          ..render(newView('x\ny\nz'));
        frames(create());
        final fitted = buf.toString();
        buf.clear();
        frames(create(knowsSize: false));
        expect(fitted, buf.toString());
      });
    }
  });

  test('AnsiRenderer writes long open styles as they are', () {
    // Style.render shortens these. A frame keeps its bytes.
    String frame(String top) {
      final buf = StringBuffer();
      AnsiRenderer(
        output: CaptureSink(buf),
        defaultAltScreen: true,
        defaultHideCursor: false,
        terminalLines: () => 80,
      ).render(newView('$top${'\x1b[31ma\n' * 90}'));
      AnsiRenderer(
        output: CaptureSink(buf),
        defaultAltScreen: false,
        defaultHideCursor: false,
        terminalLines: () => 80,
      ).render(newView('$top${'\x1b[31ma\n' * 70}'));
      return buf.toString();
    }

    final out = frame('');
    const red = '\x1b[31m';
    expect(out, contains('\x1b[80;1H\x1b[K${red * 80}a\x1b[0m'));
    expect(out, contains('${red * 70}a\x1b[0m'));
  });
}
