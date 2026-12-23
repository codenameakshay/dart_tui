import 'dart:math' as math;

import 'package:characters/characters.dart';

import '../grapheme_width.dart';
import 'style.dart';

/// The characters a chart draws with.
///
/// dart_tui does not detect which characters a terminal font has. Use [ascii]
/// where block or braille characters show as boxes or question marks.
enum ChartGlyphs {
  /// Block characters for bars and sparklines, braille dots for lines, and
  /// box-drawing characters for axes.
  unicode,

  /// Only ASCII characters. Your own labels are not changed.
  ascii,
}

/// Formats a value for an axis or a bar.
///
/// The result may hold wide characters and emoji. Escape codes are removed,
/// and line breaks and control characters become spaces.
typedef ChartValueFormat = String Function(double value);

/// Style configuration for [SparklineModel], [BarChartModel] and
/// [LineChartModel].
///
/// Charts have an exact size, so only colours, text attributes and hyperlinks
/// of a [Style] are used: its padding, margin, border, width, height,
/// alignment and transform are ignored.
///
/// ```dart
/// final quiet = ChartStyles(axis: Style(isDim: true));
/// final chart = BarChartModel(
///   bars: [ChartBar('a', 1), ChartBar('b', 4)],
///   styles: quiet,
/// );
/// ```
final class ChartStyles {
  /// Styles for a chart. Each one defaults to no styling; [defaults] has the
  /// colours of the package.
  const ChartStyles({
    this.series = const [Style()],
    this.axis = const Style(),
    this.label = const Style(),
    this.value = const Style(),
  });

  /// One style per series, in order. A chart with more series starts again at
  /// the first one. A sparkline and a bar chart use the first style.
  final List<Style> series;

  /// Applied to axis lines.
  final Style axis;

  /// Applied to labels: the scale, bar names and legend names.
  final Style label;

  /// Applied to the values of a bar chart.
  final Style value;

  /// Defaults for light and dark terminal backgrounds.
  ///
  /// The six series colours have a contrast of at least 3:1 on both, and
  /// neighbours stay apart for red-green colour-blind readers. At 16 colours
  /// there are fewer: use the markers of a line chart to tell series apart.
  static const ChartStyles defaults = ChartStyles(
    series: [
      Style(
        adaptiveForeground: AdaptiveColor(
          light: RgbColor(122, 76, 232), // Violet
          dark: RgbColor(163, 132, 245),
        ),
        foregroundComplete: CompleteColor(ansi: 13),
      ),
      Style(
        adaptiveForeground: AdaptiveColor(
          light: RgbColor(200, 80, 0), // Orange
          dark: RgbColor(236, 122, 51),
        ),
        foregroundComplete: CompleteColor(ansi: 9),
      ),
      Style(
        adaptiveForeground: AdaptiveColor(
          light: RgbColor(0, 132, 106), // Aqua
          dark: RgbColor(0, 176, 146),
        ),
      ),
      Style(
        adaptiveForeground: AdaptiveColor(
          light: RgbColor(154, 112, 0), // Gold
          dark: RgbColor(201, 143, 16),
        ),
      ),
      Style(
        adaptiveForeground: AdaptiveColor(
          light: RgbColor(37, 125, 224), // Blue
          dark: RgbColor(74, 155, 240),
        ),
      ),
      Style(
        adaptiveForeground: AdaptiveColor(
          light: RgbColor(201, 58, 120), // Magenta
          dark: RgbColor(232, 87, 143),
        ),
        foregroundComplete: CompleteColor(ansi: 9),
      ),
    ],
    axis: Style(
      adaptiveForeground: AdaptiveColor(
        light: RgbColor(140, 143, 161),
        dark: RgbColor(108, 112, 134),
      ),
    ),
    label: Style(
      adaptiveForeground: AdaptiveColor(
        light: RgbColor(76, 79, 105),
        dark: RgbColor(166, 173, 200),
      ),
    ),
    value: Style(
      adaptiveForeground: AdaptiveColor(
        light: RgbColor(76, 79, 105),
        dark: RgbColor(205, 214, 244),
      ),
    ),
  );
}

// ── Internal helpers (not exported) ──────────────────────────────────────────

/// The style of series [index] in [styles].
Style chartSeriesStyle(ChartStyles styles, int index) => styles.series.isEmpty
    ? const Style()
    : styles.series[index % styles.series.length];

/// A grid of styled cells. Everything a chart draws goes through it, so the
/// output is exactly [width] x [height] cells. Writes outside are ignored.
final class ChartGrid {
  /// A grid of [width] by [height] blank cells. A negative size counts as 0.
  ChartGrid(int width, int height)
      : width = math.max(0, width),
        height = math.max(0, height);

  /// The number of columns ([width]) and rows ([height]), never negative.
  final int width, height;

