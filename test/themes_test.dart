import 'dart:math' as math;

import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/testing.dart';
import 'package:test/test.dart';

import '../example/themes.dart';

/// The themes whose contrast is guaranteed. The three older dark themes keep
/// the colours people know, and some of those are below the limits.
const _checked = [
  Theme.auto,
  Theme.catppuccinLatte,
  Theme.githubLight,
  Theme.highContrastDark,
  Theme.highContrastLight,
];

const _lightTerminals = [
  RgbColor(255, 255, 255),
  RgbColor(245, 245, 245),
  RgbColor(238, 238, 238),
];
const _darkTerminals = [
  RgbColor(0, 0, 0),
  RgbColor(30, 30, 30),
  RgbColor(40, 44, 52),
];

void main() {
  setUp(() {
    final profile = Style.defaultProfile;
    final dark = Style.hasDarkBackground;
    Style.defaultProfile = ColorProfile.trueColor;
    Style.hasDarkBackground = true;
    addTearDown(() {
      Style.defaultProfile = profile;
      Style.hasDarkBackground = dark;
    });
  });

  group('contrast', () {
    for (final theme in _checked) {
      final high = theme.name.startsWith('high-contrast');
      for (final (background, dark) in _backgrounds(theme)) {
        test('${theme.name} on ${_hex(background)}', () {
          Style.hasDarkBackground = dark;
          for (final (profile, text, line) in [
            (ColorProfile.trueColor, high ? 7.0 : 4.5, 3.0),
            // The nearest palette colour can have a little less contrast.
            (ColorProfile.ansi256, high ? 6.8 : 4.4, 2.9),
            (ColorProfile.ansi, 3.0, 2.9),
          ]) {
            Style.defaultProfile = profile;
            _views(theme).forEach((component, view) {
              for (final cell in _cells(view, theme, background, dark)) {
                expect(
                  _contrast(cell.foreground, cell.background),
                  greaterThanOrEqualTo(_isLine(cell.char) ? line : text),
                  reason: '$component, ${profile.name}: "${cell.char}" is '
                      '${_hex(cell.foreground)} on ${_hex(cell.background)}',
                );
              }
            });
          }
        });
      }
    }
  });

  test('256 colours never use the 16 that a terminal can repaint', () {
    Style.defaultProfile = ColorProfile.ansi256;
    for (final theme in _checked) {
      for (final dark in [true, false]) {
        Style.hasDarkBackground = dark;
        _views(theme).forEach((component, view) {
          // The background of `base` is for [Theme.paint], which is exact.
          for (final match in RegExp(r'\x1b\[38;5;(\d+)m').allMatches(view)) {
            expect(int.parse(match[1]!), greaterThanOrEqualTo(16),
                reason: '${theme.name}, $component');
          }
        });
      }
    }
  });

  group('without colour', () {
    for (final theme in Theme.builtIn) {
      test('${theme.name} marks the selection and the focus', () {
        for (final profile in [ColorProfile.noColor, ColorProfile.ansi]) {
          Style.defaultProfile = profile;
          final views = _views(theme);
          List<String> linesOf(String component) =>
              views[component]!.split('\n');
          String lineWith(String component, String text) =>
              linesOf(component).firstWhere((l) => stripAnsi(l).contains(text));

          for (final (component, selected, other) in [
            ('list', 'one', 'two'),
            ('select list', 'one', 'two'),
            ('tree', 'root', 'leaf'),
          ]) {
            expect(lineWith(component, selected), contains('\x1b[7m'),
                reason: component);
            expect(lineWith(component, other), isNot(contains('\x1b[7m')),
                reason: component);
          }
          expect(stripAnsi(lineWith('multi select', 'one')), startsWith('›'));
          expect(stripAnsi(lineWith('table', '1')), startsWith('›'));
          expect(stripAnsi(lineWith('table', '3')), startsWith(' '));
          final tabs = _cellsOf(linesOf('tabs').first);
          expect(tabs.firstWhere((c) => c.char == 'O').underline, isTrue);
          expect(tabs.firstWhere((c) => c.char == 'T').underline, isFalse);
          expect(
            stripAnsi(theme.pane(focused: true).render('x')),
            isNot(stripAnsi(theme.pane().render('x'))),
          );
        }
      });

      test('${theme.name} writes no colour codes with NO_COLOR', () {
        Style.defaultProfile = ColorProfile.noColor;
        _views(theme).forEach((component, view) {
          expect(view, isNot(matches(r'\x1b\[(?:[34]8|3\d|4[0-7]|9\d|10\d)')),
              reason: component);
        });
      });
    }
  });

  group('auto', () {
    test('restyles a component that is already made', () async {
      final list = ListModel(
          items: const [ListItem(title: 'one'), ListItem(title: 'two')],
          styles: Theme.auto.listStyles);
      final t = TuiTester(list, profile: ColorProfile.trueColor);
      addTearDown(t.dispose);
      await t.waitFor((screen) => screen.contains('two'));
      final dark = t.styledScreen;
      expect(dark, contains('38;2;205;214;244'));

      await t.send(BackgroundColorMsg(0xffffff));
      expect(t.model, same(list));
      expect(t.styledScreen, contains('38;2;76;79;105'));
      expect(t.styledScreen, isNot(contains('38;2;205;214;244')));

      await t.send(BackgroundColorMsg(0x1e1e1e));
      expect(t.styledScreen, dark);
      await t.quit();
    });

    test('starts from COLORFGBG', () async {
      final t = TuiTester(
        SelectListModel(
            items: const ['one', 'two'], styles: Theme.auto.selectListStyles),
        profile: ColorProfile.trueColor,
        environment: const {'COLORFGBG': '0;15'},
      );
      addTearDown(t.dispose);
      await t.waitFor((screen) => screen.contains('two'));
      expect(t.styledScreen, contains('38;2;76;79;105'));
      await t.quit();
    });

    test('a pane has the colour for the current background', () {
      Style.hasDarkBackground = false;
      expect(Theme.auto.pane().render('x'), contains('38;2;124;127;147'));
      Style.hasDarkBackground = true;
      expect(Theme.auto.pane().render('x'), contains('38;2;148;154;180'));
    });
  });

  group('paint', () {
    test('sets the background and the text colour of the view', () {
      final view = Theme.githubLight.paint(newView('x'));
      expect(view.backgroundColor, 0xffffff);
      expect(view.foregroundColor, 0x1f2328);
      expect(view.content, 'x');
    });

    test('keeps the colours the view already has', () {
      final view = Theme.nord.paint(View(content: 'x', backgroundColor: 1));
      expect(view.backgroundColor, 1);
      expect(view.foregroundColor, 0xeceff4);
    });

    test('does nothing for auto and with NO_COLOR', () {
      expect(Theme.auto.paint(newView('x')).backgroundColor, isNull);
      Style.defaultProfile = ColorProfile.noColor;
      final view = Theme.githubLight.paint(newView('x'));
      expect(view.backgroundColor, isNull);
      expect(view.foregroundColor, isNull);
    });

    test('the program gives the terminal its colours back', () async {
      final output = CaptureSink();
      await Program(options: [
        withInput(null),
        withOutput(output),
        withoutSignalHandler(),
        withEnvironment(const {}),
        withColorProfile(ColorProfile.trueColor),
      ]).run(_Painted());
      expect(output.text, contains('\x1b]11;#eff1f5\x07'));
      expect(output.text, contains('\x1b]10;#4c4f69\x07'));
      expect(output.text.lastIndexOf('\x1b]111\x07'),
          greaterThan(output.text.indexOf('\x1b]11;#')));
      expect(output.text, contains('\x1b]110\x07'));
    });
  });

  test('a pane keeps its border colour around styled content', () {
    final line = Theme.nord
        .pane()
        .render(Theme.nord.accent.render('styled'))
        .split('\n')[1];
    final cells = _cellsOf(line);
    expect(cells.first.foreground, const RgbColor(76, 86, 106));
    expect(cells.last.char, '│');
    expect(cells.last.foreground, const RgbColor(76, 86, 106));
  });

  test('a pane uses the theme colour from foregroundComplete too', () {
    const color = Style(
        foregroundComplete: CompleteColor(trueColor: RgbColor(1, 2, 3)),
        border: Border.box);
    const theme = Theme(
        name: 'mine',
        base: Style(),
        muted: Style(),
        accent: Style(),
        highlight: Style(),
        success: Style(),
        warning: Style(),
        error: Style(),
        border: color,
        focusBorder: color);
    expect(theme.pane().render('x'), contains('38;2;1;2;3'));
    expect(stripAnsi(theme.pane(focused: true).render('x')), startsWith('┏'));
    // A theme without any colours works in every component.
    _views(theme).forEach(
        (component, view) => expect(view, isNotEmpty, reason: component));
  });

  test('chart series start with the accent and stay apart from it', () {
    for (final theme in Theme.builtIn) {
      for (final dark in [true, false]) {
        Style.hasDarkBackground = dark;
        final colors = [
          for (final style in theme.chartStyles.series)
            _cellsOf(style.render('x')).single.foreground!
        ];
        expect(
            colors.first, _cellsOf(theme.accent.render('x')).single.foreground);
        expect(colors.length, greaterThanOrEqualTo(6), reason: theme.name);
        for (final color in colors.skip(1)) {
          final (r, g, b) = (
            color.r - colors.first.r,
            color.g - colors.first.g,
            color.b - colors.first.b
          );
          expect(math.sqrt(r * r + g * g + b * b), greaterThan(60),
              reason: theme.name);
        }
      }
    }
  });

  test('typed text and placeholder are readable with FormStyles.light', () {
    Style.hasDarkBackground = false;
    final view = Form([
      Group([
        Field.input(key: 'a', title: 'A', initial: 'typed'),
        Field.input(key: 'b', title: 'B', placeholder: 'hint'),
        Field.password(key: 'c', title: 'C', initial: 'secret'),
        Field.text(key: 'd', title: 'D', initial: 'typed'),
      ]),
    ], styles: FormStyles.light)
        .view()
        .content;
    for (final cell
        in _cells(view, Theme.auto, const RgbColor(255, 255, 255), false)) {
      expect(_contrast(cell.foreground, cell.background),
          greaterThanOrEqualTo(4.5),
          reason: '"${cell.char}" is ${_hex(cell.foreground)}');
    }
  });

  test('withStyles restyles a half-filled form and keeps its state', () async {
    final form = Form([
      Group([Field.input(key: 'first', title: 'First', initial: 'one')],
          title: 'Page one'),
      Group([
        Field.input(key: 'name', title: 'Name'),
        Field.input(
            key: 'mail',
            title: 'Mail',
            validate: (v) => v.contains('@') ? null : 'needs an @'),
        Field.text(key: 'notes', title: 'Notes', initial: 'a\nb'),
      ], title: 'Page two'),
    ], styles: FormStyles.dark);
    final t = TuiTester(_Restyled(form));
    addTearDown(t.dispose);
    await t.press('enter');
    await t.type('Ada');
    await t.press('enter');
    await t.type('adax');
    await t.press('left');
    await t.press('enter'); // Refused: the field shows its error.
    final before = t.screen;
    expect(before, contains('needs an @'));

    await t.send(BackgroundColorMsg(0xffffff));
    final restyled = (t.model! as _Restyled).form;
    expect(restyled.styles, same(FormStyles.light));
    expect(t.screen, before);

    // The cursor is still before the x, and the form still completes.
    await t.type('@');
    await t.press('enter');
    await t.press('ctrl+d');
    final done = (t.model! as _Restyled).form;
    expect(done.submitted, isTrue);
    expect(done.values.toMap(),
        {'first': 'one', 'name': 'Ada', 'mail': 'ada@x', 'notes': 'a\nb'});
  });

  group('example/themes.dart', () {
    test('matches the golden, and moves through every theme', () async {
      final t = TuiTester(ThemesDemo(), width: 100, height: 20);
      addTearDown(t.dispose);
      await t.waitFor((screen) => screen.contains('Services'));
      expectScreen(t.screen, 'test/goldens/themes_demo.txt');

      for (final theme in [...Theme.builtIn.skip(1), Theme.auto]) {
        await t.press('down');
        expect((t.model! as ThemesDemo).theme, same(theme));
        expect(t.screen, contains('› ${theme.name}'));
      }
      await t.press('up');
      expect((t.model! as ThemesDemo).theme, same(Theme.builtIn.last));
    });

    test('keeps the selected row and the typed text on a theme change',
        () async {
      final t = TuiTester(ThemesDemo(), width: 100, height: 20);
      addTearDown(t.dispose);
      await t.press('tab');
      await t.press('down');
      await t.press('tab');
      await t.type('q 日本');
      await t.press('tab');
      await t.press('down');
      expect(t.screen, contains('› worker'));
      expect(t.screen, contains('q 日本'));
      expect(t.isRunning, isTrue);
    });

    test('fits every size, down to nothing', () async {
      final t = TuiTester(ThemesDemo(), width: 100, height: 20);
      addTearDown(t.dispose);
      for (final (w, h) in const [(200, 60), (60, 12), (20, 5), (3, 2)]) {
        await t.resize(w, h);
        final lines = stripAnsi(t.styledScreen).split('\n');
        expect(lines, hasLength(h), reason: '$w x $h');
        for (final line in lines) {
          expect(getWidth(line), w, reason: '$w x $h');
        }
      }
      await t.resize(0, 0);
      expect(t.screen, '');
    });
  });

  test('built-in themes have different names', () {
    final names = {for (final theme in Theme.builtIn) theme.name};
    expect(names, hasLength(Theme.builtIn.length));
  });
}

