import 'dart:math' as math;

import '../forms/form_styles.dart';
import '../msg.dart' show ColorProfile;
import '../view.dart';
import 'chart.dart';
import 'command_palette.dart';
import 'cursor.dart';
import 'help.dart';
import 'list.dart';
import 'multi_select.dart';
import 'overlay.dart';
import 'progress.dart';
import 'scrollbar.dart';
import 'select_list.dart';
import 'spinner.dart';
import 'split_pane.dart';
import 'status_bar.dart';
import 'style.dart';
import 'table.dart';
import 'tabs.dart';
import 'text_area.dart';
import 'text_input.dart';
import 'tree.dart';

/// A named collection of [Style] presets for common semantic roles.
///
/// Use a built-in theme (see [builtIn]) or construct your own. Most component
/// `*.defaults` constants use [catppuccin] colours (charts use adaptive
/// colours in [ChartStyles.defaults]).
///
/// To theme a whole app, keep one [Theme] in your model, give each component
/// the styles made from it, and [paint] the view:
///
/// ```dart
/// final list = ListModel(items: items, styles: theme.listStyles);
/// final form = Form(groups, styles: theme.formStyles);
///
/// @override
/// View view() => theme.paint(newView(
///     theme.pane(focused: true).render(list.view().content)));
/// ```
///
/// A component keeps the styles it was made with. To switch to another theme,
/// give each one its new styles with `withStyles`, for example
/// `list.withStyles(next.listStyles)`. It keeps the rest of the component, such
/// as the cursor. [TextInputModel], [TextAreaModel] and [TableModel] have
/// `copyWith(styles: ...)` instead, and [DialogModel], [CommandPaletteModel]
/// and [StatusBarModel] take new styles when constructed. [auto] needs no
/// switch: its colours follow the terminal background on every render.
///
/// In true colour, the themes other than [catppuccin], [nord] and [dracula]
/// have a contrast of at least 4.5:1 for text (7:1 in the high-contrast
/// themes) and 3:1 for borders. The component styles also mark the selected
/// and focused item without colour (reverse video, bold, underline, border
/// shape or a pointer), so they work with `NO_COLOR` and in 16-colour
/// terminals. Plain mode removes all styles, so only pointers and border shapes
/// are left there.
final class Theme {
  /// Creates a theme from one [Style] per role.
  ///
  /// Set only colours and text attributes, and a [Style.border] in [border]
  /// and [focusBorder].
  const Theme({
    required this.name,
    required this.base,
    required this.muted,
    required this.accent,
    required this.highlight,
    required this.success,
    required this.warning,
    required this.error,
    required this.border,
    required this.focusBorder,
  });

  /// An identifier such as `nord`, for a settings file or a `--theme` option.
  final String name;

  /// Normal body text, on the theme's background.
  ///
  /// A theme without a background colour here sits on the terminal's own.
  final Style base;

  /// Secondary / muted text.
  final Style muted;

  /// Active item, cursor, selection highlight foreground.
  final Style accent;

  /// Selected row / active tab background.
  final Style highlight;

  /// Text that says something worked, such as a passed check.
  final Style success;

  /// Text that warns, without stopping anything.
  final Style warning;

  /// Text that says something failed.
  final Style error;

  /// Unfocused container border.
  final Style border;

  /// Focused container border (accent color).
  final Style focusBorder;

  // ── Built-in themes ──────────────────────────────────────────────────────

