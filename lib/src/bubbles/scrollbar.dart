import 'dart:math' as math;

import '../cmd.dart';
import '../layout.dart' show CellRect;
import '../model.dart';
import '../msg.dart';
import '../view.dart';
import 'style.dart';
import 'viewport.dart';

/// Style configuration for [ScrollbarModel].
final class ScrollbarStyles {
  /// Styles of the bar. Each defaults to no styling; [defaults] has colours.
  const ScrollbarStyles({
    this.thumb = const Style(),
    this.activeThumb = const Style(),
    this.track = const Style(),
  });

  /// Applied to the thumb.
  final Style thumb;

  /// Applied to the thumb while it is dragged.
  final Style activeThumb;

  /// Applied to the rest of the bar.
  final Style track;

  /// Beautiful defaults using the Catppuccin Mocha palette.
  static const ScrollbarStyles defaults = ScrollbarStyles(
    thumb: Style(foregroundRgb: RgbColor(127, 132, 156)), // Overlay1
    activeThumb: Style(foregroundRgb: RgbColor(203, 166, 247)), // Mauve
    track: Style(foregroundRgb: RgbColor(69, 71, 90)), // Surface1
  );
}

/// A scrollbar for a [ViewportModel], or for any list: it only needs [total],
/// [visible] and [offset].
///
/// Keep one in your model, so that it remembers a drag. For a mouse message,
/// tell it the current scroll position and where it is on the screen, and
/// scroll to its new [offset]:
///
/// ```dart
/// case MouseMsg():
///   final (bar, _) = scrollbar
///       .follow(text)
///       .copyWith(rect: layout.rects(width, height)['bar'])
///       .update(msg);
///   return (copyWith(scrollbar: bar, text: text.scrollTo(bar.offset)), null);
/// ```
///
/// In the layout, it takes one column (or one row, when [horizontal]):
///
/// ```dart
/// CellLayout(
///   id: 'bar',
///   size: const LayoutSize.fixed(1),
///   (w, h) => scrollbar.follow(text).render(h),
/// )
/// ```
///
/// The left button drags the thumb; dragging needs mouse motion enabled
/// (`withMouseCellMotion()` or `withMouseAllMotion()`). A press elsewhere on
/// the bar moves the middle of the thumb there, and drags on from that. A drag
/// goes on until the button is released, wherever the pointer is.
///
/// The thumb is at least one cell. It touches an end of the bar only when the
/// content is scrolled to that end, if at least two cells are free next to it.
/// When everything fits, it fills the bar.
///
/// Thumb and track are different characters, so it is readable without colour.
/// In plain mode it is that text; the mouse needs a full-screen program.
final class ScrollbarModel extends Model {
  /// A bar for [total] rows of which [visible] show, from the row [offset]. It
  /// is a column, or a row when [horizontal] is true. [ascii] draws it with
  /// `#`, `|` and `-`. [rect] is where it is on the screen, and it is empty by
  /// default, which draws nothing and ignores the mouse.
  ScrollbarModel({
    int total = 0,
    int visible = 0,
    int offset = 0,
    this.horizontal = false,
    this.ascii = false,
    this.rect = const CellRect(0, 0, 0, 0),
    this.styles = ScrollbarStyles.defaults,
  })  : total = math.max(0, total),
        visible = math.max(0, visible),
        offset = offset.clamp(
          0,
          math.max<int>(0, math.max(0, total) - math.max(0, visible)),
        ),
        _grab = null;

  ScrollbarModel._({
    required this.total,
    required this.visible,
    required this.offset,
    required this.horizontal,
    required this.ascii,
    required this.rect,
    required this.styles,
    required int? grab,
  }) : _grab = grab;

  /// All rows (or columns) of the content. Default 0; less counts as 0.
  final int total;

  /// How many of them show at once. Default 0; less counts as 0.
  final int visible;

  /// The first one that shows. Default 0, kept between 0 and [maxOffset].
  final int offset;

  /// Whether it is a row for sideways scrolling. Default false: a column.
  final bool horizontal;

  /// Whether to draw with `#`, `|` and `-` only. Default false.
  final bool ascii;

  /// Where the bar is on the screen, for the mouse. Its height (or width, when
  /// [horizontal]) is also the length of [view]; an empty rect draws nothing
  /// and ignores clicks. Default empty.
  final CellRect rect;

  /// Default [ScrollbarStyles.defaults].
  final ScrollbarStyles styles;

  /// The cell of the thumb that the pointer holds, or null.
  final int? _grab;

  /// The largest [offset]: 0 when everything fits.
  int get maxOffset => math.max(0, total - visible);

  /// Whether the thumb is being dragged.
  bool get isDragging => _grab != null;

