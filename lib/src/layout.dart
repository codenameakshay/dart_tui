import 'dart:math' as math;

import 'ansi_state.dart';
import 'bubbles/style.dart' show getWidth;
import 'msg.dart' show Mouse;

/// How many cells one child of a [CellLayout.row] or [CellLayout.column] gets
/// along that row or column. See [splitCells] for the exact rules.
///
/// Bounds are in cells. When [min] is above [max], [min] wins. Negative
/// values count as 0. Percentages are read to a thousandth and count as at
/// most 1000, and weights count as at most 1000000.
final class LayoutSize {
  /// Exactly [cells] cells.
  const LayoutSize.fixed(int cells) : this._(_Kind.fixed, cells, cells, cells);

  /// [percent] of the space that is left after the gaps, kept between [min]
  /// (default 0) and [max] (default: no limit).
  const LayoutSize.percent(num percent, {int min = 0, int? max})
      : this._(_Kind.percent, percent, min, max);

  /// A share of the space the other children leave, kept between [min]
  /// (default 0) and [max] (default: no limit).
  ///
  /// Fill children share that space by [weight] (default 1): a weight of 2
  /// gets twice the cells of a weight of 1. A weight of 0 stays at [min].
  const LayoutSize.fill({int weight = 1, int min = 0, int? max})
      : this._(_Kind.fill, weight, min, max);

  const LayoutSize._(this._kind, this._amount, this.min, this.max);

  final _Kind _kind;
  final num _amount;

  /// The fewest cells this child takes, unless the total is too small.
  final int min;

  /// The most cells this child takes; null means no limit.
  final int? max;

  int get _low => math.max(0, min);

  /// The share as a whole number, so that ties are exact: thousandths of a
  /// percent, or the weight. Capped, so that the arithmetic cannot overflow.
  int get _share {
    if (!(_amount > 0)) return 0; // Also NaN.
    return _kind == _Kind.percent
        ? (math.min(_amount, 1000) * 1000).round()
        : math.min(_amount, 1000000).toInt();
  }
}

enum _Kind { fixed, percent, fill }

/// Splits [total] cells between [sizes], in order, with [gap] empty cells
/// between neighbours, and returns where each child starts and its size.
///
/// This is the arithmetic behind [CellLayout], for code that only needs
/// numbers:
///
/// ```dart
/// final [label, input] = splitCells(width, const [
///   LayoutSize.percent(30, max: 20),
///   LayoutSize.fill(),
/// ], gap: 1);
/// // label.size, input.start, input.size
/// ```
///
/// **Order.** Fixed children get their cells, percent children get their part
/// of the space left after the gaps, and fill children share the rest.
///
/// **Rounding.** Sizes are whole cells. Each share is rounded down, and the
/// cells left over go one each to the children with the largest dropped
/// fractions; the earlier child wins a tie. So 50% and 50% of 81 is 41 and 40,
/// and percentages that add up to 100 use every cell.
///
/// **Adding up.** Sizes and gaps never go over [total]. They add up to exactly
/// [total] when a fill child can still grow. Otherwise the cells left over
/// stay empty after the last child.
///
/// **Too small.** When the children do not fit, space is taken in this order:
///
/// 1. fill children, down to their `min`;
/// 2. percent children, down to their `min`;
/// 3. gaps, the last one first;
/// 4. fixed sizes and minimums, from the last child back to the first.
///
/// So the first children stay usable, and a child near the end can get size 0.
/// Negative totals and gaps count as 0.
List<({int start, int size})> splitCells(
  int total,
  List<LayoutSize> sizes, {
  int gap = 0,
}) {
  if (sizes.isEmpty) return const [];
  total = math.max(0, total);
  gap = gap.clamp(0, total);
  final cells = [for (final s in sizes) math.min(s._low, total)];

  // What the gaps, percent and fill children can use above the minimums.
  final spare = math.max(0, total - _sum(cells));
  var gapsLeft = math.min(gap * (sizes.length - 1), spare);
  final available = total - gapsLeft;
  if (spare > gapsLeft) {
    int bound(int i, int wanted) =>
        math.max(cells[i], math.min(wanted, sizes[i].max ?? total));

    // 100% is 100000 thousandths. Without a percent child these are all 0.
    final percents = _divide(available, 100000, [
      for (final s in sizes) s._kind == _Kind.percent ? s._share : 0,
    ]);
    _grow(sizes, cells, _Kind.percent, available - _sum(cells),
        [for (final (i, p) in percents.indexed) bound(i, p)]);
    _grow(sizes, cells, _Kind.fill, available - _sum(cells),
        [for (var i = 0; i < sizes.length; i++) bound(i, total)]);
  }

  final spans = <({int start, int size})>[];
  var start = 0;
  for (final wanted in cells) {
    final size = math.min(wanted, total - start);
    spans.add((start: start, size: size));
    final after = math.min(gap, gapsLeft);
    gapsLeft -= after;
    start += size + after;
  }
  return spans;
}

