import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/src/png_decoder.dart';
import 'package:test/test.dart';

import 'png_bytes.dart';

void main() {
  List<int> pixel(DecodedPng png, int x, int y) {
    final at = (y * png.width + x) * 4;
    return png.rgba.sublist(at, at + 4);
  }

  test('reads every colour type and bit depth', () {
    // Each file is two pixels: a black or first one, then a white or last one.
    final cases = <String, (int, int, List<int>, List<int>, List<int>)>{
      'gray 1': (0, 1, [0x40], [0, 0, 0, 255], [255, 255, 255, 255]),
      'gray 2': (0, 2, [0x30], [0, 0, 0, 255], [255, 255, 255, 255]),
      'gray 4': (0, 4, [0x0f], [0, 0, 0, 255], [255, 255, 255, 255]),
      'gray 8': (0, 8, [7, 200], [7, 7, 7, 255], [200, 200, 200, 255]),
      'gray 16': (
        0,
        16,
        [7, 99, 200, 99],
        [7, 7, 7, 255],
        [200, 200, 200, 255]
      ),
      'rgb 8': (2, 8, [1, 2, 3, 4, 5, 6], [1, 2, 3, 255], [4, 5, 6, 255]),
      'rgb 16': (
        2,
        16,
        [1, 0, 2, 0, 3, 0, 4, 0, 5, 0, 6, 0],
        [1, 2, 3, 255],
        [4, 5, 6, 255]
      ),
      'palette 1': (3, 1, [0x40], [10, 11, 12, 128], [20, 21, 22, 255]),
      'palette 8': (3, 8, [1, 0], [20, 21, 22, 255], [10, 11, 12, 128]),
      'gray alpha 8': (4, 8, [9, 50, 8, 60], [9, 9, 9, 50], [8, 8, 8, 60]),
      'rgba 8': (6, 8, [1, 2, 3, 4, 5, 6, 7, 8], [1, 2, 3, 4], [5, 6, 7, 8]),
    };
    cases.forEach((name, c) {
      final (type, depth, row, first, second) = c;
      final png = decodePng(pngFile(2, 1, [0, ...row],
          type: type,
          depth: depth,
          palette: type == 3 ? [10, 11, 12, 20, 21, 22] : null,
          alpha: type == 3 ? [128] : null))!;
      expect(pixel(png, 0, 0), first, reason: name);
      expect(pixel(png, 1, 0), second, reason: name);
    });
  });

  test('undoes all five filters', () {
    final random = Random(1);
    const width = 5, height = 10, stride = width * 3;
    final want = List.generate(
        height, (_) => List.generate(stride, (_) => random.nextInt(256)));
    final filtered = <int>[];
    for (var y = 0; y < height; y++) {
      final filter = y % 5; // The first row and a later one use filter 0.
      filtered.add(filter);
      for (var i = 0; i < stride; i++) {
        final a = i < 3 ? 0 : want[y][i - 3];
        final b = y == 0 ? 0 : want[y - 1][i];
        final c = i < 3 || y == 0 ? 0 : want[y - 1][i - 3];
        final p = a + b - c;
        final pa = (p - a).abs(), pb = (p - b).abs(), pc = (p - c).abs();
        final guess = switch (filter) {
          0 => 0,
          1 => a,
          2 => b,
          3 => (a + b) ~/ 2,
          _ => pa <= pb && pa <= pc ? a : (pb <= pc ? b : c),
        };
        filtered.add((want[y][i] - guess) & 255);
      }
    }
    final png = decodePng(pngFile(width, height, filtered))!;
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        expect(pixel(png, x, y).take(3), want[y].skip(x * 3).take(3),
            reason: 'row $y, column $x');
      }
    }
  });

  test('refuses damaged, interlaced and too large files', () {
    final good = [0, 1, 2, 3];
    expect(decodePng(pngFile(1, 1, good)), isNotNull);
    expect(decodePng(pngFile(1, 1, good, interlace: 1)), isNull);
    expect(decodePng(pngFile(1, 1, [9, 1, 2, 3])), isNull, reason: 'filter');
    expect(decodePng(pngFile(1, 2, good)), isNull, reason: 'too few rows');
    expect(
        decodePng(pngFile(1, 1, [0, 5], type: 3, palette: [1, 2, 3])), isNull,
        reason: 'no such palette entry');
    expect(decodePng(pngFile(5000, 5000, good)), isNull, reason: 'too large');
    expect(decodePng(Uint8List(0)), isNull);
  });

  test('stops at a zip bomb instead of inflating it', () {
    // 200 MB of zeros behind a header that says one pixel.
    final packed = BytesBuilder();
    final deflate = ZLibCodec(level: 9)
        .encoder
        .startChunkedConversion(ByteConversionSink.withCallback(packed.add));
    final zeros = Uint8List(1024 * 1024);
    for (var i = 0; i < 200; i++) {
      deflate.add(zeros);
    }
    deflate.close();
    final before = ProcessInfo.currentRss;
    expect(decodePng(pngFile(1, 1, packed.takeBytes(), packed: true)), isNull);
    expect(ProcessInfo.currentRss - before, lessThan(100 * 1024 * 1024));
  });

  test('random damage and cut-off files never throw', () {
    final random = Random(20261222);
    final files = [
      pngFile(9, 7, [
        for (var y = 0; y < 7; y++) ...[
          y % 5,
          for (var i = 0; i < 27; i++) random.nextInt(256)
        ]
      ]),
      pngFile(
          9,
          7,
          [
            for (var y = 0; y < 7; y++) ...[y % 5, 0x1b, 0xe4]
          ],
          type: 3,
          depth: 1,
          palette: [1, 2, 3, 4, 5, 6],
          alpha: [0]),
    ];
    void draw(Uint8List bytes) => ImageModel(
            bytes: bytes,
            width: 6,
            height: 4,
            protocol: ImageProtocol.halfBlocks)
        .view();
    for (final file in files) {
      for (var end = 0; end < file.length; end++) {
        draw(Uint8List.sublistView(file, 0, end));
      }
      // More rounds: DART_TUI_FUZZ_ROUNDS=200000 dart test ...
      final rounds =
          int.parse(Platform.environment['DART_TUI_FUZZ_ROUNDS'] ?? '3000');
      for (var i = 0; i < rounds; i++) {
        final damaged = Uint8List.fromList(file);
        for (var n = 1 + random.nextInt(4); n > 0; n--) {
          damaged[random.nextInt(file.length)] = random.nextInt(256);
        }
        draw(damaged);
      }
    }
    for (var i = 0; i < 1000; i++) {
      draw(Uint8List.fromList([
        ...file8(random.nextInt(4)),
        for (var n = random.nextInt(80); n > 0; n--) random.nextInt(256),
      ]));
    }
  });
}

/// The first bytes of a PNG, GIF or JPEG file, or of none of them.
List<int> file8(int type) => const [
      [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a],
      [0x47, 0x49, 0x46, 0x38, 0x39, 0x61],
      [0xff, 0xd8, 0xff],
      <int>[],
    ][type];
