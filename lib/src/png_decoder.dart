import 'dart:io';
import 'dart:typed_data';

import 'bubbles/style.dart' show RgbColor;

/// The most pixels [decodePng] takes: 16 million, or 64 MB decoded.
const _maxPixels = 16 * 1024 * 1024;
const _pngSignature = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];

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
  if (bytes.length < 33) return null;
  for (var i = 0; i < _pngSignature.length; i++) {
    if (bytes[i] != _pngSignature[i]) return null;
  }
  final data = ByteData.sublistView(bytes);
  if (data.getUint32(8) != 13 || data.getUint32(12) != 0x49484452) return null;

  final width = data.getUint32(16), height = data.getUint32(20);
  final depth = bytes[24], type = bytes[25];
  final channels =
      switch (type) { 0 || 3 => 1, 2 => 3, 4 => 2, 6 => 4, _ => 0 };
  final validDepth = switch (type) {
    0 => const [1, 2, 4, 8, 16].contains(depth),
    3 => const [1, 2, 4, 8].contains(depth),
    2 || 4 || 6 => depth == 8 || depth == 16,
    _ => false,
  };
  if (channels == 0 ||
      !validDepth ||
      bytes[26] != 0 ||
      bytes[27] != 0 ||
      bytes[28] != 0 ||
      width == 0 ||
      height == 0 ||
      width > _maxPixels ||
      height > _maxPixels ||
      width > _maxPixels ~/ height) {
    return null;
  }

  final stride = (width * channels * depth + 7) ~/ 8;
  final raw = _Inflated((stride + 1) * height);
  final inflate = ZLibDecoder().startChunkedConversion(raw);
  var palette = Uint8List(0), alpha = Uint8List(0);
  var at = 8;
  var sawEnd = false;
  while (at < bytes.length) {
    if (at + 12 > bytes.length) return null;
    final length = data.getUint32(at);
    if (at + 12 + length > bytes.length) return null;
    final chunkType = data.getUint32(at + 4);
    final body = Uint8List.sublistView(bytes, at + 8, at + 8 + length);
    switch (chunkType) {
      case 0x49444154: // IDAT
        inflate.add(body);
      case 0x504c5445: // PLTE
        if (length == 0 || length % 3 != 0 || length > 768) return null;
        palette = body;
      case 0x74524e53: // tRNS
        alpha = body;
      case 0x49454e44: // IEND
        if (length != 0) return null;
        sawEnd = true;
    }
    if (sawEnd) break;
    at += 12 + length;
  }
  if (!sawEnd) return null;
  inflate.close();
  if (raw.length != raw.limit) return null;

  final pixels = raw.takeBytes();
  final step = (channels * depth + 7) ~/ 8; // The pixel to the left, in bytes.
  for (var y = 0; y < height; y++) {
    _unfilter(pixels, y * (stride + 1), stride, step, y == 0);
  }

  final max = (1 << depth) - 1;
  final trGray =
      type == 0 && alpha.length == 2 ? (alpha[0] << 8) | alpha[1] : -1;
  final hasTrRgb = type == 2 && alpha.length == 6;
  final trR = hasTrRgb ? (alpha[0] << 8) | alpha[1] : -1;
  final trG = hasTrRgb ? (alpha[2] << 8) | alpha[3] : -1;
  final trB = hasTrRgb ? (alpha[4] << 8) | alpha[5] : -1;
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
    int rawSample(int index) => depth == 16
        ? (pixels[row + index * 2] << 8) | pixels[row + index * 2 + 1]
        : sample(index);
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
          if (type == 0 && trGray >= 0 && rawSample(x) == trGray) {
            rgba[out + 3] = 0;
          }
        default:
          for (var c = 0; c < channels; c++) {
            rgba[out + c] = sample(x * channels + c);
          }
          if (hasTrRgb &&
              rawSample(x * 3) == trR &&
              rawSample(x * 3 + 1) == trG &&
              rawSample(x * 3 + 2) == trB) {
            rgba[out + 3] = 0;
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
  _Inflated(this.limit);

  final int limit;
  final BytesBuilder _buffer = BytesBuilder(copy: false);
  int length = 0;

  @override
  void add(List<int> data) {
    if (length + data.length > limit) {
      throw const FormatException('more PNG data than the header says');
    }
    _buffer.add(data);
    length += data.length;
  }

  Uint8List takeBytes() => _buffer.takeBytes();

  @override
  void close() {}
}

/// The pixels of a PNG file.
final class DecodedPng {
  DecodedPng._(this.width, this.height, this.rgba);

  /// The size in pixels.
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
