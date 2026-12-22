import 'dart:math' as math;

import '../cmd.dart';
import '../model.dart';
import '../msg.dart' show Msg;
import '../view.dart';
import 'chart.dart';
import 'style.dart';

/// One line of a [LineChartModel].
final class ChartSeries {
  const ChartSeries(this.label, this.values, {this.style, this.marker});

  /// The name in the legend. May hold wide characters and emoji.
  final String label;

  /// The values, oldest first. NaN leaves a gap. The list is not copied.
  final List<num> values;

  /// Style of the line. Defaults to the entry of [ChartStyles.series] at the
  /// position of this series.
  final Style? style;

  /// The character that marks this line on the chart and in the legend.
  ///
  /// Defaults to one of `●▲■◆○△`, or of `*+ox#@` with [ChartGlyphs.ascii], by
  /// position. A marker that is not one cell wide is replaced by the default.
  final String? marker;
}

/// Draws one or more series as lines, with axes and a legend.
///
/// ```dart
/// LineChartModel(
///   series: [
///     ChartSeries('web', [12, 18, 9, 22]),
///     ChartSeries('api', [5, 7, 6, 11]),
///   ],
///   xLabels: ['09:00', '12:00'],
/// )
/// ```
///
/// It only displays [series]: [update] returns the same model. Build a new one
/// when the data changes.
///
/// **Size.** The view is always [width] x [height] cells, padded with spaces.
/// A size of 0 or less gives an empty view. When space is short, the legend
/// goes first, then the labels, then the axes; the lines stay to the end.
///
/// **Data.** The values of the longest series are spread over the full width,
/// and the other series use the same positions, so shorter ones end early. Pad
/// a live feed with NaN to keep its positions fixed. Lines are drawn with
/// braille dots, two across and four down in each cell. With more values than
/// dots, each column of dots covers everything from the lowest to the highest
/// of its values, so peaks and dips both stay visible. Infinite values, and
/// values outside [min] and [max], are drawn at the edge. Without any value
/// the chart shows [emptyText].
///
/// **Without colour.** With two or more series, each line carries its own
/// marker, and the legend shows it. With [ChartGlyphs.ascii] the whole line is
/// made of its marker. Markers and colours repeat after six series. Where lines
/// cross in one cell, the later series is on top.
///
/// **Plain mode.** A program in plain mode prints the chart as it is. Use
/// [plainText] for a log or a screen reader.
final class LineChartModel extends Model {
  /// Creates a line chart. [min] must not be greater than [max] (asserted).
  LineChartModel({
    required this.series,
    this.width = 60,
    this.height = 12,
    this.min,
    this.max,
    this.xLabels = const [],
    this.formatValue,
    this.showLegend = true,
    this.emptyText = 'No data',
    this.glyphs = ChartGlyphs.unicode,
    this.styles = ChartStyles.defaults,
  }) : assert(min == null || max == null || min <= max,
            'min must not be greater than max');

  /// The lines, drawn in this order. The list is not copied.
  final List<ChartSeries> series;

  /// Width in cells. Defaults to 60.
  final int width;

  /// Height in cells. Defaults to 12.
  final int height;

  /// Bottom of the value axis. Defaults to the lowest value.
  final num? min;

  /// Top of the value axis. Defaults to the highest value.
  final num? max;

  /// Labels under the chart, spread evenly from the left to the right end.
  /// Labels that would touch another one are left out; the first and the last
  /// go before the others. Defaults to none.
  final List<String> xLabels;

  /// Formats the labels of the value axis. By default they have a k, M, G or T
  /// suffix, and three significant digits or as many as it takes to tell them
  /// apart.
  final ChartValueFormat? formatValue;

  /// Whether to name the lines above the chart. Defaults to true. One series
  /// alone never has a legend.
  final bool showLegend;

  /// Shown when there is no value to draw. Defaults to `No data`.
  final String emptyText;

  /// The characters to draw with. Defaults to [ChartGlyphs.unicode].
  final ChartGlyphs glyphs;

  final ChartStyles styles;

  static const _markers = ['●', '▲', '■', '◆', '○', '△'];
  static const _asciiMarkers = ['*', '+', 'o', 'x', '#', '@'];

  /// The bit of each dot in a braille character, by column and row.
  static const _dots = [
    [0x01, 0x02, 0x04, 0x40],
    [0x08, 0x10, 0x20, 0x80],
  ];

  bool get _isAscii => glyphs == ChartGlyphs.ascii;

  @override
  (Model, Cmd?) update(Msg msg) => (this, null);