/// Picks the form's styles again when the terminal's background is known.
final class _Restyled extends Model {
  _Restyled(this.form);
  final Form form;

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is BackgroundColorMsg) {
      return (
        _Restyled(form.withStyles(FormStyles.forBackground(msg.rgb))),
        null
      );
    }
    final (next, cmd) = form.update(msg);
    return (_Restyled(next as Form), cmd);
  }

  @override
  View view() => form.view();
}

final class _Painted extends Model {
  @override
  Cmd? init() => () => QuitMsg();
  @override
  (Model, Cmd?) update(Msg msg) => (this, null);
  @override
  View view() => Theme.catppuccinLatte.paint(newView('x'));
}

/// The theme's own background, and the terminals it can sit on: [Theme.auto]
/// has no background, and a terminal can ignore the one of another theme.
Iterable<(RgbColor, bool)> _backgrounds(Theme theme) sync* {
  final own = theme.base.backgroundRgb;
  if (own != null) yield (own, isDarkRgb(_packed(own)));
  if (own == null || !isDarkRgb(_packed(own))) {
    for (final color in _lightTerminals) {
      if (color != own) yield (color, false);
    }
  }
  if (own == null || isDarkRgb(_packed(own))) {
    for (final color in _darkTerminals) {
      if (color != own) yield (color, true);
    }
  }
}