int _sum(Iterable<int> values) => values.fold(0, (sum, v) => sum + v);

/// Shares [extra] more cells between the children of [kind], in proportion to
/// their amounts, with each one kept between its size in [cells] and [high].
void _grow(
  List<LayoutSize> sizes,
  List<int> cells,
  _Kind kind,
  int extra,
  List<int> high,
) {
  var open = [
    for (final (i, s) in sizes.indexed)
      if (s._kind == kind && s._share > 0) i,
  ];
  // The space these children share, including what they already hold.
  var space = extra + _sum(open.map((i) => cells[i]));

  // As in CSS flexbox: find the children whose fair share breaks a bound, fix
  // the ones on the side that is further out, and share the rest again.
  while (open.isNotEmpty) {
    final shares = [for (final i in open) sizes[i]._share];
    final whole = _sum(shares);
    // How far each child's bound is from its fair share, times [whole].
    final off = [
      for (final (n, i) in open.indexed)
        (space * shares[n]).clamp(cells[i] * whole, high[i] * whole) -
            space * shares[n],
    ];
    final side = _sum(off);
    final stillOpen = <int>[];
    for (final (n, i) in open.indexed) {
      if (off[n] > 0 && side >= 0) {
        space -= cells[i];
      } else if (off[n] < 0 && side <= 0) {
        space -= cells[i] = high[i];
      } else {
        stillOpen.add(i);
      }
    }
    if (stillOpen.length == open.length) {
      final parts = _divide(space, whole, shares);
      for (final (n, i) in open.indexed) {
        cells[i] = parts[n];
      }
      return;
    }
    open = stillOpen;
  }
}

/// [space] * share / [whole] for each of [shares], in whole numbers that add
/// up to their rounded sum (largest remainder method; ties go to the earlier
/// one).
List<int> _divide(int space, int whole, List<int> shares) {
  final parts = [for (final s in shares) space * s ~/ whole];
  final rest = [for (final s in shares) space * s % whole];
  final order = [for (var i = 0; i < shares.length; i++) i]..sort((a, b) =>
      rest[a] != rest[b] ? rest[b].compareTo(rest[a]) : a.compareTo(b));
  for (final i in order.take((_sum(rest) + whole ~/ 2) ~/ whole)) {
    parts[i]++;
  }
  return parts;
}

/// A rectangle of terminal cells. [x] and [y] count from 0 at the top left,
/// like the coordinates of a [Mouse] event.
final class CellRect {
  /// Makes a rectangle with its top left cell at [x], [y].
  const CellRect(this.x, this.y, this.width, this.height);

  /// The first column.
  final int x;

  /// The first row.
  final int y;

  /// The number of columns.
  final int width;

  /// The number of rows.
  final int height;

  /// The first column after this rectangle.
  int get right => x + width;

  /// The first row after this rectangle.
  int get bottom => y + height;

  /// Whether it has no cells.
  bool get isEmpty => width <= 0 || height <= 0;

  /// Whether the cell at column [x], row [y] is inside. An empty rectangle
  /// contains nothing.
  bool contains(int x, int y) =>
      x >= this.x && x < right && y >= this.y && y < bottom;

  @override
  bool operator ==(Object other) =>
      other is CellRect &&
      other.x == x &&
      other.y == y &&
      other.width == width &&
      other.height == height;

  @override
  int get hashCode => Object.hash(x, y, width, height);