  @override
  View view() {
    final grid = ChartGrid(width, height);
    if (grid.isEmpty) return newView('');
    final (lo, hi) = _range();

    // Hand out rows and columns. The plot keeps 8 x 3 cells.
    final axis = grid.width > 8 && grid.height > 3 ? 1 : 0;
    var spare = grid.height - 3 - axis;
    final xLabelRow = axis > 0 && spare > 0 && xLabels.isNotEmpty ? 1 : 0;
    spare -= xLabelRow;
    var plotHeight = grid.height - axis - xLabelRow;
    var ticks = _ticks(plotHeight, lo, hi);
    var labelWidth = axis > 0 ? _scaleWidth(grid.width, ticks) : 0;
    // The legend goes before the scale, and needs a cell for each name.
    final legendRow = labelWidth > 0 &&
            spare > 0 &&
            showLegend &&
            series.length > 1 &&
            grid.width - labelWidth - axis >= series.length * 5 - 2
        ? 1
        : 0;
    if (legendRow > 0) {
      ticks = _ticks(--plotHeight, lo, hi);
      labelWidth = _scaleWidth(grid.width, ticks);
    }

    final left = labelWidth + axis;
    final plot = _Plot(
      grid.width - left,
      plotHeight,
      _isAscii ? 1 : 2,
      _isAscii ? 1 : 4,
    );

    if (axis > 0) {
      final bottom = legendRow + plotHeight;
      for (var y = legendRow; y < bottom; y++) {
        grid.put(labelWidth, y, _isAscii ? '|' : '│', styles.axis);
      }
      grid.put(labelWidth, bottom, _isAscii ? '+' : '└', styles.axis);
      for (var x = left; x < grid.width; x++) {
        grid.put(x, bottom, _isAscii ? '-' : '─', styles.axis);
      }
      if (labelWidth > 0) {
        for (final (share, text) in ticks) {
          final y = legendRow + plot.dotRow(share) ~/ plot.dotsDown;
          grid.textRight(0, y, text, styles.label, labelWidth);
          grid.put(labelWidth, y, _isAscii ? '+' : '┤', styles.axis);
        }
      }
      if (xLabelRow > 0) _drawXLabels(grid, left, bottom + 1, plot.width);
    }
    if (legendRow > 0) _drawLegend(grid, left, plot.width);
    _drawLines(grid, plot, left, legendRow, lo, hi);
    return newView(grid.render());
  }

  (double, double) _range() {
    var (lo, hi) =
        chartRange(series.expand((s) => s.values), min: min, max: max);
    if (lo < hi) return (lo, hi);
    // Flat data: make room around it, but keep a limit the caller chose.
    final room = lo == 0 ? 1.0 : lo.abs() / 2;
    final up = max == null || min != null;
    if (min == null && (lo != 0 || !up)) lo -= room;
    if (up) hi += room;
    const most = double.maxFinite;
    return (lo.clamp(-most, most), hi.clamp(-most, most));
  }

  /// The labels of the value axis and their share of the range.
  List<(double, String)> _ticks(int rows, double lo, double hi) {
    final steps = switch (rows) { >= 9 => 4, >= 5 => 2, _ => 1 };
    final values = <double>[];
    for (var i = 0; i <= steps; i++) {
      final at = i / steps;
      // Halved first, so that a very large range cannot overflow.
      final half = lo / 2 * (1 - at) + hi / 2 * at;
      // Rounding can miss zero by a hair, and 1e-17 is not a useful label.
      values.add(half.abs() < (hi / 2 - lo / 2) * 1e-9 ? 0 : half * 2);
    }
    final texts = formatChartScale(values, formatValue);
    return [
      for (var i = 0; i <= steps; i++) (i / steps, chartText(texts[i])),
    ];
  }

  /// The width of the value labels, or 0 when they leave too little room.
  static int _scaleWidth(int width, List<(double, String)> ticks) {
    final widest =
        ticks.fold<int>(0, (w, tick) => math.max(w, getWidth(tick.$2)));
    return width < 9 + widest ? 0 : widest;
  }

  String _marker(int index) {
    final own = series[index].marker;
    if (own != null && getWidth(own) == 1 && chartText(own) == own) return own;
    final defaults = _isAscii ? _asciiMarkers : _markers;
    return defaults[index % defaults.length];
  }

  Style _style(int index) =>
      series[index].style ?? chartSeriesStyle(styles, index);

  void _drawLegend(ChartGrid grid, int left, int room) {
    final names = [for (final s in series) chartText(s.label)];
    // Two cells for the marker and its space, and two between names.
    final fixed = series.length * 2 + (series.length - 1) * 2;
    var most = names.fold<int>(0, (w, name) => math.max(w, getWidth(name)));
    final total = names.fold<int>(fixed, (w, name) => w + getWidth(name));
    if (total > room) most = (room - fixed) ~/ series.length;
    var x = left;
    for (var i = 0; i < series.length; i++) {
      final name = truncate(names[i], most);
      grid.put(x, 0, _marker(i), _style(i));
      grid.text(x + 2, 0, name, styles.label, most);
      x += getWidth(name) + 4;
    }
  }