/// Every component, in the states that have their own style.
Map<String, String> _views(Theme theme) {
  String view(Model model) => model.view().content;
  const items = [
    ListItem(title: 'one', description: 'first'),
    ListItem(title: 'two', description: 'second'),
  ];
  Form form(List<FormField> fields) =>
      Form([Group(fields, title: 'Page')], styles: theme.formStyles);
  return {
    'roles': [
      for (final style in [
        theme.base,
        theme.muted,
        theme.accent,
        theme.highlight.inherit(theme.base),
        theme.success,
        theme.warning,
        theme.error,
      ])
        style.render('text'),
      theme.border.render('─'),
      theme.focusBorder.render('─'),
    ].join('\n'),
    'pane': theme.pane().render(theme.muted.render('text')),
    'focused pane': theme.pane(focused: true).render('text'),
    'list':
        view(ListModel(items: items, title: 'Title', styles: theme.listStyles)),
    'filtered list':
        view(ListModel(items: items, filter: 'zz', styles: theme.listStyles)),
    'select list': view(SelectListModel(
        items: const ['one', 'two'],
        title: 'Title',
        styles: theme.selectListStyles)),
    'multi select': view(MultiSelectModel(items: const [
      MultiSelectItem(label: 'one', selected: true),
      MultiSelectItem(label: 'two'),
    ], title: 'Title', styles: theme.multiSelectStyles)),
    'table': view(TableModel(columns: const [
      TableColumn(title: 'A', width: 4),
      TableColumn(title: 'B', width: 4),
    ], rows: const [
      ['1', '2'],
      ['3', '4'],
    ], styles: theme.tableStyles)),
    'tabs': view(TabsModel(
        tabs: const [('One', 'text'), ('Two', '')], styles: theme.tabsStyles)),
    'tree': view(TreeModel(
        root: const TreeNode(label: 'root', children: [
          TreeNode(label: 'open', children: [TreeNode(label: 'leaf')]),
          TreeNode(
              label: 'closed',
              isExpanded: false,
              children: [TreeNode(label: 'leaf')]),
        ]),
        styles: theme.treeStyles)),
    'input': [
      for (final model in [
        TextInputModel(
            label: 'Name',
            value: 'da',
            cursorPos: 2,
            suggestions: const ['dart'],
            styles: theme.inputStyles),
        TextInputModel(
            label: 'Name',
            value: 'x',
            focused: false,
            styles: theme.inputStyles),
        TextInputModel(
            placeholder: 'hint', focused: false, styles: theme.inputStyles),
      ])
        view(model),
    ].join('\n'),
    'text area': [
      view(TextAreaModel(value: 'text', styles: theme.textAreaStyles)),
      view(TextAreaModel(
          placeholder: 'hint', focused: false, styles: theme.textAreaStyles)),
    ].join('\n'),
    'cursor': [
      view(CursorModel(styles: theme.cursorStyles)),
      view(CursorModel(focused: false, styles: theme.cursorStyles)),
    ].join(),
    'help': view(HelpModel(
        entries: const [(key: 'q', description: 'quit')],
        showBorder: true,
        styles: theme.helpStyles)),
    'progress': view(ProgressModel(
        fraction: 0.5, width: 8, label: 'Job', styles: theme.progressStyles)),
    'spinner': view(
        SpinnerModel(prefix: 'a ', suffix: ' b', styles: theme.spinnerStyles)),
    'line chart': LineChartModel(
      series: [
        for (var i = 0; i < 6; i++)
          ChartSeries('series $i', [0.0 + i, 6.0 - i]),
      ],
      width: 60,
      height: 12,
      styles: theme.chartStyles,
    ).view().content,
    'bar chart': BarChartModel(
      bars: const [ChartBar('one', 1), ChartBar('two', 2)],
      width: 30,
      height: 6,
      styles: theme.chartStyles,
    ).view().content,
    'form': view(form([
      Field.note(title: 'Note', description: 'about'),
      Field.input(key: 'i', title: 'I', initial: 'typed'),
      Field.input(key: 'p', title: 'P', placeholder: 'hint'),
      Field.text(key: 't', title: 'T', initial: 'typed'),
      Field.file(key: 'f', title: 'F'),
      Field.selectOf<int>(
          key: 'a',
          title: 'A',
          options: const [Option('x', 1), Option('y', 2)]),
      Field.multiSelectOf<int>(
          key: 'b',
          title: 'B',
          initial: const {1},
          options: const [Option('x', 1), Option('y', 2)]),
      Field.confirm(key: 'c', title: 'C').withError('wrong'),
      Field.input(key: 'e', title: 'E').withError('required'),
    ])),
  };
}