  /// A copy with other numbers or [rect]. A parameter that is left out keeps
  /// its value, and so do [horizontal], [ascii] and [styles]. A drag goes on.
  ScrollbarModel copyWith({
    int? total,
    int? visible,
    int? offset,
    CellRect? rect,
  }) =>
      ScrollbarModel(
        total: total ?? this.total,
        visible: visible ?? this.visible,
        offset: offset ?? this.offset,
        horizontal: horizontal,
        ascii: ascii,
        rect: rect ?? this.rect,
        styles: styles,
      )._held(_grab);

  /// This scrollbar with other [styles], for example after a change of theme.
  /// Its numbers and [rect] stay as they are, and a drag goes on.
  ScrollbarModel withStyles(ScrollbarStyles styles) => ScrollbarModel._(
        total: total,
        visible: visible,
        offset: offset,
        horizontal: horizontal,
        ascii: ascii,
        rect: rect,
        styles: styles,
        grab: _grab,
      );

  /// A copy with the numbers of [viewport]: its rows as they are wrapped, or
  /// its columns when [horizontal].
  ScrollbarModel follow(ViewportModel viewport) => horizontal
      ? copyWith(
          total: viewport.totalColumns,
          visible: viewport.visibleColumns,
          offset: viewport.xOffset,
        )
      : copyWith(
          total: viewport.totalLines,
          visible: viewport.height,
          offset: viewport.yOffset,
        );

  ScrollbarModel _held(int? grab) => ScrollbarModel._(
        total: total,
        visible: visible,
        offset: offset,
        horizontal: horizontal,
        ascii: ascii,
        rect: rect,
        styles: styles,
        grab: grab,
      );

  int get _length => rect.isEmpty ? 0 : (horizontal ? rect.width : rect.height);

  /// Where the thumb is on a bar of [length] cells.
  ({int start, int size}) _thumb(int length) {
    if (maxOffset == 0 || length <= 0) {
      return (start: 0, size: math.max(0, length));
    }
    final size = (length.toDouble() * visible / total)
        .round()
        .clamp(1, math.max<int>(1, length - 1));
    final room = length - size;
    var start = (offset.toDouble() * room / maxOffset).round();
    if (room > 1 && offset > 0 && offset < maxOffset) {
      start = start.clamp(1, room - 1);
    }
    return (start: start, size: size);
  }

  @override
  (ScrollbarModel, Cmd?) update(Msg msg) {
    if (msg is! MouseMsg) return (this, null);
    final mouse = msg.mouse;
    final at = horizontal ? mouse.x - rect.x : mouse.y - rect.y;
    final grab = _grab;
    switch (msg) {
      case MouseClickMsg() when mouse.button == MouseButton.left:
        if (maxOffset > 0 && rect.contains(mouse.x, mouse.y)) {
          final (:start, :size) = _thumb(_length);
          if (at >= start && at < start + size) {
            return (_held(at - start), null);
          }
          final moved = _moveThumb(at - size ~/ 2);
          final landed = moved._thumb(_length);
          final cell =
              (at - landed.start).clamp(0, math.max<int>(0, landed.size - 1));
          return (moved._held(cell), null);
        }
        if (grab != null) return (_held(null), null);
      case MouseReleaseMsg()
          when grab != null &&
              (mouse.button == MouseButton.left ||
                  mouse.button == MouseButton.none):
        return (_held(null), null);
      // Without the left button, the release happened where we could not see it.
      case MouseMotionMsg() when grab != null:
        if (mouse.button != MouseButton.left) return (_held(null), null);
        if (_length <= 0 || maxOffset == 0) return (this, null);
        final held = grab.clamp(0, math.max<int>(0, _thumb(_length).size - 1));
        return (_held(held)._moveThumb(at - held), null);
    }
    return (this, null);
  }

  ScrollbarModel _moveThumb(int start) {
    if (_length <= 0) return this;
    final thumb = _thumb(_length);
    final room = _length - thumb.size;
    // Past an end is exactly that end, also when the bar has no cell for it.
    if (start < 0) return copyWith(offset: 0);
    if (start > room) return copyWith(offset: maxOffset);
    // A thumb that stays in its cell keeps the exact offset.
    if (start == thumb.start) return this;
    if (start == 0) return copyWith(offset: 0);
    if (start == room) return copyWith(offset: maxOffset);
    return copyWith(offset: (start.toDouble() * maxOffset / room).round());
  }

  @override
  View view() => newView(render(_length));

  /// The bar, [length] cells long; empty when [length] is 0 or less.
  String render(int length) {
    if (length <= 0) return '';
    final (:start, :size) = _thumb(length);
    final thumb = isDragging ? styles.activeThumb : styles.thumb;
    final full = ascii ? '#' : '█';
    if (horizontal) {
      final line = ascii ? '-' : '─';
      return [
        if (start > 0) styles.track.render(line * start),
        thumb.render(full * size),
        if (start + size < length)
          styles.track.render(line * (length - start - size)),
      ].join();
    }
    return [
      for (var i = 0; i < length; i++)
        i >= start && i < start + size
            ? thumb.render(full)
            : styles.track.render(ascii ? '|' : '│'),
    ].join('\n');
  }
}
