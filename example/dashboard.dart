// Run: dart run example/dashboard.dart
// A live dashboard with sparklines, a line chart and bar charts. It follows
// the window size. Space pauses, a switches to ASCII, q quits.
// Piped to a file or another program, it prints the numbers as text.

import 'dart:io';
import 'dart:math';

import 'package:dart_tui/dart_tui.dart';

Future<void> main() async {
  if (!stdout.hasTerminal) {
    print(DashboardModel().plainText());
    return;
  }
  await Program(
    options: [
      withAltScreen(),
      withTickInterval(const Duration(milliseconds: 200)),
    ],
  ).run(DashboardModel());
}

const _samples = 1000;

/// Generated once, with fixed seeds.
final _requests = _walk(1200, 90, low: 300);
final _errors = _walk(0.8, 0.12, low: 0);
final _regions = {
  'us-east': _walk(28, 2, low: 5, spikes: true),
  'eu-west': _walk(52, 2, low: 5),
  'ap-south': _walk(88, 3, low: 5),
};
final _slowest = [
  for (var i = 0; i < _samples; i++)
    _regions.values.map((r) => r[i]).reduce(max),
];
final _cores = [for (var i = 0; i < 8; i++) _walk(35 + i * 6, 6, high: 100)];
final _routes = {
  '/checkout': _walk(420, 25),
  '/search': _walk(310, 25),
  '/login': _walk(180, 15),
  '/images': _walk(95, 10),
};

/// A random walk that stays around [mean]. Each one has its own seed: these
/// lists are built on first use, so a shared one would depend on what the
/// window has room for.
List<double> _walk(double mean, double step,
    {double low = 0, double high = double.infinity, bool spikes = false}) {
  final random = Random(mean.round());
  var value = mean;
  return List.generate(_samples, (i) {
    value += (mean - value) * 0.08 + (random.nextDouble() - 0.5) * 2 * step;
    final spike = spikes && i % 70 > 66 ? mean * 1.6 : 0;
    return (value + spike).clamp(low, high);
  });
}

final class DashboardModel extends Model {
  DashboardModel({
    this.width = 80,
    this.height = 24,
    this.now = 200,
    this.paused = false,
    this.glyphs = ChartGlyphs.unicode,
  });

  final int width, height;

  /// The index of the latest value. Each tick moves it by one.
  final int now;
  final bool paused;
  final ChartGlyphs glyphs;

  DashboardModel _with(
          {int? width,
          int? height,
          int? now,
          bool? paused,
          ChartGlyphs? glyphs}) =>
      DashboardModel(
        width: width ?? this.width,
        height: height ?? this.height,
        now: now ?? this.now,
        paused: paused ?? this.paused,
        glyphs: glyphs ?? this.glyphs,
      );

  @override
  (Model, Cmd?) update(Msg msg) => switch (msg) {
        WindowSizeMsg() => (_with(width: msg.width, height: msg.height), null),
        TickMsg() when !paused => (
            _with(now: (now % _samples + 1) % _samples),
            null
          ),
        KeyMsg(key: 'q' || 'ctrl+c') => (this, () => quit()),
        KeyMsg(key: 'space') => (_with(paused: !paused), null),
        KeyMsg(key: 'a') => (
            _with(
                glyphs: glyphs == ChartGlyphs.ascii
                    ? ChartGlyphs.unicode
                    : ChartGlyphs.ascii),
            null
          ),
        _ => (this, null),
      };

  /// The last [count] values of [data], up to [now].
  List<double> _last(List<double> data, int count) {
    if (count <= 0) return const [];
    final start = (now % data.length - count + 1) % data.length;
    return [for (var i = 0; i < count; i++) data[(start + i) % data.length]];
  }

  double _latest(List<double> data) => data[now % data.length];