typedef _Cell = ({String char, RgbColor foreground, RgbColor background});
typedef _RawCell = ({
  String char,
  RgbColor? foreground,
  RgbColor? background,
  bool reverse,
  bool underline
});

/// The visible characters of [view] in the colours a terminal shows.
Iterable<_Cell> _cells(
    String view, Theme theme, RgbColor background, bool dark) sync* {
  // Where [Theme.paint] cannot set the text colour, it is the terminal's own.
  final text = background == theme.base.backgroundRgb
      ? theme.base.foregroundRgb!
      : dark
          ? const RgbColor(255, 255, 255)
          : const RgbColor(0, 0, 0);
  for (final cell in _cellsOf(view)) {
    if (cell.char == ' ') continue;
    final fg = cell.foreground ?? text, bg = cell.background ?? background;
    yield (
      char: cell.char,
      foreground: cell.reverse ? bg : fg,
      background: cell.reverse ? fg : bg,
    );
  }
}

/// Reads [view] as a terminal does: characters and their SGR state.
List<_RawCell> _cellsOf(String view) {
  final cells = <_RawCell>[];
  RgbColor? fg, bg;
  var reverse = false, underline = false;
  for (final match
      in RegExp(r'\x1b\[([\d;:]*)m|([^\n])', unicode: true).allMatches(view)) {
    final char = match[2];
    if (char != null) {
      cells.add((
        char: char,
        foreground: fg,
        background: bg,
        reverse: reverse,
        underline: underline
      ));
      continue;
    }
    final codes =
        match[1]!.split(';').map((c) => int.tryParse(c) ?? 0).toList();
    final color = switch (codes) {
      [_, 2, final r, final g, final b] => RgbColor(r, g, b),
      [_, 5, final index] => _palette(index),
      _ => null,
    };
    switch (codes.first) {
      case 0:
        (fg, bg, reverse, underline) = (null, null, false, false);
      case 4:
        underline = true;
      case 7:
        reverse = true;
      case 38:
        fg = color;
      case 48:
        bg = color;
      case >= 30 && < 38 || >= 90 && < 98:
        fg = _palette(codes.first % 10 + (codes.first >= 90 ? 8 : 0));
      case >= 40 && < 48 || >= 100 && < 108:
        bg = _palette(codes.first % 10 + (codes.first >= 100 ? 8 : 0));
    }
  }
  return cells;
}