  void _drawXLabels(ChartGrid grid, int left, int y, int room) {
    final last = xLabels.length - 1;
    final taken = <(int, int)>[];
    for (final i in [0, if (last > 0) last, for (var i = 1; i < last; i++) i]) {
      final text = truncate(chartText(xLabels[i]), room);
      final cells = getWidth(text);
      final center = last == 0 ? 0 : i * (room - 1) / last;
      final x = (center - (cells - 1) / 2).round().clamp(0, room - cells);
      final end = x + cells;
      if (taken.any((t) => x <= t.$2 && end >= t.$1)) continue;
      taken.add((x, end));
      grid.text(left + x, y, text, styles.label, cells);
    }
  }

  void _drawLines(
      ChartGrid grid, _Plot plot, int left, int top, double lo, double hi) {
    final longest = series.fold<int>(0, (n, s) => math.max(n, s.values.length));
    // The cell row of each line in each cell column, or -1.
    final paths = [
      for (final s in series) plot.trace(s.values, longest, lo, hi),
    ];
    if (paths.every((path) => path.every((row) => row < 0))) {
      grid.textCenter(left, top + (plot.height - 1) ~/ 2, emptyText,
          styles.label, plot.width);
      return;
    }
    for (var y = 0; y < plot.height; y++) {
      for (var x = 0; x < plot.width; x++) {
        final cell = y * plot.width + x;
        final owner = plot.owners[cell];
        if (owner < 0) continue;
        grid.put(
          left + x,
          top + y,
          _isAscii
              ? _marker(owner)
              : String.fromCharCode(0x2800 + plot.dots[cell]),
          _style(owner),
        );
      }
    }
    if (_isAscii || series.length < 2) return;

    // Markers, about every 16 columns, in different columns for each line.
    final used = <int>{};
    final step = math.min(plot.width, math.max(16, series.length * 3));
    for (var i = 0; i < series.length; i++) {
      bool mark(int x) {
        final row = paths[i][x];
        if (row < 0 || !used.add(row * plot.width + x)) return false;
        grid.put(left + x, top + row, _marker(i), _style(i));
        return true;
      }

      var marked = false;
      final first = (i * 2 + 1) * step ~/ (series.length * 2);
      for (var x = first; x < plot.width; x += step) {
        if (mark(x)) marked = true;
      }
      // A short line can miss all of those columns.
      for (var x = plot.width - 1; x >= 0 && !marked; x--) {
        marked = mark(x);
      }
    }
  }

  /// The data as text, one line per series, for example
  /// `api: latest 11, min 5, max 11, 4 values`, or [emptyText] without
  /// series. NaN is not counted.
  String plainText() {
    if (series.isEmpty) return chartText(emptyText);
    return [
      for (final s in series)
        '${chartText(s.label)}: ${chartSummary(s.values, formatValue)}',
    ].join('\n');
  }
}

/// The dots of all lines. Each cell has [dotsAcross] x [dotsDown] dots.
final class _Plot {
  _Plot(this.width, this.height, this.dotsAcross, this.dotsDown)
      : dots = List.filled(width * height, 0),
        owners = List.filled(width * height, -1);

  final int width, height, dotsAcross, dotsDown;

  /// The braille bits of each cell.
  final List<int> dots;

  /// The last series that drew in each cell, or -1.
  final List<int> owners;

  var _count = 0;

  /// The row of dots for a value at [share] of the range, from the top.
  int dotRow(double share) => ((1 - share) * (height * dotsDown - 1)).round();

  /// Draws the next line. Returns a cell row it passes in each cell column, or
  /// -1 where it does not draw.
  List<int> trace(List<num> values, int longest, double lo, double hi) {
    final owner = _count++;
    final rows = List.filled(width, -1);
    void dot(int x, int y) {
      final column = x ~/ dotsAcross, row = y ~/ dotsDown;
      final cell = row * width + column;
      dots[cell] |= LineChartModel._dots[x % dotsAcross][y % dotsDown];
      owners[cell] = owner;
      rows[column] = row;
    }

    // The column of dots being filled: its highest, lowest and last row.
    var column = -1, top = 0, bottom = 0, last = 0;
    void finish() {
      for (var y = top; column >= 0 && y <= bottom; y++) {
        dot(column, y);
      }
    }

    final across = width * dotsAcross - 1;
    for (var i = 0; i < values.length; i++) {
      final value = values[i].toDouble();
      if (value.isNaN) {
        finish();
        column = -1;
        continue;
      }
      final x = longest < 2 ? 0 : (i * across / (longest - 1)).round();
      final y = dotRow(chartFraction(value, lo, hi));
      if (x == column) {
        top = math.min(top, y);
        bottom = math.max(bottom, y);
        last = y;
        continue;
      }
      if (column >= 0) {
        finish();
        final dx = x - column, dy = y - last;
        final steps = math.max(dx, dy.abs());
        for (var s = 1; s < steps; s++) {
          dot(column + (dx * s / steps).round(),
              last + (dy * s / steps).round());
        }
      }
      column = x;
      top = bottom = last = y;
    }
    finish();
    return rows;
  }
}