  @override
  String toString() => 'CellRect($x, $y, $width x $height)';
}

/// Rows and columns that split a width and height between their children.
///
/// Describe the screen once, then [render] it, or ask [rects] where each part
/// is (for mouse clicks, or to size a viewport in `update`):
///
/// ```dart
/// CellLayout get screen => CellLayout.column([
///       CellLayout(header, size: const LayoutSize.fixed(1)),
///       CellLayout.row(gap: 1, [
///         CellLayout(
///           list,
///           id: 'list',
///           size: const LayoutSize.percent(30, min: 20),
///         ),
///         CellLayout(id: 'detail', detail),
///       ]),
///     ]);
///
/// @override
/// View view() => newView(screen.render(width, height));
/// ```
///
/// Each child is built with the exact width and height it was given. What it
/// returns is padded with spaces or clipped to that size, so children always
/// line up: a wide character that does not fit is replaced by a space, escape
/// sequences are never cut, and colours and links left open end at the
/// child's edge. Inside a child, tabs become 4 spaces and other control
/// characters are dropped, because they would move the cursor.
///
/// A child with no width or no height is not built. It still has a rectangle.
/// A child can get 1 cell, which is too small for a border. `Style` counts a
/// negative width or height as 0, and what does not fit is clipped.
///
/// A layout only makes strings: it adds no colours, so `NO_COLOR` needs no
/// care, and it works the same in plain mode, at the size you pass.
final class CellLayout {
  /// One child, drawn by [build] with its exact width and height in cells.
  ///
  /// [size] (default: [LayoutSize.fill]) is its size along the row or column
  /// it is in; across it, a child always gets the full size. [id] is its key
  /// in [rects].
  const CellLayout(
    String Function(int width, int height) build, {
    this.size = const LayoutSize.fill(),
    this.id,
  })  : _build = build,
        _children = const [],
        _gap = 0,
        _isRow = false;

  /// Children side by side, with [gap] empty columns between them (default 0).
  /// Their [size]s are widths; each child gets the full height.
  const CellLayout.row(
    List<CellLayout> children, {
    int gap = 0,
    this.size = const LayoutSize.fill(),
    this.id,
  })  : _build = null,
        _children = children,
        _gap = gap,
        _isRow = true;

  /// Children stacked from top to bottom, with [gap] empty rows between them
  /// (default 0). Their [size]s are heights; each child gets the full width.
  const CellLayout.column(
    List<CellLayout> children, {
    int gap = 0,
    this.size = const LayoutSize.fill(),
    this.id,
  })  : _build = null,
        _children = children,
        _gap = gap,
        _isRow = false;

  /// The size along the parent row or column. The outermost layout ignores it.
  final LayoutSize size;

  /// The key of this part in [rects]; null leaves it out.
  final Object? id;

  final String Function(int width, int height)? _build;
  final List<CellLayout> _children;
  final int _gap;
  final bool _isRow;

  /// Draws everything in [width] x [height] cells: exactly [height] lines,
  /// each exactly [width] cells wide by [getWidth].
  ///
  /// Returns an empty string when [width] or [height] is 0 or less, for
  /// example before the first `WindowSizeMsg`.
  String render(int width, int height) => _lines(width, height).join('\n');

  /// Where each part with an [id] is when drawn in [width] x [height] cells,
  /// rows and columns included. Builds no child.
  ///
  /// Throws [ArgumentError] when two parts have the same [id].
  Map<Object, CellRect> rects(int width, int height) {
    final found = <Object, CellRect>{};
    _collect(
      CellRect(0, 0, math.max(0, width), math.max(0, height)),
      found,
    );
    return found;
  }

  void _collect(CellRect rect, Map<Object, CellRect> found) {
    if (id case final id?) {
      if (found.containsKey(id)) {
        throw ArgumentError.value(
            id, 'id', 'used by two parts of a CellLayout');
      }
      found[id] = rect;
    }
    final spans = _split(rect.width, rect.height);
    for (final (i, child) in _children.indexed) {
      final (:start, :size) = spans[i];
      child._collect(
        _isRow
            ? CellRect(rect.x + start, rect.y, size, rect.height)
            : CellRect(rect.x, rect.y + start, rect.width, size),
        found,
      );
    }
  }