  @override
  View view() {
    if (width <= 0 || height <= 0) return newView('');
    // Rows go to the line chart first, then the tiles, then the bars.
    final body = height - 1;
    final tiles = body >= 14 && width >= 18 ? 5 : 0;
    final bars = body >= 22 && width >= 12 ? 9 : 0;
    final sep = glyphs == ChartGlyphs.ascii ? '|' : '·';
    return newView(joinVertical(Align.left, [
      if (tiles > 0) _tiles(tiles),
      if (body > 0) _latency(body - tiles - bars),
      if (bars > 0) _bars(bars),
      truncate(
        _muted.render(' space ${paused ? 'resume' : 'pause'}'
            ' $sep a ${glyphs == ChartGlyphs.ascii ? 'unicode' : 'ascii'}'
            ' $sep q quit'),
        width,
      ),
    ]));
  }

  String _tiles(int rows) {
    final tiles = [
      ('Requests', '${_latest(_requests).round()}/s', _requests),
      ('Slowest region', '${_latest(_slowest).round()} ms', _slowest),
      ('Errors', '${_latest(_errors).toStringAsFixed(2)}%', _errors),
    ];
    return _row(rows, [
      for (final (title, value, data) in tiles)
        (
          title,
          (w, h) => joinVertical(Align.left, [
                const Style(isBold: true).render(truncate(value, w)),
                _chart(SparklineModel(
                  values: _last(data, w),
                  width: w,
                  height: h - 1,
                  glyphs: glyphs,
                  style: _single,
                )),
              ]),
        ),
    ]);
  }

  LineChartModel _latencyChart(int w, int h) => LineChartModel(
        series: [
          for (final MapEntry(:key, :value) in _regions.entries)
            ChartSeries(key, _last(value, 90)),
        ],
        width: w,
        height: h,
        min: 0,
        max: 120,
        xLabels: const ['90 s ago', '60 s', '30 s', 'now'],
        glyphs: glyphs,
      );

  String _latency(int rows) {
    if (width < 6 || rows < 3) return _chart(_latencyChart(width, rows));
    return _row(rows, [
      ('Latency by region, ms', (w, h) => _chart(_latencyChart(w, h))),
    ]);
  }

  String _bars(int rows) => _row(rows, [
        (
          'Requests by route',
          (w, h) => _chart(BarChartModel(
                bars: [
                  for (final MapEntry(:key, :value) in _routes.entries)
                    ChartBar(key, _latest(value).round(), style: _single),
                ],
                width: w,
                height: h,
                max: 500,
                glyphs: glyphs,
              )),
        ),
        (
          'CPU by core, %',
          (w, h) => _chart(BarChartModel(
                bars: [
                  for (final (i, core) in _cores.indexed)
                    ChartBar('$i', _latest(core).round(), style: _single),
                ],
                width: w,
                height: h,
                max: 100,
                direction: BarChartDirection.vertical,
                glyphs: glyphs,
              )),
        ),
      ]);

  String _chart(Model chart) => chart.view().content;

  /// Panels side by side that fill [width] x [rows] cells. Each one is a title
  /// and its content, built for the space inside the border.
  String _row(int rows, List<(String, String Function(int, int))> panels) {
    final blocks = <String>[];
    var left = width;
    for (final (i, (title, content)) in panels.indexed) {
      final w = left ~/ (panels.length - i);
      left -= w;
      if (w < 6 || rows < 3) continue;
      blocks.add(Style(
        border: glyphs == ChartGlyphs.ascii ? Border.normal : Border.rounded,
        borderForeground: Style.hasDarkBackground
            ? const RgbColor(98, 104, 128)
            : const RgbColor(156, 160, 176),
        borderTitle: truncate(' $title ', w - 2),
        padding: const EdgeInsets.symmetric(horizontal: 1),
      ).render(content(w - 4, rows - 2)));
    }
    return joinHorizontal(AlignVertical.top, blocks);
  }

  /// The dashboard for a log or a screen reader.
  String plainText() => [
        'Requests per second: ${_latest(_requests).round()}',
        'Errors, percent: ${_latest(_errors).toStringAsFixed(2)}',
        'Latency by region, ms:',
        LineChartModel(
          series: [
            for (final MapEntry(:key, :value) in _regions.entries)
              ChartSeries(key, _last(value, 90)),
          ],
          formatValue: (v) => '${v.round()}',
        ).plainText(),
      ].join('\n');
}

/// The colour of every chart that shows one measure. The regions use the
/// default series colours.
final _single = ChartStyles.defaults.series[4];
final _muted = ChartStyles.defaults.label;
