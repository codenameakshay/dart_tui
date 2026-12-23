import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:characters/characters.dart';

import 'bubbles/style.dart';
import 'color_detect.dart';
import 'grapheme_width.dart';
import 'msg.dart' show ColorProfile, Msg;
import 'png_decoder.dart';
import 'terminal_control.dart';

/// How an image is drawn. See [detectImageProtocol].
enum ImageProtocol {
  /// No picture: the alt text.
  none,

  /// Two pixels per cell, drawn with `▀`, `▄` and colours. PNG only. Works in
  /// any terminal with 256 colours, and everywhere text works.
  halfBlocks,

  /// The Kitty graphics protocol with Unicode placeholders: Ghostty (tested)
  /// and kitty 0.28 or newer (from its documentation). PNG only.
  kitty,

  /// iTerm2's inline images (OSC 1337): iTerm2 and WezTerm, both from their
  /// documentation or source and not tested. PNG, JPEG and GIF.
  /// Only for [printImage]: such a picture does not survive a redraw.
  iterm2,
}

/// Picks the [ImageProtocol] for the terminal from environment variables.
///
/// [environment] defaults to [Platform.environment] and [isTerminal] to
/// whether stdout is a terminal. Nothing is sent to the terminal.
///
/// The rules, first match wins:
///
/// 1. Output that is not a terminal, or `TERM=dumb`, gives
///    [ImageProtocol.none].
/// 2. `DART_TUI_IMAGES` set to `kitty`, `iterm2`, `blocks` or `none` (also
///    `off`, `0`, `false`) gives that one. Use it for a terminal that is not
///    in this list, such as VS Code with `terminal.integrated.enableImages` on
///    (`iterm2`; the setting is off by default and a program cannot see it).
///    `blocks` still gives [ImageProtocol.halfBlocks], but drawing it needs
///    256 colours or more; with fewer, the alt text shows instead.
/// 3. `DART_TUI_ACCESSIBLE` or `ACCESSIBLE` (any value other than empty, `0`
///    or `false`) gives [ImageProtocol.none].
/// 4. Outside tmux, screen and Zellij, which do not pass images on: a `TERM`
///    with `kitty` or `ghostty` in it, or `TERM_PROGRAM=ghostty`, gives
///    [ImageProtocol.kitty]. A `TERM` with `wezterm` in it,
///    `TERM_PROGRAM=WezTerm` or `iTerm.app`, or `LC_TERMINAL=iTerm2`, gives
///    [ImageProtocol.iterm2].
/// 5. At least 256 colours (see [detectColorProfile]) gives
///    [ImageProtocol.halfBlocks].
/// 6. Anything else gives [ImageProtocol.none].
///
/// So a terminal that is not known never gets picture data. SSH passes on
/// `TERM`, which is enough for kitty and Ghostty unless it was changed: see
/// `ImageModel.update` for how to ask the terminal.
///
/// `NO_COLOR` turns off half blocks, which are coloured text, but not the
/// other two.
ImageProtocol detectImageProtocol({
  Map<String, String>? environment,
  bool? isTerminal,
}) {
  final env = environment ?? Platform.environment;
  final terminal = isTerminal ?? stdoutIsTerminal();
  if (isPlainOutput(env, terminal)) return ImageProtocol.none;
  switch (env['DART_TUI_IMAGES']?.trim().toLowerCase()) {
    case 'kitty':
      return ImageProtocol.kitty;
    case 'iterm2':
      return ImageProtocol.iterm2;
    case 'blocks':
      return ImageProtocol.halfBlocks;
    case 'none' || 'off' || '0' || 'false':
      return ImageProtocol.none;
  }
  bool isSet(String name) => (env[name] ?? '').isNotEmpty;
  bool isOn(String name) {
    final v = env[name]?.trim().toLowerCase() ?? '';
    return v.isNotEmpty && v != '0' && v != 'false';
  }

  if (isOn('DART_TUI_ACCESSIBLE') || isOn('ACCESSIBLE')) {
    return ImageProtocol.none;
  }
  final term = (env['TERM'] ?? '').toLowerCase();
  final program = env['TERM_PROGRAM'] ?? '';
  final multiplexed = isSet('TMUX') ||
      isSet('STY') ||
      isSet('ZELLIJ') ||
      isSet('ZELLIJ_SESSION_NAME') ||
      program == 'tmux' ||
      term.startsWith('tmux') ||
      term.startsWith('screen');
  if (!multiplexed) {
    if (term.contains('kitty') ||
        term.contains('ghostty') ||
        program == 'ghostty') {
      return ImageProtocol.kitty;
    }
    if (program == 'iTerm.app' ||
        program == 'WezTerm' ||
        term.contains('wezterm') ||
        env['LC_TERMINAL'] == 'iTerm2') {
      return ImageProtocol.iterm2;
    }
  }
  final colors = detectColorProfile(environment: env, isTerminal: terminal);
  return colors.index >= ColorProfile.ansi256.index
      ? ImageProtocol.halfBlocks
      : ImageProtocol.none;
}

