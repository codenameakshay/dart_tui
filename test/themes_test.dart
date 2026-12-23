import 'dart:async';
import 'dart:math' as math;

import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/src/prompts.dart' show promptSummaryKey;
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
              final cells = _cells(view, theme, background, dark).toList();
              expect(cells, isNotEmpty, reason: '$component, ${profile.name}');
              for (final cell in cells) {
                expect(cell.dim, isFalse,
                    reason:
                        '$component, ${profile.name}: "${cell.char}" is faint');
                expect(
                  _seen(cell),
                  greaterThanOrEqualTo(_isLine(cell.char) ? line : text),
                  reason: '$component, ${profile.name}: "${cell.char}" is '
                      '${_hex(cell.foreground)} on ${_hex(cell.background)}'
                      '${cell.dim ? ', faint' : ''}',
                );
              }
            });
          }
        });
      }
    }
  });

  test('the older dark themes keep their contrast in every component', () {
    // Colours of these themes that are below the limits on their own
    // background, and how far. People know the colours, so they stay.
    // Border-only entries apply only to lines, never to text.
    final known = {
      Theme.catppuccin: (
        text: <RgbColor, double>{},
        line: {
          const RgbColor(88, 91, 112): 2.45, // border
        },
      ),
      Theme.nord: (
        text: {
          const RgbColor(123, 136, 161): 3.49, // muted
          const RgbColor(191, 97, 106): 3.05, // error
        },
        line: {
          const RgbColor(76, 86, 106): 1.69, // border
        },
      ),
      Theme.dracula: (
        text: {
          const RgbColor(98, 114, 164): 3.02, // muted
        },
        line: {
          const RgbColor(98, 114, 164): 3.02, // border
        },
      ),
    };
    known.forEach((theme, weak) {
      final background = theme.base.backgroundRgb!;
      // The description is information, so it is not in a weak role.
      final description = _overlays(theme)['palette']!
          .split('\n')
          .firstWhere((line) => stripAnsi(line).contains('about'));
      for (final cell in _cells(description, theme, background, true)) {
        expect(cell.dim, isFalse, reason: theme.name);
        expect(_seen(cell), greaterThanOrEqualTo(4.5), reason: theme.name);
      }
      _views(theme).forEach((component, view) {
        final cells = _cells(view, theme, background, true).toList();
        expect(cells, isNotEmpty, reason: component);
        for (final cell in cells) {
          final isLine = _isLine(cell.char);
          final floor = isLine
              ? (weak.line[cell.foreground] ?? 3.0)
              : (weak.text[cell.foreground] ?? 4.5);
          expect(cell.dim, isFalse,
              reason: '${theme.name}, $component: "${cell.char}" is faint');
          expect(
            _seen(cell),
            greaterThanOrEqualTo(floor),
            reason: '${theme.name}, $component: "${cell.char}" is '
                '${_hex(cell.foreground)} on ${_hex(cell.background)}'
                '${cell.dim ? ', faint' : ''}',
          );
        }
      });
    });
  });

  test('text that must look different is faint only without colours', () async {
    // Everything that would look like other text with NO_COLOR.
    Map<String, String> views(
            InputStyles input,
            TextAreaStyles area,
            CursorStyles cursor,
            CommandPaletteStyles palette,
            FullListStyles list,
            FormStyles form) =>
        {
          'list description': ListModel(items: const [
            ListItem(title: 'a'),
            ListItem(title: 'b', description: 'x'),
          ], styles: list)
              .view()
              .content
              .split('\n')
              .firstWhere((line) => stripAnsi(line).trim() == 'x'),
          'form placeholder': Form([
            Group([Field.input(key: 'k', title: 'K', placeholder: 'x')]),
          ], styles: form)
              .view()
              .content
              .split('\n')
              .firstWhere((line) => stripAnsi(line).trim() == 'x'),
          'placeholder':
              TextInputModel(placeholder: 'x', focused: false, styles: input)
                  .view()
                  .content,
          'text area placeholder':
              TextAreaModel(placeholder: 'x', focused: false, styles: area)
                  .view()
                  .content,
          'suggestion': TextInputModel(
                  value: 'd',
                  cursorPos: 1,
                  suggestions: const ['dx'],
                  styles: input)
              .view()
              .content,
          'blurred cursor':
              CursorModel(focused: false, styles: cursor).view().content,
          'palette placeholder': CommandPaletteModel<int>(
            commands: const [PaletteCommand('on')],
            placeholder: 'x',
            styles: palette,
          ).view().content.split('\n').first,
          'disabled command': CommandPaletteModel<int>(commands: const [
            PaletteCommand('on'),
            PaletteCommand('x', enabled: false),
          ], styles: palette)
              .view()
              .content
              .split('\n')
              .firstWhere((line) => stripAnsi(line).contains(' x')),
        };
    final sets = <String, Map<String, String>>{};
    for (final profile in ColorProfile.values) {
      Style.defaultProfile = profile;
      Style.hasDarkBackground = true;
      sets['defaults'] = views(
          InputStyles.defaults,
          TextAreaStyles.defaults,
          CursorStyles.defaults,
          CommandPaletteStyles.defaults,
          FullListStyles.defaults,
          FormStyles.defaults);
      sets['light defaults'] = views(
          InputStyles.light,
          TextAreaStyles.light,
          CursorStyles.defaults,
          CommandPaletteStyles.light,
          FullListStyles.light,
          FormStyles.light);
      for (final theme in Theme.builtIn) {
        sets[theme.name] = views(
            theme.inputStyles,
            theme.textAreaStyles,
            theme.cursorStyles,
            theme.commandPaletteStyles,
            theme.listStyles,
            theme.formStyles);
      }
      Style.hasDarkBackground = false;
      sets['auto light'] = views(
          Theme.auto.inputStyles,
          Theme.auto.textAreaStyles,
          Theme.auto.cursorStyles,
          Theme.auto.commandPaletteStyles,
          Theme.auto.listStyles,
          Theme.auto.formStyles);
      sets.forEach((name, views) => views.forEach((part, view) {
            final cell =
                _cellsOf(view).lastWhere((c) => c.char == 'x' || c.char == '█');
            expect(cell.dim, profile == ColorProfile.noColor,
                reason: '$name, $part, ${profile.name}');
          }));
    }
    Style.hasDarkBackground = true;

    // The answer of a finished prompt is faint only without colours.
    for (final profile in ColorProfile.values) {
      final t = TuiTester.run(
        () => runZoned(
          () => promptConfirm('ok?'),
          zoneValues: {promptSummaryKey: true},
        ),
        profile: profile,
      );
      addTearDown(t.dispose);
      await t.press('y');
      await t.done();
      final cell = _cellsOf(t.styledScreen).lastWhere((c) => c.char == 'Y');
      expect(cell.dim, profile == ColorProfile.noColor,
          reason: 'prompt answer, ${profile.name}');
    }
  });

  test('faintWithoutColour handles custom styles and profile fallbacks', () {
    String renderPlaceholder(Style style) => TextInputModel(
            placeholder: 'x',
            focused: false,
            styles: InputStyles(placeholder: style))
        .view()
        .content;

    // Styles without a text colour, or that decide faint themselves, stay as
    // they are.
    Style.defaultProfile = ColorProfile.noColor;
    for (final style in [
      const Style(),
      const Style(backgroundRgb: RgbColor(1, 2, 3)),
      const Style(foregroundRgb: RgbColor(1, 2, 3), isDim: false),
      const Style(foregroundComplete: CompleteColor()),
    ]) {
      expect(_cellsOf(renderPlaceholder(style)).single.dim, isFalse,
          reason: 'noColor: $style');
    }

    Style.defaultProfile = ColorProfile.trueColor;
    expect(
      _cellsOf(renderPlaceholder(
              const Style(foregroundRgb: RgbColor(1, 2, 3), isDim: true)))
          .single
          .dim,
      isTrue,
    );
    expect(
      _cellsOf(renderPlaceholder(const Style(
              foregroundRgb: RgbColor(1, 2, 3), profile: ColorProfile.noColor)))
          .single
          .dim,
      isTrue,
    );

    // A CompleteColor that has no value for the active profile writes no text
    // colour, so it becomes faint there.
    const onlyTrueColor =
        Style(foregroundComplete: CompleteColor(trueColor: RgbColor(1, 2, 3)));
    const onlyAnsi = Style(foregroundComplete: CompleteColor(ansi: 8));
    for (final profile in ColorProfile.values) {
      Style.defaultProfile = profile;
      expect(_cellsOf(renderPlaceholder(onlyTrueColor)).single.dim,
          profile != ColorProfile.trueColor,
          reason: 'onlyTrueColor, ${profile.name}');
      expect(_cellsOf(renderPlaceholder(onlyAnsi)).single.dim,
          profile != ColorProfile.ansi,
          reason: 'onlyAnsi, ${profile.name}');
    }
  });

  test('a match in a disabled command is faint too without colours', () {
    List<_RawCell> disabledMatchRow(CommandPaletteStyles styles) {
      final palette = CommandPaletteModel<int>(
        commands: const [PaletteCommand('ab', enabled: false)],
        styles: styles,
      ).update(keyPressFor('a')).$1;
      final line = palette
          .view()
          .content
          .split('\n')
          .firstWhere((l) => stripAnsi(l).contains('ab'));
      return _cellsOf(line);
    }

    Style.defaultProfile = ColorProfile.noColor;
    final noColorRow = disabledMatchRow(CommandPaletteStyles.defaults);
    expect(noColorRow.firstWhere((c) => c.char == 'a').dim, isTrue);
    expect(noColorRow.firstWhere((c) => c.char == 'a').underline, isTrue);
    expect(noColorRow.firstWhere((c) => c.char == 'b').dim, isTrue);
  });

  test('16 colours keep placeholders, suggestions and disabled commands apart',
      () {
    Style.defaultProfile = ColorProfile.ansi;
    // Muted and normal text can land in the same slot, and then need another
    // attribute.
    Object attrsOf(_RawCell c) => (
          c.foreground,
          c.bold,
          c.dim,
          c.italic,
          c.reverse,
          c.underline,
        );
    void check(String name, InputStyles input, TextAreaStyles area,
        CommandPaletteStyles palette) {
      final typedInput = TextInputModel(
              value: 'd',
              cursorPos: 1,
              suggestions: const ['dx'],
              styles: input)
          .view()
          .content;
      final inputCells = _cellsOf(typedInput);
      expect(
        attrsOf(inputCells.lastWhere((c) => c.char == 'x')),
        isNot(attrsOf(inputCells.firstWhere((c) => c.char == 'd'))),
        reason: '$name input suggestion',
      );
      final inputPlaceholder =
          TextInputModel(placeholder: 'x', focused: false, styles: input)
              .view()
              .content;
      expect(
        attrsOf(_cellsOf(inputPlaceholder).single),
        isNot(attrsOf(inputCells.firstWhere((c) => c.char == 'd'))),
        reason: '$name input placeholder',
      );
      final areaText = TextAreaModel(value: 'x', styles: area).view().content;
      final areaPlaceholder =
          TextAreaModel(placeholder: 'x', focused: false, styles: area)
              .view()
              .content;
      expect(
        attrsOf(_cellsOf(areaPlaceholder).single),
        isNot(attrsOf(_cellsOf(areaText).single)),
        reason: '$name text area placeholder',
      );
      final paletteEmpty = CommandPaletteModel<int>(
        commands: const [
          PaletteCommand('sel'),
          PaletteCommand('on'),
          PaletteCommand('off', enabled: false),
        ],
        placeholder: 'x',
        styles: palette,
      );
      final emptyLines = paletteEmpty.view().content.split('\n');
      final typedLines =
          paletteEmpty.update(keyPressFor('x')).$1.view().content.split('\n');
      expect(
        attrsOf(_cellsOf(emptyLines.first).lastWhere((c) => c.char == 'x')),
        isNot(attrsOf(
            _cellsOf(typedLines.first).lastWhere((c) => c.char == 'x'))),
        reason: '$name palette placeholder',
      );
      final onLine =
          emptyLines.firstWhere((l) => stripAnsi(l).contains('  on'));
      final offLine =
          emptyLines.firstWhere((l) => stripAnsi(l).contains('  off'));
      expect(
        attrsOf(_cellsOf(offLine).firstWhere((c) => c.char == 'o')),
        isNot(attrsOf(_cellsOf(onLine).firstWhere((c) => c.char == 'o'))),
        reason: '$name palette disabled command',
      );
    }

    Style.hasDarkBackground = true;
    check('dark defaults', InputStyles.defaults, TextAreaStyles.defaults,
        CommandPaletteStyles.defaults);
    check('light defaults', InputStyles.light, TextAreaStyles.light,
        CommandPaletteStyles.light);
    for (final theme in Theme.builtIn) {
      check(theme.name, theme.inputStyles, theme.textAreaStyles,
          theme.commandPaletteStyles);
    }
    Style.hasDarkBackground = false;
    check('auto light', Theme.auto.inputStyles, Theme.auto.textAreaStyles,
        Theme.auto.commandPaletteStyles);
  });

  test('default styles are at least 3:1 on the background they are for', () {
    // Decoration that is weaker.
    const known = {
      'dark scrollbar 2': 2.30, // the track of a scrollbar, on black
    };
    void check(String name, Style style, RgbColor background) {
      final cell = _cells(style.withInline(true).render('x'), Theme.auto,
              background, background == const RgbColor(0, 0, 0))
          .single;
      expect(cell.dim, isFalse, reason: '$name is faint');
      expect(_seen(cell), greaterThanOrEqualTo(known[name] ?? 3.0),
          reason: '$name is ${_hex(cell.foreground)} on '
              '${_hex(cell.background)}${cell.dim ? ', faint' : ''}');
    }

    _defaults(dark: true).forEach((name, styles) {
      for (final (i, style) in styles.indexed) {
        check('dark $name $i', style, const RgbColor(0, 0, 0));
      }
    });
    _defaults(dark: false).forEach((name, styles) {
      for (final (i, style) in styles.indexed) {
        check('light $name $i', style, const RgbColor(255, 255, 255));
      }
    });
  });

  test('256 colours never use the 16 that a terminal can repaint', () {
    Style.defaultProfile = ColorProfile.ansi256;
    for (final theme in _checked) {
      for (final dark in [true, false]) {
        Style.hasDarkBackground = dark;
        _views(theme).forEach((component, view) {
          for (final match
              in RegExp(r'\x1b\[[34]8;5;(\d+)m').allMatches(view)) {
            expect(int.parse(match[1]!), greaterThanOrEqualTo(16),
                reason: '${theme.name}, $component (${match[0]})');
          }
        });
      }
    }
  });

  test('16 colours keep the colour of statuses and chart series', () {
    // Slots 0, 7, 8 and 15 are black, grey and white.
    const grey = {0, 7, 8, 15};
    int slot(Style style) {
      final code = int.parse(
          RegExp(r'\x1b\[(3[0-7]|9[0-7])m').firstMatch(style.render('x'))![1]!);
      return code >= 90 ? code - 82 : code - 30;
    }

    void checkSeries(List<Style> series, String name,
        {bool skipFirst = false}) {
      final slots = [for (final style in series) slot(style)];
      final checked = skipFirst ? slots.skip(1) : slots;
      expect(checked.any(grey.contains), isFalse, reason: '$name: $slots');
      for (var i = 1; i < slots.length; i++) {
        expect(slots[i], isNot(slots[i - 1]), reason: '$name: $slots');
      }
      expect(slots.last, isNot(slots.first), reason: '$name: $slots');
    }

    Style.defaultProfile = ColorProfile.ansi;
    for (final dark in [true, false]) {
      Style.hasDarkBackground = dark;
      checkSeries(ChartStyles.defaults.series, 'ChartStyles.defaults');
      for (final theme in Theme.builtIn) {
        // On purpose: no green is readable on every dark and light terminal,
        // and high-contrast-light uses black for green and yellow.
        if (theme != Theme.auto && theme != Theme.highContrastLight) {
          expect(const {2, 10}, contains(slot(theme.success)),
              reason: '${theme.name} success');
        }
        if (theme != Theme.highContrastLight) {
          expect(const {3, 11}, contains(slot(theme.warning)),
              reason: '${theme.name} warning');
        }
        expect(const {1, 9}, contains(slot(theme.error)),
            reason: '${theme.name} error');
        if (!(theme == Theme.auto && dark)) {
          expect(grey, isNot(contains(slot(theme.accent))),
              reason: '${theme.name} accent');
          expect(grey, isNot(contains(slot(theme.focusBorder))),
              reason: '${theme.name} focusBorder');
        }
        // On auto with a dark background, the first series is the accent (grey).
        checkSeries(theme.chartStyles.series, theme.name,
            skipFirst: theme == Theme.auto && dark);
      }
    }
  });

  test('16 colours keep the accent on matches and groups in the palette', () {
    Style.defaultProfile = ColorProfile.ansi;
    for (final theme in Theme.builtIn) {
      for (final dark in [true, false]) {
        // At 16 colours, auto has the same white for text and accent on dark.
        if (theme == Theme.auto && dark) continue;
        Style.hasDarkBackground = dark;
        final row = _cellsOf(_overlays(theme)['palette search']!
            .split('\n')
            .firstWhere((line) => stripAnsi(line).contains('open recent')));
        final accent = _cellsOf(theme.accent.render('x')).single.foreground;
        for (final char in ['o', 'F']) {
          expect(row.firstWhere((c) => c.char == char).foreground, accent,
              reason: '${theme.name}: $char');
        }
        expect(row.firstWhere((c) => c.char == 'r').foreground, isNot(accent),
            reason: theme.name);
      }
    }
  });

  test('16 colours keep muted text apart from normal text', () {
    Style.defaultProfile = ColorProfile.ansi;
    int slot(Style style) {
      final code = int.parse(
          RegExp(r'\x1b\[(3[0-7]|9[0-7])m').firstMatch(style.render('x'))![1]!);
      return code >= 90 ? code - 82 : code - 30;
    }

    for (final dark in [true, false]) {
      final list = FullListStyles.forDarkBackground(dark);
      final form = FormStyles.forDarkBackground(dark);
      final input = InputStyles.forDarkBackground(dark);
      final area = TextAreaStyles.forDarkBackground(dark);
      final palette = CommandPaletteStyles.forDarkBackground(dark);
      for (final (name, muted, text) in [
        ('list description', list.description, list.normalTitle),
        ('list status', list.statusBar, list.normalTitle),
        ('list without results', list.noResults, list.normalTitle),
        ('form description', form.description, form.title),
        ('form help', form.help, form.title),
        ('input label', input.label, input.text),
        ('input placeholder', input.placeholder, input.text),
        ('input suggestion', input.suggestion, input.text),
        ('text area placeholder', area.placeholder, area.text),
        ('palette placeholder', palette.placeholder, palette.query),
        ('palette disabled', palette.disabled, palette.title),
        ('palette description', palette.description, palette.title),
        ('palette without results', palette.noResults, palette.title),
        if (dark) ...[
          ('help', HelpStyles.dark.description, list.normalTitle),
          ('tabs', TabsStyles.defaults.inactiveTab, list.normalTitle),
          (
            'multi select',
            MultiSelectStyles.defaults.statusBar,
            MultiSelectStyles.defaults.normalItem
          ),
          (
            'progress',
            ProgressStyles.defaults.label,
            ProgressStyles.defaults.percent
          ),
          ('dialog', DialogStyles.defaults.button, list.normalTitle),
        ],
      ]) {
        expect(slot(muted), isNot(slot(text)),
            reason: '${dark ? 'dark' : 'light'} $name');
      }

      // What is drawn on the selected row and on the status bar has another
      // slot than their background.
      final bar = StatusBarStyles.forDarkBackground(dark);
      int background(Style style) {
        final code = int.parse(RegExp(r'\x1b\[(4[0-7]|10[0-7])m')
            .firstMatch(style.render('x'))![1]!);
        return code >= 100 ? code - 92 : code - 40;
      }

      for (final (name, style, row) in [
        ('selected title', palette.selected, palette.selected),
        ('key hint', palette.keyHint, palette.selected),
        ('match', palette.match, palette.selected),
        ('group', palette.group, palette.selected),
        ('status bar', bar.bar, bar.bar),
        ('hint', bar.hints.description, bar.bar),
      ]) {
        expect(_contrast(_palette(slot(style)), _palette(background(row))),
            greaterThanOrEqualTo(2.9),
            reason: '${dark ? 'dark' : 'light'} $name');
      }
      // The blue and the grey of real terminals are much closer than here.
      if (dark) {
        for (final (style, row) in [
          (palette.keyHint, palette.selected),
          (bar.hints.description, bar.bar),
        ]) {
          expect(background(row), 4);
          expect(slot(style), isNot(8));
        }
      }
    }

    // auto has one slot for light and dark, and the muted text of
    // high-contrast-light is black on purpose.
    for (final theme in Theme.builtIn) {
      if (theme == Theme.auto || theme == Theme.highContrastLight) continue;
      expect(slot(theme.muted), isNot(slot(theme.base)), reason: theme.name);
    }
  });

  test('a default style with another colour shows it at 16 colours', () {
    Style.defaultProfile = ColorProfile.ansi;
    const red = RgbColor(255, 0, 0);
    const blue = RgbColor(0, 0, 255);
    final description = HelpStyles.defaults.description;
    expect(description.foregroundComplete, isNotNull);
    expect(description.foregroundColorRgb(255, 0, 0).render('x'),
        '\x1b[91mx\x1b[0m');
    // An RGB colour wins over a 256-colour one, in every profile. So this is
    // the old colour, but without its slot.
    expect(description.foregroundColor256(196).render('x'),
        Style(foregroundRgb: description.foregroundRgb).render('x'));

    void check(String name, Style style) {
      // Check two distinct 16-colour targets so styles already mapped to red
      // (slot 9) cannot pass while keeping their old slot.
      for (final color in const [red, blue]) {
        final adaptive = AdaptiveColor(light: color, dark: color);
        if (style.foregroundRgb != null) {
          expect(
              _cellsOf(style
                      .copyWith(foregroundRgb: color)
                      .withBorder(Border.none)
                      .render('x'))
                  .single
                  .foreground,
              color,
              reason: '$name fg $color');
        }
        if (style.adaptiveForeground != null) {
          expect(
              _cellsOf(style
                      .withAdaptiveForeground(adaptive)
                      .withBorder(Border.none)
                      .render('x'))
                  .single
                  .foreground,
              color,
              reason: '$name adaptive fg $color');
        }
        if (style.backgroundRgb != null) {
          expect(
              _cellsOf(style
                      .copyWith(backgroundRgb: color)
                      .withBorder(Border.none)
                      .render('x'))
                  .single
                  .background,
              color,
              reason: '$name bg $color');
        }
        if (style.adaptiveBackground != null) {
          expect(
              _cellsOf(style
                      .withAdaptiveBackground(adaptive)
                      .withBorder(Border.none)
                      .render('x'))
                  .single
                  .background,
              color,
              reason: '$name adaptive bg $color');
        }
      }
    }

    for (final dark in [true, false]) {
      _defaults(dark: dark).forEach((name, styles) {
        for (final style in styles) {
          check(name, style);
        }
      });
    }
    for (final style in ChartStyles.defaults.series) {
      check('chart series', style);
    }
    for (final theme in Theme.builtIn) {
      for (final style in [
        theme.base,
        theme.muted,
        theme.accent,
        theme.highlight,
        theme.success,
        theme.warning,
        theme.error,
        theme.border,
        theme.focusBorder,
      ]) {
        check(theme.name, style);
      }
    }
  });

  test('default styles name slots for 16 colours only', () {
    for (final dark in [true, false]) {
      _defaults(dark: dark).forEach((name, styles) {
        for (final style in styles) {
          final complete = style.foregroundComplete;
          final behind = style.backgroundComplete;
          expect((
            complete?.trueColor,
            complete?.ansi256,
            behind?.trueColor,
            behind?.ansi256
          ), (
            null,
            null,
            null,
            null
          ), reason: name);
          if (complete != null) {
            expect(style.foregroundRgb ?? style.adaptiveForeground, isNotNull,
                reason: name);
          }
          if (behind != null) {
            expect(style.backgroundRgb ?? style.adaptiveBackground, isNotNull,
                reason: name);
          }
        }
      });
    }
  });

  test('a 16-colour slot does not change the other profiles', () {
    CompleteColor? dropAnsi(CompleteColor? c) =>
        c == null || (c.trueColor == null && c.ansi256 == null)
            ? null
            : CompleteColor(trueColor: c.trueColor, ansi256: c.ansi256);
    Style withoutAnsi(Style s) => Style(
          foreground256: s.foreground256,
          background256: s.background256,
          foregroundRgb: s.foregroundRgb,
          backgroundRgb: s.backgroundRgb,
          foregroundComplete: dropAnsi(s.foregroundComplete),
          backgroundComplete: dropAnsi(s.backgroundComplete),
          adaptiveForeground: s.adaptiveForeground,
          adaptiveBackground: s.adaptiveBackground,
          isBold: s.isBold,
          isDim: s.isDim,
          isItalic: s.isItalic,
          isUnderline: s.isUnderline,
          underlineStyle: s.underlineStyle,
          underlineColor: s.underlineColor,
          isStrikethrough: s.isStrikethrough,
          isReverse: s.isReverse,
          isBlink: s.isBlink,
          isOverline: s.isOverline,
          border: s.border,
          borderForeground: s.borderForeground,
          borderBackground: s.borderBackground,
          profile: s.profile,
        );
    Theme withoutAnsiTheme(Theme t) => Theme(
          name: t.name,
          base: withoutAnsi(t.base),
          muted: withoutAnsi(t.muted),
          accent: withoutAnsi(t.accent),
          highlight: withoutAnsi(t.highlight),
          success: withoutAnsi(t.success),
          warning: withoutAnsi(t.warning),
          error: withoutAnsi(t.error),
          border: withoutAnsi(t.border),
          focusBorder: withoutAnsi(t.focusBorder),
        );

    final fgCode = RegExp(r'\x1b\[(?:38|3[0-7]|9[0-7])');
    for (final profile in [
      ColorProfile.trueColor,
      ColorProfile.ansi256,
      ColorProfile.noColor,
    ]) {
      Style.defaultProfile = profile;
      for (final dark in [true, false]) {
        Style.hasDarkBackground = dark;
        for (final theme in Theme.builtIn) {
          final stripped = withoutAnsiTheme(theme);
          final painted = theme.paint(newView('x'));
          final strippedPainted = stripped.paint(newView('x'));
          expect(painted.backgroundColor, strippedPainted.backgroundColor,
              reason: '${theme.name}, ${profile.name}');
          expect(painted.foregroundColor, strippedPainted.foregroundColor,
              reason: '${theme.name}, ${profile.name}');
          expect(_views(theme), _views(stripped),
              reason: '${theme.name}, ${profile.name}, dark=$dark');
          for (final style in [
            theme.accent,
            theme.success,
            theme.warning,
            theme.error,
            theme.focusBorder,
            ...theme.chartStyles.series,
          ]) {
            final rendered = style.render('x');
            expect(rendered, withoutAnsi(style).render('x'),
                reason: '${theme.name}, ${profile.name}, dark=$dark');
            if (profile != ColorProfile.noColor) {
              expect(rendered, matches(fgCode),
                  reason: '${theme.name}, ${profile.name}, dark=$dark');
            }
          }
        }
        for (final style in ChartStyles.defaults.series) {
          final rendered = style.render('x');
          expect(rendered, withoutAnsi(style).render('x'),
              reason: 'ChartStyles.defaults, ${profile.name}, dark=$dark');
          if (profile != ColorProfile.noColor) {
            expect(rendered, matches(fgCode),
                reason: 'ChartStyles.defaults, ${profile.name}, dark=$dark');
          }
        }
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
          for (final (component, selected, other) in [
            ('modal with a dialog', 'Y', 'N'),
            ('palette', 'f', 'r'),
          ]) {
            final cells = _cellsOf(views[component]!);
            _RawCell cell(String char) => component == 'palette'
                ? _cellsOf(lineWith(
                        component, char == 'f' ? 'open file' : 'open recent'))
                    .firstWhere((c) => c.char == 'o')
                : cells.firstWhere((c) => c.char == char);
            expect(cell(selected).reverse, isTrue, reason: component);
            expect(cell(other).reverse, isFalse, reason: component);
          }
          expect(stripAnsi(views['modal with a dialog']!),
              allOf(contains('[ Yes ]'), isNot(contains('[ No'))));
          expect(stripAnsi(lineWith('palette', 'open file')), startsWith('›'));
          // The selected row is one block: matches and hints don't break it.
          final row = _cellsOf(lineWith('palette search', '›'));
          expect({for (final c in row) (c.foreground, c.background, c.reverse)},
              hasLength(1));
          expect(row.firstWhere((c) => c.char == 'o').underline, isTrue);
          expect(
              _cellsOf(lineWith('palette search', 'open recent'))
                  .firstWhere((c) => c.char == 'o')
                  .underline,
              isTrue);
          expect(stripAnsi(views['dragged split pane']!),
              isNot(stripAnsi(views['split pane']!)));
          expect(stripAnsi(lineWith('multi select', 'one')), startsWith('›'));
          expect(
              _cellsOf(lineWith('multi select', '[x]'))
                  .firstWhere((c) => c.char == 'x')
                  .bold,
              isTrue);
          expect(
              _cellsOf(lineWith('multi select', '[ ]'))
                  .firstWhere((c) => c.char == '[')
                  .bold,
              isFalse);
          expect(stripAnsi(lineWith('table', '1')), startsWith('›'));
          expect(stripAnsi(lineWith('table', '3')), startsWith(' '));
          final tabs = _cellsOf(linesOf('tabs').first);
          expect(tabs.firstWhere((c) => c.char == 'O').underline, isTrue);
          expect(tabs.firstWhere((c) => c.char == 'T').underline, isFalse);
          final inputLines = linesOf('input');
          expect(_cellsOf(inputLines[0]).firstWhere((c) => c.char == 'N').bold,
              isTrue);
          expect(_cellsOf(inputLines[1]).firstWhere((c) => c.char == 'N').bold,
              isFalse);
          expect(
              _cellsOf(inputLines[2]).firstWhere((c) => c.char == 'h').italic,
              isTrue);
          expect(
              _cellsOf(linesOf('text area')[1])
                  .firstWhere((c) => c.char == 'h')
                  .italic,
              isTrue);
          final cursorCells = _cellsOf(views['cursor']!);
          expect(cursorCells.first.bold, isTrue);
          expect(cursorCells.last.bold, isFalse);
          final helpLine = lineWith('help', 'quit');
          expect(
              _cellsOf(helpLine).firstWhere((c) => c.char == 'q').bold, isTrue);
          expect(
              _cellsOf(helpLine).lastWhere((c) => c.char == 't').bold, isFalse);
          expect(stripAnsi(lineWith('form', 'I')), startsWith('›'));
          expect(
            stripAnsi(
                linesOf('form').firstWhere((l) => stripAnsi(l).trim() == 'P')),
            startsWith('  '),
          );
          expect(
              _cellsOf(lineWith('form', '(•)'))
                  .firstWhere((c) => c.char == '•')
                  .bold,
              isTrue);
          expect(
              _cellsOf(lineWith('form', '( )'))
                  .firstWhere((c) => c.char == 'y')
                  .bold,
              isFalse);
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

    test('custom theme without bold accent still marks focus with NO_COLOR',
        () {
      Style.defaultProfile = ColorProfile.noColor;
      final custom = _customTheme(
        accent: const Style(foregroundRgb: RgbColor(80, 180, 255)),
      );
      final focusedInput =
          TextInputModel(label: 'Name', value: 'x', styles: custom.inputStyles)
              .view()
              .content;
      final blurredInput = TextInputModel(
              label: 'Name',
              value: 'x',
              focused: false,
              styles: custom.inputStyles)
          .view()
          .content;
      expect(focusedInput, isNot(blurredInput));
      expect(
          _cellsOf(focusedInput).firstWhere((c) => c.char == 'N').bold, isTrue);
      expect(
          _cellsOf(CursorModel(styles: custom.cursorStyles).view().content)
              .single
              .bold,
          isTrue);
      expect(
          _cellsOf(HelpModel(
            entries: const [(key: 'q', description: 'quit')],
            styles: custom.helpStyles,
          ).view().content)
              .firstWhere((c) => c.char == 'q')
              .bold,
          isTrue);
      final formView = Form([
        Group([
          Field.input(key: 'a', title: 'Active'),
          Field.input(key: 'b', title: 'Other'),
        ]),
      ], styles: custom.formStyles)
          .view()
          .content;
      expect(
          _cellsOf(formView.split('\n').first)
              .firstWhere((c) => c.char == 'A')
              .bold,
          isTrue);
    });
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

    test('restyles overlays that are already open', () async {
      // Make every component on a dark background, then switch to light and
      // render the exact same models without rebuilding their styles.
      Style.hasDarkBackground = true;
      Mouse at(int x, int y) => Mouse(x: x, y: y, button: MouseButton.left);
      final (modal, _) = ModalModel(styles: Theme.auto.modalStyles)
          .update(WindowSizeMsg(60, 20))
          .$1
          .open(
            DialogModel(
              title: 'Title',
              text: 'text',
              buttons: const [('Yes', 1), ('No', 2)],
              styles: Theme.auto.dialogStyles,
            ),
            title: 'Box',
          );
      var toasts = ToastModel(maxVisible: 4, styles: Theme.auto.toastStyles)
          .update(WindowSizeMsg(40, 20))
          .$1;
      for (final level in ToastLevel.values) {
        toasts = toasts.show('text', level: level).$1;
      }
      final oneLineToasts = toasts.update(WindowSizeMsg(40, 4)).$1;
      final palette = CommandPaletteModel<int>(
        commands: const [
          PaletteCommand('open file',
              group: 'Files', keyHint: 'ctrl+o', description: 'about'),
          PaletteCommand('open recent', group: 'Files', keyHint: 'ctrl+r'),
        ],
        styles: Theme.auto.commandPaletteStyles,
      );
      final statusBar = StatusBarModel(
        left: 'left',
        center: 'center',
        right: 'right',
        hints: const [(key: 'q', description: 'quit')],
        styles: Theme.auto.statusBarStyles,
      );
      final bar = ScrollbarModel(
        total: 90,
        visible: 30,
        offset: 30,
        rect: const CellRect(0, 0, 1, 9),
        styles: Theme.auto.scrollbarStyles,
      );
      final draggedBar = bar.update(MouseClickMsg(at(0, 4))).$1;
      final split = SplitPaneModel(
        rect: const CellRect(0, 0, 30, 9),
        styles: Theme.auto.splitPaneStyles,
      );
      final draggedSplit = split.update(MouseClickMsg(at(15, 4))).$1;

      Map<String, String> renderAll() => {
            'modal with a dialog': modal.view().content,
            'toasts': toasts.view().content,
            'toasts in one line each': oneLineToasts.view().content,
            'palette': palette.view().content,
            'status bar': statusBar.render(60),
            'scrollbar': bar.view().content,
            'dragged scrollbar': draggedBar.view().content,
            'split pane': split.view().content,
            'dragged split pane': draggedSplit.view().content,
          };

      final dark = renderAll();
      expect(dark['toasts'], contains('38;2;203;166;247'));
      Style.hasDarkBackground = false;
      final light = renderAll();
      for (final component in dark.keys) {
        expect(light[component], isNot(dark[component]), reason: component);
      }
      expect(light['toasts'], contains('38;2;136;46;239'));
      expect(light['toasts in one line each'], contains('38;2;136;46;239'));
      expect(light['modal with a dialog'], contains('38;2;136;46;239'));
      expect(light['modal with a dialog'], contains('38;2;76;79;105'));

      // Through a real BackgroundColorMsg in a Program.
      Style.hasDarkBackground = true;
      final t = TuiTester(modal,
          width: 60, height: 12, profile: ColorProfile.trueColor);
      addTearDown(t.dispose);
      await t.waitFor((s) => s.contains('Title'));
      expect(t.styledScreen, contains('38;2;203;166;247'));
      await t.send(BackgroundColorMsg(0xffffff));
      expect(t.styledScreen, contains('38;2;136;46;239'));
      expect(t.styledScreen, isNot(contains('38;2;203;166;247')));
      await t.quit();
    });

    test('a pane has the colour for the current background', () {
      Style.hasDarkBackground = false;
      expect(Theme.auto.pane().render('x'), contains('38;2;124;127;147'));
      Style.hasDarkBackground = true;
      expect(Theme.auto.pane().render('x'), contains('38;2;127;132;156'));
    });

    test('restyles an existing form and chart after BackgroundColorMsg',
        () async {
      final form = Form([
        Group([
          Field.input(key: 'a', title: 'A', initial: 'typed'),
          Field.password(key: 'p', title: 'P', initial: 'secret'),
          Field.text(key: 't', title: 'T', initial: 'body'),
        ]),
      ], styles: Theme.auto.formStyles);
      final chart = LineChartModel(
        series: const [
          ChartSeries('a', [1, 2]),
          ChartSeries('b', [2, 1]),
        ],
        width: 30,
        height: 8,
        styles: Theme.auto.chartStyles,
      );
      final formTester = TuiTester(form, profile: ColorProfile.trueColor);
      addTearDown(formTester.dispose);
      await formTester.waitFor((s) => s.contains('typed'));
      expect(formTester.styledScreen, contains('38;2;205;214;244'));
      await formTester.send(BackgroundColorMsg(0xffffff));
      expect((formTester.model! as Form).styles, same(form.styles));
      expect(formTester.styledScreen, contains('38;2;76;79;105'));
      expect(formTester.styledScreen, isNot(contains('38;2;205;214;244')));
      await formTester.quit();

      final chartTester = TuiTester(chart, profile: ColorProfile.trueColor);
      addTearDown(chartTester.dispose);
      await chartTester.waitFor((s) => s.contains('a'));
      expect(chartTester.styledScreen, contains('38;2;203;166;247'));
      await chartTester.send(BackgroundColorMsg(0xffffff));
      expect(chartTester.model, same(chart));
      expect(chartTester.styledScreen, contains('38;2;136;46;239'));
      expect(chartTester.styledScreen, isNot(contains('38;2;203;166;247')));
      await chartTester.quit();
    });

    test(
        'custom adaptive accent chart avoids series collisions on both backgrounds',
        () {
      final custom = _customTheme(
        base: const Style(
          adaptiveForeground: AdaptiveColor(
            light: RgbColor(30, 30, 30),
            dark: RgbColor(230, 230, 230),
          ),
        ),
        accent: const Style(
          adaptiveForeground: AdaptiveColor(
            light: RgbColor(200, 80, 0),
            dark: RgbColor(163, 132, 245),
          ),
        ),
      );
      Style.hasDarkBackground = true;
      final styles = custom.chartStyles;
      for (final dark in [true, false]) {
        Style.hasDarkBackground = dark;
        final colors = [
          for (final s in styles.series)
            _cellsOf(s.render('x')).single.foreground!
        ];
        for (final other in colors.skip(1)) {
          final (r, g, b) = (
            other.r - colors.first.r,
            other.g - colors.first.g,
            other.b - colors.first.b
          );
          expect(math.sqrt(r * r + g * g + b * b), greaterThan(60),
              reason: 'dark=$dark');
        }
      }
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

      final keepFg = Theme.nord.paint(View(content: 'x', foregroundColor: 2));
      expect(keepFg.backgroundColor, 0x2e3440);
      expect(keepFg.foregroundColor, 2);

      final keepBoth = Theme.nord
          .paint(View(content: 'x', backgroundColor: 1, foregroundColor: 2));
      expect(keepBoth.backgroundColor, 1);
      expect(keepBoth.foregroundColor, 2);
    });

    test('does nothing for auto and with NO_COLOR', () {
      expect(Theme.auto.paint(newView('x')).backgroundColor, isNull);
      Style.defaultProfile = ColorProfile.noColor;
      final view = Theme.githubLight.paint(newView('x'));
      expect(view.backgroundColor, isNull);
      expect(view.foregroundColor, isNull);
    });

    test('the program gives the terminal its colours back', () async {
      for (final extra in [
        const <ProgramOption>[],
        [withAltScreen()],
        [withCellRenderer()],
      ]) {
        final output = CaptureSink();
        await Program(options: [
          withInput(null),
          withOutput(output),
          withoutSignalHandler(),
          withEnvironment(const {}),
          withColorProfile(ColorProfile.trueColor),
          ...extra,
        ]).run(_Painted());
        expect(output.text, contains('\x1b]11;#eff1f5\x07'));
        expect(output.text, contains('\x1b]10;#4c4f69\x07'));
        expect(output.text.lastIndexOf('\x1b]111\x07'),
            greaterThan(output.text.indexOf('\x1b]11;#')));
        expect(output.text.lastIndexOf('\x1b]110\x07'),
            greaterThan(output.text.indexOf('\x1b]10;#')));
      }
    });

    test('plain mode writes no colour or escape codes', () async {
      final output = CaptureSink();
      await Program(options: [
        withInput(null),
        withOutput(output),
        withoutSignalHandler(),
        withPlainMode(),
        withColorProfile(ColorProfile.trueColor),
      ]).run(_Painted());
      expect(output.text, isNot(contains('\x1b')));
      expect(output.text.trim(), 'x');
    });

    test('switching from a painted theme to auto resets terminal colours',
        () async {
      final output = CaptureSink();
      await Program(options: [
        withInput(null),
        withOutput(output),
        withoutSignalHandler(),
        withEnvironment(const {}),
        withColorProfile(ColorProfile.trueColor),
      ]).run(_SwitchToAuto());
      final painted = output.text.indexOf('\x1b]11;#ffffff\x07');
      final resetBg = output.text.indexOf('\x1b]111\x07');
      final resetFg = output.text.indexOf('\x1b]110\x07');
      expect(painted, greaterThanOrEqualTo(0));
      expect(resetBg, greaterThan(painted));
      expect(resetFg, greaterThan(painted));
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

  group('custom themes', () {
    test('foreground256 and background256 work in paint, pane and charts', () {
      final theme = _customTheme(
        base: const Style(foreground256: 250, background256: 234),
        muted: const Style(foreground256: 244),
        accent: const Style(foreground256: 208, isBold: true),
        highlight: const Style(background256: 237),
        border: const Style(foreground256: 242, border: Border.rounded),
        focusBorder: const Style(foreground256: 208, border: Border.thick),
      );
      final painted = theme.paint(newView('x'));
      expect(painted.backgroundColor, 0x1c1c1c);
      expect(painted.foregroundColor, 0xbcbcbc);
      expect(theme.pane().render('x'), contains('38;2;108;108;108'));
      expect(theme.pane(focused: true).render('x'), contains('38;2;255;135;0'));
      final series = theme.chartStyles.series;
      // 256-colour 208 (255, 135, 0) drops nearby dark Orange and Gold.
      expect(series, hasLength(5));
      for (final other in series.skip(1)) {
        expect(other.adaptiveForeground, isNull);
        final c = other.foregroundRgb!;
        final (r, g, b) = (c.r - 255, c.g - 135, c.b);
        expect(math.sqrt(r * r + g * g + b * b), greaterThan(60));
      }
      _views(theme).forEach(
          (component, view) => expect(view, isNotEmpty, reason: component));
    });

    test('foregroundComplete and backgroundComplete follow Style precedence',
        () {
      final theme = _customTheme(
        base: const Style(
          foregroundRgb: RgbColor(255, 0, 0),
          foregroundComplete: CompleteColor(trueColor: RgbColor(10, 20, 30)),
          backgroundComplete: CompleteColor(trueColor: RgbColor(250, 250, 250)),
        ),
        accent: const Style(
          foregroundRgb: RgbColor(255, 0, 0),
          foregroundComplete: CompleteColor(trueColor: RgbColor(0, 0, 200)),
        ),
        border: const Style(
          foregroundRgb: RgbColor(255, 0, 0),
          foregroundComplete: CompleteColor(trueColor: RgbColor(100, 100, 100)),
          border: Border.rounded,
        ),
        focusBorder: const Style(
          foregroundRgb: RgbColor(255, 0, 0),
          foregroundComplete: CompleteColor(trueColor: RgbColor(0, 0, 200)),
          border: Border.thick,
        ),
      );
      final painted = theme.paint(newView('x'));
      expect(painted.backgroundColor, 0xfafafa);
      expect(painted.foregroundColor, 0x0a141e);
      expect(theme.pane().render('x'), contains('38;2;100;100;100'));
      expect(theme.pane(focused: true).render('x'), contains('38;2;0;0;200'));

      // githubLight's focused pane respects its 16-colour ANSI 4 override.
      Style.defaultProfile = ColorProfile.ansi;
      expect(Theme.githubLight.pane(focused: true).render('x'),
          contains('\x1b[34m'));
    });

    test('border without colour, with borderForeground, padding, none or thick',
        () {
      final noColorBorder = _customTheme(
        border: const Style(border: Border.rounded),
        focusBorder: const Style(border: Border.thick),
      );
      expect(noColorBorder.pane().render('x'), '╭─╮\n│x│\n╰─╯');
      expect(noColorBorder.pane(focused: true).render('x'), '┏━┓\n┃x┃\n┗━┛');

      final borderFgAndPadding = _customTheme(
        border: const Style(
          border: Border.rounded,
          borderForeground: RgbColor(110, 120, 130),
          padding: EdgeInsets.all(1),
        ),
        focusBorder: const Style(
          border: Border.thick,
          borderForeground: RgbColor(100, 200, 255),
        ),
      );
      expect(
          borderFgAndPadding.pane().render('x'), contains('38;2;110;120;130'));
      final sep = borderFgAndPadding.tableStyles.separator.render('───');
      expect(sep, contains('38;2;110;120;130'));
      expect(sep.split('\n'), hasLength(1));

      final bothThick = _customTheme(
        border: const Style(border: Border.thick),
        focusBorder: const Style(border: Border.thick),
      );
      expect(
        stripAnsi(bothThick.pane(focused: true).render('x')),
        isNot(stripAnsi(bothThick.pane().render('x'))),
      );
      expect(stripAnsi(bothThick.pane(focused: true).render('x')),
          startsWith('╔'));

      final noBorder = _customTheme();
      expect(noBorder.pane().render('x'), startsWith('╭'));
      expect(noBorder.pane(focused: true).render('x'), startsWith('┏'));

      final copiedBorders = _customTheme(
        border: Style(border: Border.rounded.copyWith()),
        focusBorder: Style(border: Border.rounded.copyWith()),
      );
      expect(
        stripAnsi(copiedBorders.pane(focused: true).render('x')),
        startsWith('┏'),
      );
    });

    test('base with padding, border, or adaptiveForeground on fixed background',
        () {
      final paddedBase = _customTheme(
        base: const Style(
          foregroundRgb: RgbColor(200, 200, 200),
          backgroundRgb: RgbColor(20, 20, 20),
          padding: EdgeInsets.all(2),
          border: Border.box,
        ),
      );
      expect(paddedBase.listStyles.normalTitle.render('hi').split('\n'),
          hasLength(1));
      expect(stripAnsi(paddedBase.tableStyles.normalRow.render('hi')), 'hi');
      expect(stripAnsi(paddedBase.inputStyles.text.render('hi')), 'hi');
      expect(stripAnsi(paddedBase.formStyles.title.render('hi')), 'hi');

      Style.hasDarkBackground = true;
      final adaptiveOnLight = _customTheme(
        base: const Style(
          adaptiveForeground: AdaptiveColor(
            light: RgbColor(0, 0, 0),
            dark: RgbColor(255, 255, 255),
          ),
          backgroundRgb: RgbColor(255, 255, 255),
        ),
      );
      final painted = adaptiveOnLight.paint(newView('x'));
      expect(painted.backgroundColor, 0xffffff);
      expect(painted.foregroundColor, 0x000000);
      expect(adaptiveOnLight.listStyles.normalTitle.render('hi'),
          contains('38;2;0;0;0'));
    });

    test(
        'borderForegroundComplete and adaptiveBorderForeground work in pane '
        'and lines', () {
      const borderComplete = CompleteColor(
        trueColor: RgbColor(10, 20, 30),
        ansi256: 99,
        ansi: 5,
      );
      const focusComplete = CompleteColor(ansi: 6);
      final completeTheme = _customTheme(
        border: const Style(
          border: Border.rounded,
          borderForegroundComplete: borderComplete,
        ),
        focusBorder: const Style(
          border: Border.thick,
          borderForeground: RgbColor(40, 50, 60),
          borderForegroundComplete: focusComplete,
        ),
      );
      expect(completeTheme.pane().render('x'), contains('38;2;10;20;30'));
      expect(completeTheme.pane(focused: true).render('x'),
          contains('38;2;40;50;60'));
      expect(completeTheme.tableStyles.separator.render('─'),
          contains('38;2;10;20;30'));

      Style.defaultProfile = ColorProfile.ansi256;
      expect(completeTheme.pane().render('x'), contains('38;5;99'));
      expect(
          completeTheme.tableStyles.separator.render('─'), contains('38;5;99'));

      Style.defaultProfile = ColorProfile.ansi;
      expect(completeTheme.pane().render('x'), contains('\x1b[35m'));
      expect(
          completeTheme.pane(focused: true).render('x'), contains('\x1b[36m'));
      expect(completeTheme.tableStyles.separator.render('─'),
          contains('\x1b[35m'));
      expect(completeTheme.chartStyles.axis.render('─'), contains('\x1b[35m'));

      Style.defaultProfile = ColorProfile.trueColor;
      final adaptiveTheme = _customTheme(
        border: const Style(
          border: Border.rounded,
          adaptiveBorderForeground: AdaptiveColor(
            light: RgbColor(1, 2, 3),
            dark: RgbColor(4, 5, 6),
          ),
        ),
        focusBorder: const Style(
          border: Border.thick,
          adaptiveBorderForeground: AdaptiveColor(
            light: RgbColor(7, 8, 9),
            dark: RgbColor(10, 11, 12),
          ),
        ),
      );
      Style.hasDarkBackground = true;
      expect(adaptiveTheme.pane().render('x'), contains('38;2;4;5;6'));
      expect(adaptiveTheme.pane(focused: true).render('x'),
          contains('38;2;10;11;12'));
      expect(adaptiveTheme.tableStyles.separator.render('─'),
          contains('38;2;4;5;6'));

      Style.hasDarkBackground = false;
      expect(adaptiveTheme.pane().render('x'), contains('38;2;1;2;3'));
      expect(adaptiveTheme.pane(focused: true).render('x'),
          contains('38;2;7;8;9'));
      expect(adaptiveTheme.tableStyles.separator.render('─'),
          contains('38;2;1;2;3'));

      // On a fixed light background, adaptiveBorderForeground follows the
      // theme's background rather than Style.hasDarkBackground.
      Style.hasDarkBackground = true;
      final adaptiveOnLight = _customTheme(
        base: const Style(backgroundRgb: RgbColor(255, 255, 255)),
        border: const Style(
          border: Border.rounded,
          adaptiveBorderForeground: AdaptiveColor(
            light: RgbColor(1, 2, 3),
            dark: RgbColor(4, 5, 6),
          ),
          borderForegroundComplete: CompleteColor(ansi: 4),
        ),
      );
      expect(adaptiveOnLight.pane().render('x'), contains('38;2;1;2;3'));
      expect(adaptiveOnLight.tableStyles.separator.render('─'),
          contains('38;2;1;2;3'));
      Style.defaultProfile = ColorProfile.ansi;
      expect(adaptiveOnLight.pane().render('x'), contains('\x1b[34m'));
      expect(adaptiveOnLight.tableStyles.separator.render('─'),
          contains('\x1b[34m'));

      // Text foreground still takes precedence over borderForeground* fields.
      Style.defaultProfile = ColorProfile.ansi;
      final fgWins = _customTheme(
        border: const Style(
          border: Border.rounded,
          foregroundRgb: RgbColor(0, 128, 0),
          borderForegroundComplete: CompleteColor(ansi: 5),
        ),
      );
      expect(fgWins.pane().render('x'), contains('\x1b[32m'));
      expect(fgWins.tableStyles.separator.render('─'), contains('\x1b[32m'));
    });

    test(
        'overlay, palette, status bar, scrollbar and split pane work with '
        'custom themes', () {
      // Selected palette row stays one reversed block in true colour across
      // all built-in themes and custom themes (even with accent isReverse: false).
      for (final theme in [
        ...Theme.builtIn,
        _customTheme(),
        _customTheme(
          accent: const Style(
            foregroundRgb: RgbColor(80, 180, 255),
            isReverse: false,
          ),
        ),
        _customTheme(
          base: const Style(foreground256: 250, background256: 234),
          accent: const Style(foreground256: 208),
        ),
      ]) {
        final search = _overlays(theme)['palette search']!;
        final line =
            search.split('\n').firstWhere((l) => stripAnsi(l).contains('›'));
        final row = _cellsOf(line);
        expect(
          {for (final c in row) (c.foreground, c.background, c.reverse)},
          hasLength(1),
          reason: '${theme.name} selected palette row broke',
        );
        expect(row.first.reverse, isTrue, reason: theme.name);
        expect(row.firstWhere((c) => c.char == 'o').underline, isTrue,
            reason: theme.name);
      }

      // Border without colour, Border.none, and highlight without background.
      final plain = _customTheme(
        base: const Style(foregroundRgb: RgbColor(200, 200, 200)),
        highlight: const Style(isReverse: true),
        border: const Style(border: Border.none),
        focusBorder: const Style(border: Border.none),
      );
      expect(plain.modalStyles.box.render('x'), startsWith('╭'));
      expect(plain.toastStyles.info.render('x'), startsWith('╭'));
      expect(plain.statusBarStyles.bar.render('x'), contains('\x1b[7m'));
      _overlays(plain).forEach(
          (component, view) => expect(view, isNotEmpty, reason: component));

      // borderForeground*, adaptiveBorderForeground, and foreground256 work
      // in modal, toasts, scrollbar and split pane.
      final borderOnly = _customTheme(
        border: const Style(
          border: Border.box,
          borderForeground: RgbColor(11, 22, 33),
        ),
        focusBorder: const Style(
          border: Border.thick,
          borderForegroundComplete: CompleteColor(
            trueColor: RgbColor(10, 20, 30),
            ansi256: 99,
            ansi: 5,
          ),
        ),
        accent: const Style(foreground256: 208),
      );
      expect(borderOnly.modalStyles.box.render('x'), contains('38;2;10;20;30'));
      expect(
          stripAnsi(borderOnly.modalStyles.box.render('x')), startsWith('┌'));
      expect(
          borderOnly.toastStyles.info.render('x'), contains('38;2;255;135;0'));
      expect(borderOnly.scrollbarStyles.track.render('│'),
          contains('38;2;11;22;33'));
      expect(borderOnly.splitPaneStyles.divider.render('│'),
          contains('38;2;11;22;33'));
      Style.defaultProfile = ColorProfile.ansi;
      expect(borderOnly.modalStyles.box.render('x'), contains('\x1b[35m'));
      Style.defaultProfile = ColorProfile.trueColor;

      final adaptiveBorder = _customTheme(
        focusBorder: const Style(
          border: Border.rounded,
          adaptiveBorderForeground: AdaptiveColor(
            light: RgbColor(1, 2, 3),
            dark: RgbColor(4, 5, 6),
          ),
        ),
      );
      Style.hasDarkBackground = true;
      final modalBox = adaptiveBorder.modalStyles.box;
      expect(modalBox.render('x'), contains('38;2;4;5;6'));
      Style.hasDarkBackground = false;
      expect(modalBox.render('x'), contains('38;2;1;2;3'));
    });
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
    final raw = _cellsOf(view);
    for (final char in const ['t', 'h', '•']) {
      expect(
        raw.where((c) => c.char == char).every((c) => c.foreground != null),
        isTrue,
        reason: '"$char" should be explicitly coloured',
      );
    }
    for (final cell
        in _cells(view, Theme.auto, const RgbColor(255, 255, 255), false)) {
      expect(_contrast(cell.foreground, cell.background),
          greaterThanOrEqualTo(4.5),
          reason: '"${cell.char}" is ${_hex(cell.foreground)}');
    }
  });

  test('FormStyles null input and textArea keep default output byte for byte',
      () {
    Form build(FormStyles styles) => Form([
          Group([
            Field.input(key: 'a', title: 'A', initial: 'typed'),
            Field.input(key: 'b', title: 'B', placeholder: 'hint'),
            Field.password(key: 'c', title: 'C', initial: 'secret'),
            Field.text(key: 'd', title: 'D', initial: 'line 1\nline 2'),
          ]),
        ], styles: styles);

    const explicitDefaults = FormStyles(
      input: InputStyles.defaults,
      textArea: TextAreaStyles.defaults,
    );
    expect(build(const FormStyles()).view().content,
        build(explicitDefaults).view().content);

    // Switching back from light to dark (where input/textArea are null) reverts.
    final light = build(FormStyles.light);
    expect(light.withStyles(FormStyles.dark).view().content,
        build(FormStyles.dark).view().content);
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
    // Move cursor in text area and restyle again: text-area cursor survives.
    await t.press('left');
    await t.send(BackgroundColorMsg(0x1e1e1e));
    await t.type('Z');
    await t.press('ctrl+d');
    final done = (t.model! as _Restyled).form;
    expect(done.submitted, isTrue);
    expect(done.values.toMap(),
        {'first': 'one', 'name': 'Ada', 'mail': 'ada@x', 'notes': 'a\nZb'});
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

    test('the titles of panes without focus are muted, not the border',
        () async {
      final t = TuiTester(ThemesDemo(),
          width: 100, height: 20, profile: ColorProfile.trueColor);
      addTearDown(t.dispose);
      while ((t.model! as ThemesDemo).theme != Theme.nord) {
        await t.press('down');
      }
      final top = _cellsOf(t.styledScreen.split('\n').first);
      final title = top.indexWhere((c) => c.char == 'v');
      expect(top[title].foreground, Theme.nord.muted.foregroundRgb);
      final after = top.skip(title).firstWhere((c) => c.char == '─');
      expect(after.foreground, Theme.nord.border.foregroundRgb);
      final focused = top.firstWhere((c) => c.char == 'T');
      expect(focused.foreground, Theme.nord.focusBorder.foregroundRgb);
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

  test('contrast parser reads compound SGR, dim and underline subparameters',
      () {
    final compound =
        _cellsOf('\x1b[1;2;31ma\x1b[4:2mb\x1b[22;24;39mc').toList();
    expect(compound[0].bold, isTrue);
    expect(compound[0].dim, isTrue);
    expect(compound[0].foreground, const RgbColor(128, 0, 0));
    // Subparameter underline (4:2) must not reset foreground colour.
    expect(compound[1].underline, isTrue);
    expect(compound[1].foreground, const RgbColor(128, 0, 0));
    expect(compound[2].bold, isFalse);
    expect(compound[2].dim, isFalse);
    expect(compound[2].underline, isFalse);
    expect(compound[2].foreground, isNull);
  });

  test('success is green on a light terminal with 256 colours', () {
    addTearDown(() => Style.hasDarkBackground = true);
    Style.hasDarkBackground = false;
    for (final theme in [Theme.auto, Theme.catppuccinLatte]) {
      expect(theme.success.withProfile(ColorProfile.ansi256).render('x'),
          contains('\x1b[38;5;22m'),
          reason: theme.name);
    }
    expect(
      Theme.catppuccinLatte.success.foregroundRgb,
      Theme.auto.success.adaptiveForeground?.light,
    );
    expect(
      Theme.catppuccinLatte.success.foregroundRgb,
      const RgbColor(36, 104, 36),
    );
    final overridden = Theme.catppuccinLatte.success
        .foregroundColorRgb(255, 0, 0)
        .withProfile(ColorProfile.ansi256)
        .render('x');
    expect(overridden, isNot(contains('\x1b[38;5;22m')));
    expect(overridden, contains('\x1b[38;5;196m'));

    final overriddenToast = Theme.catppuccinLatte.toastStyles.success
        .withBorderForeground(const RgbColor(255, 0, 0))
        .withProfile(ColorProfile.ansi256)
        .render('x');
    expect(overriddenToast, isNot(contains('\x1b[38;5;22m')));
    expect(overriddenToast, contains('\x1b[38;5;196m'));
  });
}

Theme _customTheme({
  Style base = const Style(),
  Style muted = const Style(),
  Style accent = const Style(),
  Style highlight = const Style(),
  Style border = const Style(),
  Style focusBorder = const Style(),
}) =>
    Theme(
      name: 'custom',
      base: base,
      muted: muted,
      accent: accent,
      highlight: highlight,
      success: const Style(),
      warning: const Style(),
      error: const Style(),
      border: border,
      focusBorder: focusBorder,
    );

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

final class _SwitchMsg extends Msg {
  const _SwitchMsg();
}

final class _SwitchToAuto extends Model {
  _SwitchToAuto([this.theme = Theme.githubLight]);
  final Theme theme;
  @override
  Cmd? init() => () => const _SwitchMsg();
  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is _SwitchMsg) {
      return (_SwitchToAuto(Theme.auto), () => QuitMsg());
    }
    return (this, null);
  }

  @override
  View view() => theme.paint(newView('x'));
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

/// The components that lie over an app or frame it, in the states that have
/// their own style. Their boxes on their own: what is behind a modal is faint
/// on purpose.
Map<String, String> _overlays(Theme theme) {
  const size = CellRect(0, 0, 30, 9);
  final split = SplitPaneModel(rect: size, styles: theme.splitPaneStyles);
  final bar = ScrollbarModel(
      total: 90,
      visible: 30,
      offset: 30,
      rect: const CellRect(0, 0, 1, 9),
      styles: theme.scrollbarStyles);
  Mouse at(int x, int y) => Mouse(x: x, y: y, button: MouseButton.left);
  final (modal, _) =
      ModalModel(styles: theme.modalStyles).update(WindowSizeMsg(60, 20));
  var toasts = ToastModel(maxVisible: 4, styles: theme.toastStyles)
      .update(WindowSizeMsg(40, 20))
      .$1;
  for (final level in ToastLevel.values) {
    toasts = toasts.show('text', level: level).$1;
  }
  final palette = CommandPaletteModel<int>(
    commands: const [
      PaletteCommand('open file',
          group: 'Files', keyHint: 'ctrl+o', description: 'about'),
      PaletteCommand('open recent', group: 'Files', keyHint: 'ctrl+r'),
      PaletteCommand('off', group: 'Files', keyHint: 'x', enabled: false),
    ],
    styles: theme.commandPaletteStyles,
  );
  String typed(String query) {
    Model model = palette;
    for (final char in query.split('')) {
      model = model.update(keyPressFor(char)).$1;
    }
    return model.view().content;
  }

  return {
    'modal with a dialog': modal
        .open(
            DialogModel(
                title: 'Title',
                text: 'text',
                buttons: const [('Yes', 1), ('No', 2)],
                styles: theme.dialogStyles),
            title: 'Box')
        .$1
        .view()
        .content,
    'toasts': toasts.view().content,
    'toasts in one line each':
        toasts.update(WindowSizeMsg(40, 4)).$1.view().content,
    'palette': palette.view().content,
    'palette search': typed('open'),
    'palette without results': typed('zz'),
    'status bar': StatusBarModel(
            left: 'left',
            center: 'center',
            right: 'right',
            hints: const [
              (key: 'q', description: 'quit'),
              (key: 'h', description: 'help')
            ],
            styles: theme.statusBarStyles)
        .render(60),
    'scrollbar': bar.view().content,
    'dragged scrollbar': bar.update(MouseClickMsg(at(0, 4))).$1.view().content,
    'split pane': split.view().content,
    'dragged split pane':
        split.update(MouseClickMsg(at(15, 4))).$1.view().content,
  };
}

/// Every component, in the states that have their own style.
Map<String, String> _views(Theme theme) {
  String view(Model model) => model.view().content;
  const items = [
    ListItem(title: 'one', description: 'first'),
    ListItem(title: 'two', description: 'second'),
  ];
  Form form(List<FormField> fields) => Form([
        Group(fields, title: 'Page'),
        Group([Field.input(key: 'next', title: 'Next')], title: 'Page 2'),
      ], styles: theme.formStyles);
  return {
    ..._overlays(theme),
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
    'filtered list': view(ListModel(
        items: items,
        filter: 'zz',
        filterMode: true,
        styles: theme.listStyles)),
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
    'sparkline': SparklineModel(
      values: const [1, 3, 2, 5],
      width: 8,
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
      Field.password(key: 'pw', title: 'PW', initial: 'secret'),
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
      Field.confirm(key: 'c', title: 'C'),
      Field.input(key: 'e', title: 'E').withError('required'),
    ])),
  };
}

typedef _Cell = ({
  String char,
  RgbColor foreground,
  RgbColor background,
  bool dim,
});
typedef _RawCell = ({
  String char,
  RgbColor? foreground,
  RgbColor? background,
  bool bold,
  bool dim,
  bool italic,
  bool reverse,
  bool underline,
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
      dim: cell.dim,
    );
  }
}

/// Reads [view] as a terminal does: characters and their SGR state.
List<_RawCell> _cellsOf(String view) {
  final cells = <_RawCell>[];
  RgbColor? fg, bg;
  var bold = false,
      dim = false,
      italic = false,
      reverse = false,
      underline = false;
  for (final match
      in RegExp(r'\x1b\[([\d;:]*)m|([^\n])', unicode: true).allMatches(view)) {
    final char = match[2];
    if (char != null) {
      cells.add((
        char: char,
        foreground: fg,
        background: bg,
        bold: bold,
        dim: dim,
        italic: italic,
        reverse: reverse,
        underline: underline,
      ));
      continue;
    }
    final raw = match[1]!;
    final parts = raw.isEmpty ? const ['0'] : raw.split(';');
    for (var i = 0; i < parts.length; i++) {
      final sub = parts[i].split(':');
      final code = int.tryParse(sub.first);
      if (code == null) continue;
      if ((code == 38 || code == 48) && i + 1 < parts.length) {
        final mode = int.tryParse(parts[i + 1]);
        RgbColor? color;
        if (mode == 2 && i + 4 < parts.length) {
          final r = int.tryParse(parts[i + 2]);
          final g = int.tryParse(parts[i + 3]);
          final b = int.tryParse(parts[i + 4]);
          if (r != null && g != null && b != null) color = RgbColor(r, g, b);
          i += 4;
        } else if (mode == 5 && i + 2 < parts.length) {
          final index = int.tryParse(parts[i + 2]);
          if (index != null) color = _palette(index);
          i += 2;
        }
        if (code == 38) {
          fg = color;
        } else {
          bg = color;
        }
        continue;
      }
      switch (code) {
        case 0:
          fg = null;
          bg = null;
          bold = false;
          dim = false;
          italic = false;
          reverse = false;
          underline = false;
        case 1:
          bold = true;
        case 2:
          dim = true;
        case 3:
          italic = true;
        case 4:
          underline = sub.length == 1 || sub[1] != '0';
        case 7:
          reverse = true;
        case 22:
          bold = false;
          dim = false;
        case 23:
          italic = false;
        case 24:
          underline = false;
        case 27:
          reverse = false;
        case 39:
          fg = null;
        case 49:
          bg = null;
        case >= 30 && < 38 || >= 90 && < 98:
          fg = _palette(code % 10 + (code >= 90 ? 8 : 0));
        case >= 40 && < 48 || >= 100 && < 108:
          bg = _palette(code % 10 + (code >= 100 ? 8 : 0));
      }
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

/// The contrast of [cell] as terminals draw it. For faint text, Windows
/// Terminal halves the brightness, and xterm.js mixes the text with the
/// background: this takes the worse of the two.
double _seen(_Cell cell) {
  final (:foreground, :background, :dim, char: _) = cell;
  if (!dim) return _contrast(foreground, background);
  return math.min(
    _contrast(blend(foreground, const RgbColor(0, 0, 0), 0.5), background),
    _contrast(blend(foreground, background, 0.5), background),
  );
}

/// The default styles of the components that have any, in the order of their
/// fields. Only some have a version for light backgrounds.
Map<String, List<Style>> _defaults({required bool dark}) {
  final help = HelpStyles.forDarkBackground(dark);
  final list = FullListStyles.forDarkBackground(dark);
  final input = InputStyles.forDarkBackground(dark);
  final area = TextAreaStyles.forDarkBackground(dark);
  final palette = CommandPaletteStyles.forDarkBackground(dark);
  final bar = StatusBarStyles.forDarkBackground(dark);
  final form = FormStyles.forDarkBackground(dark);
  const select = ListStyles.defaults, multi = MultiSelectStyles.defaults;
  const tabs = TabsStyles.defaults, table = TableStyles.defaults;
  const tree = TreeStyles.defaults, cursor = CursorStyles.defaults;
  const progress = ProgressStyles.defaults, dialog = DialogStyles.defaults;
  const scrollbar = ScrollbarStyles.defaults, split = SplitPaneStyles.defaults;
  return {
    'help': [help.title, help.key, help.description, help.separator],
    'list': [
      list.title,
      list.selectedTitle,
      list.normalTitle,
      list.description,
      list.cursor,
      list.filterPrompt,
      list.filterInput,
      list.statusBar,
      list.noResults,
    ],
    'input': [
      input.label,
      input.focusedLabel,
      input.text,
      input.placeholder,
      input.suggestion,
    ],
    'text area': [area.text, area.placeholder],
    'palette': [
      palette.prompt,
      palette.query,
      palette.placeholder,
      palette.rule,
      palette.group,
      palette.title,
      palette.selected,
      palette.disabled,
      palette.match,
      palette.keyHint,
      palette.description,
      palette.noResults,
    ],
    'status bar': [bar.bar],
    'form': [
      form.title,
      form.activeTitle,
      form.description,
      form.error,
      form.cursor,
      form.option,
      form.selectedOption,
      form.checkedBox,
      form.uncheckedBox,
      form.help,
      form.pageIndicator,
    ],
    if (dark) ...{
      'select list': [
        select.title,
        select.selectedItem,
        select.normalItem,
        select.cursor,
      ],
      'multi select': [
        multi.title,
        multi.cursor,
        multi.selectedItem,
        multi.normalItem,
        multi.checkedBox,
        multi.uncheckedBox,
        multi.statusBar,
      ],
      'tabs': [tabs.activeTab, tabs.inactiveTab, tabs.divider, tabs.content],
      'table': [
        table.header,
        table.selectedRow,
        table.normalRow,
        table.separator,
      ],
      'tree': [
        tree.connector,
        tree.label,
        tree.selectedLabel,
        tree.expandedIcon,
        tree.collapsedIcon,
      ],
      'cursor': [cursor.focused, cursor.blurred],
      'progress': [
        progress.filled,
        progress.empty,
        progress.label,
        progress.percent,
      ],
      'dialog': [
        dialog.title,
        dialog.text,
        dialog.button,
        dialog.focusedButton,
      ],
      'scrollbar': [scrollbar.thumb, scrollbar.activeThumb, scrollbar.track],
      'split pane': [split.divider, split.activeDivider],
      'spinner': [SpinnerStyles.defaults.frame],
    },
  };
}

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
