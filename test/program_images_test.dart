import 'dart:async';
import 'dart:io';

import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/src/image.dart';
import 'package:dart_tui/testing.dart';
import 'package:test/test.dart';

import 'png_bytes.dart';

/// Runs commands and keeps the messages it gets. A [_Do] runs its command.
final class _App extends Model {
  _App({this.start, this.altScreen = true, this.onView});
  final Cmd? start;
  final bool altScreen;
  final void Function()? onView;
  final List<Msg> seen = [];

  @override
  Cmd? init() => start;

  @override
  (Model, Cmd?) update(Msg msg) {
    seen.add(msg);
    return (this, msg is _Do ? msg.cmd : null);
  }

  @override
  View view() {
    onView?.call();
    return View(content: 'text', altScreen: altScreen);
  }
}

final class _Do extends Msg {
  _Do(this.cmd);
  final Cmd? cmd;
}

void main() {
  ImageModel image() => ImageModel(
        bytes: solidPng(4, 2, const [1, 2, 3]),
        width: 4,
        protocol: ImageProtocol.kitty,
      );

  /// Runs [cmds] in order, then ends the program with [end].
  Future<String> run(
    List<Cmd?> cmds, {
    bool cell = false,
    bool altScreen = true,
    bool plain = false,
    void Function(Program program)? end,
    List<ProgramOption> options = const [],
  }) async {
    final out = CaptureSink();
    final program = Program(options: [
      withOutput(out),
      withInput(null),
      withoutSignalHandler(),
      withEnvironment(const {}),
      withWindowSize(20, 5),
      withColorProfile(ColorProfile.trueColor),
      withPlainMode(plain),
      if (cell) withCellRenderer(),
      ...options,
    ]);
    final last = end == null
        ? quit
        : () => _Do(() {
              end(program);
              return null;
            });
    final done = program.run(
      _App(start: sequence([...cmds, last]), altScreen: altScreen),
    );
    // A killed program ends with an error.
    await (end == null
        ? done
        : done.then<void>((_) {}, onError: (Object _) {}));
    return out.text;
  }

  for (final cell in [false, true]) {
    final name = cell ? 'CellRenderer' : 'AnsiRenderer';

    test('$name: pictures left at the end go before the alternate screen',
        () async {
      final kept = image(), other = image(), gone = image();
      final text = await run([
        kept.init(),
        kept.init(), // Sent twice, removed once.
        other.init(),
        gone.init(),
        gone.dispose(),
      ], cell: cell);
      expect('a=T'.allMatches(text), hasLength(4));
      final deletes = RegExp('\x1b_Ga=d[^\x1b]*').allMatches(text).toList();
      expect(deletes, hasLength(3));
      expect(deletes.map((m) => m[0]).toSet(), hasLength(3));
      expect(deletes.map((m) => m[0]), everyElement(contains(',i=')));
      expect(deletes.last.end, lessThan(text.indexOf('\x1b[?1049l')));
    });

    test('$name: kill removes pictures too', () async {
      final text =
          await run([image().init()], cell: cell, end: (p) => p.kill());
      expect('\x1b_Ga=T'.allMatches(text), hasLength(1));
      final delete = text.indexOf('\x1b_Ga=d,d=I,i=');
      expect(delete, greaterThan(0));
      expect(delete, lessThan(text.indexOf('\x1b[?1049l')));
    });

    test('$name: an inline program keeps its pictures', () async {
      final text = await run([image().init()], cell: cell, altScreen: false);
      expect(text, contains('\x1b_Ga=T'));
      expect(text, isNot(contains('\x1b_Ga=d')));
    });

    test('$name: a program without pictures writes the same bytes as before',
        () async {
      expect(await run(const [], cell: cell), _alt[cell]);
      expect(await run(const [], cell: cell, altScreen: false), _inline[cell]);
    });
  }

  test('plain mode sends no picture', () async {
    expect(await run([image().init()], plain: true), 'text\n');
  });

  test('a program without a renderer sends no picture', () async {
    expect(await run([image().init()], options: [withoutRenderer()]),
        isNot(contains('\x1b_G')));
  });

  group('lifecycle', () {
    List<ProgramOption> options(IOSink out) => [
          withOutput(out),
          withInput(null),
          withoutSignalHandler(),
          withEnvironment(const {}),
          withWindowSize(20, 5),
        ];
    int count(String text, String part) => part.allMatches(text).length;

    test('each run of one program removes only its own pictures', () async {
      final out = CaptureSink();
      final program = Program(options: options(out));
      Future<void> runWith(Cmd? cmd) =>
          program.run(_App(start: sequence([cmd, quit])));
      await runWith(image().init());
      expect(count(out.text, '\x1b_Ga=d'), 1);
      out.clear();
      await runWith(null);
      expect(out.text, isNot(contains('\x1b_G')));
      await runWith(image().init());
      expect(count(out.text, '\x1b_Ga=T'), 1);
      expect(count(out.text, '\x1b_Ga=d'), 1);
    });

    test('a second run started during a quitting render does not keep old ids',
        () async {
      final out = CaptureSink();
      final program = Program(options: options(out));
      final ready = Completer<void>();
      Future<Model>? second;
      var quitting = false;
      final first = program.run(_App(
        start: sequence([
          image().init(),
          () => _Do(() {
                ready.complete();
                return null;
              }),
        ]),
        onView: () {
          if (quitting && second == null) {
            expect(count(out.text, '\x1b_Ga=T'), 1);
            out.clear();
            second = program.run(_App(start: quit));
          }
        },
      ));
      await ready.future;
      quitting = true;
      program
        ..send(_Do(null))
        ..send(QuitMsg());
      await first;
      await second!;
      expect(out.text, isNot(contains('\x1b_G')));
    });

    test('two programs one after the other do not share pictures', () async {
      final out = CaptureSink();
      await Program(options: options(out))
          .run(_App(start: sequence([image().init(), quit])));
      out.clear();
      await Program(options: options(out)).run(_App(start: quit));
      expect(out.text, isNot(contains('\x1b_G')));
    });

    for (final (name, end) in [
      ('quit', (Program program) => program.quit()),
      ('kill', (Program program) => program.kill()),
    ]) {
      test('a picture that is ready after $name is not sent', () async {
        final out = CaptureSink();
        final started = Completer<void>(), ready = Completer<void>();
        final finished = Completer<void>();
        final picture = image();
        final program = Program(options: options(out));
        final done = program.run(_App(start: () async {
          started.complete();
          await ready.future;
          finished.complete();
          return await picture.init()!();
        }));
        await started.future;
        end(program);
        await done.then<void>((_) {}, onError: (Object _) {});
        ready.complete();
        await finished.future;
        await pumpEventQueue();
        expect(out.text, isNot(contains('\x1b_G')));
      });
    }

    test('kill twice, and kill before the first frame, send nothing extra',
        () async {
      final out = CaptureSink();
      final early = Program(options: options(out));
      final done = early.run(_App(start: image().init()));
      early.kill();
      early.kill();
      await done.then<void>((_) {}, onError: (Object _) {});
      await pumpEventQueue();
      expect(out.text, isNot(contains('\x1b_G')));
    });

    test('a picture is not sent while the app has released the terminal',
        () async {
      final out = CaptureSink();
      final program = Program(options: options(out));
      final ready = Completer<void>();
      final done = program.run(_App(start: () {
        ready.complete();
        return null;
      }));
      await ready.future;
      await program.releaseTerminal();
      program.send(_Do(image().init()));
      await pumpEventQueue();
      expect(out.text, isNot(contains('\x1b_G')));
      await program.restoreTerminal();
      program.send(_Do(image().init()));
      program.send(_Do(() => _Do(quit)));
      await done;
      expect(count(out.text, '\x1b_Ga=T'), 1);
      expect(count(out.text, '\x1b_Ga=d'), 1);
    });

    test('a failing output still restores the terminal', () async {
      final out = _FailsOnDelete();
      await Program(options: options(out))
          .run(_App(start: sequence([image().init(), quit])));
      expect(out.text, contains('\x1b_Ga=T'));
      expect(out.text, contains('\x1b[?1049l'));
      expect(out.text, contains('\x1b[?25h'));
    });
  });

  test('the model does not see the data of a picture', () async {
    final app = _App(start: sequence([image().init(), quit]));
    await Program(options: [
      withOutput(CaptureSink()),
      withInput(null),
      withoutSignalHandler(),
    ]).run(app);
    expect(app.seen.whereType<KittyImageMsg>(), isEmpty);
  });
}