/// Prints a picture at the cursor, for command-line programs.
///
/// ```dart
/// printImage(File('cover.png').readAsBytesSync(), width: 30, alt: 'Cover');
/// ```
///
/// [bytes] is a PNG, JPEG or GIF file. The picture keeps its shape and fits in
/// [width] columns (default 40, and never more than the terminal's) and, when
/// given, in [height] rows. A cell is taken to be twice as high as it is wide.
/// [alt] says what the picture shows: control characters and bidirectional
/// controls are removed from it, and runs of whitespace become one space.
///
/// [protocol] defaults to [detectImageProtocol]. Output that is not a terminal,
/// or `TERM=dumb`, gets the line `[image: alt]` (or `[image]` when [alt] is
/// empty), whatever [protocol] is. So does a size of 0 or less, or a terminal
/// that cannot show this file. Kitty and half blocks take only PNG, and half
/// blocks also refuse interlaced PNGs and PNGs over 16,777,216 pixels. A file
/// that is over 10 MiB, over 10000 pixels wide or high, lacks a valid header
/// (or, for PNG, is cut short or lacks an IHDR, IDAT or IEND chunk) is never
/// sent, and gets the alt text.
///
/// A PNG with intact chunks but damaged pixel data or bad IHDR format fields
/// is sent as it is to kitty and iTerm2, and a JPEG or GIF cut short or
/// damaged after its size header is sent as it is to iTerm2; the terminal may
/// show nothing for it. Half blocks decode PNGs themselves, so for them the
/// alt text shows when the data cannot be decoded (a broken zlib stream, a
/// bad filter byte, bad IHDR or palette data, or rows that do not match the
/// size), and the picture shows the wrong pixels when it can.
///
/// The picture stays in the scrollback. In a program use `ImageModel`.
void printImage(
  List<int> bytes, {
  int width = 40,
  int? height,
  String alt = '',
  ImageProtocol? protocol,
}) =>
    writeImage(stdout, bytes,
        width: width, height: height, alt: alt, protocol: protocol);

/// Internal: writes [printImage]'s output to [out].
void writeImage(
  StringSink out,
  List<int> bytes, {
  int width = 40,
  int? height,
  String alt = '',
  ImageProtocol? protocol,
  Map<String, String>? environment,
  bool? isTerminal,
  int? terminalColumns,
}) {
  final env = environment ?? Platform.environment;
  final terminal = isTerminal ?? stdoutIsTerminal();
  final plain = isPlainOutput(env, terminal);
  final columns = terminalColumns ?? _stdoutTerminalColumns();
  out.write(encodeImage(
    ImageSource(bytes),
    width: columns > 0 ? math.min(width, columns) : width,
    height: height,
    alt: alt,
    protocol: plain
        ? ImageProtocol.none
        : protocol ?? detectImageProtocol(environment: env, isTerminal: true),
    profile: detectColorProfile(environment: env, isTerminal: terminal),
  ));
}