  List<({int start, int size})> _split(int width, int height) => splitCells(
        _isRow ? width : height,
        [for (final child in _children) child.size],
        gap: _gap,
      );

  /// Exactly [height] lines of [width] cells, or none if there is no width.
  List<String> _lines(int width, int height) {
    if (width <= 0 || height <= 0) return const [];
    if (_build case final build?) {
      return _fit(build(width, height), width, height);
    }

    final spans = _split(width, height);
    if (_isRow) {
      final rows = List.generate(height, (_) => StringBuffer());
      var x = 0;
      for (final (i, child) in _children.indexed) {
        final (:start, :size) = spans[i];
        if (size == 0) continue;
        final gap = ' ' * (start - x);
        for (final (y, line) in child._lines(size, height).indexed) {
          rows[y]
            ..write(gap)
            ..write(line);
        }
        x = start + size;
      }
      final rest = ' ' * (width - x);
      return [for (final row in rows) '$row$rest'];
    }

    final blank = ' ' * width;
    final lines = <String>[];
    for (final (i, child) in _children.indexed) {
      final (:start, :size) = spans[i];
      if (size == 0) continue;
      while (lines.length < start) {
        lines.add(blank);
      }
      lines.addAll(child._lines(width, size));
    }
    while (lines.length < height) {
      lines.add(blank);
    }
    return lines;
  }
}

/// [content] as exactly [height] lines of [width] cells. Every line closes the
/// styles it opens; a style that goes on in the next line is opened again.
//
// ponytail: two halves of one grapheme (flag letters, Hangul jamo) in touching
// children still join on screen; separate them with a gap if it ever matters.
List<String> _fit(String content, int width, int height) {
  final state = AnsiStateTracker();
  final lines = <String>[];
  for (final line in content.split('\n').take(height)) {
    final out = StringBuffer(state.openSequence);
    var used = 0;
    String? close; // Set once the line is full.
    final runs = _asciiRuns(line);
    for (final token in runs ?? tokenizeAnsi(line)) {
      if (token.isControl) {
        // Past the edge, styles still count for the lines below.
        state.accept(token.value);
        if (close == null) out.write(token.value);
      } else if (close == null) {
        final isTab = token.value == '\t';
        final text = isTab ? '    ' : token.value;
        final cells = isTab ? 4 : token.width;
        // A control character, a broken escape, or a mark without its base.
        if (cells == 0) continue;
        if (used + cells > width) {
          if (isTab || runs != null) {
            out.write(text.substring(0, width - used));
            used = width;
          }
          close = state.closeSequence;
          continue;
        }
        // A joiner at the end would merge with whatever is drawn next.
        out.write(text.replaceAll(_endJoiner, ''));
        used += cells;
      }
    }
    out
      ..write(close ?? state.closeSequence)
      ..write(' ' * (width - used));
    lines.add(out.toString());
  }
  while (lines.length < height) {
    lines.add(' ' * width);
  }
  return lines;
}

final _endJoiner = RegExp('\u200d+\$');

/// The fast path for [_fit]: [line] as whole runs of text and SGR sequences,
/// or null when it has anything other than those and printable ASCII.
List<AnsiToken>? _asciiRuns(String line) {
  final runs = <AnsiToken>[];
  var i = 0;
  while (i < line.length) {
    final start = i;
    final isControl = line.codeUnitAt(i) == 0x1b;
    if (isControl) {
      if (!line.startsWith('[', ++i)) return null;
      // Digits, ':' and ';', then the final 'm'.
      do {
        i++;
      } while (i < line.length &&
          line.codeUnitAt(i) >= 0x30 &&
          line.codeUnitAt(i) <= 0x3b);
      if (!line.startsWith('m', i++)) return null;
    } else {
      while (i < line.length &&
          line.codeUnitAt(i) >= 0x20 &&
          line.codeUnitAt(i) <= 0x7e) {
        i++;
      }
      if (i == start) return null;
    }
    final run = line.substring(start, i);
    runs.add(AnsiToken(run, isControl ? 0 : run.length, isControl: isControl));
  }
  return runs;
}