  /// Catppuccin Mocha: dark, soft purples. Used by most component `*.defaults`
  /// style constants (except [ChartStyles.defaults]).
  static const Theme catppuccin = Theme(
    name: 'catppuccin',
    base: Style(
      foregroundRgb: RgbColor(205, 214, 244), // #CDD6F4 Text
      backgroundRgb: RgbColor(30, 30, 46), // #1E1E2E Base
    ),
    muted: Style(
      foregroundRgb: RgbColor(166, 173, 200), // #A6ADC8 Subtext0
      foregroundComplete: CompleteColor(ansi: 8),
    ),
    accent: Style(
      foregroundRgb: RgbColor(203, 166, 247), // #CBA6F7 Mauve
      foregroundComplete: CompleteColor(ansi: 13),
      isBold: true,
    ),
    highlight: Style(
      backgroundRgb: RgbColor(49, 50, 68), // #313244 Surface0
    ),
    success: Style(
      foregroundRgb: RgbColor(166, 227, 161), // #A6E3A1 Green
      foregroundComplete: CompleteColor(ansi: 10),
    ),
    warning: Style(
      foregroundRgb: RgbColor(249, 226, 175), // #F9E2AF Yellow
      foregroundComplete: CompleteColor(ansi: 11),
    ),
    error: Style(
      foregroundRgb: RgbColor(243, 139, 168), // #F38BA8 Red
      foregroundComplete: CompleteColor(ansi: 9),
    ),
    border: Style(
      foregroundRgb: RgbColor(88, 91, 112), // #585B70 Surface2
      border: Border.rounded,
    ),
    focusBorder: Style(
      foregroundRgb: RgbColor(203, 166, 247), // #CBA6F7 Mauve
      foregroundComplete: CompleteColor(ansi: 13),
      border: Border.rounded,
    ),
  );

  /// Nord: cool arctic blues.
  static const Theme nord = Theme(
    name: 'nord',
    base: Style(
      foregroundRgb: RgbColor(236, 239, 244), // #ECEFF4 Nord6
      backgroundRgb: RgbColor(46, 52, 64), // #2E3440 Nord0
    ),
    muted: Style(
      foregroundRgb: RgbColor(123, 136, 161), // #7B88A1, Nord3 is too dark
    ),
    accent: Style(
      foregroundRgb: RgbColor(136, 192, 208), // #88C0D0 Nord8 Frost
      foregroundComplete: CompleteColor(ansi: 14),
      isBold: true,
    ),
    highlight: Style(
      backgroundRgb: RgbColor(59, 66, 82), // #3B4252 Nord1
    ),
    success: Style(
      foregroundRgb: RgbColor(163, 190, 140), // #A3BE8C Nord14
      foregroundComplete: CompleteColor(ansi: 10),
    ),
    warning: Style(
      foregroundRgb: RgbColor(235, 203, 139), // #EBCB8B Nord13
      foregroundComplete: CompleteColor(ansi: 11),
    ),
    error: Style(
      foregroundRgb: RgbColor(191, 97, 106), // #BF616A Nord11
      foregroundComplete: CompleteColor(ansi: 9),
    ),
    border: Style(
      foregroundRgb: RgbColor(76, 86, 106), // #4C566A Nord3
      border: Border.box,
    ),
    focusBorder: Style(
      foregroundRgb: RgbColor(136, 192, 208), // #88C0D0 Nord8
      foregroundComplete: CompleteColor(ansi: 14),
      border: Border.box,
    ),
  );

  /// Dracula: dark grey background with purple and bright accents.
  static const Theme dracula = Theme(
    name: 'dracula',
    base: Style(
      foregroundRgb: RgbColor(248, 248, 242), // #F8F8F2 Foreground
      backgroundRgb: RgbColor(40, 42, 54), // #282A36 Background
    ),
    muted: Style(
      foregroundRgb: RgbColor(98, 114, 164), // #6272A4 Comment
    ),
    accent: Style(
      foregroundRgb: RgbColor(189, 147, 249), // #BD93F9 Purple
      foregroundComplete: CompleteColor(ansi: 13),
      isBold: true,
    ),
    highlight: Style(
      backgroundRgb: RgbColor(68, 71, 90), // #44475A Current Line
    ),
    success: Style(
      foregroundRgb: RgbColor(80, 250, 123), // #50FA7B Green
      foregroundComplete: CompleteColor(ansi: 10),
    ),
    warning: Style(
      foregroundRgb: RgbColor(255, 184, 108), // #FFB86C Orange
      foregroundComplete: CompleteColor(ansi: 11),
    ),
    error: Style(
      foregroundRgb: RgbColor(255, 85, 85), // #FF5555 Red
    ),
    border: Style(
      foregroundRgb: RgbColor(98, 114, 164), // #6272A4 Comment
      border: Border.rounded,
    ),
    focusBorder: Style(
      foregroundRgb: RgbColor(189, 147, 249), // #BD93F9 Purple
      foregroundComplete: CompleteColor(ansi: 13),
      border: Border.rounded,
    ),
  );

