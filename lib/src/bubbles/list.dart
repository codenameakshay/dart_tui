import 'package:characters/characters.dart';

import '../cmd.dart';
import '../fuzzy.dart';
import '../model.dart';
import '../msg.dart';
import '../view.dart';
import 'nested_style.dart';
import 'style.dart';

/// A single item in a [ListModel].
final class ListItem {
  /// An item with a [title], a [description] line under it, and a
  /// [filterValue] to search in instead of the title.
  const ListItem({
    required this.title,
    this.description = '',
    this.filterValue = '',
  });

  /// Primary label displayed in the list.
  final String title;

  /// Optional secondary text shown below [title].
  final String description;

  /// Custom value used for fuzzy filtering. Defaults to [title] when empty.
  final String filterValue;

  String get _filterKey => filterValue.isNotEmpty ? filterValue : title;
}

/// Style configuration for [ListModel].
final class FullListStyles {
  /// Styles of a list. Each defaults to no styling; [dark] and [light] have
  /// colours.
  const FullListStyles({
    this.title = const Style(),
    this.selectedTitle = const Style(),
    this.normalTitle = const Style(),
    this.description = const Style(),
    this.cursor = const Style(),
    this.filterPrompt = const Style(),
    this.filterInput = const Style(),
    this.statusBar = const Style(),
    this.noResults = const Style(),
  });

  /// [dark] when [isDark] is true, otherwise [light].
  factory FullListStyles.forDarkBackground(bool isDark) =>
      isDark ? dark : light;

  /// [dark] or [light], by whether the background colour [rgb] (`0xRRGGBB`) is
  /// dark.
  factory FullListStyles.forBackground(int rgb) =>
      FullListStyles.forDarkBackground(isDarkRgb(rgb));

  /// Applied to the list header/title.
  final Style title;

  /// Applied to the selected item's title.
  final Style selectedTitle;

  /// Applied to unselected items' titles.
  final Style normalTitle;

  /// Applied to item description lines. Where their colour is not written, such
  /// as with `NO_COLOR`, they are faint.
  final Style description;

  /// Applied to the cursor character (`›`).
  final Style cursor;

  /// Applied to the `/` filter prompt prefix.
  final Style filterPrompt;

  /// Applied to the filter input text.
  final Style filterInput;

  /// Applied to the status bar (`12 items` or `3/12 items`).
  final Style statusBar;

  /// Applied to the `No results` line when [ListModel.filteredItems] is empty.
  final Style noResults;

  /// Colours for a dark terminal background, in Catppuccin Mocha.
  static const FullListStyles dark = FullListStyles(
    title: Style(
      foregroundRgb: RgbColor(205, 214, 244),
      isBold: true,
    ),
    selectedTitle: Style(
      foregroundRgb: RgbColor(30, 30, 46),
      backgroundRgb: RgbColor(203, 166, 247), // Mauve
      isBold: true,
    ),
    normalTitle: Style(
      foregroundRgb: RgbColor(205, 214, 244),
    ),
    description: Style(
      foregroundRgb: RgbColor(166, 173, 200), // Subtext0
      foregroundComplete: CompleteColor(ansi: 8),
    ),
    cursor: Style(
      foregroundRgb: RgbColor(203, 166, 247), // Mauve
      isBold: true,
    ),
    filterPrompt: Style(
      foregroundRgb: RgbColor(137, 180, 250), // Blue
      isBold: true,
    ),
    filterInput: Style(
      foregroundRgb: RgbColor(205, 214, 244),
    ),
    statusBar: Style(
      foregroundRgb: RgbColor(88, 91, 112), // Surface2
    ),
    noResults: Style(
      foregroundRgb: RgbColor(166, 173, 200),
      foregroundComplete: CompleteColor(ansi: 8),
    ),
  );

  /// Colours for a light terminal background, in Catppuccin Latte.
  static const FullListStyles light = FullListStyles(
    title: Style(
        foregroundRgb: RgbColor(76, 79, 105),
        foregroundComplete: CompleteColor(ansi: 0),
        isBold: true),
    selectedTitle: Style(
      foregroundRgb: RgbColor(239, 241, 245),
      backgroundRgb: RgbColor(136, 57, 239),
      isBold: true,
    ),
    normalTitle: Style(
        foregroundRgb: RgbColor(76, 79, 105),
        foregroundComplete: CompleteColor(ansi: 0)),
    description: Style(foregroundRgb: RgbColor(108, 111, 133)),
    cursor: Style(foregroundRgb: RgbColor(136, 57, 239), isBold: true),
    filterPrompt: Style(foregroundRgb: RgbColor(30, 102, 245), isBold: true),
    filterInput: Style(
        foregroundRgb: RgbColor(76, 79, 105),
        foregroundComplete: CompleteColor(ansi: 0)),
    statusBar: Style(foregroundRgb: RgbColor(108, 111, 133)),
    noResults: Style(foregroundRgb: RgbColor(108, 111, 133)),
  );

