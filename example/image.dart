import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dart_tui/dart_tui.dart';

// ── A picture in a scrolling page ─────────────────────────────────────────────
//
//   dart run example/image.dart                 the full-screen page
//   dart run example/image.dart cover.png       with your own PNG
//   dart run example/image.dart --print         print it and exit
//
// Ghostty and kitty show the real picture. Other terminals with 256 colours
// show it as blocks, and the rest show its alt text. Force one with
// DART_TUI_IMAGES=kitty, iterm2, blocks or none.

const _alt = 'Sunset over two hills';

Future<void> main(List<String> args) async {
  final paths = args.where((arg) => arg != '--print');
  final bytes =
      paths.isEmpty ? sunsetPng(480, 320) : File(paths.first).readAsBytesSync();
  final alt = paths.isEmpty ? _alt : paths.first;

  if (args.contains('--print')) {
    printImage(bytes, width: 40, alt: alt);
    return;
  }
  await Program(options: [withAltScreen()]).run(
    PageModel(ImageModel(bytes: bytes, width: 36, alt: alt)),
  );
}

final class PageModel extends Model {
  PageModel(
    this.image, {
    this.width = 80,
    this.height = 24,
    this.offset = 0,
    this.dialog = false,
  });

  final ImageModel image;
  final int width, height, offset;
  final bool dialog;

  PageModel _copy({
    ImageModel? image,
    int? width,
    int? height,
    int? offset,
    bool? dialog,
  }) =>
      PageModel(
        image ?? this.image,
        width: width ?? this.width,
        height: height ?? this.height,
        offset: offset ?? this.offset,
        dialog: dialog ?? this.dialog,
      );

  @override
  Cmd? init() => image.init();

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case KeyPressMsg(key: 'q' || 'esc' || 'ctrl+c'):
        return (this, quit);
      case KeyPressMsg(key: 'down' || 'j'):
        return (_copy(offset: math.min(offset + 1, _page.lastOffset)), null);
      case KeyPressMsg(key: 'up' || 'k'):
        return (_copy(offset: math.max(offset - 1, 0)), null);
      case KeyPressMsg(key: 'o'):
        return (_copy(dialog: !dialog), null);
      case KeyPressMsg(key: '+' || '='):
        final maxImage = math.max(width - 4, 1);
        return _resized(math.min(image.width + 4, maxImage));
      case KeyPressMsg(key: '-'):
        final maxImage = math.max(width - 4, 1);
        final minImage = math.min(8, maxImage);
        return _resized(math.max(image.width - 4, minImage));
      case WindowSizeMsg(:final width, :final height):
        final next = _copy(width: width, height: height, offset: 0);
        final maxImage = math.max(width - 4, 1);
        return image.width > maxImage ? next._resized(maxImage) : (next, null);
    }
    // Everything else goes to the picture: it follows the environment, and is
    // sent again after a suspend.
    final (next, cmd) = image.update(msg);
    return (_copy(image: next), cmd);
  }

  (Model, Cmd?) _resized(int columns) {
    final (next, cmd) = image.resize(columns);
    return (_copy(image: next, offset: 0), cmd);
  }

  ({String text, int rows, int lastOffset}) get _page {
    final frame = const Style()
        .withBorder(Border.rounded)
        .withBorderForeground(const RgbColor(110, 110, 150))
        .render(image.view().content);
    final text = [
      'A picture is ordinary text here:',
      'it scrolls, and a dialog can cover it.',
      '',
      frame,
      '',
      'Drawn as: ${image.protocol.name}',
      for (var i = 1; i <= 8; i++) 'More text below the picture, line $i',
    ].join('\n');
    final rows = math.max(height - 2, 1);
    return (
      text: text,
      rows: rows,
      lastOffset: math.max('\n'.allMatches(text).length + 1 - rows, 0),
    );
  }

  @override
  View view() {
    if (width < 1 || height < 1) return newView('');
    final page = _page;
    var body = ViewportModel(
      content: page.text,
      width: width,
      height: page.rows,
      yOffset: offset,
      softWrap: false,
      fillHeight: true,
    ).view().content;
    if (dialog) {
      final box = const Style()
          .withBorder(Border.rounded)
          .withPadding(const EdgeInsets.symmetric(horizontal: 2))
          .render('A dialog\non top');
      final dialogX = math.min(10, math.max(width - 14, 0));
      final dialogY = math.min(6, math.max(page.rows - 4, 0));
      body = (Canvas(width, page.rows)
            ..paint(0, 0, body)
            ..paint(dialogX, dialogY, box, zIndex: 1))
          .render();
    }
    final help = const Style()
        .dim()
        .render(truncate('↑/↓ scroll · +/- size · o dialog · q quit', width));
    return newView(height < 3 ? body : '$body\n\n$help');
  }
}

// ── The sample picture, made in code ──────────────────────────────────────────

/// A PNG file of a sunset.
Uint8List sunsetPng(int width, int height) {
  final rows = BytesBuilder();
  for (var y = 0; y < height; y++) {
    rows.addByte(0); // No filter.
    for (var x = 0; x < width; x++) {
      final down = y / height, across = x / width;
      final dx = x - width * 0.65, dy = y - height * 0.5;
      rows.add(down > 0.85 + 0.05 * math.sin(across * 11 + 2)
          ? const [10, 50, 50]
          : down > 0.72 + 0.08 * math.sin(across * 7)
              ? const [20, 90, 70]
              : dx * dx + dy * dy < height * height * 0.04
                  ? const [255, 230, 120]
                  : [
                      (40 + 215 * down).round(),
                      (30 + 120 * down).round(),
                      (110 - 10 * down).round(),
                    ]);
    }
  }
  return Uint8List.fromList([
    ...[0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a],
    ..._chunk('IHDR', [..._uint32(width), ..._uint32(height), 8, 2, 0, 0, 0]),
    ..._chunk('IDAT', zlib.encode(rows.takeBytes())),
    ..._chunk('IEND', const []),
  ]);
}

List<int> _chunk(String type, List<int> data) {
  final body = [...type.codeUnits, ...data];
  var crc = 0xffffffff;
  for (final byte in body) {
    crc ^= byte;
    for (var bit = 0; bit < 8; bit++) {
      crc = crc.isOdd ? (crc >> 1) ^ 0xedb88320 : crc >> 1;
    }
  }
  return [..._uint32(data.length), ...body, ..._uint32(crc ^ 0xffffffff)];
}

List<int> _uint32(int value) =>
    [value >> 24 & 255, value >> 16 & 255, value >> 8 & 255, value & 255];
