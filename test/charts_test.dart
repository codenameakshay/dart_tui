import 'dart:math' as math;

import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/src/bubbles/chart.dart';
import 'package:dart_tui/testing.dart';
import 'package:test/test.dart';

const nan = double.nan;
const inf = double.infinity;

/// The data edge cases every chart has to survive.
final cases = <String, List<num>>{
  'empty': [],
  'single point': [5],
  'constant': [5, 5, 5, 5],
  'all zero': [0, 0, 0],
  'negative': [-5, -1, -9],
  'mixed signs': [-5, 3, 0, 8, -2],
  'NaN': [1, nan, 3, nan],
  'only NaN': [nan, nan],
  'infinity': [1, inf, -inf, 4],
  'only infinity': [inf, -inf],
  'very large range': [-double.maxFinite, 0, double.maxFinite],
  'very small range': [1, 1 + 1e-15, 1 - 1e-15],
  'smallest numbers': [0, 5e-324, -5e-324],
  'more points than columns': [for (var i = 0; i < 500; i++) math.sin(i / 9)],
  'fewer points than columns': [1, 9],
};

typedef Build = Model Function(
    List<num> data, int w, int h, ChartGlyphs glyphs);

final charts = <String, Build>{
  'SparklineModel': (data, w, h, glyphs) =>
      SparklineModel(values: data, width: w, height: h, glyphs: glyphs),
  for (final direction in BarChartDirection.values)
    'BarChartModel ${direction.name}': (data, w, h, glyphs) => BarChartModel(
          bars: [for (final (i, v) in data.indexed) ChartBar('b$i', v)],
          width: w,
          height: h,
          direction: direction,
          glyphs: glyphs,
        ),
  'LineChartModel': (data, w, h, glyphs) => LineChartModel(
        series: [
          ChartSeries('a', data),
          ChartSeries('b', data.reversed.toList())
        ],
        width: w,
        height: h,
        xLabels: const ['from', 'mid', 'to'],
        glyphs: glyphs,
      ),
};

/// Fails unless [model] draws exactly [w] x [h] cells.
void expectSize(Model model, int w, int h, String reason) {
  final content = model.view().content;
  if (w <= 0 || h <= 0) {
    expect(content, '', reason: reason);
    return;
  }
  final lines = content.split('\n');
  expect(lines, hasLength(h), reason: '$reason, $w x $h');
  for (final line in lines) {
    expect(getWidth(line), w, reason: '$reason, $w x $h: "$line"');
  }
}

String text(Model model) => plainScreen(model.view().content);
List<String> rows(Model model) => stripAnsi(model.view().content).split('\n');

