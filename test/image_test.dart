import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:characters/characters.dart';
import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/src/grapheme_width.dart';
import 'package:dart_tui/src/image.dart';
import 'package:dart_tui/src/renderer.dart';
import 'package:dart_tui/testing.dart';
import 'package:test/test.dart';

import '../example/image.dart' show PageModel;
import 'png_bytes.dart';

const _red = [200, 30, 40];
final _placeholder = String.fromCharCode(0x10eeee);

/// Sends messages to the picture, resizes on window changes, and quits on `q`.
final class _Host extends Model {
  _Host(this.image);
  final ImageModel image;

  @override
  Cmd? init() => image.init();

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is KeyPressMsg && msg.key == 'q') return (this, quit);
    if (msg is WindowSizeMsg) {
      final (next, cmd) = image.resize(msg.width, msg.height);
      return (_Host(next), cmd);
    }
    final (next, cmd) = image.update(msg);
    return (_Host(next), cmd);
  }

  @override
  View view() => image.view();
}

void main() {
  late ColorProfile savedProfile;
  setUp(() {
    savedProfile = Style.defaultProfile;
    Style.defaultProfile = ColorProfile.trueColor;
  });
  tearDown(() => Style.defaultProfile = savedProfile);

  final png = solidPng(40, 20, _red);

  ImageModel image({
    List<int>? bytes,
    int width = 8,
    int? height,
    String alt = 'A red box',
    ImageProtocol protocol = ImageProtocol.kitty,
    Style altStyle = const Style(),
  }) =>
      ImageModel(
          bytes: bytes ?? png,
          width: width,
          height: height,
          alt: alt,
          protocol: protocol,
          altStyle: altStyle);

  Future<KittyImageMsg> sent(Cmd? cmd) async => await cmd!() as KittyImageMsg;

  group('detectImageProtocol', () {
    ImageProtocol detect(Map<String, String> env, {bool terminal = true}) =>
        detectImageProtocol(environment: env, isTerminal: terminal);
    const kitty = {'TERM': 'xterm-kitty'};

    test('knows terminals from the environment', () {
      expect(detect(kitty), ImageProtocol.kitty);
      expect(detect({'TERM': 'xterm-ghostty'}), ImageProtocol.kitty);
      expect(detect({'TERM': 'xterm-256color', 'TERM_PROGRAM': 'ghostty'}),
          ImageProtocol.kitty);
      expect(detect({'TERM': 'wezterm'}), ImageProtocol.iterm2);
      for (final env in [
        {'TERM_PROGRAM': 'iTerm.app'},
        {'TERM_PROGRAM': 'WezTerm'},
        {'LC_TERMINAL': 'iTerm2'},
      ]) {
        expect(detect({'TERM': 'xterm-256color', ...env}), ImageProtocol.iterm2,
            reason: '$env');
      }
      // Images are off by default in VS Code, and a program cannot see that.
      expect(detect({'TERM': 'xterm-256color', 'TERM_PROGRAM': 'vscode'}),
          ImageProtocol.halfBlocks);
      expect(detect({'TERM': 'xterm'}), ImageProtocol.none);
    });

    test('sends nothing to a pipe or a dumb terminal, even when forced', () {
      for (final env in [
        kitty,
        {...kitty, 'DART_TUI_IMAGES': 'kitty'},
        {...kitty, 'FORCE_COLOR': '3'},
      ]) {
        expect(detect(env, terminal: false), ImageProtocol.none);
        expect(detect({...env, 'TERM': 'dumb'}), ImageProtocol.none);
      }
    });

    test('needs only TERM over SSH, and not one of a multiplexer', () {
      expect(detect({'TERM': 'xterm-ghostty'}), ImageProtocol.kitty);
      expect(detect({'TERM': 'xterm-kitty'}), ImageProtocol.kitty);
      // The outer terminal's variables are still there; TMUX and STY are not.
      const outer = {
        'TERM_PROGRAM': 'ghostty',
        'GHOSTTY_RESOURCES_DIR': '/x',
        'KITTY_WINDOW_ID': '1',
        'LC_TERMINAL': 'iTerm2',
      };
      for (final term in ['tmux-256color', 'screen-256color']) {
        expect(detect({...outer, 'TERM': term}), ImageProtocol.halfBlocks);
      }
      expect(detect({...outer, 'TERM': 'screen'}), isNot(ImageProtocol.kitty));
    });

    test('uses blocks inside tmux, screen and Zellij', () {
      for (final env in [
        {'TERM': 'tmux-256color', 'TERM_PROGRAM': 'tmux', 'TMUX': '/tmp/x'},
        {...kitty, 'TMUX': '/tmp/x'},
        {'TERM': 'screen-256color', 'LC_TERMINAL': 'iTerm2'},
        {...kitty, 'STY': '1.x', 'COLORTERM': 'truecolor'},
        {...kitty, 'ZELLIJ': '0'},
        {'TERM': 'xterm-ghostty', 'TERM_PROGRAM': 'tmux'},
        {
          'TERM': 'xterm-256color',
          'TERM_PROGRAM': 'tmux',
          'LC_TERMINAL': 'iTerm2'
        },
        {'TERM': 'xterm-ghostty', 'ZELLIJ_SESSION_NAME': 'main'},
      ]) {
        expect(detect(env), ImageProtocol.halfBlocks, reason: '$env');
      }
    });

    test('can be forced and turned off', () {
      const names = {
        'kitty': ImageProtocol.kitty,
        'iterm2': ImageProtocol.iterm2,
        ' Blocks ': ImageProtocol.halfBlocks,
        'none': ImageProtocol.none,
        'off': ImageProtocol.none,
      };
      names.forEach((name, protocol) {
        expect(
            detect({...kitty, 'TMUX': 'x', 'DART_TUI_IMAGES': name}), protocol);
      });
      expect(detect({...kitty, 'DART_TUI_IMAGES': 'nonsense'}),
          ImageProtocol.kitty);
      expect(detect({...kitty, 'ACCESSIBLE': '1'}), ImageProtocol.none);
      expect(detect({...kitty, 'ACCESSIBLE': '0'}), ImageProtocol.kitty);
      expect(detect({...kitty, 'ACCESSIBLE': ' 0 '}), ImageProtocol.kitty);
      expect(detect({...kitty, 'ACCESSIBLE': ' false '}), ImageProtocol.kitty);
      expect(detect({...kitty, 'DART_TUI_ACCESSIBLE': '   '}),
          ImageProtocol.kitty);
    });

    test('NO_COLOR turns off blocks, not real pictures', () {
      expect(detect({'TERM': 'xterm-256color', 'NO_COLOR': '1'}),
          ImageProtocol.none);
      expect(detect({...kitty, 'NO_COLOR': '1'}), ImageProtocol.kitty);
    });
  });

  group('file header', () {
    test('fits PNG, GIF and JPEG in the space and keeps the shape', () {
      final gif = Uint8List.fromList([...'GIF89a'.codeUnits, 40, 0, 20, 0]);
      final jpeg = Uint8List.fromList([
        ...[0xff, 0xd8, 0xff, 0xe0, 0, 4, 1, 1], // Another segment first.
        ...[0xff, 0xff, 0xc2, 0, 11, 8, 0, 20, 0, 40, 1, 1, 1, 1],
      ]);
      for (final bytes in [png, gif, jpeg]) {
        final source = ImageSource(bytes);
        expect(source.supports(ImageProtocol.iterm2), isTrue);
        expect(source.supports(ImageProtocol.kitty), identical(bytes, png));
        expect(source.fit(40, null), (40, 10));
        expect(source.fit(40, 5), (20, 5));
        expect(source.fit(1, null), (1, 1));
        expect(source.fit(0, null), (0, 0));
        expect(source.fit(40, 0), (0, 0));
        expect(source.fit(5000, null), (297, 74));
      }
      expect(ImageSource(solidPng(1, 2000, _red)).fit(40, 10), (1, 10));
    });

    test('refuses files that are cut short, empty or too large', () {
      final huge = Uint8List(10 * 1024 * 1024 + 1)..setAll(0, png);
      for (final bytes in [
        Uint8List.sublistView(png, 0, png.length - 1),
        Uint8List(0),
        utf8.encode('not a picture'),
        huge,
        pngFile(10001, 1, const [0]),
        pngFile(0, 1, const [0]),
      ]) {
        expect(ImageSource(bytes).supports(ImageProtocol.iterm2), isFalse);
      }
    });

    test('validates PNG, JPEG and GIF framing strictly', () {
      final gif87 = Uint8List.fromList([...'GIF87a'.codeUnits, 40, 0, 20, 0]);
      final badGif = Uint8List.fromList([...'GIF8xx'.codeUnits, 40, 0, 20, 0]);
      expect(ImageSource(gif87).supports(ImageProtocol.iterm2), isTrue);
      expect(ImageSource(badGif).supports(ImageProtocol.iterm2), isFalse);

      final zeroIhdr = Uint8List.fromList([
        0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, //
        0, 0, 0, 0, 0x49, 0x48, 0x44, 0x52, 0, 0, 0, 1,
        0, 0, 0, 1, 0x49, 0x44, 0x41, 0x54, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0x49, 0x45, 0x4e, 0x44, 0, 0, 0, 0,
      ]);
      expect(ImageSource(zeroIhdr).supports(ImageProtocol.kitty), isFalse);

      final badIend = Uint8List.fromList(png);
      badIend[badIend.length - 9] = 1;
      expect(ImageSource(badIend).supports(ImageProtocol.kitty), isFalse);

      final jpegTem = Uint8List.fromList([
        0xff, 0xd8, 0xff, 0x01, //
        0xff, 0xc0, 0, 11, 8, 0, 20, 0, 40, 1, 1, 1, 1,
      ]);
      final temSource = ImageSource(jpegTem);
      expect(temSource.supports(ImageProtocol.iterm2), isTrue);
      expect(temSource.fit(40, null), (40, 10));

      final jpegStuffed = Uint8List.fromList([
        0xff, 0xd8, 0xff, 0x00, 0, 2, //
        0xff, 0xc0, 0, 11, 8, 0, 20, 0, 40, 1, 1, 1, 1,
      ]);
      expect(ImageSource(jpegStuffed).supports(ImageProtocol.iterm2), isFalse);

      final shortSof =
          Uint8List.fromList([0xff, 0xd8, 0xff, 0xc0, 0, 2, 8, 0, 20, 0, 40]);
      final truncatedSof = Uint8List.fromList(
          [0xff, 0xd8, 0xff, 0xc0, 0, 0xff, 8, 0, 20, 0, 40]);
      expect(ImageSource(shortSof).supports(ImageProtocol.iterm2), isFalse);
      expect(ImageSource(truncatedSof).supports(ImageProtocol.iterm2), isFalse);
    });

    test('copies input bytes and rejects oversized lists without reading them',
        () {
      expect(
        ImageSource(_UnreadableList(10 * 1024 * 1024 + 1))
            .supports(ImageProtocol.iterm2),
        isFalse,
      );

      final buf = Uint8List.fromList(png);
      final source = ImageSource(buf);
      buf.fillRange(0, buf.length, 0);
      expect(source.halfBlocks(4, 2, ColorProfile.trueColor), isNotNull);

      expect(
        ImageSource(pngFile(10001, 1, const [0, 1, 2, 3]))
            .halfBlocks(4, 1, ColorProfile.trueColor),
        isNull,
      );
      expect(
        ImageSource(solidPng(10001, 1, _red))
            .halfBlocks(4, 1, ColorProfile.trueColor),
        isNull,
      );
    });
  });

  group('what is sent', () {
    test('Kitty data goes in chunks of at most 4096 bytes', () {
      // Bytes that do not compress, so that several chunks are needed.
      final big = pngFile(60, 60,
          List.generate(60 * 181, (i) => i % 181 == 0 ? 0 : i * i % 251),
          packed: true);
      final source = ImageSource(big);
      final sequences = RegExp('\x1b_G([^;]*);([^\x1b]*)\x1b\\\\')
          .allMatches(source.kittyTransmit(8, 4))
          .toList();
      expect(sequences.map((m) => m[0]).join(), source.kittyTransmit(8, 4));
      expect(sequences.length, greaterThan(2));
      expect(sequences.first[1],
          'a=T,U=1,f=100,i=${source.id},p=1,c=8,r=4,q=2,m=1');
      for (final m in sequences.skip(1)) {
        expect(m[1], identical(m, sequences.last) ? 'q=2,m=0' : 'q=2,m=1');
      }
      for (final m in sequences) {
        expect(m[2]!.length, lessThanOrEqualTo(4096));
        expect(m[2]!.length % 4, 0);
      }
      expect(base64Decode(sequences.map((m) => m[2]).join()), big);
    });

    test('every placeholder cell is one character, one column wide', () {
      final source = ImageSource(png);
      final cells = stripAnsi(source.kittyCells(kittyMaxCells, kittyMaxCells))
          .split('\n');
      expect(cells, hasLength(297));
      for (final line in cells) {
        expect(line.characters, hasLength(297));
        for (final cell in line.characters) {
          expect(graphemeWidth(cell), 1);
        }
      }
      expect(cells.expand((l) => l.characters).toSet(), hasLength(297 * 297));
    });

    String encode(ImageProtocol protocol,
            {List<int>? bytes,
            String alt = 'A red box',
            ColorProfile profile = ColorProfile.trueColor}) =>
        encodeImage(ImageSource(bytes ?? png),
            width: 8, alt: alt, protocol: protocol, profile: profile);

    test('printImage: every protocol, and the alt text', () {
      expect(encode(ImageProtocol.kitty), startsWith('\x1b_Ga=T,U=1,'));
      expect(encode(ImageProtocol.kitty), endsWith('\x1b[0m\n'));
      expect(
          encode(ImageProtocol.iterm2),
          '\x1b]1337;File=inline=1;size=${png.length};width=8;height=2;'
          'preserveAspectRatio=1:${base64Encode(png)}\x07\n');
      final row = '\x1b[38;2;200;30;40m\x1b[48;2;200;30;40m${'▀' * 8}\x1b[0m';
      expect(encode(ImageProtocol.halfBlocks), '$row\n$row\n');
      expect(encode(ImageProtocol.halfBlocks, profile: ColorProfile.ansi256),
          contains('\x1b[38;5;'));
      for (final (protocol, bytes, profile) in [
        (ImageProtocol.none, png, ColorProfile.trueColor),
        (ImageProtocol.halfBlocks, png, ColorProfile.noColor),
        (ImageProtocol.kitty, Uint8List(3), ColorProfile.trueColor),
        (ImageProtocol.kitty, utf8.encode('GIF89a((((('), ColorProfile.ansi),
      ]) {
        expect(encode(protocol, bytes: bytes, profile: profile),
            '[image: A red box]\n');
      }
      expect(encode(ImageProtocol.none, alt: ''), '[image]\n');
    });

    test('printImage writes only the alt text to a pipe', () {
      final out = CaptureSink();
      IOOverrides.runZoned(
        () => printImage(png, alt: 'A red box', protocol: ImageProtocol.kitty),
        stdout: () => _Pipe(out),
      );
      expect(out.text, '[image: A red box]\n');
    });

    test('printImage survives StdoutException from terminalColumns', () {
      final out = CaptureSink();
      IOOverrides.runZoned(
        () => printImage(png,
            width: 8, alt: 'A red box', protocol: ImageProtocol.none),
        stdout: () => _ThrowingColumnsTerminal(out),
      );
      expect(out.text, '[image: A red box]\n');
    });

    test('printImage writes only the alt text on TERM=dumb, even when forced',
        () {
      for (final protocol in [
        ImageProtocol.kitty,
        ImageProtocol.iterm2,
        ImageProtocol.halfBlocks,
      ]) {
        final out = CaptureSink();
        writeImage(
          out,
          png,
          alt: 'A red box',
          protocol: protocol,
          environment: const {'TERM': 'dumb'},
          isTerminal: true,
          terminalColumns: 80,
        );
        expect(out.text, '[image: A red box]\n', reason: '$protocol');
      }
    });

    test('printImage clamps width to terminalColumns', () {
      final out = CaptureSink();
      writeImage(
        out,
        png,
        width: 40,
        alt: 'A red box',
        protocol: ImageProtocol.kitty,
        environment: const {'TERM': 'xterm-ghostty'},
        isTerminal: true,
        terminalColumns: 8,
      );
      expect(out.text, contains(',c=8,r=2,'));
    });

    test('alt text cannot carry control characters', () {
      const evil = 'a\x1b]0;x\x07b\x1b[31m\nc\u009b2J\x1b_Gi=1\x1b\\d\r\x7f';
      final controls = RegExp('[\x00-\x09\x0b-\x1f\x7f-\x9f]');
      expect(encode(ImageProtocol.none, alt: evil), isNot(contains(controls)));
      final view = image(alt: evil, width: 60, bytes: const []).view().content;
      expect(stripAnsi(view), isNot(contains(controls)));
      expect(view, isNot(contains('\x1b[31m')));
      expect(view, isNot(contains('\x1b]')));
      expect(view.split('\n'), hasLength(3));

      const bidi = 'a\u202eb\u2066c\u2069d\u200ee';
      expect(cleanAltText(bidi), 'abcde');
      expect(encode(ImageProtocol.none, alt: bidi), '[image: abcde]\n');

      expect(cleanAltText('\ufe0fhello'), 'hello');
      expect(cleanAltText('a \ufe0f'), 'a');
      expect(cleanAltText('\u0301\ufe0fhello'), isNot(contains('\ufe0f')));
      expect(cleanAltText('\u0301\ufe0fhello'), endsWith('hello'));
      expect(cleanAltText('☀️ 👩‍👩‍👧'), '☀️ 👩‍👩‍👧');
    });
  });

  group('half blocks', () {
    test('average the pixels, and leave clear ones empty', () {
      // Left half clear; right half clear above and blue below.
      final bytes = pngFile(
          2,
          2,
          [
            ...[0, 9, 9, 9, 0, 9, 9, 9, 0],
            ...[0, 9, 9, 9, 0, 0, 0, 255, 255],
          ],
          type: 6);
      expect(ImageSource(bytes).halfBlocks(2, 1, ColorProfile.trueColor),
          ' \x1b[38;2;0;0;255m▄\x1b[0m');
      final mixed = pngFile(2, 2, [
        ...[0, 0, 0, 0, 100, 100, 100],
        ...[0, 100, 100, 100, 200, 200, 200],
      ]);
      expect(ImageSource(mixed).halfBlocks(1, 1, ColorProfile.trueColor),
          contains('38;2;50;50;50'));
    });

    test('are drawn once, not in every view', () {
      final model = image(protocol: ImageProtocol.halfBlocks);
      expect(identical(model.view().content, model.view().content), isTrue);
      Style.defaultProfile = ColorProfile.ansi256;
      expect(model.view().content, contains('\x1b[38;5;'));
    });
  });

  group('ImageModel', () {
    test('has the same size for every way to draw it', () {
      for (final protocol in ImageProtocol.values) {
        for (final (width, height) in [
          (30, null),
          (30, 4),
          (5, null),
          (4, null),
          (1, null),
          (1, 1),
        ]) {
          for (final bytes in [png, Uint8List(0)]) {
            final model = image(
                bytes: bytes,
                width: width,
                height: height,
                alt: '日本語 👩‍👩‍👧 a long description of the picture',
                protocol: protocol);
            final (columns, rows) = model.size;
            final lines = model.view().content.split('\n');
            expect(lines, hasLength(rows), reason: '$protocol $width×$height');
            expect(rows, lessThanOrEqualTo(height ?? 1000));
            expect(columns, lessThanOrEqualTo(width));
            for (final line in lines) {
              expect(getWidth(line), columns,
                  reason: '$protocol $width×$height "$line"');
            }
          }
        }
        expect(image(width: 0, protocol: protocol).view().content, '');
        expect(image(height: -1, protocol: protocol).view().content, '');
        expect(
            image(width: 0, bytes: const [], protocol: protocol).size, (0, 0));
      }
    });

    test('the box with alt text', () {
      Style.defaultProfile = ColorProfile.noColor;
      expect(
          image(width: 20, protocol: ImageProtocol.none).view().content,
          '╭──────────────────╮\n'
          '│                  │\n'
          '│     A red box    │\n'
          '│                  │\n'
          '╰──────────────────╯');
      expect(image(width: 6, bytes: const []).view().content,
          '╭────╮\n│  A │\n╰────╯');
    });

    test('altStyle layout properties and leading U+FE0F cannot break size', () {
      final square = solidPng(20, 20, _red);
      final styles = [
        const Style(
          padding: EdgeInsets.all(1),
          margin: EdgeInsets.all(1),
          border: Border.box,
          width: 20,
          height: 5,
        ),
        Style(transform: (s) => '$s\nextra wide text'),
      ];
      for (final style in styles) {
        for (final alt in const ['\ufe0fhello', 'a\u202eb']) {
          for (final bytes in [png, square, const <int>[]]) {
            for (final (width, height) in const [(10, 3), (10, 5), (4, 1)]) {
              final model = image(
                bytes: bytes,
                width: width,
                height: height,
                alt: alt,
                protocol: ImageProtocol.none,
                altStyle: style,
              );
              final (columns, rows) = model.size;
              final lines = model.view().content.split('\n');
              expect(lines, hasLength(rows), reason: '$width×$height "$alt"');
              for (final line in lines) {
                expect(getWidth(line), columns,
                    reason: '$width×$height "$alt" "$line"');
              }
            }
          }
        }
      }
    });

    test('sends the file once, then only the new size', () async {
      final model = image();
      final first = await sent(model.init());
      expect(first.sequence, startsWith('\x1b_Ga=T,U=1,'));
      expect(first.keeps, isTrue);
      final (bigger, cmd) = model.resize(16);
      expect((await sent(cmd)).sequence,
          '\x1b_Ga=p,U=1,i=${first.id},p=1,c=16,r=4,q=2\x1b\\');
      expect(bigger.size, (16, 4));
      expect(bigger.resize(16).$2, isNull, reason: 'the size did not change');
      expect(bigger.resize(0).$2, isNull);
      final gone = await sent(bigger.dispose());
      expect(gone.sequence, '\x1b_Ga=d,d=I,i=${first.id},q=2\x1b\\');
      expect(gone.keeps, isFalse);
      // The terminal does not have the file any more.
      expect((await sent(bigger.resize(8).$2)).sequence,
          startsWith('\x1b_Ga=T,U=1,'));
    });

    test('deferred resize observes init and dispose commands in sequence',
        () async {
      final first = image();
      final c1 = first.init();
      final (_, c2) = first.resize(16);
      await sent(c1);
      expect((await sent(c2)).sequence, startsWith('\x1b_Ga=p,U=1,'));

      final second = image();
      await sent(second.init());
      final d = second.dispose();
      final (_, r) = second.resize(16);
      await sent(d);
      expect((await sent(r)).sequence, startsWith('\x1b_Ga=T,U=1,'));
    });

    test('sends nothing when it is not a real picture', () {
      for (final model in [
        image(protocol: ImageProtocol.none),
        image(protocol: ImageProtocol.halfBlocks),
        image(protocol: ImageProtocol.iterm2),
        image(bytes: const [1, 2]),
      ]) {
        expect(model.init(), isNull);
        expect(model.dispose(), isNull);
        expect(model.resize(4).$2, isNull);
      }
      expect(image(width: 0).init(), isNull);
    });

    test('is sent again after a suspend', () async {
      final (_, cmd) = image().update(ResumeMsg());
      expect((await sent(cmd)).sequence, startsWith('\x1b_Ga=T'));
    });

    test('a forced protocol ignores the environment', () {
      for (final msg in [
        EnvMsg(const {}),
        CapabilityMsg('TN=xterm-ghostty'),
      ]) {
        final (next, cmd) = image(protocol: ImageProtocol.none).update(msg);
        expect(next.protocol, ImageProtocol.none);
        expect(cmd, isNull);
      }
    });

    test('follows the environment and the name of the terminal', () {
      IOOverrides.runZoned(stdout: () => _Terminal(CaptureSink()), () {
        final model = ImageModel(bytes: png, width: 8);
        final (plain, _) =
            model.update(EnvMsg(const {'TERM': 'xterm-256color'}));
        expect(plain.protocol, ImageProtocol.halfBlocks);
        expect(plain.update(CapabilityMsg('TN=unknown')).$1.protocol,
            ImageProtocol.halfBlocks);
        final (named, cmd) = plain.update(CapabilityMsg('TN=xterm-ghostty'));
        expect(named.protocol, ImageProtocol.kitty);
        expect(cmd, isNotNull);
        for (final env in [
          {'TERM': 'tmux-256color', 'TMUX': 'x'},
          {'TERM': 'xterm-256color', 'DART_TUI_IMAGES': 'blocks'},
        ]) {
          final (stays, none) = plain
              .update(EnvMsg(env))
              .$1
              .update(CapabilityMsg('TN=xterm-ghostty'));
          expect(stays.protocol, ImageProtocol.halfBlocks, reason: '$env');
          expect(none, isNull);
        }
      });
    });

    test(
        'CapabilityMsg respects TERM guards and ordering, and EnvMsg downgrade disposes',
        () => IOOverrides.runZoned(
              () async {
                for (final env in const [
                  {'TERM': 'dumb'},
                  {'TERM': 'tmux-256color'},
                  {'TERM': 'screen-256color'},
                ]) {
                  final (afterEnv, _) =
                      ImageModel(bytes: png, width: 8).update(EnvMsg(env));
                  final (afterCap, cmd) =
                      afterEnv.update(CapabilityMsg('TN=xterm-ghostty'));
                  expect(afterCap.protocol, isNot(ImageProtocol.kitty),
                      reason: '$env');
                  expect(cmd, isNull, reason: '$env');
                }

                final (capFirst, _) = ImageModel(bytes: png, width: 8)
                    .update(CapabilityMsg('TN=xterm-ghostty'));
                final (afterPlainEnv, _) =
                    capFirst.update(EnvMsg(const {'TERM': 'xterm-256color'}));
                expect(afterPlainEnv.protocol, ImageProtocol.kitty);
                final (afterTmuxEnv, _) = afterPlainEnv
                    .update(EnvMsg(const {'TERM': 'tmux-256color'}));
                expect(afterTmuxEnv.protocol, ImageProtocol.halfBlocks);

                final (kittyModel, _) = ImageModel(bytes: png, width: 8)
                    .update(EnvMsg(const {'TERM': 'xterm-ghostty'}));
                expect(kittyModel.protocol, ImageProtocol.kitty);
                await sent(kittyModel.init());
                final (downgraded, disposeCmd) =
                    kittyModel.update(EnvMsg(const {'TERM': 'xterm-256color'}));
                expect(downgraded.protocol, ImageProtocol.halfBlocks);
                expect(disposeCmd, isNotNull);
                final disposed = await sent(disposeCmd);
                expect(disposed.sequence, startsWith('\x1b_Ga=d,d=I,'));
                expect(disposed.keeps, isFalse);

                final (reUpgraded, _) =
                    downgraded.update(EnvMsg(const {'TERM': 'xterm-ghostty'}));
                expect(reUpgraded.protocol, ImageProtocol.kitty);
                final (_, resizeCmd) = reUpgraded.resize(16);
                expect((await sent(resizeCmd)).sequence,
                    startsWith('\x1b_Ga=T,U=1,'));
              },
              stdout: () => _Terminal(CaptureSink()),
            ));

    test('shows the alt text in a program under test, and follows a resize',
        () async {
      final t =
          TuiTester(_Host(image(width: 12, protocol: ImageProtocol.none)));
      addTearDown(t.dispose);
      await t.resize(5, 2);
      expect(t.screen, contains('[A re'));
      await t.press('q');
    });

    test('PageModel keeps image width valid on narrow terminals', () {
      final start = PageModel(image(width: 36, protocol: ImageProtocol.none));
      final (narrow, _) = start.update(WindowSizeMsg(4, 10));
      expect((narrow as PageModel).image.width, greaterThanOrEqualTo(1));

      final (medium, _) = start.update(WindowSizeMsg(10, 24));
      final page = medium as PageModel;
      expect(page.image.width, 6);
      final (afterPlus, _) = page.update(keyPressFor('+'));
      expect((afterPlus as PageModel).image.width, 6);
      final (afterMinus, _) = page.update(keyPressFor('-'));
      expect((afterMinus as PageModel).image.width, lessThanOrEqualTo(6));
      expect(afterMinus.image.width, greaterThanOrEqualTo(1));
    });
  });

  group('in the renderers', () {
    // What survives here is what the terminal needs: each placeholder cell in
    // its place, with the colour that holds the image id.
    List<String> placeholders(String text) =>
        RegExp('$_placeholder..', unicode: true)
            .allMatches(text)
            .map((m) => m[0]!)
            .toList();

    TeaRenderer renderer(CaptureSink out, {required bool cell}) => cell
        ? CellRenderer(
            output: out, defaultAltScreen: true, defaultHideCursor: true)
        : AnsiRenderer(
            output: out, defaultAltScreen: true, defaultHideCursor: true);

    for (final cell in [false, true]) {
      final name = cell ? 'CellRenderer' : 'AnsiRenderer';

      test('$name writes each cell, and only a changed row again', () {
        final out = CaptureSink();
        final r = renderer(out, cell: cell);
        final model = image();
        final id = RegExp(r'\x1b\[38;2;\d+;\d+;\d+m')
            .stringMatch(model.view().content)!;
        String frame(String side) => joinHorizontal(
            AlignVertical.top, [model.view().content, ' 界 $side']);
        r.render(newView(frame('one')));
        expect(placeholders(out.text), hasLength(16));
        expect(placeholders(out.text), placeholders(model.view().content));
        expect(out.text, contains(id));
        out.clear();
        r.render(newView(frame('two')));
        // The second row did not change. A cell renderer leaves both.
        expect(placeholders(out.text), hasLength(cell ? 0 : 8));
        out.clear();
        r.render(newView('gone'));
        expect(placeholders(out.text), isEmpty);
        r.render(newView(frame('two')));
        expect(placeholders(out.text), hasLength(16));
      });
    }

    test('two pictures, and one picture twice, keep their own ids', () {
      final a = image(), b = image();
      final view = joinHorizontal(AlignVertical.top, [
        for (final m in [a, b, a]) m.view().content
      ]);
      final ids = RegExp(r'\x1b\[38;2;[\d;]+m')
          .allMatches(view.split('\n').first)
          .map((m) => m[0])
          .toList();
      expect(ids, hasLength(3));
      expect(ids[0], isNot(ids[1]));
      expect(ids[0], ids[2]);
      expect(placeholders(view), hasLength(48));
    });

    test('a viewport and a canvas cut it between cells', () {
      final all = placeholders(image().view().content);
      final cut = ViewportModel(
              content: image().view().content,
              width: 3,
              height: 1,
              xOffset: 2,
              yOffset: 1,
              softWrap: false)
          .view()
          .content;
      expect(placeholders(cut), all.sublist(10, 13));
      final canvas = Canvas(8, 2)
        ..paint(0, 0, image().view().content)
        ..paint(2, 0, '界', zIndex: 1);
      expect(placeholders(canvas.render()), [...all.take(2), ...all.skip(4)]);
      expect(getWidth(canvas.render().split('\n').first), 8);
    });
  });
}

final class _Pipe implements Stdout {
  _Pipe(this.out);
  final CaptureSink out;

  @override
  bool get hasTerminal => false;
  @override
  void write(Object? object) => out.write(object);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _Terminal extends _Pipe {
  _Terminal(super.out);

  @override
  bool get hasTerminal => true;
  @override
  int get terminalColumns => 80;
}

final class _ThrowingColumnsTerminal extends _Terminal {
  _ThrowingColumnsTerminal(super.out);

  @override
  int get terminalColumns => throw const StdoutException('no size');
}

final class _UnreadableList extends ListBase<int> {
  _UnreadableList(this._length);
  final int _length;

  @override
  int get length => _length;

  @override
  set length(int value) => throw UnsupportedError('fixed length');

  @override
  int operator [](int index) =>
      throw StateError('should not read oversized list');

  @override
  void operator []=(int index, int value) =>
      throw UnsupportedError('read only');
}