  /// Whether the grid has no cell, because its width or its height is 0.
  bool get isEmpty => width == 0 || height == 0;

  late final _chars =
      List.generate(height, (_) => List<String>.filled(width, ' '));
  late final _styles =
      List.generate(height, (_) => List<Style?>.filled(width, null));

  /// Writes [char], which must be one cell wide.
  void put(int x, int y, String char, Style style) {
    if (x < 0 || y < 0 || x >= width || y >= height) return;
    // Blank all cells of a wide character that this one covers in part.
    var start = x, end = x + 1;
    while (start > 0 && _chars[y][start].isEmpty) {
      start--;
    }
    while (end < width && _chars[y][end].isEmpty) {
      end++;
    }
    _chars[y].fillRange(start, end, ' ');
    _styles[y].fillRange(start, end, null);
    _chars[y][x] = char;
    _styles[y][x] = style;
  }

  /// Writes [text] from column [x], cut to [maxWidth] cells.
  void text(int x, int y, String text, Style style, int maxWidth) {
    if (x < 0 || y < 0 || x >= width || y >= height || maxWidth <= 0) return;
    var column = x;
    final room = math.min(maxWidth, width - x);
    for (final char in truncate(chartText(text), room).characters) {
      final cells = graphemeWidth(char);
      if (cells == 0) continue;
      put(column, y, char, style);
      // The other cells of a wide character: no text of their own.
      for (var i = 1; i < cells; i++) {
        put(column + i, y, '', style);
      }
      column += cells;
    }
  }

  /// Like [text], with [text] at the right end of the [cells] cells from [x].
  void textRight(int x, int y, String text, Style style, int cells) {
    if (cells <= 0) return;
    final shown = truncate(chartText(text), cells);
    this.text(x + math.max(0, cells - getWidth(shown)), y, shown, style, cells);
  }

  /// Like [text], centred in the [cells] cells from [x].
  void textCenter(int x, int y, String text, Style style, int cells) {
    if (cells <= 0) return;
    final shown = truncate(chartText(text), cells);
    this.text(x + math.max(0, (cells - getWidth(shown)) ~/ 2), y, shown, style,
        cells);
  }

  /// The grid as text: one line per row, with the styles of its cells. Empty
  /// when the grid has no cell.
  String render() {
    if (isEmpty) return '';
    final cached = Map<Style, Style>.identity();
    final out = StringBuffer();
    for (var y = 0; y < height; y++) {
      if (y > 0) out.write('\n');
      for (var x = 0; x < width;) {
        final style = _styles[y][x];
        final run = StringBuffer();
        for (; x < width && identical(_styles[y][x], style); x++) {
          run.write(_chars[y][x]);
        }
        // Drop padding, borders, sizes and transforms, which would break the grid.
        out.write(style == null
            ? run.toString()
            : cached.putIfAbsent(style, () => _cellStyle(style)).render(
                  run.toString(),
                ));
      }
    }
    return out.toString();
  }
}

Style _cellStyle(Style style) => Style(
      foreground256: style.foreground256,
      background256: style.background256,
      foregroundRgb: style.foregroundRgb,
      backgroundRgb: style.backgroundRgb,
      foregroundComplete: style.foregroundComplete,
      backgroundComplete: style.backgroundComplete,
      adaptiveForeground: style.adaptiveForeground,
      adaptiveBackground: style.adaptiveBackground,
      isBold: style.isBold,
      isDim: style.isDim,
      isItalic: style.isItalic,
      isUnderline: style.isUnderline,
      underlineStyle: style.underlineStyle,
      underlineColor: style.underlineColor,
      isStrikethrough: style.isStrikethrough,
      isReverse: style.isReverse,
      isBlink: style.isBlink,
      isOverline: style.isOverline,
      underlineSpaces: style.underlineSpaces,
      strikethroughSpaces: style.strikethroughSpaces,
      inline: true,
      profile: style.profile,
      hyperlinkUrl: style.hyperlinkUrl,
      hyperlinkParams: style.hyperlinkParams,
    );

final _controls = RegExp(r'[\x00-\x1f\x7f-\x9f]+');

/// [text] on one line, without escape codes and control characters.
String chartText(String text) => stripAnsi(text).replaceAll(_controls, ' ');

/// The lowest and highest value to draw. NaN and infinite values do not
/// count, and [min] and [max] win over the data. Without any value: 0 to 1.
(double, double) chartRange(Iterable<num> values, {num? min, num? max}) {
  var lo = double.infinity, hi = double.negativeInfinity;
  for (final value in values) {
    if (!value.isFinite) continue;
    lo = math.min(lo, value.toDouble());
    hi = math.max(hi, value.toDouble());
  }
  final from = min != null && min.isFinite ? min.toDouble() : null;
  final to = max != null && max.isFinite ? max.toDouble() : null;
  if (lo > hi) {
    lo = from ?? (to == null ? 0 : math.min(0, to));
    hi = to ?? math.max(1, lo);
  }
  lo = from ?? lo;
  hi = to ?? hi;
  if (lo <= hi) return (lo, hi);
  // All data is on the far side of the one limit that was given.
  return from != null ? (lo, lo) : (hi, hi);
}