  /// Defaults remain optimized for dark terminal backgrounds.
  static const FullListStyles defaults = dark;
}

/// A scrollable list with a cursor and a fuzzy filter.
///
/// It takes these keys:
///
/// - `↑`/`k`, `↓`/`j`: move the cursor by one item. It stops at the ends.
/// - `pgup`/`ctrl+b`, `pgdown`/`ctrl+f`: move by [height] items.
/// - `home`/`g`, `end`/`G`: go to the first or last item.
/// - `/`: start to type a filter.
/// - `Esc` or `ctrl+c`: clear the filter, if there is one.
///
/// While the user types a filter ([filterMode]), characters go to it, backspace
/// removes one (or leaves filter mode when empty), `↑`/`ctrl+p` and
/// `↓`/`ctrl+n` move the cursor, `Enter` keeps the filter, and `Esc` clears it.
/// The space bar does nothing there: a filter cannot have a space.
///
/// The wheel moves the cursor and a left click selects an item, see
/// [viewOffsetY]. The list does not act on `Enter`: read [selected] in your
/// `update`. While [filterMode] is true, Enter only ends the typing.
///
/// ```dart
/// (Model, Cmd?) update(Msg msg) {
///   final (nextList, cmd) = listModel.update(msg);
///   final next = nextList as ListModel;
///   if (msg is KeyPressMsg && msg.key == 'enter' && !listModel.filterMode) {
///     handleSelection(next.selected);
///   }
///   return (copyWith(list: next), cmd);
/// }
/// ```
final class ListModel extends Model {
  /// A list of [items] with the cursor on [cursor] (default the first item).
  /// It shows [height] items at once (default 10), a status line under them
  /// when [showStatusBar] is true, and a description under each item when
  /// [showDescription] is true.
  ListModel({
    required this.items,
    this.cursor = 0,
    this.title = '',
    this.height = 10,
    this.filter = '',
    this.filterMode = false,
    this.styles = FullListStyles.defaults,
    this.showStatusBar = true,
    this.showDescription = true,
    this.viewOffsetY = 0,
  });

  /// The full list of items (unfiltered).
  final List<ListItem> items;

  /// The cursor position in [filteredItems], from 0, as it was given.
  ///
  /// It can be past the end, for example after a filter; [selected] and
  /// [selectedIndex] use the nearest item then.
  final int cursor;

  /// Optional list title displayed above the item list.
  final String title;

  /// Most items to show at once. A description takes a line under its item,
  /// which does not count.
  final int height;

  /// The screen row (from 0) of the first line of this list. A click is
  /// mapped to an item with it, so set it when the list does not start on the
  /// top row. Default 0.
  final int viewOffsetY;

  /// Current filter query string.
  final String filter;

  /// Whether the user is currently typing a filter query.
  final bool filterMode;

  /// The colours. Defaults to [FullListStyles.defaults].
  final FullListStyles styles;

  /// Whether to show the number of items under the list, as `12 items` or, with
  /// a filter, `3/12 items`. Default true.
  final bool showStatusBar;

  /// Whether to show [ListItem.description] under each title. Default true. An
  /// item without one takes one row.
  final bool showDescription;

  // ── Derived state ──────────────────────────────────────────────────────────

  /// Items that match the current [filter] query (fuzzy, case-insensitive).
  ///
  /// Memoized: computed once per model instance on first access, so the
  /// repeated reads in `update()`/`view()`/`selected`/`_safeCursor` don't each
  /// re-run the filter.
  late final List<ListItem> filteredItems = _computeFilteredItems();

  List<ListItem> _computeFilteredItems() {
    if (filter.isEmpty) return items;
    final q = filter.toLowerCase().codeUnits;
    return items
        .where(
            (item) => isSubsequence(item._filterKey.toLowerCase().codeUnits, q))
        .toList();
  }

  /// The currently highlighted item, or null when [filteredItems] is empty.
  ListItem? get selected {
    final fi = filteredItems;
    if (fi.isEmpty) return null;
    return fi[cursor.clamp(0, fi.length - 1)];
  }

  int get _safeCursor {
    final fi = filteredItems;
    if (fi.isEmpty) return 0;
    return cursor.clamp(0, fi.length - 1);
  }

  // ── Update ─────────────────────────────────────────────────────────────────