int _stdoutTerminalColumns() {
  try {
    return stdout.hasTerminal ? stdout.terminalColumns : 0;
  } on StdoutException {
    return 0;
  }
}

/// Internal: what [printImage] writes.
String encodeImage(
  ImageSource source, {
  required int width,
  int? height,
  required String alt,
  required ImageProtocol protocol,
  required ColorProfile profile,
}) {
  final (columns, rows) = source.fit(width, height);
  if (columns > 0 && source.supports(protocol)) {
    switch (protocol) {
      case ImageProtocol.kitty:
        return '${source.kittyTransmit(columns, rows)}'
            '${source.kittyCells(columns, rows)}\n';
      case ImageProtocol.iterm2:
        return '\x1b]1337;File=inline=1;size=${source.bytes.length};'
            'width=$columns;height=$rows;preserveAspectRatio=1:'
            '${base64Encode(source.bytes)}\x07\n';
      case ImageProtocol.halfBlocks:
        final blocks = source.halfBlocks(columns, rows, profile);
        if (blocks != null) return '$blocks\n';
      case ImageProtocol.none:
    }
  }
  final text = cleanAltText(alt);
  return text.isEmpty ? '[image]\n' : '[image: $text]\n';
}

final _bidiControls = RegExp(r'[\u061c\u200e\u200f\u202a-\u202e\u2066-\u2069]');

/// Internal: [alt] on one line, without control characters.
String cleanAltText(String alt) {
  final cleaned = sanitizeOscText(alt.replaceAll(RegExp(r'\s+'), ' '))
      .replaceAll(_bidiControls, '');
  if (!cleaned.contains('\ufe0f')) return cleaned.trim();
  final out = StringBuffer();
  for (final grapheme in cleaned.characters) {
    if (grapheme.contains('\ufe0f') &&
        (grapheme.startsWith(' ') || graphemeWidth(grapheme) == 0)) {
      out.write(grapheme.replaceAll('\ufe0f', ''));
    } else {
      out.write(grapheme);
    }
  }
  return out.toString().trim();
}

const _maxBytes = 10 * 1024 * 1024;
const _maxPixels = 10000; // Per side; kitty and Ghostty refuse more.
final _random = math.Random();

/// Internal: an image file, its size, and its forms for the terminal.
final class ImageSource {
  /// Reads the type and size from [bytes]. A file over 10 MiB is stored as
  /// empty; one with a broken header or broken PNG chunks is treated as
  /// unreadable.
  ImageSource(List<int> bytes)
      : bytes = bytes.length > _maxBytes
            ? Uint8List(0)
            : Uint8List.fromList(bytes) {
    _info = this.bytes.isEmpty ? null : _readInfo(this.bytes);
  }

  /// The file's bytes, or none when the file is over 10 MiB.
  final Uint8List bytes;
  late final ({bool png, int width, int height})? _info;

  /// The Kitty image id, in the 24 bits a foreground colour holds. Ids are
  /// shared by all programs in a terminal, so it is random.
  final int id = _random.nextInt(0xffffff) + 1;

  /// Whether a program was asked to send the file, so that a new size does not
  /// need the file again.
  bool isSent = false;

  late final DecodedPng? _pixels = decodePng(bytes);

  /// Whether this file can be sent with [protocol]. Half blocks also need the
  /// pixels to decode, which [halfBlocks] checks.
  bool supports(ImageProtocol protocol) => switch (protocol) {
        ImageProtocol.none => false,
        ImageProtocol.iterm2 => _info != null,
        _ => _info?.png ?? false,
      };

  /// The largest size in cells with this shape in [width] x [height], or
  /// (0, 0) for no room or an unreadable file.
  (int, int) fit(int width, int? height) {
    final info = _info;
    if (info == null || width <= 0 || (height != null && height <= 0)) {
      return (0, 0);
    }
    final maxRows = math.min(height ?? kittyMaxCells, kittyMaxCells);
    var columns = math.min(width, kittyMaxCells);
    var rows = (columns * info.height / info.width / 2).round();
    if (rows > maxRows) {
      rows = maxRows;
      columns = (rows * 2 * info.width / info.height).round().clamp(1, columns);
    }
    return (columns, math.max(rows, 1));
  }

