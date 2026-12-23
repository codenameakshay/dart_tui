import 'dart:math' as math;

import '../cmd.dart';
import '../layout.dart';
import '../model.dart';
import '../msg.dart';
import '../view.dart';
import 'key_map.dart';
import 'style.dart';

/// Style configuration for [SplitPaneModel].
final class SplitPaneStyles {
  /// Styles of the divider. Each defaults to no styling; [defaults] has
  /// colours.
  const SplitPaneStyles({
    this.divider = const Style(),
    this.activeDivider = const Style(),
  });

  /// Applied to the divider.
  final Style divider;

  /// Applied to the divider while it is dragged.
  final Style activeDivider;

  /// Default styles using the Catppuccin Mocha palette.
  static const SplitPaneStyles defaults = SplitPaneStyles(
    divider: Style(foregroundRgb: RgbColor(88, 91, 112)), // Surface2
    activeDivider: Style(foregroundRgb: RgbColor(203, 166, 247)), // Mauve
  );
}

/// Two panes with a divider that moves with the keys or the mouse.
///
/// It keeps the [ratio]; [layout] puts the panes into a [CellLayout]. Before a
/// message, tell it where it is on the screen:
///
/// ```dart
/// CellLayout get screen =>
///     split.layout(CellLayout(files), CellLayout(preview));
///
/// (Model, Cmd?) update(Msg msg) {
///   final rects = screen.rects(width, height);
///   final (next, _) = split.copyWith(rect: rects[split.id]).update(msg);
///   return (copyWith(split: next), null);
/// }
/// ```
///
/// For a split in a split, pass the [layout] of one as a pane of the other,
/// give each its own [id], and send the message to both. Nested splits with
/// the same orientation share the default keys unless you route key messages
/// to one or give each its own [shrink] and [grow] bindings.
///
/// **Mouse.** The left button drags the divider; enable mouse motion with
/// `withMouseCellMotion()` or `withMouseAllMotion()`. The drag goes on until
/// the button is released, also when the pointer leaves the divider or the
/// panes.
///
/// **Keys.** Shift+←/→ (Shift+↑/↓ when [stacked]) move the divider by [step]
/// cells. Change them with `shrink` and `grow`. As a [KeyMap] it gives its
/// keys to `HelpModel.fromKeyMap`.
///
/// **Size.** Only the keys and the mouse change [ratio]. A window that gets
/// too small and large again shows the same split as before. The panes keep
/// [minFirst] and [minSecond] cells; when there is no room for both, the
/// second pane gives way first, then the divider, and the divider cannot be
/// moved.
///
/// The divider is a thicker line while it is dragged, so that shows without
/// colour too. In plain mode [layout] is text like any other; keys and mouse
/// need a full-screen program.
final class SplitPaneModel extends Model implements KeyMap {
  /// A split with the panes side by side, or one above the other when
  /// [stacked] is true. The first pane gets [ratio] of the size (default 0.5).
  /// [minFirst] and [minSecond] are the fewest cells of each pane, and [step]
  /// is how many cells a key press moves the divider.
  SplitPaneModel({
    this.id = 'split',
    double ratio = 0.5,
    this.stacked = false,
    int minFirst = 1,
    int minSecond = 1,
    int step = 2,
    KeyBinding? shrink,
    KeyBinding? grow,
    this.ascii = false,
    this.rect = const CellRect(0, 0, 0, 0),
    this.styles = SplitPaneStyles.defaults,
  })  : ratio = ratio.isNaN ? 0.5 : ratio.clamp(0.0, 1.0),
        minFirst = math.max(0, minFirst),
        minSecond = math.max(0, minSecond),
        step = math.max(0, step),
        shrink = shrink ??
            (stacked
                ? const KeyBinding(
                    keys: ['shift+up'],
                    help: (key: 'shift+↑', description: 'move divider up'))
                : const KeyBinding(
                    keys: ['shift+left'],
                    help: (key: 'shift+←', description: 'move divider left'))),
        grow = grow ??
            (stacked
                ? const KeyBinding(
                    keys: ['shift+down'],
                    help: (key: 'shift+↓', description: 'move divider down'))
                : const KeyBinding(
                    keys: ['shift+right'],
                    help: (key: 'shift+→', description: 'move divider right'))),
        isDragging = false;

  SplitPaneModel._(
    SplitPaneModel from, {
    double? ratio,
    CellRect? rect,
    bool? isDragging,
    SplitPaneStyles? styles,
  })  : id = from.id,
        ratio = ratio ?? from.ratio,
        stacked = from.stacked,
        minFirst = from.minFirst,
        minSecond = from.minSecond,
        step = from.step,
        shrink = from.shrink,
        grow = from.grow,
        ascii = from.ascii,
        rect = rect ?? from.rect,
        styles = styles ?? from.styles,
        isDragging = isDragging ?? from.isDragging;

  /// The key of the whole split in [CellLayout.rects]. Default `'split'`.
  final Object id;

  /// The part of the size the first pane gets, from 0 to 1. Default 0.5.
  final double ratio;

  /// Whether the panes are one above the other. Default false: side by side.
  final bool stacked;

  /// The fewest cells of the first pane. Default 1; less counts as 0.
  final int minFirst;

  /// The fewest cells of the second pane. Default 1; less counts as 0.
  final int minSecond;

  /// How many cells a key press moves the divider. Default 2; less counts as 0.
  final int step;

  /// Makes the first pane smaller.
  final KeyBinding shrink;

