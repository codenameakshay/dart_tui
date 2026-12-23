import 'dart:math' as math;

import 'package:characters/characters.dart';
import '../cmd.dart';
import '../grapheme_width.dart';
import '../model.dart';
import '../msg.dart';
import '../view.dart';
import 'first_visible.dart';
import 'style.dart';

/// A column definition for [TableModel].
final class TableColumn {
  /// Creates a column with the header [title] and a [width] in terminal cells.
  const TableColumn({required this.title, required this.width});

  /// The header text. It is cut to [width] when it is longer, and padded with
  /// spaces when it is shorter.
  final String title;

  /// The width of the column in terminal cells. Cells and the header are cut or
  /// padded to it. The column separator is not part of it.
  final int width;
}

/// Per-cell style callback. [row] is the 0-based data row index (not counting
/// the header). [col] is the 0-based column index. Return the [Style] to apply
/// to that cell's text, or `null` to use the default row style.
typedef TableStyleFunc = Style? Function(int row, int col);

/// Style configuration for [TableModel].
final class TableStyles {
  /// Creates the styles of the table. Each one defaults to no styling.
  const TableStyles({
    this.header = const Style(),
    this.selectedRow = const Style(),
    this.normalRow = const Style(),
    this.separator = const Style(),
    this.styleFunc,
  });

  /// Applied to header cell text.
  final Style header;

  /// Applied to the currently selected data row.
  final Style selectedRow;

  /// Applied to all non-selected data rows.
  final Style normalRow;

  /// Applied to the line between header and rows, and between columns.
  final Style separator;

  /// Optional per-cell override. When non-null, called for each data cell
  /// instead of [selectedRow] / [normalRow]. Return `null` to fall back to
  /// the default row style.
  final TableStyleFunc? styleFunc;

  /// Default styles using the Catppuccin Mocha palette.
  static const TableStyles defaults = TableStyles(
    header: Style(
      foregroundRgb: RgbColor(205, 214, 244), // Text
      isBold: true,
      isUnderline: true,
    ),
    selectedRow: Style(
      backgroundRgb: RgbColor(49, 50, 68), // Surface0
    ),
    normalRow: Style(
      foregroundRgb: RgbColor(205, 214, 244), // Text
    ),
    separator: Style(
      foregroundRgb: RgbColor(88, 91, 112), // Surface2
    ),
  );
}

/// Tabular data viewer with keyboard navigation.
///
/// ```dart
/// final table = TableModel(
///   columns: const [TableColumn(title: 'Name', width: 12)],
///   rows: const [['alpha'], ['beta']],
/// );
/// ```
final class TableModel extends Model {
  /// Creates a table of [rows] under [columns]. The cursor starts on the first
  /// row, and up to 10 rows are shown. A row with fewer cells than there are
  /// columns shows empty cells, and extra cells are not drawn.
  TableModel({
    required this.columns,
    required this.rows,
    this.cursor = 0,
    this.scrollOffset = 0,
    this.height = 10,
    this.styles = TableStyles.defaults,
    this.viewOffsetY = 0,
  });

  /// The columns, from left to right.
  final List<TableColumn> columns;

  /// The data rows, without the header. Each row is a list of cell texts.
  final List<List<String>> rows;

  /// The 0-based index of the selected data row, not counting the header. A
  /// cursor past the last row selects no row.
  final int cursor;

  /// The 0-based index of the first data row to show, as it was given.
  ///
  /// The table starts at another row when the row at [cursor] would not show, or
  /// when lines would stay empty below the last row, for example after [height]
  /// changed. To scroll without a selected row, set [cursor] to -1.
  final int scrollOffset;

  /// The maximum number of data rows shown, not counting the header and
  /// separator. The default is 10.
  final int height;

  /// The colours of the header, the rows and the separators.
  final TableStyles styles;

  /// Vertical screen offset (rows) of this component's top edge.
  ///
  /// Set by the parent to enable click-to-select mouse handling. The header and
  /// separator take 2 rows, so data rows start at `viewOffsetY + 2`. Leave at 0
  /// when the component renders at the top.
  final int viewOffsetY;

  /// Returns a copy with the given fields changed. A parameter that is left
  /// out, or null, keeps the current value. No field is nullable, so none needs
  /// a clear parameter.
  ///
  /// With other [rows] and no [cursor], a cursor that is on a row stays on one:
  /// on the last when there are fewer rows now. Without any rows it is 0.
  TableModel copyWith({
    List<TableColumn>? columns,
    List<List<String>>? rows,
    int? cursor,
    int? scrollOffset,
    int? height,
    TableStyles? styles,
    int? viewOffsetY,
  }) =>
      TableModel(
        columns: columns ?? this.columns,
        rows: rows ?? this.rows,
        cursor: cursor ?? (rows == null ? this.cursor : _cursorIn(rows)),
        scrollOffset: scrollOffset ?? this.scrollOffset,
        height: height ?? this.height,
        styles: styles ?? this.styles,
        viewOffsetY: viewOffsetY ?? this.viewOffsetY,
      );