  /// Sends the file and makes the placement that [kittyCells] shows.
  String kittyTransmit(int columns, int rows) {
    final data = base64Encode(bytes);
    final out = StringBuffer();
    for (var i = 0; i < data.length; i += 4096) {
      final end = math.min(i + 4096, data.length);
      final more = end < data.length ? 1 : 0;
      out
        ..write('\x1b_G')
        ..write(i == 0
            ? 'a=T,U=1,f=100,i=$id,p=1,c=$columns,r=$rows,q=2,m=$more'
            : 'q=2,m=$more')
        ..write(';')
        ..write(data.substring(i, end))
        ..write('\x1b\\');
    }
    return out.toString();
  }

  /// Changes the size of the placement of an image that was sent before.
  String kittyPlace(int columns, int rows) =>
      '\x1b_Ga=p,U=1,i=$id,p=1,c=$columns,r=$rows,q=2\x1b\\';

  /// The text cells that the terminal replaces with the picture. Each cell
  /// names its own row and column, so it can be moved, cut or redrawn alone.
  String kittyCells(int columns, int rows) {
    final color = '\x1b[38;2;${id >> 16};${(id >> 8) & 0xff};${id & 0xff}m';
    return [
      for (var row = 0; row < rows; row++)
        '$color${[
          for (var column = 0; column < columns; column++)
            String.fromCharCodes(
                [0x10eeee, _diacritics[row], _diacritics[column]]),
        ].join()}\x1b[0m',
    ].join('\n');
  }

  /// The picture as `▀` and `▄` cells, or null when the size is not positive,
  /// [profile] has fewer than 256 colours, or the file cannot be decoded.
  String? halfBlocks(int columns, int rows, ColorProfile profile) {
    if (columns <= 0 ||
        rows <= 0 ||
        !supports(ImageProtocol.halfBlocks) ||
        profile.index < ColorProfile.ansi256.index) {
      return null;
    }
    final pixels = _pixels;
    if (pixels == null) return null;
    final colors = pixels.scale(columns, rows * 2);
    final style = Style(profile: profile);
    final lines = <String>[];
    for (var row = 0; row < rows; row++) {
      final line = StringBuffer();
      for (var start = 0; start < columns;) {
        final top = colors[row * 2 * columns + start];
        final bottom = colors[(row * 2 + 1) * columns + start];
        var end = start + 1;
        while (end < columns &&
            colors[row * 2 * columns + end] == top &&
            colors[(row * 2 + 1) * columns + end] == bottom) {
          end++;
        }
        line.write(switch ((top, bottom)) {
          (null, null) => ' ' * (end - start),
          (null, final low?) =>
            style.copyWith(foregroundRgb: low).render('▄' * (end - start)),
          (final high?, final low) => style
              .copyWith(foregroundRgb: high, backgroundRgb: low)
              .render('▀' * (end - start)),
        });
        start = end;
      }
      lines.add(line.toString());
    }
    return lines.join('\n');
  }
}

/// Internal: tells the program to send [sequence] to the terminal, and whether
/// the terminal keeps the picture [id] after it. The program removes pictures
/// that are left when it leaves the alternate screen.
final class KittyImageMsg extends Msg {
  /// Creates a message that writes [sequence] for the picture [id].
  KittyImageMsg(this.id, this.sequence, {required this.keeps});

  /// The Kitty image id that [sequence] transmits or removes.
  final int id;

  /// The escape sequence to write to the terminal.
  final String sequence;

  /// Whether the picture stays after [sequence]. When true, the program
  /// removes it when it leaves the alternate screen. When false, [sequence]
  /// has just removed it.
  final bool keeps;
}

/// Internal: removes the image [id] and its data from the terminal.
String kittyDelete(int id) => '\x1b_Ga=d,d=I,i=$id,q=2\x1b\\';