  /// This list with other [styles], for example after a change of theme.
  /// The cursor and the filter stay as they are.
  ListModel withStyles(FullListStyles styles) => ListModel(
        items: items,
        cursor: cursor,
        title: title,
        height: height,
        filter: filter,
        filterMode: filterMode,
        styles: styles,
        showStatusBar: showStatusBar,
        showDescription: showDescription,
        viewOffsetY: viewOffsetY,
      );

  @override
  (Model, Cmd?) update(Msg msg) {
    // Mouse scroll wheel navigation
    if (msg is MouseClickMsg || msg is MouseWheelMsg) {
      final mouse = (msg as MouseMsg).mouse;
      final fi = filteredItems;
      if (fi.isEmpty) return (this, null);
      switch (mouse.button) {
        case MouseButton.wheelUp:
          final cur = _safeCursor;
          return (_copy(cursor: cur > 0 ? cur - 1 : 0), null);
        case MouseButton.wheelDown:
          final cur = _safeCursor;
          return (
            _copy(cursor: cur < fi.length - 1 ? cur + 1 : fi.length - 1),
            null,
          );
        case MouseButton.left:
          // Click-to-select: map y → item index
          final relY = mouse.y - viewOffsetY;
          // Account for title rows above the item list
          var headerRows = 0;
          if (title.isNotEmpty) headerRows += 2; // title + blank line
          if (filterMode || filter.isNotEmpty) {
            headerRows += 2; // filter + blank
          }
          final itemY = relY - headerRows;
          if (itemY >= 0) {
            final start = _viewportStart(_safeCursor, fi.length, height);
            var row = 0;
            for (var idx = start;
                idx < fi.length && idx < start + height;
                idx++) {
              final itemRows =
                  showDescription && fi[idx].description.isNotEmpty ? 2 : 1;
              if (itemY < row + itemRows) return (_copy(cursor: idx), null);
              row += itemRows;
            }
          }
          return (this, null);
        default:
          return (this, null);
      }
    }
    if (msg is! KeyMsg || msg is KeyReleaseMsg) return (this, null);
    final fi = filteredItems;

    if (filterMode) {
      return _updateFilterMode(msg);
    }

    switch (msg.key) {
      case 'up':
      case 'k':
        if (fi.isEmpty) return (this, null);
        final cur = _safeCursor;
        return (_copy(cursor: cur > 0 ? cur - 1 : 0), null);
      case 'down':
      case 'j':
        if (fi.isEmpty) return (this, null);
        final cur = _safeCursor;
        return (
          _copy(cursor: cur < fi.length - 1 ? cur + 1 : fi.length - 1),
          null,
        );
      case 'pgup':
      case 'ctrl+b':
        if (fi.isEmpty) return (this, null);
        final cur = _safeCursor;
        return (_copy(cursor: (cur - height).clamp(0, fi.length - 1)), null);
      case 'pgdown':
      case 'ctrl+f':
        if (fi.isEmpty) return (this, null);
        final cur = _safeCursor;
        return (
          _copy(cursor: (cur + height).clamp(0, fi.length - 1)),
          null,
        );
      case 'home':
      case 'g':
        return (_copy(cursor: 0), null);
      case 'end':
      case 'G':
        return (
          _copy(cursor: fi.isEmpty ? 0 : fi.length - 1),
          null,
        );
      case '/':
        return (_copy(filterMode: true), null);
      case 'esc':
      case 'ctrl+c':
        if (filter.isNotEmpty) {
          return (_copy(filter: '', filterMode: false, cursor: 0), null);
        }
        return (this, null);
      default:
        return (this, null);
    }
  }

  (Model, Cmd?) _updateFilterMode(KeyMsg msg) {
    switch (msg.key) {
      case 'esc':
        return (_copy(filterMode: false, filter: '', cursor: 0), null);
      case 'backspace':
        if (filter.isEmpty) {
          return (_copy(filterMode: false), null);
        }
        final newFilter = filter.characters.skipLast(1).toString();
        return (
          _copy(filter: newFilter, cursor: 0, filterMode: true),
          null,
        );
      case 'enter':
        return (_copy(filterMode: false), null);
      case 'up':
      case 'ctrl+p':
        final cur = _safeCursor;
        return (_copy(cursor: cur > 0 ? cur - 1 : 0), null);
      case 'down':
      case 'ctrl+n':
        final cur = _safeCursor;
        final last = filteredItems.length - 1;
        return (_copy(cursor: cur < last ? cur + 1 : cur), null);
      default:
        // Append printable characters to filter
        final key = msg.key;
        if (key.characters.length == 1 && !key.startsWith('\x1b')) {
          final newFilter = filter + key;
          return (_copy(filter: newFilter, cursor: 0, filterMode: true), null);
        }
        return (this, null);
    }
  }