/// Where [value] is between [lo] and [hi], from 0 to 1. Values outside, and
/// infinite ones, are at the nearest end. A flat range gives 0 at or below it
/// and 1 above it.
double chartFraction(double value, double lo, double hi) {
  if (value == double.infinity) return 1;
  if (value == double.negativeInfinity) return 0;
  if (hi <= lo) return value > hi ? 1 : 0;
  final span = hi - lo;
  final at = span.isFinite
      ? (value - lo) / span
      : (value / 2 - lo / 2) / (hi / 2 - lo / 2);
  return at.clamp(0.0, 1.0);
}

/// [value] with up to [digits] significant digits and a k, M, G or T suffix.
String formatChartValue(double value, [int digits = 3]) {
  if (value.isNaN) return 'n/a';
  if (value.isInfinite) return value > 0 ? 'inf' : '-inf';
  if (value == 0) return '0';
  final keep = math.max(1, digits);
  var (sig, exp) = _decimalParts(value.abs().toString());
  if (sig.length > keep) {
    (sig, exp) = _decimalParts(value.abs().toStringAsExponential(keep - 1));
  }
  final sign = value < 0 ? '-' : '';
  if (exp < -4 || exp >= 15) {
    final frac = sig.length > 1 ? '.${sig.substring(1)}' : '';
    return '$sign${sig[0]}${frac}e$exp';
  }
  if (exp >= 3) {
    const suffixes = ['k', 'M', 'G', 'T'];
    return '$sign${_decimalString(sig, exp % 3 + 1)}${suffixes[exp ~/ 3 - 1]}';
  }
  if (exp >= 0) return '$sign${_decimalString(sig, exp + 1)}';
  return '${sign}0.${'0' * (-exp - 1)}$sig';
}

(String, int) _decimalParts(String text) {
  final e = text.indexOf('e');
  var mantissa = e < 0 ? text : text.substring(0, e);
  var exp = e < 0 ? 0 : int.parse(text.substring(e + 1));
  final dot = mantissa.indexOf('.');
  if (dot >= 0) {
    exp -= mantissa.length - dot - 1;
    mantissa = mantissa.substring(0, dot) + mantissa.substring(dot + 1);
  }
  var start = 0;
  while (start < mantissa.length && mantissa.codeUnitAt(start) == 0x30) {
    start++;
  }
  var end = mantissa.length;
  while (end > start && mantissa.codeUnitAt(end - 1) == 0x30) {
    end--;
  }
  exp += mantissa.length - start - 1;
  return (mantissa.substring(start, end), exp);
}

String _decimalString(String sig, int whole) {
  if (sig.length <= whole) return '$sig${'0' * (whole - sig.length)}';
  return '${sig.substring(0, whole)}.${sig.substring(whole)}';
}

String _plainNumber(double value, int digits) {
  final text = '${double.parse(value.toStringAsPrecision(digits))}';
  return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
}

/// Formats [values] so that different values look different, with as few
/// digits as that needs.
List<String> formatChartScale(List<double> values, ChartValueFormat? format) {
  if (format != null) return [for (final v in values) format(v)];
  final distinct = values.toSet().length;
  var labels = const <String>[];
  for (var digits = 3; digits <= 17; digits++) {
    labels = [for (final v in values) formatChartValue(v, digits)];
    if (labels.toSet().length >= distinct) break;
  }
  return labels;
}

/// [value] for plain text: no unit suffix, since a reader may be a tool.
String chartPlainValue(double value, ChartValueFormat? format) {
  if (format != null) return chartText(format(value));
  if (!value.isFinite) return formatChartValue(value);
  if (value == 0) return '0';
  return _plainNumber(value, 6);
}

/// One line that sums up [values], for plain text output.
String chartSummary(List<num> values, ChartValueFormat? format) {
  double? lo, hi, latest;
  var count = 0;
  for (final value in values) {
    final v = value.toDouble();
    if (v.isNaN) continue;
    count++;
    latest = v;
    lo = lo == null ? v : math.min(lo, v);
    hi = hi == null ? v : math.max(hi, v);
  }
  if (latest == null) return 'no data';
  String show(double v) => chartPlainValue(v, format);
  return 'latest ${show(latest)}, min ${show(lo!)}, max ${show(hi!)}, '
      '$count ${count == 1 ? 'value' : 'values'}';
}