  /// Catppuccin Latte: light, soft purples. Some colours are darker than
  /// in the original palette, which is too pale for text.
  static const Theme catppuccinLatte = Theme(
    name: 'catppuccin-latte',
    base: Style(
      foregroundRgb: RgbColor(76, 79, 105), // #4C4F69 Text
      foregroundComplete: CompleteColor(ansi: 0),
      backgroundRgb: RgbColor(239, 241, 245), // #EFF1F5 Base
    ),
    muted: Style(foregroundRgb: RgbColor(92, 95, 119)), // #5C5F77 Subtext1
    accent: Style(
      foregroundRgb: RgbColor(136, 46, 239), // Mauve, darker
      // The nearest slot, named: `base` names one, which Style.inherit takes.
      foregroundComplete: CompleteColor(ansi: 5),
      isBold: true,
    ),
    highlight: Style(
      backgroundRgb: RgbColor(204, 208, 218), // #CCD0DA Surface0
    ),
    success: Style(
      foregroundRgb: RgbColor(40, 104, 40), // Green, darker
      // The nearest of the 256 colours is a grey.
      foregroundComplete: CompleteColor(ansi256: 22),
    ),
    warning: Style(foregroundRgb: RgbColor(142, 85, 8)), // Yellow, darker
    error: Style(foregroundRgb: RgbColor(210, 15, 57)), // #D20F39 Red
    border: Style(
      foregroundRgb: RgbColor(124, 127, 147), // #7C7F93 Overlay2
      border: Border.rounded,
    ),
    focusBorder: Style(
      foregroundRgb: RgbColor(136, 46, 239), // Mauve, darker
      border: Border.thick,
    ),
  );

  /// GitHub Light: near-black text on white, with a blue accent.
  static const Theme githubLight = Theme(
    name: 'github-light',
    base: Style(
      foregroundRgb: RgbColor(31, 35, 40), // #1F2328
      backgroundRgb: RgbColor(255, 255, 255),
    ),
    muted: Style(foregroundRgb: RgbColor(89, 99, 110)), // #59636E
    accent: Style(
      foregroundRgb: RgbColor(5, 80, 174), // #0550AE
      // The nearest of the 16 colours is cyan, which is pale in many terminals.
      foregroundComplete: CompleteColor(ansi: 4),
      isBold: true,
    ),
    highlight: Style(backgroundRgb: RgbColor(221, 244, 255)), // #DDF4FF
    success: Style(foregroundRgb: RgbColor(17, 99, 41)), // #116329
    warning: Style(foregroundRgb: RgbColor(125, 78, 0)), // #7D4E00
    error: Style(foregroundRgb: RgbColor(164, 14, 38)), // #A40E26
    border: Style(
      foregroundRgb: RgbColor(110, 119, 129), // #6E7781
      border: Border.rounded,
    ),
    focusBorder: Style(
      foregroundRgb: RgbColor(5, 80, 174), // #0550AE
      foregroundComplete: CompleteColor(ansi: 4),
      border: Border.thick,
    ),
  );

  /// White on black, with a contrast of at least 7:1 for all text. The
  /// selected row is in reverse video.
  static const Theme highContrastDark = Theme(
    name: 'high-contrast-dark',
    base: Style(
      foregroundRgb: RgbColor(255, 255, 255),
      backgroundRgb: RgbColor(0, 0, 0),
    ),
    muted: Style(foregroundRgb: RgbColor(208, 208, 208)),
    accent: Style(
      foregroundRgb: RgbColor(86, 214, 255),
      isBold: true,
    ),
    highlight: Style(isReverse: true),
    success: Style(
      foregroundRgb: RgbColor(120, 255, 140),
      foregroundComplete: CompleteColor(ansi: 10),
    ),
    warning: Style(
      foregroundRgb: RgbColor(255, 215, 0),
    ),
    error: Style(
      foregroundRgb: RgbColor(255, 160, 160),
      foregroundComplete: CompleteColor(ansi: 9),
    ),
    border: Style(
      foregroundRgb: RgbColor(208, 208, 208),
      border: Border.rounded,
    ),
    focusBorder: Style(
      foregroundRgb: RgbColor(86, 214, 255),
      border: Border.thick,
    ),
  );