  /// The cursor for other [rows]. One that selects no row stays as it is.
  int _cursorIn(List<List<String>> rows) =>
      cursor < 0 || cursor >= this.rows.length
          ? cursor
          : math.min(cursor, math.max(0, rows.length - 1));

  /// The first row to show, with the row at the cursor in the window.
  int get _top => firstVisibleRow(
        offset: scrollOffset,
        cursor: cursor,
        height: height,
        count: rows.length,
      );

  TableModel _moveCursor(int delta) {
    final newCursor =
        (cursor + delta).clamp(0, rows.isEmpty ? 0 : rows.length - 1);
    final newOffset = firstVisibleRow(
      offset: _top,
      cursor: newCursor,
      height: height,
      count: rows.length,
    );
    return copyWith(cursor: newCursor, scrollOffset: newOffset);
  }

  /// Moves the cursor through the data rows. It handles up/k and down/j (one
  /// row), pgup and pgdown (by [height] rows), home and end (to the first and
  /// last row), and the mouse wheel (one row). A left click on a data row
  /// selects that row. [viewOffsetY] is the screen row of the table's top edge.
  /// Returns a [TableModel] as [Model], so cast it. The command is always null.
  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is MouseClickMsg || msg is MouseWheelMsg) {
      final mouse = (msg as MouseMsg).mouse;
      switch (mouse.button) {
        case MouseButton.wheelUp:
          return (_moveCursor(-1), null);
        case MouseButton.wheelDown:
          return (_moveCursor(1), null);
        case MouseButton.left:
          // Header occupies 2 rows (header + separator line)
          const headerRows = 2;
          final relY = mouse.y - viewOffsetY - headerRows;
          if (relY >= 0 && relY < height) {
            final idx = _top + relY;
            if (idx >= 0 && idx < rows.length) {
              return (_moveCursor(idx - cursor), null);
            }
          }
          return (this, null);
        default:
          return (this, null);
      }
    }
    if (msg is! KeyMsg || msg is KeyReleaseMsg) return (this, null);
    switch (msg.key) {
      case 'up':
      case 'k':
        return (_moveCursor(-1), null);
      case 'down':
      case 'j':
        return (_moveCursor(1), null);
      case 'pgup':
        return (_moveCursor(-height), null);
      case 'pgdown':
        return (_moveCursor(height), null);
      case 'home':
        return (_moveCursor(-cursor), null);
      case 'end':
        return (_moveCursor(rows.length - cursor), null);
      default:
        return (this, null);
    }
  }

  /// Draws the header, a separator line and the visible rows. The selected row
  /// starts with a `›`. Each line starts with two cells, and the columns are
  /// separated by ` │ `. The table draws no border.
  @override
  View view() {
    final b = StringBuffer();
    final columnSeparator = styles.separator.render(' │ ');

    // Header
    final headerCells = columns.map((c) {
      final visWidth = textWidth(c.title);
      final title = visWidth > c.width
          ? _truncateVisible(c.title, c.width)
          : c.title + ' ' * (c.width - visWidth);
      return styles.header.render(title);
    }).join(columnSeparator);
    b.writeln('  $headerCells');

    // Separator
    final sepLine = columns.map((c) => '─' * c.width).join('─┼─');
    b.writeln('  ${styles.separator.render(sepLine)}');

    // Rows
    final top = _top;
    final end = (top + height).clamp(0, rows.length);
    for (var i = top; i < end; i++) {
      final dataRowIndex = i; // 0-based data row index for styleFunc
      final row = rows[i];
      final isSelected = i == cursor;
      final cells = List.generate(columns.length, (ci) {
        final cell = ci < row.length ? row[ci] : '';
        final visWidth = textWidth(cell);
        final truncated = visWidth > columns[ci].width
            ? _truncateVisible(cell, columns[ci].width)
            : cell + ' ' * (columns[ci].width - visWidth);
        // Per-cell styleFunc takes priority
        final cellStyle = styles.styleFunc?.call(dataRowIndex, ci) ??
            (isSelected ? styles.selectedRow : styles.normalRow);
        return cellStyle.render(truncated);
      });
      final line = cells.join(columnSeparator);
      b.write(
          isSelected ? '${styles.selectedRow.render('›')} $line' : '  $line');
      if (i < end - 1) b.writeln();
    }

    return newView(b.toString());
  }

  static String _truncateVisible(String s, int maxWidth) {
    if (maxWidth <= 0) return '';
    var currentWidth = 0;
    final b = StringBuffer();
    for (final char in s.characters) {
      final charWidth = graphemeWidth(char);
      if (currentWidth + charWidth > maxWidth) break;
      b.write(char);
      currentWidth += charWidth;
    }
    if (currentWidth < maxWidth) b.write(' ' * (maxWidth - currentWidth));
    return b.toString();
  }
}
