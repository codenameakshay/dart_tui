import 'dart:math' as math;

import '../cmd.dart';
import '../model.dart';
import '../msg.dart' show Msg;
import '../view.dart';
import 'chart.dart';
import 'style.dart';

/// A small trend line made of bars, such as `▁▂▄▇█▅▂`.
///
/// ```dart
/// SparklineModel(values: [3, 5, 9, 4, 7], width: 20)
/// ```
///
/// It only displays [values]: [update] returns the same model. Build a new
/// one when the data changes.
///
/// **Size.** The view is always [width] x [height] cells, padded with spaces.
/// A size of 0 or less gives an empty view, so `width: terminalWidth - 20` is
/// safe on a small terminal.
///
/// **Data.** Each value is one column, from the left. With more values than
/// columns, each column stands for a group of neighbouring values and shows
/// the highest one, so peaks stay visible and short dips may not. For a live
/// feed, pass the last [width] values: then the columns do not regroup as data
/// arrives. The lowest bar is the bottom of the range and the full height is
/// the top. NaN is a blank column, infinity is at the edge of the range, and
/// data that is all the same draws the lowest bar.
///
/// **Plain mode.** A program in plain mode prints the bars as they are. Use
/// [plainText] for a log or a screen reader.
final class SparklineModel extends Model {
  /// Creates a sparkline. [min] must not be greater than [max] (asserted).
  SparklineModel({
    required this.values,
    this.width = 40,
    this.height = 1,
    this.min,
    this.max,
    this.glyphs = ChartGlyphs.unicode,
    this.style,
    this.styles = ChartStyles.defaults,
  }) : assert(min == null || max == null || min <= max,
            'min must not be greater than max');

  /// The values, oldest first. The list is not copied.
  final List<num> values;

  /// Width in cells. Defaults to 40.
  final int width;

  /// Height in cells. Defaults to 1. Each row has eight steps.
  final int height;

  /// Bottom of the range. Defaults to the lowest value.
  final num? min;

  /// Top of the range. Defaults to the highest value.
  final num? max;

  /// The characters to draw with. Defaults to [ChartGlyphs.unicode].
  final ChartGlyphs glyphs;

  /// Style of the bars. Defaults to the first of [ChartStyles.series].
  final Style? style;

  /// Style configuration. Defaults to [ChartStyles.defaults].
  final ChartStyles styles;

  static const _blocks = ['▁', '▂', '▃', '▄', '▅', '▆', '▇', '█'];
  static const _ascii = ['.', ':', '-', '=', '+', '*', '%', '#'];

  /// This chart with other [styles], for example after a change of theme.
  /// Everything else, such as [style], stays as it is.
  SparklineModel withStyles(ChartStyles styles) => SparklineModel(
        values: values,
        width: width,
        height: height,
        min: min,
        max: max,
        glyphs: glyphs,
        style: style,
        styles: styles,
      );

  @override
  (Model, Cmd?) update(Msg msg) => (this, null);

  @override
  View view() {
    final grid = ChartGrid(width, height);
    if (grid.isEmpty) return newView('');
    final steps = glyphs == ChartGlyphs.ascii ? _ascii : _blocks;
    final bar = style ?? chartSeriesStyle(styles, 0);
    final (lo, hi) = chartRange(values, min: min, max: max);
    final columns = math.min(values.length, grid.width);
    for (var x = 0; x < columns; x++) {
      final end = (x + 1) * values.length ~/ columns;
      double? peak;
      for (var i = x * values.length ~/ columns; i < end; i++) {
        final value = values[i].toDouble();
        if (!value.isNaN && (peak == null || value > peak)) peak = value;
      }
      if (peak == null) continue;
      var level =
          1 + (chartFraction(peak, lo, hi) * (grid.height * 8 - 1)).round();
      for (var y = grid.height - 1; level > 0; y--, level -= 8) {
        grid.put(x, y, steps[math.min(level, 8) - 1], bar);
      }
    }
    return newView(grid.render());
  }

  /// The data as one line of text, for example
  /// `latest 7, min 3, max 9, 5 values`, or `no data`. NaN is not counted.
  String plainText() => chartSummary(values, null);
}
