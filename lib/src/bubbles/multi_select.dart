import '../cmd.dart';
import '../model.dart';
import '../msg.dart';
import '../view.dart';
import 'style.dart';

/// A single option in a [MultiSelectModel].
final class MultiSelectItem {
  /// An item shown as [label]. Its [value] is what
  /// [MultiSelectModel.selectedValues] returns, and [selected] says whether it
  /// starts checked.
  const MultiSelectItem({
    required this.label,
    this.value = '',
    this.selected = false,
  });

  /// Display label shown in the list.
  final String label;

  /// Arbitrary value associated with this item. Defaults to `''`, in which
  /// case [MultiSelectModel.selectedValues] uses [label].
  final String value;

  /// Whether the item is currently checked.
  final bool selected;

  /// A copy with the given fields changed. A field that is left out keeps its
  /// value.
  MultiSelectItem copyWith({String? label, String? value, bool? selected}) =>
      MultiSelectItem(
        label: label ?? this.label,
        value: value ?? this.value,
        selected: selected ?? this.selected,
      );

  String get _value => value.isNotEmpty ? value : label;
}

/// Style configuration for [MultiSelectModel].
final class MultiSelectStyles {
  /// Styles of a list. Each defaults to no styling; [defaults] has colours.
  const MultiSelectStyles({
    this.title = const Style(),
    this.cursor = const Style(),
    this.selectedItem = const Style(),
    this.normalItem = const Style(),
    this.checkedBox = const Style(),
    this.uncheckedBox = const Style(),
    this.statusBar = const Style(),
  });

  /// Applied to the optional title header.
  final Style title;

  /// Applied to the cursor indicator character (`›`).
  final Style cursor;

  /// Applied to the highlighted (cursor) item text.
  final Style selectedItem;

  /// Applied to non-highlighted item text.
  final Style normalItem;

  /// Applied to the checked box character (`[x]`).
  final Style checkedBox;

  /// Applied to the unchecked box character (`[ ]`).
  final Style uncheckedBox;

  /// Applied to the status bar (`n/m selected`).
  final Style statusBar;

  /// Default styles using the Catppuccin Mocha palette.
  static const MultiSelectStyles defaults = MultiSelectStyles(
    title: Style(
      foregroundRgb: RgbColor(205, 214, 244), // Text
      isBold: true,
    ),
    cursor: Style(
      foregroundRgb: RgbColor(203, 166, 247), // Mauve
      isBold: true,
    ),
    selectedItem: Style(
      foregroundRgb: RgbColor(203, 166, 247), // Mauve
    ),
    normalItem: Style(
      foregroundRgb: RgbColor(205, 214, 244), // Text
    ),
    checkedBox: Style(
      foregroundRgb: RgbColor(166, 227, 161), // Green
      isBold: true,
    ),
    uncheckedBox: Style(
      foregroundRgb: RgbColor(88, 91, 112), // Surface2
    ),
    statusBar: Style(
      foregroundRgb: RgbColor(88, 91, 112), // Surface2
    ),
  );
}

/// Scrollable checkbox list supporting multiple concurrent selections.
///
/// Navigation: `↑`/`k` up, `↓`/`j` down, `Space` or `x` toggle selection,
/// `a` toggle all. `Enter` is ignored so the parent can confirm.
///
/// Typical usage:
/// ```dart
/// var multi = MultiSelectModel(items: [
///   MultiSelectItem(label: 'Dart'),
///   MultiSelectItem(label: 'Flutter'),
///   MultiSelectItem(label: 'Go'),
/// ]);
///
/// // In parent update():
/// final (nextMulti, cmd) = multi.update(msg);
/// multi = nextMulti as MultiSelectModel;
/// if (msg is KeyPressMsg && msg.key == 'enter') {
///   handleSelections(multi.selected);
/// }
/// ```
final class MultiSelectModel extends Model {
  /// A list of [items] with the cursor on [cursor] (default the first item). It
  /// shows [height] items at once (default 10), with the `n/m selected` line
  /// under them when [showStatusBar] is true. With [wrap], the cursor goes from
  /// the last item to the first.
  MultiSelectModel({
    required this.items,
    this.cursor = 0,
    this.title = '',
    this.height = 10,
    this.showStatusBar = true,
    this.wrap = false,
    this.styles = MultiSelectStyles.defaults,
  });