  /// Black on white, with a contrast of at least 7:1 for all text. The
  /// selected row is in reverse video.
  static const Theme highContrastLight = Theme(
    name: 'high-contrast-light',
    base: Style(
      foregroundRgb: RgbColor(0, 0, 0),
      backgroundRgb: RgbColor(255, 255, 255),
    ),
    muted: Style(foregroundRgb: RgbColor(60, 60, 60)),
    accent: Style(foregroundRgb: RgbColor(0, 0, 160), isBold: true),
    highlight: Style(isReverse: true),
    // Green and yellow are pale in many 16-colour palettes: use black there.
    success: Style(
      foregroundRgb: RgbColor(0, 80, 0),
      foregroundComplete: CompleteColor(ansi: 0),
    ),
    warning: Style(
      foregroundRgb: RgbColor(92, 46, 0),
      foregroundComplete: CompleteColor(ansi: 0),
    ),
    error: Style(foregroundRgb: RgbColor(150, 0, 0)),
    border: Style(
      foregroundRgb: RgbColor(60, 60, 60),
      border: Border.rounded,
    ),
    focusBorder: Style(
      foregroundRgb: RgbColor(0, 0, 160),
      border: Border.thick,
    ),
  );

  /// Follows the terminal background: the colours of [catppuccinLatte] on a
  /// light terminal, and Catppuccin Mocha on a dark one.
  ///
  /// It has no background of its own, and [paint] changes nothing. Each colour
  /// is an [AdaptiveColor], chosen from [Style.hasDarkBackground] when a
  /// component renders, so an app restyles on the next frame after a
  /// `BackgroundColorMsg`, and its components can stay as they are.
  ///
  /// Limits:
  /// - The terminal's answer arrives after the first frame. Until then, and in
  ///   a terminal that never answers, `COLORFGBG` decides, and otherwise the
  ///   background counts as dark.
  /// - A `Program` asks once, right after the first frame. To notice a
  ///   background that changes later, send `requestBackgroundColor` again, for
  ///   example on a `FocusMsg`. Do not ask while another theme is painted,
  ///   and do not start on a painted theme if you plan to switch to [auto],
  ///   or the terminal answers with the painted colour.
  /// - Only light and dark are told apart. On a mid-grey background the
  ///   contrast is lower.
  /// - Code that reads [Style.foregroundRgb] or [Style.backgroundRgb] finds
  ///   null here. For a border, call [pane] in `view`.
  static const Theme auto = Theme(
    name: 'auto',
    base: Style(
      adaptiveForeground: AdaptiveColor(
        light: RgbColor(76, 79, 105),
        dark: RgbColor(205, 214, 244),
      ),
    ),
    muted: Style(
      adaptiveForeground: AdaptiveColor(
        light: RgbColor(92, 95, 119),
        dark: RgbColor(166, 173, 200),
      ),
    ),
    accent: Style(
      adaptiveForeground: AdaptiveColor(
        light: RgbColor(136, 46, 239),
        dark: RgbColor(203, 166, 247),
      ),
      isBold: true,
    ),
    highlight: Style(
      // A little darker than `base`: at 16 colours it becomes black, not grey.
      adaptiveForeground: AdaptiveColor(
        light: RgbColor(60, 62, 64),
        dark: RgbColor(205, 214, 244),
      ),
      adaptiveBackground: AdaptiveColor(
        light: RgbColor(204, 208, 218),
        dark: RgbColor(49, 50, 68),
      ),
    ),
    success: Style(
      adaptiveForeground: AdaptiveColor(
        // With more red and blue, 256 colours show a grey.
        light: RgbColor(36, 104, 36),
        dark: RgbColor(166, 227, 161),
      ),
    ),
    warning: Style(
      foregroundComplete: CompleteColor(ansi: 3),
      adaptiveForeground: AdaptiveColor(
        light: RgbColor(142, 85, 8),
        dark: RgbColor(249, 226, 175),
      ),
    ),
    error: Style(
      foregroundComplete: CompleteColor(ansi: 9),
      adaptiveForeground: AdaptiveColor(
        light: RgbColor(210, 15, 57),
        dark: RgbColor(243, 139, 168),
      ),
    ),
    border: Style(
      adaptiveForeground: AdaptiveColor(
        light: RgbColor(124, 127, 147),
        dark: RgbColor(127, 132, 156),
      ),
      border: Border.rounded,
    ),
    focusBorder: Style(
      adaptiveForeground: AdaptiveColor(
        light: RgbColor(136, 46, 239),
        dark: RgbColor(203, 166, 247),
      ),
      border: Border.thick,
    ),
  );