  ListModel _copy({
    int? cursor,
    String? filter,
    bool? filterMode,
  }) {
    return ListModel(
      items: items,
      cursor: cursor ?? _safeCursor,
      title: title,
      height: height,
      filter: filter ?? this.filter,
      filterMode: filterMode ?? this.filterMode,
      styles: styles,
      showStatusBar: showStatusBar,
      showDescription: showDescription,
      viewOffsetY: viewOffsetY,
    );
  }

  // ── Runtime mutation API ─────────────────────────────────────────────────

  /// Cursor index within the (filtered) list; 0 when empty.
  int get selectedIndex => _safeCursor;

  ListModel _withState({List<ListItem>? items, int? cursor}) => ListModel(
        items: items ?? this.items,
        cursor: cursor ?? this.cursor,
        title: title,
        height: height,
        filter: filter,
        filterMode: filterMode,
        styles: styles,
        showStatusBar: showStatusBar,
        showDescription: showDescription,
        viewOffsetY: viewOffsetY,
      );

  /// Replace all items; the cursor is clamped to the new list.
  ListModel withItems(List<ListItem> newItems) => _withState(
        items: newItems,
        cursor: cursor.clamp(0, newItems.isEmpty ? 0 : newItems.length - 1),
      );

  /// Append [item] to the end of the list.
  ListModel appendItem(ListItem item) => withItems([...items, item]);

  /// Insert [item] at [index] (clamped to a valid range).
  ListModel insertItem(int index, ListItem item) {
    final i = index.clamp(0, items.length);
    return withItems([...items.sublist(0, i), item, ...items.sublist(i)]);
  }

  /// A copy without the item at [index] of [items], not of [filteredItems].
  /// Returns this list when [index] is out of range.
  ListModel removeItemAt(int index) {
    if (index < 0 || index >= items.length) return this;
    return withItems([...items]..removeAt(index));
  }

  /// A copy with [item] at [index] of [items], not of [filteredItems]. Returns
  /// this list when [index] is out of range.
  ListModel setItemAt(int index, ListItem item) {
    if (index < 0 || index >= items.length) return this;
    return _withState(items: [...items]..[index] = item);
  }

  /// A copy with the cursor on [index], clamped to the indices of [items]
  /// (0 when empty). With a filter, [index] counts in [filteredItems].
  ListModel select(int index) => _withState(
        cursor: index.clamp(0, items.isEmpty ? 0 : items.length - 1),
      );

  // ── View ───────────────────────────────────────────────────────────────────

  @override
  View view() {
    final b = StringBuffer();
    final description = faintWithoutColour(styles.description);
    final fi = filteredItems;
    final cur = _safeCursor;

    // Title
    if (title.isNotEmpty) {
      b.writeln(styles.title.render(title));
      b.writeln();
    }

    // Filter bar
    if (filterMode || filter.isNotEmpty) {
      final prompt = styles.filterPrompt.render('/');
      final input = styles.filterInput.render(filter);
      final caret = filterMode ? '█' : '';
      b.writeln('$prompt $input$caret');
      b.writeln();
    }

    // Items (paginated viewport)
    if (fi.isEmpty) {
      b.writeln(styles.noResults.render('  No results'));
    } else {
      // Determine viewport scroll offset
      final viewportStart = _viewportStart(cur, fi.length, height);
      final viewportEnd = (viewportStart + height).clamp(0, fi.length);

      for (var i = viewportStart; i < viewportEnd; i++) {
        final item = fi[i];
        if (i == cur) {
          b.write('${styles.cursor.render('›')} ');
          b.writeln(styles.selectedTitle.render(item.title));
          if (showDescription && item.description.isNotEmpty) {
            b.writeln('  ${description.render(item.description)}');
          }
        } else {
          b.write('  ');
          b.writeln(styles.normalTitle.render(item.title));
          if (showDescription && item.description.isNotEmpty) {
            b.writeln('  ${description.render(item.description)}');
          }
        }
      }
    }

    // Status bar
    if (showStatusBar) {
      final total = items.length;
      final shown = fi.length;
      final label = filter.isNotEmpty ? '$shown/$total items' : '$total items';
      b.write(styles.statusBar.render(label));
    }

    return newView(b.toString());
  }

  /// Returns the viewport's starting index to keep [cursor] visible.
  static int _viewportStart(int cursor, int total, int height) {
    if (total <= height) return 0;
    // Center the cursor in the viewport when possible
    final ideal = cursor - height ~/ 2;
    return ideal.clamp(0, total - height);
  }
}