/// Fails when a picture is deleted, and takes everything else.
final class _FailsOnDelete implements IOSink {
  final CaptureSink _sink = CaptureSink();
  String get text => _sink.text;

  @override
  void write(Object? object) {
    if ('$object'.startsWith('\x1b_Ga=d')) throw StateError('output closed');
    _sink.write(object);
  }

  @override
  void writeln([Object? object = '']) => write('$object\n');

  @override
  Future<void> flush() => _sink.flush();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// Recorded before programs could send pictures.
const _start = '\x1b[?25l\x1b[?2004h\x1b[>4;2m\x1b[=1;1u\x1b[?u';
const _reset = '\x1b[>4m\x1b[=0;1u\x1b[?25h';
const _modesOff =
    '\x1b[?1000l\x1b[?1002l\x1b[?1003l\x1b[?1006l\x1b[?1004l\x1b[?2004l';
const _alt = {
  false: '\x1b[?1049h$_start\x1b[1;1H\x1b[Ktext$_reset\x1b[?1049l$_modesOff',
  true: '\x1b[?1049h$_start\x1b[1;1H\x1b[K\x1b[1;1Htext$_reset'
      '\x1b[?1049l$_modesOff',
};
const _inline = {
  false: '$_start\r\x1b[Ktext$_reset$_modesOff\r\n',
  true: '$_start\r\x1b[K\rtext$_reset$_modesOff\r\n',
};