  /// Makes the first pane larger.
  final KeyBinding grow;

  /// Whether to draw the divider with `|`, `-` and `#` only. Default false.
  final bool ascii;

  /// Where the split is on the screen: the panes and the divider. Default
  /// empty, which ignores keys and mouse.
  final CellRect rect;

  /// Default [SplitPaneStyles.defaults].
  final SplitPaneStyles styles;

  /// Whether the divider is being dragged.
  final bool isDragging;

  @override
  List<KeyBinding> get bindings => [shrink, grow];

  /// A copy with another [ratio] or [rect]. A parameter that is left out keeps
  /// its value, and a NaN [ratio] is ignored. A drag goes on.
  SplitPaneModel copyWith({double? ratio, CellRect? rect}) => SplitPaneModel._(
        this,
        ratio: ratio == null || ratio.isNaN ? null : ratio.clamp(0.0, 1.0),
        rect: rect,
      );

  /// This split with other [styles], for example after a change of theme. The
  /// [ratio] and [rect] stay as they are, and a drag goes on.
  SplitPaneModel withStyles(SplitPaneStyles styles) =>
      SplitPaneModel._(this, styles: styles);

  List<LayoutSize> get _sizes => [
        LayoutSize.percent(ratio * 100, min: minFirst),
        const LayoutSize.fixed(1),
        LayoutSize.fill(min: minSecond),
      ];

  int get _total => stacked ? rect.height : rect.width;

  /// The cell of the divider, counted from the start of [rect].
  ({int start, int size}) get _divider => splitCells(_total, _sizes)[1];

  /// [first] and [second] with the divider between them.
  ///
  /// The split decides the size of both panes: leaving a child's
  /// [CellLayout.size] at the default fills its pane, while a non-default size
  /// shrinks it inside its pane along the split axis. [size] (default: fill) is
  /// the size of the whole split in the row or column it is in.
  CellLayout layout(
    CellLayout first,
    CellLayout second, {
    LayoutSize size = const LayoutSize.fill(),
  }) {
    final [a, line, b] = _sizes;
    CellLayout wrap(CellLayout pane, LayoutSize paneSize) => stacked
        ? CellLayout.column([pane], size: paneSize)
        : CellLayout.row([pane], size: paneSize);
    final parts = [
      wrap(first, a),
      CellLayout(_drawDivider, size: line),
      wrap(second, b),
    ];
    return stacked
        ? CellLayout.column(parts, size: size, id: id)
        : CellLayout.row(parts, size: size, id: id);
  }

  String _drawDivider(int width, int height) {
    final char = switch ((ascii, isDragging, stacked)) {
      (true, true, _) => '#',
      (true, false, true) => '-',
      (true, false, false) => '|',
      (false, true, true) => '━',
      (false, true, false) => '┃',
      (false, false, true) => '─',
      (false, false, false) => '│',
    };
    final style = isDragging ? styles.activeDivider : styles.divider;
    return List.filled(height, style.render(char * width)).join('\n');
  }

  /// Moves the divider by [cells]; less than 0 makes the first pane smaller.
  /// Stops at [minFirst] and [minSecond]. Does nothing when [rect] is empty.
  SplitPaneModel resizeBy(int cells) {
    if (rect.isEmpty) return this;
    final last = _total - 1 - minSecond;
    if (last <= minFirst) return this;
    final current = _divider.start;
    if (cells >= last - current) return _moveDivider(last);
    if (cells <= minFirst - current) return _moveDivider(minFirst);
    return _moveDivider(current + cells);
  }

  SplitPaneModel _moveDivider(int start) {
    if (rect.isEmpty) return this;
    final last = _total - 1 - minSecond;
    if (last <= minFirst) return this;
    start = start.clamp(minFirst, last);
    if (start == _divider.start) return this;
    return copyWith(ratio: start / _total);
  }

  @override
  (SplitPaneModel, Cmd?) update(Msg msg) => (_handle(msg), null);

  SplitPaneModel _handle(Msg msg) {
    switch (msg) {
      case KeyPressMsg():
        if (shrink.matches(msg)) return resizeBy(-step);
        if (grow.matches(msg)) return resizeBy(step);
      case MouseClickMsg(:final mouse) when mouse.button == MouseButton.left:
        if (!rect.isEmpty && _total - 1 - minSecond > minFirst) {
          final (:start, :size) = _divider;
          if (size > 0 &&
              rect.contains(mouse.x, mouse.y) &&
              _along(mouse) == start) {
            return isDragging ? this : SplitPaneModel._(this, isDragging: true);
          }
        }
        if (isDragging) return SplitPaneModel._(this, isDragging: false);
      case MouseReleaseMsg(:final mouse)
          when isDragging &&
              (mouse.button == MouseButton.left ||
                  mouse.button == MouseButton.none):
        return SplitPaneModel._(this, isDragging: false);
      // Without the left button, the release happened where we could not see it.
      case MouseMotionMsg(:final mouse) when isDragging:
        return mouse.button != MouseButton.left
            ? SplitPaneModel._(this, isDragging: false)
            : _moveDivider(_along(mouse));
    }
    return this;
  }

  int _along(Mouse mouse) => stacked ? mouse.y - rect.y : mouse.x - rect.x;

  /// The divider between two empty panes, in the size of [rect]. Draw your
  /// panes with [layout].
  @override
  View view() {
    final empty = CellLayout((w, h) => '');
    return newView(layout(empty, empty).render(rect.width, rect.height));
  }
}
