import 'dart:math' as math;

import '../cmd.dart';
import '../model.dart';
import '../msg.dart' show Msg;
import '../view.dart';
import 'chart.dart';
import 'style.dart';

/// One bar of a [BarChartModel].
final class ChartBar {
  const ChartBar(this.label, this.value, {this.style});

  /// The name next to the bar. May hold wide characters and emoji.
  final String label;

  /// The length of the bar. NaN draws no bar.
  final num value;

  /// Style of this bar. Defaults to the first of [ChartStyles.series].
  final Style? style;
}

/// The direction the bars of a [BarChartModel] grow in.
enum BarChartDirection {
  /// One row per bar, growing to the right. Best for long labels.
  horizontal,

  /// Columns, growing up.
  vertical,
}

/// Compares values as bars, one per label.
///
/// ```dart
/// BarChartModel(
///   bars: [ChartBar('api', 42), ChartBar('web', 17)],
///   width: 30,
///   height: 2,
/// )
/// ```
///
/// It only displays [bars]: [update] returns the same model. Build a new one
/// when the data changes.
///
/// **Size.** The view is always [width] x [height] cells, padded with spaces.
/// A size of 0 or less gives an empty view. When space is short, the values go
/// first, then the labels, then the axis; the bars stay to the end. Labels are
/// cut to a third of the width (horizontal) or to the bar (vertical), and
/// vertical bars show their values only when all of them fit. Bars have a gap of
/// one cell between them when every bar fits with it.
///
/// **Data.** Bars always start at zero, and negative values grow the other way
/// from the axis. A value that is not zero always shows, however small. NaN
/// has no bar and the value `n/a`; an infinite bar has the full length. Bars
/// that do not fit are left out from the end, and counted where there is room
/// for it, as in `+3 more`.
/// Without bars the chart shows [emptyText].
///
/// **Plain mode.** A program in plain mode prints the chart as it is. Use
/// [plainText] for a log or a screen reader.
final class BarChartModel extends Model {
  /// Creates a bar chart. [min] must not be greater than [max] (asserted).
  BarChartModel({
    required this.bars,
    this.width = 40,
    this.height = 10,
    this.direction = BarChartDirection.horizontal,
    this.min,
    this.max,
    this.showValues = true,
    this.formatValue,
    this.emptyText = 'No data',
    this.glyphs = ChartGlyphs.unicode,
    this.styles = ChartStyles.defaults,
  }) : assert(min == null || max == null || min <= max,
            'min must not be greater than max');

  /// The bars, in the order they are drawn. The list is not copied.
  final List<ChartBar> bars;

  /// Width in cells. Defaults to 40.
  final int width;

  /// Height in cells. Defaults to 10.
  final int height;

  /// Defaults to [BarChartDirection.horizontal].
  final BarChartDirection direction;

  /// Lowest end of the scale. Defaults to the lowest value. The scale always
  /// includes zero.
  final num? min;

  /// Highest end of the scale. Defaults to the highest value. The scale always
  /// includes zero.
  final num? max;

  /// Whether to write each value. Defaults to true.
  final bool showValues;

  /// Formats the values. By default they have up to three significant digits
  /// and a k, M, G or T suffix, as in `1.25k`.
  final ChartValueFormat? formatValue;

  /// Shown when there are no [bars]. Defaults to `No data`.
  final String emptyText;

  /// The characters to draw with. Defaults to [ChartGlyphs.unicode].
  final ChartGlyphs glyphs;

  final ChartStyles styles;

  // The steps of one cell, thinnest first. Unicode has eighths that grow right
  // and up, but only halves that grow left and down.
  static const _right = ['▏', '▎', '▍', '▌', '▋', '▊', '▉', '█'];
  static const _left = ['▐', '█'];
  static const _up = ['▁', '▂', '▃', '▄', '▅', '▆', '▇', '█'];
  static const _down = ['▀', '█'];
  static const _ascii = ['#'];

  bool get _isAscii => glyphs == ChartGlyphs.ascii;

