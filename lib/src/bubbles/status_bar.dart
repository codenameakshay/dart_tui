import 'dart:math' as math;

import '../ansi_state.dart';
import '../cmd.dart';
import '../model.dart';
import '../msg.dart';
import '../view.dart';
import 'help.dart';
import 'style.dart';

/// Style configuration for [StatusBarModel].
///
/// Only colours and text attributes apply; layout fields (padding, borders,
/// margins, sizes, alignment, word wrap), transforms, hyperlinks, tab width
/// and space-skipping underline/strikethrough options are ignored.
final class StatusBarStyles {
  /// Styles of the bar. Each defaults to no styling; [dark] and [light] have
  /// colours.
  const StatusBarStyles({
    this.bar = const Style(),
    this.left = const Style(),
    this.center = const Style(),
    this.right = const Style(),
    this.hints = const HelpStyles(),
  });

  /// [dark] when [isDark] is true, otherwise [light].
  factory StatusBarStyles.forDarkBackground(bool isDark) =>
      isDark ? dark : light;

  /// [dark] or [light], by whether the background colour [rgb] (`0xRRGGBB`) is
  /// dark.
  factory StatusBarStyles.forBackground(int rgb) =>
      StatusBarStyles.forDarkBackground(isDarkRgb(rgb));

  /// Applied to the whole row. The other styles are added to this one.
  final Style bar;

  /// Applied to [StatusBarModel.left].
  final Style left;

  /// Applied to [StatusBarModel.center].
  final Style center;

  /// Applied to [StatusBarModel.right].
  final Style right;

  /// Applied to [StatusBarModel.hints]: `key`, `description`, and `separator`
  /// for the dot between two hints.
  final HelpStyles hints;

  /// Colours for a dark terminal background, in Catppuccin Mocha.
  static const StatusBarStyles dark = StatusBarStyles(
    bar: Style(
      foregroundRgb: RgbColor(205, 214, 244), // Text
      backgroundRgb: RgbColor(49, 50, 68), // Surface0
    ),
    left: Style(isBold: true),
    // Like HelpStyles.dark, but at 16 colours the bar is blue, and the grey of
    // its description is hard to read there.
    hints: HelpStyles(
      title: Style(foregroundRgb: RgbColor(203, 166, 247), isBold: true),
      key: Style(foregroundRgb: RgbColor(203, 166, 247), isBold: true),
      description: Style(foregroundRgb: RgbColor(166, 173, 200)),
      separator: Style(foregroundRgb: RgbColor(88, 91, 112)),
    ),
  );

  /// Colours for a light terminal background, in Catppuccin Latte.
  static const StatusBarStyles light = StatusBarStyles(
    bar: Style(
      foregroundRgb: RgbColor(76, 79, 105),
      foregroundComplete: CompleteColor(ansi: 0),
      backgroundRgb: RgbColor(204, 208, 218),
    ),
    left: Style(isBold: true),
    hints: HelpStyles.light,
  );

  /// Defaults remain optimized for dark terminal backgrounds.
  static const StatusBarStyles defaults = dark;
}

/// One row with a [left], [center] and [right] part, and key [hints].
///
/// ```dart
/// CellLayout(
///   size: const LayoutSize.fixed(1),
///   (w, h) => StatusBarModel(
///     left: 'notes.md',
///     right: '12:4',
///     hints: HelpModel.fromKeyMap(keys).entries,
///   ).render(w),
/// )
/// ```
///
/// The row is always exactly as wide as asked. [center] is in the middle of
/// the row, or as near to it as the other parts allow. [hints] are written
/// before [right].
///
/// **When space is short**, this gives way first:
///
/// 1. [hints], the last one first; a hint is shown whole or not at all;
/// 2. [center], then [right], then [left]: each is cut with a `…`, and gone
///    when fewer than 2 cells are left for it.
///
/// Parts and [hints] can have styling and `markZone` zones of their own. Line
/// breaks and tabs in parts or [hints] become spaces, and other control
/// characters are dropped.
///
/// In plain mode it is one line of text, like any other view.
final class StatusBarModel extends Model {
  /// A status row with the texts [left], [center] and [right], the [hints],
  /// and a row [width] cells wide (default 80).
  StatusBarModel({
    this.left = '',
    this.center = '',
    this.right = '',
    this.hints = const [],
    this.width = 80,
    this.styles = StatusBarStyles.defaults,
  });

  /// The text at the left end. Default empty.
  final String left;

  /// The text in the middle of the row. Default empty.
  final String center;

  /// The text at the right end, after the [hints]. Default empty.
  final String right;

  /// Keys to show, most important first. [HelpModel.fromKeyMap] has the
  /// `entries` of a `KeyMap`. Default none.
  final List<HelpEntry> hints;

  /// The width of [view] in cells. Default 80.
  final int width;

