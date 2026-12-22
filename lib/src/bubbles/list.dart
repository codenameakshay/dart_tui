import 'package:characters/characters.dart';

import '../cmd.dart';
import '../model.dart';
import '../msg.dart';
import '../view.dart';
import 'style.dart';

/// A single item in a [ListModel].
final class ListItem {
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

  factory FullListStyles.forDarkBackground(bool isDark) =>
      isDark ? dark : light;

  factory FullListStyles.forBackground(int rgb) =>
      FullListStyles.forDarkBackground(isDarkRgb(rgb));

  /// Applied to the list header/title.
  final Style title;

  /// Applied to the selected item's title.
  final Style selectedTitle;

  /// Applied to unselected items' titles.
  final Style normalTitle;

  /// Applied to item description lines.
  final Style description;

  /// Applied to the cursor character (`›`).
  final Style cursor;

  /// Applied to the `/` filter prompt prefix.
  final Style filterPrompt;

  /// Applied to the filter input text.
  final Style filterInput;

  /// Applied to the status bar (`x/y` count line).
  final Style statusBar;

  /// Applied when no items match the filter.
  final Style noResults;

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
      isDim: true,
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
      isDim: true,
    ),
    noResults: Style(
      foregroundRgb: RgbColor(166, 173, 200),
      isDim: true,
    ),
  );

  static const FullListStyles light = FullListStyles(
    title: Style(foregroundRgb: RgbColor(76, 79, 105), isBold: true),
    selectedTitle: Style(
      foregroundRgb: RgbColor(239, 241, 245),
      backgroundRgb: RgbColor(136, 57, 239),
      isBold: true,
    ),
    normalTitle: Style(foregroundRgb: RgbColor(76, 79, 105)),
    description: Style(foregroundRgb: RgbColor(108, 111, 133)),
    cursor: Style(foregroundRgb: RgbColor(136, 57, 239), isBold: true),
    filterPrompt: Style(foregroundRgb: RgbColor(30, 102, 245), isBold: true),
    filterInput: Style(foregroundRgb: RgbColor(76, 79, 105)),
    statusBar: Style(foregroundRgb: RgbColor(108, 111, 133)),
    noResults: Style(foregroundRgb: RgbColor(108, 111, 133)),
  );

  /// Defaults remain optimized for dark terminal backgrounds.
  static const FullListStyles defaults = dark;
}

/// A scrollable list with keyboard navigation and incremental text filtering.
///
/// Keyboard shortcuts:
/// - `↑` / `k`: move cursor up
/// - `↓` / `j`: move cursor down
/// - `/`: enter filter mode
/// - `Esc` or `ctrl+c` in filter mode: clear filter and exit filter mode
/// - Backspace in filter mode: delete last filter character
/// - Any printable key in filter mode: append to filter
/// - `Enter`: (propagated to parent model for selection handling)
///
/// Typical embedding:
/// ```dart
/// (Model, Cmd?) update(Msg msg) {
///   final (nextList, cmd) = listModel.update(msg);
///   listModel = nextList as ListModel;
///   if (msg is KeyMsg && msg.key == 'enter') {
///     handleSelection(listModel.selected);
///   }
///   return (this.copyWith(list: listModel), cmd);
/// }
/// ```
final class ListModel extends Model {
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

  /// Cursor position within [filteredItems].
  final int cursor;

  /// Optional list title displayed above the item list.
  final String title;

  /// Maximum number of item rows to show at once (viewport height).
  final int height;

  /// Vertical screen offset (rows) of this component's top edge.
  ///
  /// Set by the parent to enable click-to-select mouse handling. Leave at 0
  /// when the component renders at the top of the screen.
  final int viewOffsetY;

  /// Current filter query string.
  final String filter;

  /// Whether the user is currently typing a filter query.
  final bool filterMode;

  final FullListStyles styles;

  /// Whether to render the status bar (`x/y items`).
  final bool showStatusBar;

  /// Whether to render item descriptions.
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
    final q = filter.toLowerCase();
    return items
        .where((item) => _fuzzyMatch(item._filterKey.toLowerCase(), q))
        .toList();
  }

  /// The currently highlighted item, or null if the list is empty.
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
    if (msg is! KeyMsg) return (this, null);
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

  /// Remove the item at [index]; a no-op when out of range.
  ListModel removeItemAt(int index) {
    if (index < 0 || index >= items.length) return this;
    return withItems([...items]..removeAt(index));
  }

  /// Replace the item at [index]; a no-op when out of range.
  ListModel setItemAt(int index, ListItem item) {
    if (index < 0 || index >= items.length) return this;
    return _withState(items: [...items]..[index] = item);
  }

  /// Move the cursor to [index] (clamped to the list bounds).
  ListModel select(int index) => _withState(
        cursor: index.clamp(0, items.isEmpty ? 0 : items.length - 1),
      );

  // ── View ───────────────────────────────────────────────────────────────────

  @override
  View view() {
    final b = StringBuffer();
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
            b.writeln('  ${styles.description.render(item.description)}');
          }
        } else {
          b.write('  ');
          b.writeln(styles.normalTitle.render(item.title));
          if (showDescription && item.description.isNotEmpty) {
            b.writeln('  ${styles.description.render(item.description)}');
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

// ── Fuzzy matching ─────────────────────────────────────────────────────────────

/// Returns `true` if all characters of [query] appear in [text] in order
/// (case-insensitive subsequence match — the same algorithm used by most fuzzy
/// finders).
bool _fuzzyMatch(String text, String query) {
  if (query.isEmpty) return true;
  var ti = 0;
  var qi = 0;
  while (ti < text.length && qi < query.length) {
    if (text[ti] == query[qi]) {
      qi++;
    }
    ti++;
  }
  return qi == query.length;
}