  @override
  (Model, Cmd?) update(Msg msg) => (this, null);

  @override
  View view() {
    final grid = ChartGrid(width, height);
    if (grid.isEmpty) return newView('');
    if (bars.isEmpty) {
      grid.textCenter(
          0, (grid.height - 1) ~/ 2, emptyText, styles.label, grid.width);
    } else if (direction == BarChartDirection.horizontal) {
      _horizontal(grid);
    } else {
      _vertical(grid);
    }
    return newView(grid.render());
  }

  String _format(ChartBar bar) {
    final value = bar.value.toDouble();
    return chartText(formatValue?.call(value) ?? formatChartValue(value));
  }

  static int _widest(Iterable<String> texts) =>
      texts.fold(0, (w, text) => math.max(w, getWidth(text)));

  void _horizontal(ChartGrid grid) {
    final shown = _fit(grid.height);
    final labels = [for (final bar in shown) chartText(bar.label)];
    final values = [for (final bar in shown) _format(bar)];

    var spare = grid.width - 6; // The bars keep 6 cells.
    final axis = spare >= 1 ? 1 : 0;
    spare -= axis;
    final longest = _widest(labels);
    var labelWidth =
        math.min(longest, math.min(grid.width ~/ 3, math.max(0, spare - 1)));
    if (labelWidth < math.min(longest, 3)) labelWidth = 0;
    final left = labelWidth == 0 ? 0 : labelWidth + 1;
    spare -= left;
    // Values go before labels: none without the labels.
    final valueWidth =
        showValues && (left > 0 || longest == 0) ? _widest(values) : 0;
    final right = valueWidth > 0 && spare > valueWidth ? valueWidth + 1 : 0;

    final scale = _BarScale(this, grid.width - left - right - axis);
    final zero = left + scale.below;
    final gap = grid.height >= bars.length * 2 - 1 ? 1 : 0;
    final end = (shown.length - 1) * (gap + 1);
    for (var y = 0; axis > 0 && y <= end; y++) {
      grid.put(zero, y, _isAscii ? '|' : '│', styles.axis);
    }
    for (var i = 0; i < shown.length; i++) {
      final y = i * (gap + 1);
      final bar = shown[i];
      final style = bar.style ?? chartSeriesStyle(styles, 0);
      if (left > 0) grid.text(0, y, labels[i], styles.label, labelWidth);
      final below = bar.value < 0;
      final cells = scale.cells(bar.value, below ? _left : _right);
      for (var step = 0; step < cells.length; step++) {
        final x = below ? zero - 1 - step : zero + axis + step;
        grid.put(x, y, cells[step], style);
      }
      if (right > 0) {
        grid.textRight(
            grid.width - valueWidth, y, values[i], styles.value, valueWidth);
      }
    }
    if (shown.length < bars.length && grid.height > 1) {
      _more(grid, shown.length);
    }
  }

