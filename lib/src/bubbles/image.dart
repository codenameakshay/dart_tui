import 'dart:io';
import 'dart:math' as math;

import '../cmd.dart';
import '../image.dart';
import '../model.dart';
import '../msg.dart';
import '../view.dart';
import 'style.dart';

export '../image.dart' show ImageProtocol, detectImageProtocol, printImage;

/// A picture in a full-screen or inline program.
///
/// ```dart
/// final image = ImageModel(
///   bytes: File('cover.png').readAsBytesSync(),
///   width: 30,
///   alt: 'Album cover',
/// );
/// ```
///
/// Run the command from [init], pass every message to [update], and put the
/// text of [view] in your own view. It is ordinary text: it can scroll in a
/// viewport, sit in a border and have a dialog drawn on top.
///
/// **What is drawn.** In kitty and Ghostty, the real picture. In other
/// terminals with 256 colours, blocks of two pixels per cell. In every other
/// case, a box with [alt] (or `image` when [alt] is empty): fewer colours,
/// `NO_COLOR` with blocks, a file that is not a PNG, or one that is damaged,
/// over 10 MiB, or over 10000 pixels wide or high. Blocks also need a picture
/// that is not interlaced and has at most 16,777,216 pixels. A PNG with
/// intact chunks but damaged pixel data or bad IHDR format fields can leave
/// an empty area in kitty and Ghostty. Nothing is thrown for a bad file.
///
/// **Size.** The picture keeps its shape and fits in [width] x [height] cells,
/// with a cell taken to be twice as high as it is wide. Use [resize] to change
/// it. A size of 0 or less gives an empty view.
///
/// **Colours.** A real picture is tied to the text colour of its cells. Do not
/// give those cells another foreground, for example with a "selected row"
/// style.
///
/// **Cleaning up.** Run [dispose] when the picture goes away. A program that
/// ends in the alternate screen removes the pictures that are left. An inline
/// program leaves its last view, with the picture, on the screen.
///
/// **Other screens.** A terminal keeps pictures per screen. After
/// [enterAltScreen] or [exitAltScreen], run [init] again. Run [dispose] before
/// you leave the alternate screen that way, or its pictures stay in memory.
///
/// **Plain mode.** Output that is not a terminal gets the box with [alt]. When
/// you force `withPlainMode()` on a terminal, pass [ImageProtocol.none]: the
/// protocol comes from the environment, which does not say that the mode is on.
///
/// **Tested terminals.** Real pictures were tested in Ghostty 1.4. For kitty
/// they follow its published protocol, and were not tested.
final class ImageModel extends Model {
  /// Creates a picture from [bytes], the contents of a PNG file.
  ///
  /// [protocol] forces how it is drawn. By default it is
  /// [detectImageProtocol], first for this process and then, from the first
  /// [EnvMsg], for the environment of the program. [ImageProtocol.iterm2]
  /// pictures do not survive a redraw, so they are drawn as half blocks.
  /// Pass [protocol] in tests, so that they do not depend on the terminal.
  ImageModel({
    required List<int> bytes,
    int width = 40,
    int? height,
    String alt = '',
    ImageProtocol? protocol,
    Style altStyle = const Style(),
  }) : this._(
          ImageSource(bytes),
          width,
          height,
          cleanAltText(alt),
          altStyle,
          protocol ?? detectImageProtocol(),
          protocol != null,
          Platform.environment,
          null,
        );

  ImageModel._(
    this._source,
    this.width,
    this.height,
    this.alt,
    this.altStyle,
    this.protocol,
    this._forced,
    this._environment,
    this._terminalName,
  );

  final ImageSource _source;

  /// The most columns to use. Defaults to 40.
  final int width;

  /// The most rows to use. Defaults to null: as many as the shape needs.
  final int? height;

  /// What the picture shows, on one line and without control characters.
  final String alt;

  /// Style of the text in the box that replaces a picture.
  final Style altStyle;

  /// How the picture is drawn.
  final ImageProtocol protocol;

  final bool _forced;
  final Map<String, String> _environment;
  final String? _terminalName;

  // The last half-block drawing and the colours it was made for.
  String? _blocks;
  ColorProfile? _blocksProfile;

  late final (int, int) _size = _source.fit(width, height);

  bool get _isKitty =>
      protocol == ImageProtocol.kitty && _source.supports(protocol);

  /// The columns and rows the view takes.
  (int, int) get size {
    if (width <= 0 || (height != null && height! <= 0)) return (0, 0);
    // No size in the file: a box with room for one line of text.
    return _size.$1 > 0 ? _size : (width, math.min(height ?? 3, 3));
  }

  /// Sends the picture to a terminal that keeps it; null in all others.
  @override
  Cmd? init() {
    final (columns, rows) = _size;
    if (!_isKitty || columns == 0) return null;
    return () {
      _source.isSent = true;
      return KittyImageMsg(_source.id, _source.kittyTransmit(columns, rows),
          keeps: true);
    };
  }

