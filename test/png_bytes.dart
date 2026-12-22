import 'dart:io';
import 'dart:typed_data';

/// Builds a PNG file from its filtered rows ([packed] when they are already
/// compressed). RGB with 8 bits by default. Checksums are left at zero: this
/// package does not check them.
Uint8List pngFile(
  int width,
  int height,
  List<int> rows, {
  int type = 2,
  int depth = 8,
  int interlace = 0,
  bool packed = false,
  List<int>? palette,
  List<int>? alpha,
}) {
  List<int> uint32(int value) =>
      [value >> 24 & 255, value >> 16 & 255, value >> 8 & 255, value & 255];
  List<int> chunk(String name, List<int> data) =>
      [...uint32(data.length), ...name.codeUnits, ...data, 0, 0, 0, 0];
  return Uint8List.fromList([
    ...[0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a],
    ...chunk('IHDR',
        [...uint32(width), ...uint32(height), depth, type, 0, 0, interlace]),
    if (palette != null) ...chunk('PLTE', palette),
    if (alpha != null) ...chunk('tRNS', alpha),
    ...chunk('IDAT', packed ? rows : zlib.encode(rows)),
    ...chunk('IEND', const []),
  ]);
}

/// A PNG in one colour.
Uint8List solidPng(int width, int height, List<int> rgb) =>
    pngFile(width, height, [
      for (var y = 0; y < height; y++) ...[
        0,
        for (var x = 0; x < width; x++) ...rgb,
      ],
    ]);