  void _vertical(ChartGrid grid) {
    final shown = bars.length <= grid.width
        ? bars
        : bars.sublist(0, grid.width); // One cell each, without a gap.
    final gap = grid.width >= shown.length * 2 - 1 ? 1 : 0;
    final barWidth = (grid.width - gap * (shown.length - 1)) ~/ shown.length;
    final values = [for (final bar in shown) _format(bar)];

    var spare = grid.height - 3; // The bars keep 3 rows.
    final axis = spare >= 1 ? 1 : 0;
    spare -= axis;
    final hasLabels = shown.any((bar) => chartText(bar.label).isNotEmpty) ||
        shown.length < bars.length;
    final labelRow = spare >= 1 && hasLabels ? 1 : 0;
    spare -= labelRow;
    final valueRow =
        spare >= 1 && showValues && _widest(values) <= barWidth ? 1 : 0;

    final scale = _BarScale(this, grid.height - axis - labelRow - valueRow);
    final zero = valueRow + scale.above;
    if (axis > 0) {
      for (var x = 0; x < grid.width; x++) {
        grid.put(x, zero, _isAscii ? '-' : '─', styles.axis);
      }
    }
    for (var i = 0; i < shown.length; i++) {
      final bar = shown[i];
      final style = bar.style ?? chartSeriesStyle(styles, 0);
      final left = i * (barWidth + gap);
      final below = bar.value < 0;
      final cells = scale.cells(bar.value, below ? _down : _up);
      for (var step = 0; step < cells.length; step++) {
        final y = below ? zero + axis + step : zero - 1 - step;
        for (var x = 0; x < barWidth; x++) {
          grid.put(left + x, y, cells[step], style);
        }
      }
      if (valueRow > 0) {
        final top = zero - 1 - (below ? 0 : cells.length);
        grid.textCenter(left, top, values[i], styles.value, barWidth);
      }
      if (labelRow > 0 && shown.length == bars.length) {
        grid.textCenter(
            left, grid.height - 1, bar.label, styles.label, barWidth);
      }
    }
    if (labelRow > 0 && shown.length < bars.length) _more(grid, shown.length);
  }

  /// The bars that fit in [rows], with one row left for the `+N more` line.
  List<ChartBar> _fit(int rows) =>
      bars.length <= rows ? bars : bars.sublist(0, math.max(1, rows - 1));

  void _more(ChartGrid grid, int shown) => grid.text(0, grid.height - 1,
      '+${bars.length - shown} more', styles.label, grid.width);

  /// The data as text, one `label: value` line per bar, or [emptyText]
  /// without bars. It holds every bar, also those that do not fit in the view.
  String plainText() {
    if (bars.isEmpty) return chartText(emptyText);
    return [
      for (final bar in bars)
        '${chartText(bar.label)}: '
            '${chartPlainValue(bar.value.toDouble(), formatValue)}',
    ].join('\n');
  }
}

/// Splits the cells of a bar chart at zero and measures bars in cells.
final class _BarScale {
  _BarScale(BarChartModel chart, this._size)
      : _ascii = chart.glyphs == ChartGlyphs.ascii {
    final (dataLo, dataHi) = chartRange(
      [for (final bar in chart.bars) bar.value],
      min: chart.min,
      max: chart.max,
    );
    final lo = math.min(0.0, dataLo);
    final hi = lo == 0 && dataHi <= 0 ? 1.0 : math.max(0.0, dataHi);
    // As shares of the larger side, so that no sum can overflow.
    _unit = math.max(-lo, hi);
    final down = -lo / _unit, up = hi / _unit;
    // Each side that has values gets at least one cell.
    var cells = (_size * down / (down + up)).round();
    if (_size > 1 && lo < 0) cells = math.max(1, cells);
    if (_size > 1 && hi > 0) cells = math.min(_size - 1, cells);
    below = cells;
    above = _size - below;
    // One scale for both sides, so that their bars can be compared.
    _perUnit = math.min(
      below > 0 && down > 0 ? below / down : double.infinity,
      above > 0 && up > 0 ? above / up : double.infinity,
    );
  }

  final int _size;
  final bool _ascii;
  late final double _unit, _perUnit;

  /// Cells for negative and for positive values.
  late final int below, above;

  /// The characters of the bar for [value], from zero outwards, out of the
  /// [steps] of one cell.
  List<String> cells(num value, List<String> steps) {
    final side = value < 0 ? below : above;
    if (value.isNaN || value == 0 || side == 0) return const [];
    final glyphs = _ascii ? BarChartModel._ascii : steps;
    final share = value.isInfinite ? 1.0 : value.abs() / _unit;
    final length = value.isInfinite
        ? side.toDouble()
        : math.min(share * _perUnit, side.toDouble());
    final total = math.max(1, (length * glyphs.length).round());
    final rest = total % glyphs.length;
    return [
      for (var i = 0; i < total ~/ glyphs.length; i++) glyphs.last,
      if (rest > 0) glyphs[rest - 1],
    ];
  }
}