  /// Removes the picture from a terminal that keeps it; null in all others.
  /// To show this model again, run [init] again.
  Cmd? dispose() => _isKitty
      ? () {
          _source.isSent = false;
          return KittyImageMsg(_source.id, kittyDelete(_source.id),
              keeps: false);
        }
      : null;

  /// The same picture in at most [width] x [height] cells, and the command
  /// that tells the terminal. Run it, or the picture has the wrong size.
  (ImageModel, Cmd?) resize(int width, [int? height]) {
    final next = ImageModel._(_source, width, height, alt, altStyle, protocol,
        _forced, _environment, _terminalName);
    final (columns, rows) = next._size;
    if (!_isKitty || columns == 0 || next._size == _size) return (next, null);
    return (
      next,
      () {
        if (!_source.isSent) {
          _source.isSent = true;
          return KittyImageMsg(_source.id, _source.kittyTransmit(columns, rows),
              keeps: true);
        }
        return KittyImageMsg(_source.id, _source.kittyPlace(columns, rows),
            keeps: true);
      }
    );
  }

  /// Follows the program's environment ([EnvMsg]), and sends the picture again
  /// after a suspend ([ResumeMsg]).
  ///
  /// Also reads the terminal's own name, if you ask for it:
  ///
  /// ```dart
  /// Cmd? init() => batch([image.init(), requestCapability('TN')]);
  /// ```
  ///
  /// This finds kitty and Ghostty where the environment does not name them,
  /// such as over SSH with another `TERM`. The alt text or blocks show until
  /// the reply comes, and stay if none does. It is not sent for you, because an
  /// old terminal may print the question.
  @override
  (ImageModel, Cmd?) update(Msg msg) => switch (msg) {
        ResumeMsg() => (this, init()),
        EnvMsg(:final environment) when !_forced =>
          _use(_detect(environment, _terminalName), environment, _terminalName),
        CapabilityMsg(:final content)
            when !_forced && content.startsWith('TN=') =>
          _use(
            _detect(_environment, content.substring(3)),
            _environment,
            content.substring(3),
          ),
        _ => (this, null),
      };

  static ImageProtocol _detect(Map<String, String> env, String? terminalName) {
    final base = detectImageProtocol(environment: env);
    if (terminalName == null || base == ImageProtocol.kitty) return base;
    final term = (env['TERM'] ?? '').toLowerCase();
    if (env['TERM'] == 'dumb' ||
        term.startsWith('tmux') ||
        term.startsWith('screen')) {
      return base;
    }
    return detectImageProtocol(
              environment: {...env, 'TERM': terminalName},
            ) ==
            ImageProtocol.kitty
        ? ImageProtocol.kitty
        : base;
  }

  (ImageModel, Cmd?) _use(
      ImageProtocol next, Map<String, String> env, String? terminalName) {
    final model = ImageModel._(_source, width, height, alt, altStyle, next,
        _forced, env, terminalName);
    if (next == protocol) return (model, null);
    if (next == ImageProtocol.kitty) return (model, model.init());
    if (protocol == ImageProtocol.kitty && _source.isSent) {
      return (model, dispose());
    }
    return (model, null);
  }

  @override
  View view() {
    final (columns, rows) = size;
    if (columns == 0) return newView('');
    if (_isKitty) return newView(_source.kittyCells(columns, rows));
    if (protocol != ImageProtocol.none &&
        protocol != ImageProtocol.kitty &&
        _source.supports(ImageProtocol.halfBlocks)) {
      final profile = Style.defaultProfile;
      if (_blocksProfile != profile) {
        _blocksProfile = profile;
        _blocks = _source.halfBlocks(columns, rows, profile);
      }
      if (_blocks case final blocks?) return newView(blocks);
    }
    return newView(_altBox(columns, rows));
  }

  String _altBox(int columns, int rows) {
    final text = alt.isEmpty ? 'image' : alt;
    if (columns < 5 || rows < 3) {
      return _center(columns, rows, _styleLine('[$text]', columns));
    }
    final lines = Style(width: columns - 4, wordWrap: true)
        .render(text)
        .split('\n')
        .take(rows - 2)
        .map((line) => _styleLine(line.trimRight(), columns - 4))
        .join('\n');
    return const Style(border: Border.rounded)
        .render(_center(columns - 2, rows - 2, lines));
  }

  String _styleLine(String text, int maxWidth) => truncate(
      altStyle
          .withInline(true)
          .render(truncate(text, maxWidth))
          .replaceAll('\n', ' '),
      maxWidth);

  // Vertical first: it adds empty rows, which the horizontal step fills.
  static String _center(int width, int height, String text) => placeHorizontal(
      width, Align.center, placeVertical(height, AlignVertical.middle, text));
}