  /// Alias for [catppuccin], the palette used by most component `*.defaults`
  /// style constants.
  static const Theme defaultTheme = catppuccin;

  /// Every built-in theme, [auto] first. Each has a different [name].
  static const List<Theme> builtIn = [
    auto,
    catppuccin,
    nord,
    dracula,
    catppuccinLatte,
    githubLight,
    highContrastDark,
    highContrastLight,
  ];

  // ── Whole view ───────────────────────────────────────────────────────────

  /// Gives [view] this theme's background and text colour, and returns it.
  ///
  /// It sets [View.backgroundColor] and [View.foregroundColor], which change
  /// the terminal's own colours while the program runs and reset them on exit,
  /// so a light theme works on a dark terminal and the other way round. Colours
  /// that [view] already has are kept.
  ///
  /// Use it with `withAltScreen()`: in an inline program it repaints the whole
  /// terminal and resets the background on exit, leaving the last frame on the
  /// terminal's own background. Inline programs should use [auto].
  ///
  /// It does nothing for a theme without a background colour, such as [auto],
  /// or when [Style.defaultProfile] is [ColorProfile.noColor]; plain mode
  /// ignores the colours. In a terminal that cannot change its colours, the
  /// theme sits on the terminal's own background: use [auto] there.
  View paint(View view) {
    final background = _bgRgb(base);
    if (background == null || Style.defaultProfile == ColorProfile.noColor) {
      return view;
    }
    view.backgroundColor ??= _packed(background);
    final text = _fgRgb(base, onBackground: background);
    if (text != null) view.foregroundColor ??= _packed(text);
    return view;
  }

  /// A bordered container, with [focusBorder] when [focused] (default `false`)
  /// and [border] otherwise.
  ///
  /// Unlike those two styles it colours only the border, so the content can
  /// have its own styles. If [border] has [Border.none], [Border.rounded] is
  /// used. The focused pane also has a different border shape: [Border.thick]
  /// when both use one shape, or [Border.double] when both are already thick.
  ///
  /// A title has the colour of the border. Where that is too weak for text,
  /// style the title itself: `pane().withBorderTitle(muted.render(' Log '))`.
  ///
  /// Call it in `view`: with [auto] the colour is the one for the background
  /// at the time of the call.
  Style pane({bool focused = false}) {
    final style = focused ? focusBorder : border;
    final unfocused = border.border.enabled ? border.border : Border.rounded;
    final focusedShape =
        focusBorder.border.enabled ? focusBorder.border : unfocused;
    final shape = !focused
        ? unfocused
        : _sameBorder(focusedShape, unfocused)
            ? (_sameBorder(unfocused, Border.thick)
                ? Border.double
                : Border.thick)
            : focusedShape;
    final fg = _fgRgb(
      style,
      onBackground: _fixedBgRgb(base),
      profile: style.profile ?? Style.defaultProfile,
    );
    final resolved =
        fg == null ? _adaptiveOnBase(style.adaptiveBorderForeground) : null;
    return Style(
      border: shape,
      borderForeground: fg ?? resolved ?? style.borderForeground,
      borderForegroundComplete:
          fg == null ? style.borderForegroundComplete : null,
      adaptiveBorderForeground: fg == null && resolved == null
          ? style.adaptiveBorderForeground
          : null,
      profile: style.profile,
    );
  }

  // ── Component styles ─────────────────────────────────────────────────────

  /// Styles for a [ListModel].
  FullListStyles get listStyles => FullListStyles(
        title: _text.bold(),
        selectedTitle: _selected,
        normalTitle: _text,
        description: muted,
        cursor: accent,
        filterPrompt: accent,
        filterInput: _text,
        statusBar: muted,
        noResults: muted,
      );