void main() {
  setUp(() {
    final profile = Style.defaultProfile;
    final dark = Style.hasDarkBackground;
    Style.defaultProfile = ColorProfile.noColor;
    Style.hasDarkBackground = true;
    addTearDown(() {
      Style.defaultProfile = profile;
      Style.hasDarkBackground = dark;
    });
  });

  group('every chart', () {
    charts.forEach((name, build) {
      for (final MapEntry(key: data, value: values) in cases.entries) {
        test('$name keeps its size with $data', () {
          for (final glyphs in ChartGlyphs.values) {
            for (var w = -1; w <= 40; w++) {
              for (var h = -1; h <= 14; h++) {
                expectSize(build(values, w, h, glyphs), w, h, glyphs.name);
              }
            }
          }
        });
      }

      test('$name draws only ASCII characters with ChartGlyphs.ascii', () {
        for (final MapEntry(:key, :value) in cases.entries) {
          for (final (w, h) in [(1, 1), (12, 4), (50, 14)]) {
            final content =
                build(value, w, h, ChartGlyphs.ascii).view().content;
            expect(content, matches(RegExp(r'^[\n\x20-\x7e]*$')), reason: key);
          }
        }
      });

      test('$name has one-cell characters and no escapes without colour', () {
        for (final value in cases.values) {
          final content =
              build(value, 50, 14, ChartGlyphs.unicode).view().content;
          expect(content, isNot(contains('\x1b')));
          for (final rune in content.replaceAll('\n', '').runes) {
            expect(getWidth(String.fromCharCode(rune)), 1);
          }
        }
      });

      test('$name does not change on update', () {
        final chart = build([1, 2], 10, 2, ChartGlyphs.unicode);
        final (next, cmd) = chart.update(TickMsg(DateTime(2026)));
        expect(next, same(chart));
        expect(cmd, isNull);
      });
    });

    test('ignores the sizes, padding, borders and transform of a style', () {
      final style = Style(
        padding: const EdgeInsets.all(2),
        margin: const EdgeInsets.all(1),
        border: Border.rounded,
        width: 3,
        height: 9,
        isBold: true,
        foregroundRgb: const RgbColor(10, 20, 30),
        transform: (s) => '[$s]\n$s'.toUpperCase(),
      );
      final styles =
          ChartStyles(series: [style], axis: style, label: style, value: style);
      Style.defaultProfile = ColorProfile.trueColor;
      final bars = [ChartBar('a', 1, style: style), const ChartBar('b', -2)];
      for (final chart in [
        SparklineModel(
            values: const [1, 2], width: 20, height: 9, styles: styles),
        for (final direction in BarChartDirection.values)
          BarChartModel(
              bars: bars,
              width: 20,
              height: 9,
              direction: direction,
              styles: styles),
        LineChartModel(series: [
          const ChartSeries('a', [1, 2]),
          ChartSeries('b', const [2, 1], style: style),
        ], width: 20, height: 9, styles: styles),
      ]) {
        expectSize(chart, 20, 9, '${chart.runtimeType}');
        final content = chart.view().content;
        expect(content, contains('\x1b[1m'));
        expect(content, contains('\x1b[38;2;10;20;30m'));
        expect(stripAnsi(content), isNot(contains('[')));
      }
    });

    test('keeps underline and hyperlink attributes without breaking the grid',
        () {
      const style = Style(
        isUnderline: true,
        underlineStyle: UnderlineStyle.curly,
        underlineColor: RgbColor(200, 100, 50),
        underlineSpaces: false,
        hyperlinkUrl: 'https://example.com',
      );
      const styles =
          ChartStyles(series: [style], axis: style, label: style, value: style);
      Style.defaultProfile = ColorProfile.trueColor;
      final chart = BarChartModel(
        bars: const [ChartBar('a b', 5, style: style)],
        width: 20,
        height: 1,
        styles: styles,
      );
      expectSize(chart, 20, 1, 'underline + hyperlink');
      final content = chart.view().content;
      expect(content, contains('\x1b[4:3m'));
      expect(content, contains('\x1b[58;2;200;100;50m'));
      expect(content, contains('\x1b]8;;https://example.com\x1b\\'));
    });

    test('ChartGrid keeps wide character alignment and cell width', () {
      final grid = ChartGrid(4, 1);
      grid.textRight(0, 0, '検索', const Style(), 3);
      expect(grid.render(), ' 検 ');
      expect(getWidth(grid.render()), 4);

      final clipped = ChartGrid(4, 1);
      clipped.text(-1, 0, '検索', const Style(), 4);
      expect(getWidth(clipped.render()), 4);

      final overwriteLeft = ChartGrid(4, 1);
      overwriteLeft.text(0, 0, '検索', const Style(), 4);
      overwriteLeft.put(0, 0, 'a', const Style());
      expect(overwriteLeft.render(), 'a 索');
      expect(getWidth(overwriteLeft.render()), 4);

      final overwriteRight = ChartGrid(4, 1);
      overwriteRight.text(0, 0, '検索', const Style(), 4);
      overwriteRight.put(1, 0, 'a', const Style());
      expect(overwriteRight.render(), ' a索');
      expect(getWidth(overwriteRight.render()), 4);
    });

    test('works without any series style', () {
      const styles = ChartStyles(series: []);
      expect(
        text(SparklineModel(values: const [1, 2], width: 2, styles: styles)),
        '▁█',
      );
    });

    test('labels may be wide, long, styled or hold line breaks', () {
      const labels = [
        'データベース',
        '👩‍👩‍👧 family',
        'a\nb\tc',
        '\x1b[31mred\x1b[0m',
        ''
      ];
      for (final glyphs in ChartGlyphs.values) {
        for (var w = 0; w <= 60; w++) {
          for (final direction in BarChartDirection.values) {
            expectSize(
              BarChartModel(
                bars: [for (final label in labels) ChartBar(label, 3)],
                width: w,
                height: 7,
                direction: direction,
                formatValue: (v) => '${v.round()} 個',
                glyphs: glyphs,
              ),
              w,
              7,
              direction.name,
            );
          }
          expectSize(
            LineChartModel(
              series: [
                for (final label in labels) ChartSeries(label, const [1, 2]),
              ],
              width: w,
              height: 9,
              xLabels: labels,
              formatValue: (v) => '$v 円\n',
              glyphs: glyphs,
            ),
            w,
            9,
            'line',
          );
        }
      }
    });

    test('min above max is an assertion error', () {
      final throws = throwsA(isA<AssertionError>());
      expect(() => SparklineModel(values: const [], min: 2, max: 1), throws);
      expect(() => BarChartModel(bars: const [], min: 2, max: 1), throws);
      expect(() => LineChartModel(series: const [], min: 2, max: 1), throws);
    });

    test('limits on the far side of the data keep the size', () {
      for (final (min, max) in [(100, null), (null, -100), (5, 5), (inf, -1)]) {
        // An infinite limit is ignored, so it is not above -1.
        if (min == inf) continue;
        expectSize(
            SparklineModel(values: const [1, 2], width: 9, min: min, max: max),
            9,
            1,
            '$min to $max');
        expectSize(
            BarChartModel(
                bars: const [ChartBar('a', 1)],
                width: 20,
                height: 2,
                min: min,
                max: max),
            20,
            2,
            '$min to $max');
        expectSize(
            LineChartModel(series: const [
              ChartSeries('a', [1, 2])
            ], width: 20, height: 7, min: min, max: max),
            20,
            7,
            '$min to $max');
      }
    });

    test('default colours are readable on light and dark backgrounds', () {
      const styles = ChartStyles.defaults;
      for (final style in [...styles.series, styles.label, styles.value]) {
        final color = style.adaptiveForeground!;
        for (final light in const [
          RgbColor(255, 255, 255),
          RgbColor(239, 241, 245)
        ]) {
          expect(_contrast(color.light, light), greaterThanOrEqualTo(3));
        }
        for (final dark in const [RgbColor(0, 0, 0), RgbColor(40, 42, 54)]) {
          expect(_contrast(color.dark, dark), greaterThanOrEqualTo(3));
        }
      }
    });

    test('default colours follow the background', () {
      Style.defaultProfile = ColorProfile.trueColor;
      final chart = SparklineModel(values: const [1], width: 1);
      expect(chart.view().content, contains('38;2;163;132;245'));
      Style.hasDarkBackground = false;
      expect(chart.view().content, contains('38;2;122;76;232'));
    });
  });

  group('SparklineModel', () {
    String line(List<num> values, {int width = 8, num? min, num? max}) =>
        rows(SparklineModel(values: values, width: width, min: min, max: max))
            .single;

    test('draws one column per value, from the left', () {
      expect(line([0, 1, 2, 3, 4, 5, 6, 7]), '▁▂▃▄▅▆▇█');
      expect(line([1, 2, 3]), '▁▅█     ');
    });

    test('grows by rows', () {
      expect(
        rows(SparklineModel(values: const [0, 1, 2], width: 3, height: 2)),
        [' ▁█', '▁██'],
      );
    });

    test('gaps are blank, infinity is at the edge, flat data is low', () {
      expect(line([1, nan, 9], width: 3), '▁ █');
      expect(line([-inf, 5, 6, inf], width: 4), '▁▁██');
      expect(line([7, 7, 7], width: 3), '▁▁▁');
      expect(line([0, 0], width: 2), '▁▁');
      expect(line([], width: 2), '  ');
    });

    test('min and max set the range and cut values outside', () {
      expect(line([50, 50], width: 2, min: 0, max: 100), '▅▅');
      expect(line([-10, 200], width: 2, min: 0, max: 100), '▁█');
      expect(line([1, 2, 3], width: 3, min: 100), '▁▁▁');
      expect(line([1, 2, 3], width: 3, max: -100), '███');
      expect(line([10, 20], width: 2, min: 5, max: 5), '██');
    });

    test('a peak stays visible with more values than columns', () {
      for (final at in [0, 4321, 9999]) {
        final values = List<num>.filled(10000, 1)..[at] = 100;
        final row = line(values, width: 20);
        expect(row.indexOf('█'), at * 20 ~/ 10000);
        expect('█'.allMatches(row), hasLength(1));
      }
    });

    test('plainText sums up the values', () {
      expect(SparklineModel(values: const [3, nan, 9, 7.5]).plainText(),
          'latest 7.5, min 3, max 9, 3 values');
      expect(SparklineModel(values: const [3]).plainText(),
          'latest 3, min 3, max 3, 1 value');
      expect(SparklineModel(values: const [-0.0]).plainText(),
          'latest 0, min 0, max 0, 1 value');
      expect(SparklineModel(values: const [nan]).plainText(), 'no data');
    });
  });

  group('BarChartModel', () {
    BarChartModel chart(Map<String, num> data, int width, int height,
            {BarChartDirection direction = BarChartDirection.horizontal,
            bool showValues = true,
            num? min,
            num? max}) =>
        BarChartModel(
          bars: [for (final e in data.entries) ChartBar(e.key, e.value)],
          width: width,
          height: height,
          direction: direction,
          showValues: showValues,
          min: min,
          max: max,
        );
    const vertical = BarChartDirection.vertical;

    test('horizontal bars', () {
      expectScreen(
        text(chart({
          'users': 1234,
          '検索': 420.5,
          '🚀 ship': -300,
          'zero': 0,
          'none': nan,
          'tiny': 0.001,
          'all': inf,
        }, 50, 7)),
        'test/goldens/charts/bars_horizontal.txt',
      );
    });

    test('vertical bars', () {
      expectScreen(
        text(chart({'mon': 3, '火曜': 8, 'wed': -4, 'thu': 0, 'fri': 5.5}, 30, 12,
            direction: vertical)),
        'test/goldens/charts/bars_vertical.txt',
      );
    });

    test('ASCII bars', () {
      expectScreen(
        text(BarChartModel(
          bars: const [ChartBar('a', 9), ChartBar('b', -3), ChartBar('c', 4)],
          width: 30,
          height: 3,
          glyphs: ChartGlyphs.ascii,
        )),
        'test/goldens/charts/bars_ascii.txt',
      );
    });

    test('bars start at zero and share one scale', () {
      expect(rows(chart({'a': 100, 'b': 50}, 6, 2)), ['██████', '███   ']);
      expect(rows(chart({'a': 4, 'b': -4}, 6, 2)), ['   ███', '███   ']);
      // A lower limit above zero does not cut the bars.
      expect(rows(chart({'a': 100, 'b': 50}, 6, 2, min: 40)),
          ['██████', '███   ']);
      expect(rows(chart({'a': 100, 'b': 50}, 6, 2, max: 200)),
          ['███   ', '█▌    ']);
      // max: 0 clips positive bars, matching min: 0 clipping negative bars.
      expect(
          rows(chart({'a': 10}, 20, 1, max: 0)).single, isNot(contains('█')));
      expect(
          rows(chart({'a': -10}, 20, 1, min: 0)).single, isNot(contains('█')));
      expect(rows(chart({'a': 10, 'b': -10}, 20, 2, min: 0, max: 0)).join(),
          isNot(contains('█')));
    });

    test('mixed-sign zero position maximizes the shared bar scale', () {
      final posHeavy =
          rows(chart({'a': 20, 'b': -1}, 34, 2, showValues: false));
      expect('█'.allMatches(posHeavy.first), hasLength(29));
      final negHeavy =
          rows(chart({'a': 1, 'b': -20}, 34, 2, showValues: false));
      expect('█'.allMatches(negHeavy.last), hasLength(29));
    });

    test('infinite bars fill their side even without finite bars there', () {
      expect(rows(chart({'a': -inf}, 20, 1)).single, contains('████│'));
      final posAndNegInf = rows(chart({'a': 5, 'b': -inf}, 20, 2));
      expect(posAndNegInf[0], contains('│████'));
      expect(posAndNegInf[1], contains('████│'));
      final negAndPosInf = rows(chart({'a': -5, 'b': inf}, 20, 2));
      expect(negAndPosInf[0], contains('████│'));
      expect(negAndPosInf[1], contains('│████'));
      final onlyInfs = rows(chart({'a': inf, 'b': -inf}, 20, 2));
      expect(onlyInfs[0], contains('│████'));
      expect(onlyInfs[1], contains('████│'));
    });

    test('bars have a gap when all of them fit with it', () {
      expect(rows(chart({'a': 1, 'b': 2}, 4, 4)),
          ['██  ', '    ', '████', '    ']);
      expect(rows(chart({'a': 1, 'b': 2}, 4, 2)), ['██  ', '████']);
      expect(rows(chart({'a': 1, 'b': 1}, 3, 1, direction: vertical)), ['█ █']);
      expect(rows(chart({'a': 1, 'b': 1}, 2, 1, direction: vertical)), ['██']);
    });

    test('a value that is not zero always shows', () {
      expect(rows(chart({'a': 1e9, 'b': 1, 'c': 0}, 6, 3)),
          ['██████', '▏     ', '      ']);
      expect(rows(chart({'a': 1e9, 'b': -1}, 6, 2)).last, '▐     ');
    });

    test('values go first, then labels, then the axis', () {
      const data = {'abc': 1};
      final seen = [
        for (var w = 20; w > 0; w--)
          (
            values: text(chart(data, w, 1)).endsWith(' 1'),
            labels: text(chart(data, w, 1)).startsWith('abc'),
            axis: text(chart(data, w, 1)).contains('│'),
          ),
      ];
      expect(seen.first, (values: true, labels: true, axis: true));
      expect(seen.last, (values: false, labels: false, axis: false));
      for (final s in seen) {
        expect(!s.values || s.labels, isTrue);
        expect(!s.labels || s.axis, isTrue);
      }
      expect(seen, contains((values: false, labels: true, axis: true)));
      expect(seen, contains((values: false, labels: false, axis: true)));
      expect(text(chart(data, 1, 1)), '█');

      String at(int height) =>
          text(chart(data, 5, height, direction: vertical));
      expect(at(6), allOf(contains('1'), contains('abc'), contains('─')));
      expect(at(5), allOf(isNot(contains('1')), contains('abc')));
      expect(at(4), allOf(isNot(contains('abc')), contains('─')));
      expect(at(3), '█████\n█████\n█████');
    });

    test('counts the bars that do not fit', () {
      final many = {for (var i = 0; i < 30; i++) 'b$i': i + 1};
      expect(rows(chart(many, 20, 5)).last.trimRight(), '+26 more');
      expect(rows(chart(many, 20, 5)).first, startsWith('b0'));
      expect(rows(chart(many, 20, 8, direction: vertical)).last.trimRight(),
          '+10 more');
      expect(text(chart(many, 20, 1)), isNot(contains('more')));
      // No truncated "+N more" when the chart is too narrow to fit it.
      expect(text(chart(many, 4, 3)), isNot(contains('+')));
      expect(
          text(chart(many, 4, 5, direction: vertical)), isNot(contains('+')));
      // Wide vertical labels that cannot fit in barWidth 1 do not reserve a blank row.
      expect(
        rows(chart({'検索': 5, '結果': 10}, 2, 6, direction: vertical)).last,
        '──',
      );
    });

    test('vertical bars hide their values unless all of them fit', () {
      final wide = text(chart({'a': 1, 'b': 1000}, 11, 8, direction: vertical));
      expect(wide, contains('1k'));
      final narrow =
          text(chart({'a': 1, 'b': 1230}, 7, 8, direction: vertical));
      expect(narrow, isNot(contains('1')));
    });

    test('showValues, formatValue and a bar style', () {
      expect(text(chart({'a': 7}, 20, 1, showValues: false)),
          isNot(contains('7')));
      Style.defaultProfile = ColorProfile.trueColor;
      final styled = BarChartModel(
        bars: const [
          ChartBar('a', 7, style: Style(foregroundRgb: RgbColor(1, 2, 3))),
        ],
        width: 20,
        height: 1,
        formatValue: (v) => '${v.round()}ms',
      ).view().content;
      expect(styled, contains('38;2;1;2;3'));
      expect(stripAnsi(styled), endsWith(' 7ms'));
    });

    test('an empty chart says so', () {
      expect(text(BarChartModel(bars: const [], width: 11, height: 3)),
          '\n  No data\n');
      expect(
          BarChartModel(bars: const [], emptyText: 'None').plainText(), 'None');
    });

    test('plainText holds every bar', () {
      expect(
        chart({'a\nb': 1234.5, '検索': -2, 'z': -0.0, 'n': nan, 'i': inf}, 1, 1)
            .plainText(),
        'a b: 1234.5\n検索: -2\nz: 0\nn: n/a\ni: inf',
      );
    });
  });

  group('LineChartModel', () {
    final wave = [for (var i = 0; i < 80; i++) 50 + 40 * math.sin(i / 8)];
    final fall = [for (var i = 0; i < 50; i++) 90 - i];
    LineChartModel chart(int width, int height,
            {ChartGlyphs glyphs = ChartGlyphs.unicode}) =>
        LineChartModel(
          series: [
            ChartSeries('api', wave),
            ChartSeries('検索 🚀', fall),
          ],
          width: width,
          height: height,
          min: 0,
          max: 100,
          xLabels: const ['09:00', '10:00', 'now'],
          glyphs: glyphs,
        );

    test('several series with axes and a legend', () {
      expectScreen(text(chart(60, 14)), 'test/goldens/charts/line.txt');
    });

    test('ASCII lines are made of their markers', () {
      expectScreen(text(chart(60, 14, glyphs: ChartGlyphs.ascii)),
          'test/goldens/charts/line_ascii.txt');
    });

    test('the legend goes first, then the labels, then the axes', () {
      bool legend(String s) => s.contains('api');
      bool labels(String s) => s.contains('100');
      bool axes(String s) => s.contains('└');
      for (final sizes in [
        [for (var h = 14; h > 0; h--) (60, h)],
        [for (var w = 60; w > 0; w--) (w, 14)],
      ]) {
        final seen = <(bool, bool, bool)>{};
        for (final (w, h) in sizes) {
          final s = text(chart(w, h));
          expect(!legend(s) || labels(s), isTrue, reason: '$w x $h\n$s');
          expect(!labels(s) || axes(s), isTrue, reason: '$w x $h\n$s');
          seen.add((legend(s), labels(s), axes(s)));
        }
        expect(seen, containsAll([(true, true, true), (false, false, false)]));
        expect(seen, contains((false, true, true)));
      }
      expect(text(chart(1, 1)), hasLength(1));
      expect(text(chart(1, 1)).trim(), isNotEmpty);
    });

    test('a peak and a dip stay visible with more values than dots', () {
      final values = List<num>.filled(100000, 50)
        ..[12345] = 100
        ..[77777] = 0;
      final s = rows(LineChartModel(
          series: [ChartSeries('a', values)], width: 40, height: 3));
      const blank = '\u2800';
      final top = s.first.replaceAll(blank, ' ');
      final bottom = s.last.replaceAll(blank, ' ');
      expect(top.trim(), hasLength(1));
      expect(top.indexOf(RegExp(r'\S')), (12345 * 79 / 99999).round() ~/ 2);
      expect(bottom.trim(), hasLength(1));
      expect(bottom.indexOf(RegExp(r'\S')), (77777 * 79 / 99999).round() ~/ 2);
    });

    test('NaN leaves a gap', () {
      final row = rows(LineChartModel(series: const [
        ChartSeries('a', [1, 1, nan, nan, 1, 1]),
      ], width: 6, height: 1))
          .single;
      expect(row.substring(0, 1).trim(), isNotEmpty);
      expect(row.substring(2, 4), '  ');
      expect(row.substring(5).trim(), isNotEmpty);
    });

    test('flat data sits in the middle, and zero on the axis', () {
      LineChartModel flat(num value, {num? min, num? max}) => LineChartModel(
            series: [
              ChartSeries('a', [value, value]),
            ],
            width: 20,
            height: 6,
            min: min,
            max: max,
          );
      expect(rows(flat(5))[2], startsWith('  5┤⠤⠤'));
      expect(rows(flat(-5))[2], startsWith('  -5┤⠤⠤'));
      expect(rows(flat(0))[4], startsWith('  0┤⣀⣀'));
      expect(rows(flat(0, max: 0)).first, startsWith('   0┤⠉⠉'));
      expect(rows(flat(0, max: 0))[4], startsWith('  -1┤'));
      expect(rows(flat(4, min: 4))[4], startsWith('4┤⣀⣀'));
      // Non-finite limits are ignored, so flat data still sits in the middle.
      expect(rows(flat(5, max: inf))[2], startsWith('  5┤⠤⠤'));
      expect(rows(flat(5, min: -inf))[2], startsWith('  5┤⠤⠤'));
      // Subnormal flat data still expands around the value.
      expect(rows(flat(5e-324))[2], startsWith('5e-324┤⠤⠤'));
    });

    test('infinite values are at the edge', () {
      final s = rows(LineChartModel(series: const [
        ChartSeries('a', [0, inf, nan, -inf, 0]),
      ], width: 9, height: 3, min: -1, max: 1));
      expect(s.first.trim(), isNotEmpty);
      expect(s.last.trim(), isNotEmpty);
    });

    test('the scale tells close and very large values apart', () {
      List<String> scale(num a, num b) => [
            for (final row in rows(LineChartModel(series: [
              ChartSeries('a', [a, b]),
            ], width: 60, height: 6)))
              if (row.contains('┤')) row.split('┤').first.trim(),
          ];
      expect(scale(1000000, 1000002), ['1.000002M', '1.000001M', '1M']);
      expect(scale(-double.maxFinite, double.maxFinite),
          ['1.8e308', '0', '-1.8e308']);
      expect(scale(-0.1, 0.1), ['0.1', '0', '-0.1']);
      expect(scale(0, 1e-9), ['1e-9', '5e-10', '0']);
      expect(scale(0, 2500), ['2.5k', '1.25k', '0']);
      expect(scale(-5e-324, 5e-324), ['5e-324', '0', '-5e-324']);
      // A pinned range that cannot expand above double.maxFinite draws one tick.
      final pinned = rows(LineChartModel(
        series: const [
          ChartSeries('a', [1, 2]),
        ],
        width: 40,
        height: 8,
        min: double.maxFinite,
      ));
      expect([
        for (final r in pinned)
          if (r.contains('┤')) r
      ], hasLength(1));
    });

    test('tick rows match where the same value is plotted', () {
      for (final (lo, hi, value, label) in [
        (-1 - 1e-12, 1.0, 0.0, '0'),
        (0.1, 0.7, 0.4, '0.4'),
        (0.3, 0.9, 0.6, '0.6'),
        (-5e-324, 5e-324, 5e-324, '5e-324'),
      ]) {
        for (final glyphs in ChartGlyphs.values) {
          final tick = glyphs == ChartGlyphs.ascii ? '+' : '┤';
          final lines = rows(LineChartModel(
            series: [
              ChartSeries('a', [value, value, value, value]),
            ],
            width: 35,
            height: 7,
            min: lo,
            max: hi,
            glyphs: glyphs,
          ));
          final axisCol = lines.first.indexOf(tick);
          final tickRow = lines.indexWhere((r) =>
              r[axisCol] == tick && r.substring(0, axisCol).trim() == label);
          final plotRows = [
            for (var y = 0; y < lines.length - 1; y++)
              if (lines[y].substring(axisCol + 1).trim().isNotEmpty) y,
          ];
          expect(plotRows, [tickRow],
              reason: '$label in [$lo, $hi] (${glyphs.name})');
        }
      }
    });

    test('each series has its own marker without colour', () {
      for (final width in [12, 20, 40, 100]) {
        // The same data six times: the lines cover each other completely.
        final s = text(LineChartModel(
          series: [for (var i = 0; i < 6; i++) ChartSeries('s', wave)],
          width: width,
          height: 8,
          showLegend: false,
        ));
        for (final marker in ['●', '▲', '■', '◆', '○', '△']) {
          expect(s, contains(marker), reason: '$marker at $width');
        }
      }
    });

    test('a short series still gets a marker', () {
      final s = text(LineChartModel(series: [
        ChartSeries('a', List.filled(100, 1)),
        const ChartSeries('b', [5, 5]),
      ], width: 60, height: 6, showLegend: false));
      expect(s, contains('▲'));

      // Even when a longer series shares column 0 or falls back to the last column.
      final six = text(LineChartModel(series: [
        for (var i = 0; i < 5; i++) ChartSeries('s$i', List.filled(20, 5)),
        const ChartSeries('s5', [5]),
      ], width: 10, height: 6, showLegend: false));
      for (final marker in ['●', '▲', '■', '◆', '○', '△']) {
        expect(six, contains(marker));
      }

      final sparse = text(LineChartModel(series: [
        ChartSeries('s0', [for (var i = 0; i < 12; i++) i == 3 ? nan : 5]),
        ChartSeries('s1', [for (var i = 0; i < 12; i++) i == 11 ? 5 : nan]),
      ], width: 13, height: 6, showLegend: false));
      expect(sparse, allOf(contains('●'), contains('▲')));
    });

    test('one series has no marker and no legend', () {
      final s = text(LineChartModel(
          series: [ChartSeries('api', wave)], width: 60, height: 12));
      expect(s, isNot(contains('●')));
      expect(s, isNot(contains('api')));
    });

    test(
        'own markers, unless they are not one cell wide or non-ASCII in ASCII mode',
        () {
      final s = text(LineChartModel(series: const [
        ChartSeries('a', [1, 2], marker: 'A'),
        ChartSeries('b', [2, 1], marker: '🚀'),
      ], width: 30, height: 8));
      expect(s, contains('A a  ▲ b'));
      expect(s, isNot(contains('🚀')));

      final ascii = LineChartModel(series: const [
        ChartSeries('a', [1, 2], marker: 'A'),
        ChartSeries('b', [2, 1], marker: '●'),
      ], width: 30, height: 8, glyphs: ChartGlyphs.ascii)
          .view()
          .content;
      expect(ascii, matches(RegExp(r'^[\n\x20-\x7e]*$')));
      expect(ascii, contains('A a  + b'));
    });

    test('drops the legend when wide names cannot show even one character', () {
      final narrow = rows(LineChartModel(series: const [
        ChartSeries('データベース', [1, 2]),
        ChartSeries('検索エンジン', [2, 1]),
      ], width: 12, height: 8));
      expect(narrow.first, isNot(contains('●')));
      final wider = rows(LineChartModel(series: const [
        ChartSeries('データベース', [1, 2]),
        ChartSeries('検索エンジン', [2, 1]),
      ], width: 14, height: 8));
      expect(wider.first, contains('● デ  ▲ 検'));
    });

    test('labels that touch are left out, first and last stay', () {
      final s = rows(LineChartModel(
        series: [ChartSeries('a', wave)],
        width: 20,
        height: 8,
        xLabels: const ['first', 'second', 'third', 'last'],
      )).last;
      expect(s, contains('first'));
      expect(s, endsWith('last'));
      expect(s, isNot(contains('second')));

      // Empty xLabels neither block real labels nor reserve a blank row.
      final withEmpty = rows(LineChartModel(
        series: const [
          ChartSeries('a', [1, 2]),
        ],
        width: 20,
        height: 8,
        xLabels: const ['', '123456789012345'],
      )).last;
      expect(withEmpty, contains('123456789012345'));

      final allEmpty = rows(LineChartModel(
        series: const [
          ChartSeries('a', [1, 2]),
        ],
        width: 20,
        height: 8,
        xLabels: const ['', ''],
      )).last;
      expect(allEmpty, contains('└'));
    });

    test('an empty chart says so', () {
      for (final series in const [
        <ChartSeries>[],
        [ChartSeries('a', [])],
        [
          ChartSeries('a', [nan]),
        ],
      ]) {
        expect(text(LineChartModel(series: series)), contains('No data'));
      }
    });

    test('plainText has a line per series', () {
      expect(
        LineChartModel(series: const [
          ChartSeries('web 🚀', [1, 2.25]),
          ChartSeries('zero', [-0.0]),
          ChartSeries('api', []),
        ]).plainText(),
        'web 🚀: latest 2.25, min 1, max 2.25, 2 values\n'
        'zero: latest 0, min 0, max 0, 1 value\n'
        'api: no data',
      );
      expect(LineChartModel(series: const []).plainText(), 'No data');
    });
  });

  test('formatChartValue and formatChartScale', () {
    expect([
      for (final v in [
        0.0,
        -0.0,
        1.0,
        999.96,
        1234.0,
        -1500000.0,
        2.5e9,
        7e12,
        1e15,
        0.00012,
        0.00001,
        nan,
        inf,
        -inf,
      ])
        formatChartValue(v),
    ], [
      '0', '0', '1', '1k', '1.23k', '-1.5M', '2.5G', '7T', //
      '1e15', '0.00012', '1e-5', 'n/a', 'inf', '-inf',
    ]);
    // Pure decimal scaling avoids float-division collisions and float noise.
    expect(formatChartValue(1000.7, 17), '1.0007k');
    expect(formatChartValue(1e-5, 17), '1e-5');
    expect(
      formatChartScale([1000.7, 1000.7 + 1e-13], null),
      ['1.0007k', '1.0007000000000002k'],
    );
  });

  test('a bar chart of one cell shows both sides of zero', () {
    for (final direction in BarChartDirection.values) {
      final horizontal = direction == BarChartDirection.horizontal;
      final chart = BarChartModel(
        bars: const [ChartBar('a', -5), ChartBar('b', 3), ChartBar('c', 0)],
        width: horizontal ? 1 : 3,
        height: horizontal ? 3 : 1,
        direction: direction,
        showValues: false,
        glyphs: ChartGlyphs.ascii,
      );
      expect(stripAnsi(chart.view().content).replaceAll('\n', ''), '## ');
    }
  });
}

double _contrast(RgbColor a, RgbColor b) {
  double luminance(RgbColor color) {
    double channel(int value) {
      final c = value / 255;
      return c <= 0.04045
          ? c / 12.92
          : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
    }

    return 0.2126 * channel(color.r) +
        0.7152 * channel(color.g) +
        0.0722 * channel(color.b);
  }

  final (la, lb) = (luminance(a), luminance(b));
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}