  /// Default [StatusBarStyles.defaults].
  final StatusBarStyles styles;

  @override
  (Model, Cmd?) update(Msg msg) => (this, null);

  @override
  View view() => newView(render(width));

  /// The row, exactly [width] cells wide; empty when [width] is 0 or less.
  String render(int width) {
    if (width <= 0) return '';
    var used = 0;
    var overflowed = false;
    // Parts are placed from the most to the least important one, with an empty
    // cell between neighbours.
    int room() => width - used - (used > 0 ? 1 : 0);
    void take(int cells) {
      if (cells > 0) used = width - room() + cells;
    }

    String part(String text) {
      if (overflowed) return '';
      final line = _sanitize(text);
      final lineWidth = getWidth(line);
      if (lineWidth == 0) return '';
      final cells = room();
      if (lineWidth <= cells) {
        take(lineWidth);
        return line;
      }
      overflowed = true;
      if (cells < 2) return '';
      final shown = '${truncate(line, cells - 1)}…';
      take(getWidth(shown));
      return shown;
    }

    final left = part(this.left);
    final right = part(this.right);
    final center = part(this.center);

    final shownHints = <HelpEntry>[];
    var hintsWidth = 0;
    if (!overflowed) {
      for (final hint in hints) {
        final clean = (
          key: _sanitize(hint.key),
          description: _sanitize(hint.description),
        );
        final cells = (shownHints.isEmpty ? 0 : _dot.length) +
            getWidth('${clean.key} ${clean.description}');
        if (hintsWidth + cells > room()) break;
        shownHints.add(clean);
        hintsWidth += cells;
      }
    }

    final leftWidth = getWidth(left);
    final centerWidth = getWidth(center);
    final rightWidth = getWidth(right);
    final endGap = hintsWidth > 0 && rightWidth > 0 ? 1 : 0;
    final end = width - rightWidth - endGap - hintsWidth;
    final first = leftWidth > 0 ? leftWidth + 1 : 0;
    final last = end - (end < width ? 1 : 0) - centerWidth;
    final start =
        ((width - centerWidth) ~/ 2).clamp(first, math.max<int>(first, last));

    String space(int cells) => _paint(' ' * cells, const Style());
    return [
      _paint(left, styles.left),
      if (center.isEmpty)
        space(end - leftWidth)
      else ...[
        space(start - leftWidth),
        _paint(center, styles.center),
        space(end - start - centerWidth),
      ],
      for (final (i, hint) in shownHints.indexed) ...[
        if (i > 0) _paint(_dot, styles.hints.separator),
        _paint(hint.key, styles.hints.key),
        _paint(' ${hint.description}', styles.hints.description),
      ],
      space(endGap),
      _paint(right, styles.right),
    ].join();
  }

  static final _breaks = RegExp(r'\r?\n|[\r\t]');
  static final _endJoiner = RegExp('\u200d+\$');
  static const _dot = ' · ';

  static String _sanitize(String text) {
    if (text.isEmpty) return '';
    final normalized = text.replaceAll(_breaks, ' ');
    final out = StringBuffer();
    for (final token in tokenizeAnsi(normalized)) {
      if (token.isControl) {
        if (token.value == '\x1bO') continue;
        out.write(token.value);
        continue;
      }
      if (token.width == 0) continue;
      out.write(token.value.replaceAll(_endJoiner, ''));
    }
    return out.toString();
  }

  /// [text] in [style] on top of the bar's own. Every run of it opens all its
  /// styling, because a reset inside [text] also ends the bar's colours.
  String _paint(String text, Style style) {
    final base = '${_open(styles.bar)}${_open(style)}';
    final state = AnsiStateTracker();
    final out = StringBuffer();
    var run = StringBuffer();
    void flush() {
      if (run.isEmpty) return;
      final own = state.sgrOpenSequence.replaceAll(_leadingReset, '\x1b[');
      final open = '$base$own';
      out.write('$open$run${open.isEmpty ? '' : '\x1b[0m'}');
      run = StringBuffer();
    }

    for (final token in tokenizeAnsi(text)) {
      if (token.isControl) {
        flush();
        state.accept(token.value);
        if (token.value.startsWith('\x1b]8;')) out.write(token.value);
      } else {
        run.write(token.value);
      }
    }
    flush();
    if (state.hyperlinkOpenSequence.isNotEmpty) out.write('\x1b]8;;\x1b\\');
    return out.toString();
  }

  /// The colours and text attributes of [style], without the rest.
  static String _open(Style style) => tokenizeAnsi(style
          .withInline(true)
          .copyWith(transform: (text) => text)
          .render('x'))
      .takeWhile((token) => token.isControl)
      .where((token) => token.value.startsWith('\x1b['))
      .map((token) => token.value)
      .join();

  static final _leadingReset = RegExp(r'\x1b\[0*;');
}