  /// Styles for a [SelectListModel].
  ListStyles get selectListStyles => ListStyles(
        title: _text.bold(),
        selectedItem: _selected,
        normalItem: _text,
        cursor: accent,
      );

  /// Styles for a [MultiSelectModel].
  MultiSelectStyles get multiSelectStyles => MultiSelectStyles(
        title: _text.bold(),
        cursor: _accentBold,
        selectedItem: _accentBold,
        normalItem: _text,
        checkedBox: success.bold(),
        uncheckedBox: muted,
        statusBar: muted,
      );

  /// Styles for a [TableModel]. The selected row has the [highlight].
  TableStyles get tableStyles => TableStyles(
        header: _text.bold().underline(),
        selectedRow: highlight.inherit(_text).bold(),
        normalRow: _text,
        separator: _line,
      );

  /// Styles for a [TabsModel].
  TabsStyles get tabsStyles => TabsStyles(
        activeTab: accent.underline(),
        inactiveTab: muted,
        divider: _line,
        content: _text,
      );

  /// Styles for a [TreeModel].
  TreeStyles get treeStyles => TreeStyles(
        connector: _line,
        label: _text,
        selectedLabel: _selected,
        expandedIcon: accent,
        collapsedIcon: muted,
      );

  /// Styles for a [TextInputModel].
  InputStyles get inputStyles => InputStyles(
        label: muted,
        focusedLabel: _accentBold,
        text: _text,
        placeholder: muted.italic(),
        suggestion: muted.italic(),
      );

  /// Styles for a [TextAreaModel].
  TextAreaStyles get textAreaStyles =>
      TextAreaStyles(text: _text, placeholder: muted.italic());

  /// Styles for a [CursorModel].
  CursorStyles get cursorStyles =>
      CursorStyles(focused: _accentBold, blurred: muted);

  /// Styles for a [HelpModel].
  HelpStyles get helpStyles => HelpStyles(
        title: _accentBold,
        key: _accentBold,
        description: muted,
        separator: _line,
      );

  /// Styles for a [ProgressModel].
  ProgressStyles get progressStyles => ProgressStyles(
        filled: accent.unsetBold(),
        empty: _line,
        label: muted,
        percent: _text.bold(),
      );

  /// Styles for a [SpinnerModel].
  SpinnerStyles get spinnerStyles =>
      SpinnerStyles(frame: accent, prefix: _text, suffix: _text);

  /// Styles for a [SparklineModel], [BarChartModel] and [LineChartModel].
  ///
  /// The first series has the [accent] colour. The others are those of
  /// [ChartStyles.defaults], without any that look like the accent.
  ChartStyles get chartStyles {
    final background = _fixedBgRgb(base);
    if (background != null) {
      final dark = isDarkRgb(_packed(background));
      final first = _fgRgb(accent, onBackground: background);
      return ChartStyles(
        series: [
          accent.unsetBold(),
          for (final (color, ansi) in _series)
            if (first == null ||
                _distance(first, dark ? color.dark : color.light) > 60)
              Style(
                foregroundRgb: dark ? color.dark : color.light,
                // The bright slots are pale on a light background.
                foregroundComplete: ansi == null
                    ? null
                    : CompleteColor(ansi: dark ? ansi : ansi % 8),
              ),
        ],
        axis: _line,
        label: muted,
        value: _text,
      );
    }
    // On the terminal's background, series stay adaptive and stay apart from
    // the accent on both light and dark terminals.
    final firstLight =
        _fgRgb(accent, onBackground: const RgbColor(255, 255, 255));
    final firstDark = _fgRgb(accent, onBackground: const RgbColor(0, 0, 0));
    return ChartStyles(
      series: [
        accent.unsetBold(),
        for (final (color, ansi) in _series)
          if ((firstLight == null || _distance(firstLight, color.light) > 60) &&
              (firstDark == null || _distance(firstDark, color.dark) > 60))
            Style(
              adaptiveForeground: color,
              foregroundComplete:
                  ansi == null ? null : CompleteColor(ansi: ansi),
            ),
      ],
      axis: _line,
      label: muted,
      value: _text,
    );
  }