/// The standard VGA-style palette, which [Style] steps down to.
RgbColor _palette(int index) {
  if (index == 7) return const RgbColor(192, 192, 192);
  if (index == 8) return const RgbColor(128, 128, 128);
  if (index < 16) {
    final level = index < 8 ? 128 : 255;
    return RgbColor(index & 1 != 0 ? level : 0, index & 2 != 0 ? level : 0,
        index & 4 != 0 ? level : 0);
  }
  if (index >= 232) {
    final grey = 8 + (index - 232) * 10;
    return RgbColor(grey, grey, grey);
  }
  int level(int value) => value == 0 ? 0 : 55 + value * 40;
  final cube = index - 16;
  return RgbColor(level(cube ~/ 36), level(cube ~/ 6 % 6), level(cube % 6));
}

/// Borders, axes, bars, chart lines and markers.
bool _isLine(String char) {
  final rune = char.runes.single;
  return rune >= 0x2500 && rune <= 0x25ff || rune >= 0x2800 && rune <= 0x28ff;
}

int _packed(RgbColor c) => c.r << 16 | c.g << 8 | c.b;

String _hex(RgbColor c) => '#${_packed(c).toRadixString(16).padLeft(6, '0')}';

/// The WCAG 2 contrast ratio.
double _contrast(RgbColor a, RgbColor b) {
  double channel(int value) {
    final c = value / 255;
    return c <= 0.04045
        ? c / 12.92
        : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
  }

  double luminance(RgbColor c) =>
      0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);
  final (x, y) = (luminance(a), luminance(b));
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}
