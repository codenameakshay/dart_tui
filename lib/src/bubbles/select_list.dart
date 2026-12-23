import '../cmd.dart';
import '../model.dart';
import '../msg.dart';
import '../view.dart';
import 'style.dart';

/// Style configuration for [SelectListModel].
final class ListStyles {
  /// Styles of a list. Each defaults to no styling; [defaults] has colours.
  const ListStyles({
    this.title = const Style(),
    this.selectedItem = const Style(),
    this.normalItem = const Style(),
    this.cursor = const Style(),
  });

  /// Applied to the optional title header.
  final Style title;

  /// Applied to the currently selected item text.
  final Style selectedItem;

  /// Applied to all other item texts.
  final Style normalItem;

  /// Applied to the cursor indicator character (`›`).
  final Style cursor;

  /// Default styles using the Catppuccin Mocha palette.
  static const ListStyles defaults = ListStyles(
    title: Style(
      foregroundRgb: RgbColor(205, 214, 244), // Text
      isBold: true,
    ),
    selectedItem: Style(
      foregroundRgb: RgbColor(30, 30, 46), // Base (dark text on accent bg)
      backgroundRgb: RgbColor(203, 166, 247), // Mauve
      isBold: true,
    ),
    normalItem: Style(
      foregroundRgb: RgbColor(205, 214, 244), // Text
    ),
    cursor: Style(
      foregroundRgb: RgbColor(203, 166, 247), // Mauve
      isBold: true,
    ),
  );
}

/// Vertical list with a cursor (arrow keys). Reusable building block.
///
/// ```dart
/// final list = SelectListModel(items: ['Dart', 'Go', 'Rust'], wrap: true);
/// final picked = list.items[list.cursor];
/// ```
final class SelectListModel extends Model {
  /// A list of [items], with the cursor on [cursor] (default the first item).
  /// [items] must not be empty: an assertion checks it, and without assertions
  /// [view] and navigation in [update] throw an `ArgumentError`.
  SelectListModel({
    required this.items,
    this.cursor = 0,
    this.title = '',
    this.styles = ListStyles.defaults,
    this.wrap = false,
  }) : assert(items.isNotEmpty, 'items must not be empty');

  /// The lines of the list, in order.
  final List<String> items;

  /// The index of the highlighted item, from 0, as it was given.
  ///
  /// A value past either end highlights the nearest item, and the next
  /// navigation key (`up`/`k` or `down`/`j`) brings it back into the list.
  final int cursor;

  /// A heading above the list, or `''` for none.
  final String title;

  /// The colours. Defaults to [ListStyles.defaults].
  final ListStyles styles;

  /// When `true`, navigating past the first/last item wraps to the other end.
  final bool wrap;

  int get _safeCursor => cursor.clamp(0, items.length - 1);

  /// This list with other [styles], for example after a change of theme.
  /// The cursor stays where it is.
  SelectListModel withStyles(ListStyles styles) => SelectListModel(
        items: items,
        cursor: cursor,
        title: title,
        styles: styles,
        wrap: wrap,
      );

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is! KeyMsg || msg is KeyReleaseMsg) return (this, null);
    switch (msg.key) {
      case 'up':
      case 'k':
        final c = _safeCursor;
        final next = c > 0 ? c - 1 : (wrap ? items.length - 1 : 0);
        return (
          SelectListModel(
              items: items,
              cursor: next,
              title: title,
              styles: styles,
              wrap: wrap),
          null
        );
      case 'down':
      case 'j':
        final c = _safeCursor;
        final next =
            c < items.length - 1 ? c + 1 : (wrap ? 0 : items.length - 1);
        return (
          SelectListModel(
              items: items,
              cursor: next,
              title: title,
              styles: styles,
              wrap: wrap),
          null
        );
      default:
        return (this, null);
    }
  }

  @override
  View view() {
    final b = StringBuffer();
    if (title.isNotEmpty) {
      b.writeln(styles.title.render(title));
      b.writeln();
    }
    final cur = _safeCursor;
    for (var i = 0; i < items.length; i++) {
      if (i == cur) {
        b.writeln(
            '${styles.cursor.render('›')} ${styles.selectedItem.render(items[i])}');
      } else {
        b.writeln('  ${styles.normalItem.render(items[i])}');
      }
    }
    return newView(b.toString());
  }
}