  /// Styles for a [ModalModel]: the box has the colour of [focusBorder]. The
  /// view behind turns faint, as in [ModalStyles.defaults].
  ModalStyles get modalStyles => ModalStyles(
        box: _box(focusBorder),
        backdrop: ModalStyles.defaults.backdrop,
      );

  /// Styles for a [DialogModel].
  DialogStyles get dialogStyles => DialogStyles(
        title: _accentBold,
        text: _text,
        button: _text,
        focusedButton: _selected,
      );

  /// Styles for a [ToastModel]. An info toast has the [accent] colour.
  ToastStyles get toastStyles => ToastStyles(
        info: _box(accent),
        success: _box(success),
        warning: _box(warning),
        error: _box(error),
      );

  /// Styles for a [CommandPaletteModel].
  ///
  /// The selected row is in reverse video. Styles that are drawn on top of it
  /// have the [accent] colour or none, so that the row stays one block.
  CommandPaletteStyles get commandPaletteStyles => CommandPaletteStyles(
        prompt: _accentBold,
        query: _text,
        placeholder: muted.italic(),
        rule: muted,
        group: accent.unsetBold().unsetReverse(),
        title: _text,
        selected: _selected,
        disabled: muted.italic(),
        match: _accentBold.underline().unsetReverse(),
        description: _text,
        noResults: muted,
      );

  /// Styles for a [StatusBarModel]: a row with the [highlight].
  ///
  /// The parts have no colour of their own, because the accent is hard to read
  /// on the highlight of some themes.
  StatusBarStyles get statusBarStyles => StatusBarStyles(
        bar: highlight.inherit(_text),
        left: const Style(isBold: true),
        hints: const HelpStyles(key: Style(isBold: true)),
      );

  /// Styles for a [ScrollbarModel].
  ScrollbarStyles get scrollbarStyles => ScrollbarStyles(
        thumb: muted,
        activeThumb: accent.unsetBold(),
        track: _line,
      );

  /// Styles for a [SplitPaneModel].
  SplitPaneStyles get splitPaneStyles => SplitPaneStyles(
        divider: _line,
        activeDivider: accent.unsetBold(),
      );

  /// Styles for a `Form`. For a form that is already on screen, use
  /// `Form.withStyles`.
  FormStyles get formStyles => FormStyles(
        title: _text,
        activeTitle: _accentBold,
        description: muted,
        error: error,
        cursor: _accentBold,
        option: _text,
        selectedOption: success.bold(),
        checkedBox: success.bold(),
        uncheckedBox: muted,
        help: muted,
        pageIndicator: _accentBold,
        input: inputStyles,
        textArea: textAreaStyles,
      );

  // The series of [ChartStyles.defaults]: the colour, and its slot at 16
  // colours.
  static final _series = [
    for (final style in ChartStyles.defaults.series)
      (style.adaptiveForeground!, style.foregroundComplete?.ansi),
  ];

  // [base] without its background or layout, which [paint] gives to the view.
  Style get _text => _foregroundOnly(base);

  // Reverse video has the contrast of the accent colour on the background,
  // and shows without colours too.
  Style get _selected => accent.reverse();

  Style get _accentBold => accent.isBold == null ? accent.bold() : accent;

  Style get _line => _foregroundOnly(border, useBorderFallback: true);

  Style _foregroundOnly(Style style, {bool useBorderFallback = false}) {
    final fallback = useBorderFallback && _fgRgb(style) == null;
    final adaptive =
        fallback ? style.adaptiveBorderForeground : style.adaptiveForeground;
    final resolved = _adaptiveOnBase(adaptive);
    return Style(
      foreground256: style.foreground256,
      foregroundRgb:
          resolved ?? (fallback ? style.borderForeground : style.foregroundRgb),
      foregroundComplete:
          fallback ? style.borderForegroundComplete : style.foregroundComplete,
      adaptiveForeground: resolved == null ? adaptive : null,
      isBold: style.isBold,
      isDim: style.isDim,
      isItalic: style.isItalic,
      profile: style.profile,
    );
  }

