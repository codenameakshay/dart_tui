import 'dart:io';
import 'dart:typed_data';

import 'bubbles/style.dart' show RgbColor;

/// The most pixels [decodePng] takes: 16 million, or 64 MB decoded.
const _maxPixels = 16 * 1024 * 1024;

/// Decodes a PNG file, or returns null when it is damaged, has more than 16
/// million pixels, or is interlaced (rare, and not worth the code).
DecodedPng? decodePng(Uint8List bytes) {
  try {
    return _decode(bytes);
  } on FormatException {
    return null;
  } on RangeError {
    return null; // Cut short.
  }
}

DecodedPng? _decode(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  final width = data.getUint32(16), height = data.getUint32(20);
  final depth = bytes[24], type = bytes[25];
  final channels =
      switch (type) { 0 || 3 => 1, 2 => 3, 4 => 2, 6 => 4, _ => 0 };
  if (channels == 0 ||
      !const [1, 2, 4, 8, 16].contains(depth) ||
      bytes[28] != 0 ||
      width == 0 ||
      height == 0 ||
      width * height > _maxPixels) {
    return null;
  }

  final stride = (width * channels * depth + 7) ~/ 8;
  final raw = _Inflated((stride + 1) * height);
  final inflate = ZLibDecoder().startChunkedConversion(raw);
  var palette = Uint8List(0), alpha = Uint8List(0);
  for (var at = 8; at < bytes.length;) {
    final length = data.getUint32(at);
    final body = Uint8List.sublistView(bytes, at + 8, at + 8 + length);
    switch (data.getUint32(at + 4)) {
      case 0x49444154: // IDAT
        inflate.add(body);
      case 0x504c5445: // PLTE
        palette = body;
      case 0x74524e53: // tRNS
        alpha = body;
      case 0x49454e44: // IEND
        at = bytes.length;
    }
    at += 12 + length;
  }
  inflate.close();
  if (raw.length != raw.bytes.length) return null;

  final pixels = raw.bytes;
  final step = (channels * depth + 7) ~/ 8; // The pixel to the left, in bytes.
  for (var y = 0; y < height; y++) {
    _unfilter(pixels, y * (stride + 1), stride, step, y == 0);
  }

  final max = (1 << depth) - 1;
  final rgba = Uint8List(width * height * 4);
  for (var y = 0, out = 0; y < height; y++) {
    final row = y * (stride + 1) + 1;
    // One sample as it is in the file; 16-bit ones lose their low byte.
    int sample(int index) => depth == 8
        ? pixels[row + index]
        : depth == 16
            ? pixels[row + index * 2]
            : (pixels[row + index * depth ~/ 8] >>
                    (8 - depth - index * depth % 8)) &
                max;
    for (var x = 0; x < width; x++, out += 4) {
      final first = sample(x * channels);
      rgba[out + 3] = 255;
      switch (type) {
        case 3:
          if (first * 3 + 3 > palette.length) {
            throw const FormatException('palette index out of range');
          }
          rgba.setRange(out, out + 3, palette, first * 3);
          if (first < alpha.length) rgba[out + 3] = alpha[first];
        case 0 || 4:
          final gray = depth < 8 ? first * 255 ~/ max : first;
          rgba.fillRange(out, out + 3, gray);
          if (type == 4) rgba[out + 3] = sample(x * 2 + 1);
        default:
          for (var c = 0; c < channels; c++) {
            rgba[out + c] = sample(x * channels + c);
          }
      }
    }
  }
  return DecodedPng._(width, height, rgba);
}

/// Undoes the filter of the row at [at], whose first byte names the filter.
void _unfilter(Uint8List data, int at, int stride, int step, bool isFirst) {
  final filter = data[at];
  if (filter > 4) throw const FormatException('unknown PNG filter');
  if (filter == 0) return;
  for (var i = 1; i <= stride; i++) {
    final left = i > step ? data[at + i - step] : 0;
    final up = isFirst ? 0 : data[at + i - stride - 1];
    final corner = isFirst || i <= step ? 0 : data[at + i - stride - 1 - step];
    data[at + i] += switch (filter) {
      1 => left,
      2 => up,
      3 => (left + up) >> 1,
      _ => _paeth(left, up, corner),
    };
  }
}

int _paeth(int left, int up, int corner) {
  final guess = left + up - corner;
  final a = (guess - left).abs();
  final b = (guess - up).abs();
  final c = (guess - corner).abs();
  return a <= b && a <= c ? left : (b <= c ? up : corner);
}

/// Collects inflated bytes, and stops a file that holds more than its header
/// says (a zip bomb).
final class _Inflated implements Sink<List<int>> {
  _Inflated(int size) : bytes = Uint8List(size);

  final Uint8List bytes;
  int length = 0;

  @override
  void add(List<int> data) {
    if (length + data.length > bytes.length) {
      throw const FormatException('more PNG data than the header says');
    }
    bytes.setAll(length, data);
    length += data.length;
  }

  @override
  void close() {}
}

/// The pixels of a PNG file.
final class DecodedPng {
  DecodedPng._(this.width, this.height, this.rgba);

  final int width, height;

  /// Red, green, blue and alpha, row by row.
  final Uint8List rgba;

  /// The average colour of each part of the picture in a grid of [columns] x
  /// [rows], row by row; null where it is more than half transparent.
  List<RgbColor?> scale(int columns, int rows) => [
        for (var y = 0; y < rows; y++)
          for (var x = 0; x < columns; x++)
            _average(
              x * width ~/ columns,
              (x + 1) * width ~/ columns,
              y * height ~/ rows,
              (y + 1) * height ~/ rows,
            ),
      ];

  RgbColor? _average(int left, int right, int top, int bottom) {
    if (right <= left) right = left + 1;
    if (bottom <= top) bottom = top + 1;
    var r = 0, g = 0, b = 0, a = 0;
    for (var y = top; y < bottom; y++) {
      for (var at = (y * width + left) * 4, x = left; x < right; x++, at += 4) {
        final alpha = rgba[at + 3];
        r += rgba[at] * alpha;
        g += rgba[at + 1] * alpha;
        b += rgba[at + 2] * alpha;
        a += alpha;
      }
    }
    if (a * 2 < (right - left) * (bottom - top) * 255) return null;
    return RgbColor(r ~/ a, g ~/ a, b ~/ a);
  }
}