  /// The options, in the order they are shown.
  final List<MultiSelectItem> items;

  /// The index of the highlighted item, from 0, as it was given. Out-of-range
  /// values highlight the nearest item.
  final int cursor;

  /// A heading above the list, or `''` for none.
  final String title;

  /// Maximum number of item rows to show at once (viewport height).
  final int height;

  /// Whether to show how many items are selected, as `2/5 selected`, under the
  /// list when [items] is not empty. Default true.
  final bool showStatusBar;

  /// Whether the cursor goes from the last item to the first and back. Default
  /// false.
  final bool wrap;

  /// The colours. Defaults to [MultiSelectStyles.defaults].
  final MultiSelectStyles styles;

  int get _safeCursor => items.isEmpty ? 0 : cursor.clamp(0, items.length - 1);

  /// All items with [MultiSelectItem.selected] == `true`.
  List<MultiSelectItem> get selected => items.where((i) => i.selected).toList();

  /// Values of all selected items.
  List<String> get selectedValues => selected.map((i) => i._value).toList();

  /// This list with other [styles], for example after a change of theme.
  /// The cursor and the selected items stay as they are.
  MultiSelectModel withStyles(MultiSelectStyles styles) => MultiSelectModel(
        items: items,
        cursor: cursor,
        title: title,
        height: height,
        showStatusBar: showStatusBar,
        wrap: wrap,
        styles: styles,
      );

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is! KeyMsg || msg is KeyReleaseMsg) return (this, null);
    if (items.isEmpty) return (this, null);
    final cur = _safeCursor;

    switch (msg.key) {
      case 'up':
      case 'k':
        final next = cur > 0 ? cur - 1 : (wrap ? items.length - 1 : 0);
        return (_copy(cursor: next), null);

      case 'down':
      case 'j':
        final next =
            cur < items.length - 1 ? cur + 1 : (wrap ? 0 : items.length - 1);
        return (_copy(cursor: next), null);

      case 'space':
      case 'x':
        return (_toggleAt(cur), null);

      case 'a':
        // Toggle all: if every item is selected, deselect all; otherwise select all.
        final allSelected = items.every((i) => i.selected);
        final toggled =
            items.map((i) => i.copyWith(selected: !allSelected)).toList();
        return (_copy(items: toggled), null);

      default:
        return (this, null);
    }
  }

  MultiSelectModel _toggleAt(int index) {
    if (items.isEmpty) return this;
    final toggled = List<MultiSelectItem>.from(items);
    toggled[index] =
        toggled[index].copyWith(selected: !toggled[index].selected);
    return _copy(items: toggled);
  }

  MultiSelectModel _copy({
    List<MultiSelectItem>? items,
    int? cursor,
  }) =>
      MultiSelectModel(
        items: items ?? this.items,
        cursor: cursor ?? _safeCursor,
        title: title,
        height: height,
        showStatusBar: showStatusBar,
        wrap: wrap,
        styles: styles,
      );

  @override
  View view() {
    final b = StringBuffer();

    if (title.isNotEmpty) {
      b.writeln(styles.title.render(title));
      b.writeln();
    }

    if (items.isEmpty) {
      return newView(b.toString());
    }

    final cur = _safeCursor;
    final start = _viewportStart(cur, items.length, height);
    final end = (start + height).clamp(0, items.length);

    for (var i = start; i < end; i++) {
      final item = items[i];
      final box = item.selected
          ? styles.checkedBox.render('[x]')
          : styles.uncheckedBox.render('[ ]');
      final label = i == cur
          ? '${styles.cursor.render('›')} $box ${styles.selectedItem.render(item.label)}'
          : '  $box ${styles.normalItem.render(item.label)}';
      if (i < end - 1) {
        b.writeln(label);
      } else {
        b.write(label);
      }
    }

    if (showStatusBar) {
      final selectedCount = items.where((item) => item.selected).length;
      b.writeln();
      b.write(
          styles.statusBar.render('$selectedCount/${items.length} selected'));
    }

    return newView(b.toString());
  }

  /// Returns the viewport start index to keep [cursor] visible.
  static int _viewportStart(int cursor, int total, int height) {
    if (total <= height) return 0;
    final ideal = cursor - height ~/ 2;
    return ideal.clamp(0, total - height);
  }
}