/// The type and size from the file's header, or null when it is not a PNG,
/// JPEG or GIF, is cut short, or is too large to send.
({bool png, int width, int height})? _readInfo(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  final ({bool png, int width, int height})? info;
  try {
    info = switch (bytes) {
      [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, ...] => _pngInfo(data),
      [0x47, 0x49, 0x46, 0x38, 0x37 || 0x39, 0x61, ...] => (
          png: false,
          width: data.getUint16(6, Endian.little),
          height: data.getUint16(8, Endian.little),
        ),
      [0xff, 0xd8, ...] => _jpegInfo(data),
      _ => null,
    };
  } on RangeError {
    return null; // Cut short.
  }
  if (info == null ||
      info.width < 1 ||
      info.height < 1 ||
      info.width > _maxPixels ||
      info.height > _maxPixels) {
    return null;
  }
  return info;
}

/// Walks all chunks, so that a file that was cut short is refused.
({bool png, int width, int height})? _pngInfo(ByteData data) {
  const idat = 0x49444154, iend = 0x49454e44, ihdr = 0x49484452;
  if (data.getUint32(8) != 13 || data.getUint32(12) != ihdr) return null;
  var hasPixels = false;
  for (var at = 8;;) {
    final length = data.getUint32(at);
    final type = data.getUint32(at + 4);
    if (type == idat) hasPixels = true;
    if (type == iend) {
      if (length != 0) return null;
      data.getUint32(at + 8); // Its checksum must be there too.
      if (!hasPixels) return null;
      return (png: true, width: data.getUint32(16), height: data.getUint32(20));
    }
    at += 12 + length;
  }
}

/// Finds the frame header (SOF), which holds the size.
({bool png, int width, int height})? _jpegInfo(ByteData data) {
  for (var at = 2;;) {
    if (data.getUint8(at) != 0xff) return null;
    final marker = data.getUint8(at + 1);
    if (marker == 0xff) {
      at++; // Fill byte.
      continue;
    }
    if (marker == 0x00) return null;
    if (marker == 0x01 || (marker >= 0xd0 && marker <= 0xd8)) {
      at += 2;
      continue;
    }
    // C4, C8 and CC are tables, not frame headers.
    if (marker >= 0xc0 &&
        marker <= 0xcf &&
        marker != 0xc4 &&
        marker != 0xc8 &&
        marker != 0xcc) {
      final length = data.getUint16(at + 2);
      if (length < 8 || at + 2 + length > data.lengthInBytes) return null;
      return (
        png: false,
        width: data.getUint16(at + 7),
        height: data.getUint16(at + 5),
      );
    }
    if (marker == 0xd9 || marker == 0xda) return null;
    final length = data.getUint16(at + 2);
    if (length < 2) return null;
    at += 2 + length;
  }
}

/// Internal: the most rows or columns a placeholder can name.
final int kittyMaxCells = _diacritics.length;