  // A box over the app, with its border in the colour of [role].
  Style _box(Style role) {
    final color = _foregroundOnly(role, useBorderFallback: true);
    final index = color.foreground256;
    return Style(
      border: border.border.enabled ? border.border : Border.rounded,
      borderForeground:
          color.foregroundRgb ?? (index == null ? null : _ansi256ToRgb(index)),
      borderForegroundComplete: color.foregroundComplete,
      adaptiveBorderForeground: color.adaptiveForeground,
      padding: const EdgeInsets.symmetric(horizontal: 1),
      profile: color.profile,
    );
  }

  RgbColor? _adaptiveOnBase(AdaptiveColor? color) {
    final bg = _fixedBgRgb(base);
    if (bg == null || color == null) return null;
    return isDarkRgb(_packed(bg)) ? color.dark : color.light;
  }

  static int _packed(RgbColor c) => c.r << 16 | c.g << 8 | c.b;

  static RgbColor? _fixedBgRgb(Style style) {
    final complete = style.backgroundComplete;
    if (complete?.trueColor case final c?) return c;
    if (style.backgroundRgb case final c?) return c;
    if (style.background256 case final i?) return _ansi256ToRgb(i);
    if (complete?.ansi256 case final i?) return _ansi256ToRgb(i);
    if (complete?.ansi case final i?) return _ansi256ToRgb(i);
    return null;
  }

  static RgbColor? _bgRgb(Style style) {
    final complete = style.backgroundComplete;
    if (complete?.trueColor case final c?) return c;
    if (style.adaptiveBackground case final c?) {
      return Style.hasDarkBackground ? c.dark : c.light;
    }
    return _fixedBgRgb(style);
  }

  static RgbColor? _fgRgb(
    Style style, {
    RgbColor? onBackground,
    ColorProfile? profile,
  }) {
    final complete = style.foregroundComplete;
    if (profile != null && complete != null) {
      final tier = switch (profile) {
        ColorProfile.noColor => null,
        ColorProfile.trueColor => complete.trueColor,
        ColorProfile.ansi256 =>
          complete.ansi256 != null ? _ansi256ToRgb(complete.ansi256!) : null,
        ColorProfile.ansi =>
          complete.ansi != null ? _ansi256ToRgb(complete.ansi!) : null,
      };
      if (tier != null) return tier;
    }
    if (complete?.trueColor case final c?) return c;
    if (style.adaptiveForeground case final c?) {
      final dark = onBackground == null
          ? Style.hasDarkBackground
          : isDarkRgb(_packed(onBackground));
      return dark ? c.dark : c.light;
    }
    if (style.foregroundRgb case final c?) return c;
    if (style.foreground256 case final i?) return _ansi256ToRgb(i);
    if (complete?.ansi256 case final i?) return _ansi256ToRgb(i);
    if (complete?.ansi case final i?) return _ansi256ToRgb(i);
    return null;
  }

  static RgbColor _ansi256ToRgb(int index) {
    final i = index.clamp(0, 255);
    if (i == 7) return const RgbColor(192, 192, 192);
    if (i == 8) return const RgbColor(128, 128, 128);
    if (i < 16) {
      final level = i < 8 ? 128 : 255;
      return RgbColor(
        i & 1 != 0 ? level : 0,
        i & 2 != 0 ? level : 0,
        i & 4 != 0 ? level : 0,
      );
    }
    if (i >= 232) {
      final grey = 8 + (i - 232) * 10;
      return RgbColor(grey, grey, grey);
    }
    int level(int v) => v == 0 ? 0 : 55 + v * 40;
    final cube = i - 16;
    return RgbColor(level(cube ~/ 36), level(cube ~/ 6 % 6), level(cube % 6));
  }

  static bool _sameBorder(Border a, Border b) =>
      a.enabled == b.enabled &&
      a.topLeft == b.topLeft &&
      a.topRight == b.topRight &&
      a.bottomLeft == b.bottomLeft &&
      a.bottomRight == b.bottomRight &&
      a.horizontal == b.horizontal &&
      a.vertical == b.vertical &&
      a.showTop == b.showTop &&
      a.showRight == b.showRight &&
      a.showBottom == b.showBottom &&
      a.showLeft == b.showLeft;

  static double _distance(RgbColor a, RgbColor b) {
    final r = a.r - b.r, g = a.g - b.g, blue = a.b - b.b;
    return math.sqrt(r * r + g * g + blue * blue);
  }
}