/// The combining characters that number rows and columns, in order. From
/// kitty's rowcolumn-diacritics.txt.
const _diacritics = <int>[
  // Combining class 230, from Unicode 6.0.0.
  0x305, 0x30d, 0x30e, 0x310, 0x312, 0x33d, 0x33e, 0x33f, 0x346,
  0x34a, 0x34b, 0x34c, 0x350, 0x351, 0x352, 0x357, 0x35b, 0x363,
  0x364, 0x365, 0x366, 0x367, 0x368, 0x369, 0x36a, 0x36b, 0x36c,
  0x36d, 0x36e, 0x36f, 0x483, 0x484, 0x485, 0x486, 0x487, 0x592,
  0x593, 0x594, 0x595, 0x597, 0x598, 0x599, 0x59c, 0x59d, 0x59e,
  0x59f, 0x5a0, 0x5a1, 0x5a8, 0x5a9, 0x5ab, 0x5ac, 0x5af, 0x5c4,
  0x610, 0x611, 0x612, 0x613, 0x614, 0x615, 0x616, 0x617, 0x657,
  0x658, 0x659, 0x65a, 0x65b, 0x65d, 0x65e, 0x6d6, 0x6d7, 0x6d8,
  0x6d9, 0x6da, 0x6db, 0x6dc, 0x6df, 0x6e0, 0x6e1, 0x6e2, 0x6e4,
  0x6e7, 0x6e8, 0x6eb, 0x6ec, 0x730, 0x732, 0x733, 0x735, 0x736,
  0x73a, 0x73d, 0x73f, 0x740, 0x741, 0x743, 0x745, 0x747, 0x749,
  0x74a, 0x7eb, 0x7ec, 0x7ed, 0x7ee, 0x7ef, 0x7f0, 0x7f1, 0x7f3,
  0x816, 0x817, 0x818, 0x819, 0x81b, 0x81c, 0x81d, 0x81e, 0x81f,
  0x820, 0x821, 0x822, 0x823, 0x825, 0x826, 0x827, 0x829, 0x82a,
  0x82b, 0x82c, 0x82d, 0x951, 0x953, 0x954, 0xf82, 0xf83, 0xf86,
  0xf87, 0x135d, 0x135e, 0x135f, 0x17dd, 0x193a, 0x1a17, 0x1a75, 0x1a76,
  0x1a77, 0x1a78, 0x1a79, 0x1a7a, 0x1a7b, 0x1a7c, 0x1b6b, 0x1b6d, 0x1b6e,
  0x1b6f, 0x1b70, 0x1b71, 0x1b72, 0x1b73, 0x1cd0, 0x1cd1, 0x1cd2, 0x1cda,
  0x1cdb, 0x1ce0, 0x1dc0, 0x1dc1, 0x1dc3, 0x1dc4, 0x1dc5, 0x1dc6, 0x1dc7,
  0x1dc8, 0x1dc9, 0x1dcb, 0x1dcc, 0x1dd1, 0x1dd2, 0x1dd3, 0x1dd4, 0x1dd5,
  0x1dd6, 0x1dd7, 0x1dd8, 0x1dd9, 0x1dda, 0x1ddb, 0x1ddc, 0x1ddd, 0x1dde,
  0x1ddf, 0x1de0, 0x1de1, 0x1de2, 0x1de3, 0x1de4, 0x1de5, 0x1de6, 0x1dfe,
  0x20d0, 0x20d1, 0x20d4, 0x20d5, 0x20d6, 0x20d7, 0x20db, 0x20dc, 0x20e1,
  0x20e7, 0x20e9, 0x20f0, 0x2cef, 0x2cf0, 0x2cf1, 0x2de0, 0x2de1, 0x2de2,
  0x2de3, 0x2de4, 0x2de5, 0x2de6, 0x2de7, 0x2de8, 0x2de9, 0x2dea, 0x2deb,
  0x2dec, 0x2ded, 0x2dee, 0x2def, 0x2df0, 0x2df1, 0x2df2, 0x2df3, 0x2df4,
  0x2df5, 0x2df6, 0x2df7, 0x2df8, 0x2df9, 0x2dfa, 0x2dfb, 0x2dfc, 0x2dfd,
  0x2dfe, 0x2dff, 0xa66f, 0xa67c, 0xa67d, 0xa6f0, 0xa6f1, 0xa8e0, 0xa8e1,
  0xa8e2, 0xa8e3, 0xa8e4, 0xa8e5, 0xa8e6, 0xa8e7, 0xa8e8, 0xa8e9, 0xa8ea,
  0xa8eb, 0xa8ec, 0xa8ed, 0xa8ee, 0xa8ef, 0xa8f0, 0xa8f1, 0xaab0, 0xaab2,
  0xaab3, 0xaab7, 0xaab8, 0xaabe, 0xaabf, 0xaac1, 0xfe20, 0xfe21, 0xfe22,
  0xfe23, 0xfe24, 0xfe25, 0xfe26, 0x10a0f, 0x10a38, 0x1d185, 0x1d186, 0x1d187,
  0x1d188, 0x1d189, 0x1d1aa, 0x1d1ab, 0x1d1ac, 0x1d1ad, 0x1d242, 0x1d243,
  0x1d244,
];
