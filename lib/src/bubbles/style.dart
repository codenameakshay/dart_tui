import 'package:characters/characters.dart';

import '../ansi_state.dart';
import '../color_detect.dart';
import '../grapheme_width.dart';
import '../msg.dart';
import '../terminal_control.dart';

const _sgrReset = '\x1b[0m';

/// Horizontal alignment of text and blocks.
enum Align {
  /// At the left.
  left,

  /// In the middle.
  center,

  /// At the right.
  right
}

/// Vertical alignment: of the content of a [Style] with a [Style.height], and
/// of the blocks in [joinHorizontal].
enum AlignVertical {
  /// At the top.
  top,

  /// In the middle.
  middle,

  /// At the bottom.
  bottom
}

/// The shape of an underline.
///
/// Terminals that know only the plain underline show the others as a plain one,
/// or not at all.
enum UnderlineStyle {
  /// No underline.
  none,

  /// One line.
  single,

  /// Two lines.
  double,

  /// A wavy line, as under a spelling mistake.
  curly,

  /// A dotted line.
  dotted,

  /// A dashed line.
  dashed
}

// ── AlignVertical → double helper ─────────────────────────────────────────────

/// Turns an [AlignVertical] into a number.
extension AlignVerticalDouble on AlignVertical {
  /// Where it is from the top to the bottom: 0 for top, 0.5 for middle, 1 for
  /// bottom.
  double get fraction => switch (this) {
        AlignVertical.top => 0.0,
        AlignVertical.middle => 0.5,
        AlignVertical.bottom => 1.0,
      };
}

/// Turns an [Align] into a number.
extension AlignDouble on Align {
  /// Where it is from the left to the right: 0 for left, 0.5 for center, 1 for
  /// right.
  double get fraction => switch (this) {
        Align.left => 0.0,
        Align.center => 0.5,
        Align.right => 1.0,
      };
}

/// Colours, text attributes, size, padding, border and margin for a block of
/// text.
///
/// A style never changes: each `with...` method, [copyWith] and [inherit]
/// return a new one. [render] turns text into text with ANSI codes.
///
/// ```dart
/// const box = Style(
///   foregroundRgb: RgbColor(166, 227, 161),
///   isBold: true,
///   padding: EdgeInsets.symmetric(horizontal: 1),
///   border: Border.rounded,
/// );
/// print(box.render('Saved'));
/// ```
///
/// **Colours.** The text can have several colours at once, and the first of
/// these wins: [foregroundComplete] (when it has a value for the active
/// profile), [adaptiveForeground], [foregroundRgb], [foreground256]. Setting
/// one keeps the others (except an ansi-only [foregroundComplete] on a style
/// with another text colour; see [copyWith]), so [foregroundColor256] on a
/// style with an RGB colour changes nothing. The background works the same. The
/// border foreground does too, without the 256-colour index;
/// [borderBackground], [marginBackground] and [underlineColor] take only an
/// [RgbColor]. To replace a colour, set one of the same kind, or start from a
/// style without it.
///
/// Each colour becomes the nearest one that the terminal has, see [profile].
/// With [ColorProfile.noColor] the colours go, and bold, underline and the
/// other attributes stay.
///
/// **Size.** From the inside out: text, [padding], [width] and [height],
/// [border], [margin]. So the width counts the padding, but not the border and
/// the margin.
final class Style {
  /// Makes a style.
  ///
  /// Without arguments it adds no colours, attributes, size or border. In block
  /// mode [render] still expands tabs to 4 spaces (see [Style.tabWidth]), pads
  /// shorter lines with spaces to the widest line, and balances ANSI codes.
  const Style({
    this.foreground256,
    this.background256,
    this.foregroundRgb,
    this.backgroundRgb,
    this.foregroundComplete,
    this.backgroundComplete,
    this.adaptiveForeground,
    this.adaptiveBackground,
    this.isBold,
    this.isDim,
    this.isItalic,
    this.isUnderline,
    this.underlineStyle,
    this.underlineColor,
    this.isStrikethrough,
    this.isReverse,
    this.isBlink,
    this.isOverline,
    this.underlineSpaces = true,
    this.strikethroughSpaces = true,
    this.padding = const EdgeInsets.all(0),
    this.margin = const EdgeInsets.all(0),
    this.border = Border.none,
    this.borderForeground,
    this.borderForegroundComplete,
    this.adaptiveBorderForeground,
    this.borderBackground,
    this.marginBackground,
    this.borderTitle = '',
    this.borderTitleAlignment = Align.left,
    this.width,
    this.height,
    this.maxWidth,
    this.maxHeight,
    this.align = Align.left,
    this.alignVertical = AlignVertical.top,
    this.inline = false,
    this.wordWrap = false,
    this.tabWidth = 4,
    this.profile,
    this.transform,
    this.hyperlinkUrl,
    this.hyperlinkParams = '',
  });

  /// The text colour as an index of the 256-colour palette, 0 to 255, or null
  /// for none. Used when [adaptiveForeground] and [foregroundRgb] are null and
  /// [foregroundComplete] has no value for the active profile. The value is not
  /// checked.
  final int? foreground256;

  /// The background colour as an index of the 256-colour palette, 0 to 255, or
  /// null for none. Used when [adaptiveBackground] and [backgroundRgb] are null
  /// and [backgroundComplete] has no value for the active profile.
  final int? background256;

  /// The text colour, or null for none. It wins over [foreground256], but not
  /// over [adaptiveForeground] and [foregroundComplete].
  final RgbColor? foregroundRgb;

  /// The background colour, or null for none. It wins over [background256], but
  /// not over [adaptiveBackground] and [backgroundComplete].
  final RgbColor? backgroundRgb;

  /// The text colour with a value for each colour profile, or null for none. It
  /// wins over the other text colours, unless it has no value for the profile
  /// in use.
  ///
  /// With only a [CompleteColor.ansi] value, it counts as the 16-colour version
  /// of another text colour already on the style: when [copyWith] or a method
  /// such as [foregroundColorRgb] sets a new text colour without setting
  /// [foregroundComplete], this one is dropped. That happens also when the new
  /// colour itself is hidden by an [adaptiveForeground]. When no other text
  /// colour was set, this value is kept.
  final CompleteColor? foregroundComplete;

  /// The background colour with a value for each colour profile, or null for
  /// none. It works as [foregroundComplete] does.
  final CompleteColor? backgroundComplete;

  /// The text colour for light and dark backgrounds, or null for none. It wins
  /// over [foregroundRgb] and [foreground256], but not over
  /// [foregroundComplete].
  final AdaptiveColor? adaptiveForeground;

  /// The background for light and dark terminals, or null for none. It wins
  /// over [backgroundRgb] and [background256], but not over
  /// [backgroundComplete].
  ///
  /// When one of those is set too, it decides between light and dark, not the
  /// terminal.
  final AdaptiveColor? adaptiveBackground;

  /// Bold text (SGR 1). Null leaves it unset so [inherit] can set it.
  final bool? isBold;

  /// Faint or dim text (SGR 2). Null leaves it unset so [inherit] can set it.
  final bool? isDim;

  /// Italic text (SGR 3). Null leaves it unset so [inherit] can set it.
  final bool? isItalic;

  /// Underlined text (SGR 4). Null leaves it unset so [inherit] can set it.
  /// Overridden by [underlineStyle] when set.
  final bool? isUnderline;

  /// The shape of the underline, or null to follow [isUnderline]. It wins over
  /// [isUnderline], so `copyWith(isUnderline: true)` does nothing on a style
  /// with [UnderlineStyle.none]. The [underline] method sets both.
  final UnderlineStyle? underlineStyle;

  /// The colour of the underline, or null for the colour of the text. Terminals
  /// that do not know it use the colour of the text.
  final RgbColor? underlineColor;

  /// Crossed-out text (SGR 9). Null leaves it unset so [inherit] can set it.
  final bool? isStrikethrough;

  /// Reverse video, swapping text and background colours (SGR 7). Null leaves
  /// it unset so [inherit] can set it.
  final bool? isReverse;

  /// Slow blink (SGR 5). Null leaves it unset so [inherit] can set it.
  final bool? isBlink;

  /// Overlined text (SGR 53). Null leaves it unset so [inherit] can set it.
  final bool? isOverline;

  /// Whether spaces in underlined text are underlined too. Default true.
  final bool underlineSpaces;

  /// Whether spaces in struck-through text are struck through too. Default
  /// true.
  final bool strikethroughSpaces;

  /// Empty cells between the text and the border, in the background of the
  /// text. Negative sides count as 0.
  final EdgeInsets padding;

  /// Empty cells outside the border. They have the background of the text, or
  /// [marginBackground]. Negative sides count as 0.
  final EdgeInsets margin;

  /// The frame around the text and its padding. Default [Border.none].
  final Border border;

  /// The colour of the border, or null to use the text colour when no other
  /// border foreground colour is set. Overridden by [adaptiveBorderForeground]
  /// and [borderForegroundComplete].
  final RgbColor? borderForeground;

  /// [borderForeground] per terminal colour profile. Wins over
  /// [adaptiveBorderForeground] and [borderForeground] unless it has no value
  /// for the active profile. With only [CompleteColor.ansi], it is dropped when
  /// another border colour was already set and is replaced, like
  /// [foregroundComplete].
  final CompleteColor? borderForegroundComplete;

  /// [borderForeground] for a light or dark background, chosen as for
  /// [adaptiveForeground]. Takes precedence over [borderForeground].
  final AdaptiveColor? adaptiveBorderForeground;

  /// The background behind the border characters, or null for the background of
  /// the text.
  final RgbColor? borderBackground;

  /// The background of the margin, or null, the default, for the background of
  /// the text.
  final RgbColor? marginBackground;

  /// Text in the top edge of the border. Empty, the default, shows none.
  ///
  /// It replaces the line there, so add spaces around it: `' Notes '`. It is
  /// cut to the width of the box, never makes the box wider, and is not shown
  /// without a top edge.
  final String borderTitle;

  /// Where [borderTitle] is in the top edge. Default [Align.left].
  final Align borderTitleAlignment;

  /// The width in columns, with the padding and without the border and margin.
  ///
  /// Shorter lines are filled with spaces, and longer ones are cut, or wrapped
  /// with [wordWrap]. Null, the default, is as wide as the widest line. A
  /// negative value counts as 0.
  final int? width;

  /// The height in rows, with the padding and without the border and margin.
  ///
  /// Empty rows are added as [alignVertical] says, and rows below the height
  /// are cut. Null, the default, is as high as the content. A negative value
  /// counts as 0.
  final int? height;

  /// The most columns, with the padding and without the border and margin.
  /// Longer lines are cut, or wrapped with [wordWrap].
  ///
  /// Shorter text does not grow to it. Null, the default, is no limit. It is
  /// not used when [width] is set. A negative value counts as 0.
  final int? maxWidth;

  /// The most rows, with the padding and without the border and margin. Rows
  /// below it are cut.
  ///
  /// Null, the default, is no limit. It is not used when [height] is set. A
  /// negative value counts as 0.
  final int? maxHeight;

  /// Where the text is in the [width]. Default [Align.left].
  ///
  /// The text moves as one block: its lines are first filled with spaces to the
  /// widest one, so a short line does not move on its own. To align each line,
  /// use [placeHorizontal] or pass each line to [joinVertical]. Without a
  /// [width], or when the widest line fills it, nothing moves.
  final Align align;

  /// Where the content is in the [height]. Without a height it does nothing.
  /// Default [AlignVertical.top].
  final AlignVertical alignVertical;

  /// Whether to render one line without a layout. Default false.
  ///
  /// Line breaks become spaces, and padding, margin, border, size, wrapping and
  /// alignment are not used. Colours, attributes, hyperlinks, [tabWidth] and
  /// [transform] still apply.
  final bool inline;

  /// Whether long lines are wrapped at spaces to fit in [width] or [maxWidth],
  /// instead of being cut. Default false.
  ///
  /// A word that is longer than the line is broken. Without a width it does
  /// nothing.
  final bool wordWrap;

  /// How many spaces replace each tab character. Default 4. With 0 or less,
  /// tabs stay as they are, and the measured width of the text is then wrong.
  final int tabWidth;

  /// The colours that this style may use, or null, the default, for
  /// [Style.defaultProfile].
  final ColorProfile? profile;

  /// The [ColorProfile] every style uses when its own [profile] is null.
  ///
  /// Outside a [Program] it is [ColorProfile.noColor] when `NO_COLOR` is
  /// non-empty (https://no-color.org) and `FORCE_COLOR` does not force colour,
  /// and [ColorProfile.trueColor] otherwise. A [Program] sets it for the run
  /// (from `withColorProfile`, [detectColorProfile] for real stdout, or
  /// [ColorProfile.trueColor] for a custom output) and restores it afterwards.
  /// Scripts can opt in to detection with
  /// `Style.defaultProfile = detectColorProfile();`.
  ///
  /// The value is per isolate. Programs that overlap in one isolate share
  /// it, and each restores the value it found when it started.
  static ColorProfile defaultProfile = environmentDefaultProfile();

  /// Whether the terminal background is dark, for [AdaptiveColor] in styles
  /// without a fixed text background of their own.
  ///
  /// Starts from `COLORFGBG` (for example `15;0`) and is otherwise `true`. A
  /// [Program] applies `COLORFGBG` from its environment if set, updates this
  /// when the terminal answers the background colour query
  /// ([BackgroundColorMsg]), and restores it when the run ends.
  static bool hasDarkBackground = environmentHasDarkBackground();

  /// Changes the finished text, with its colours, border and margin, as the
  /// last step of [render]. Null, the default, changes nothing.
  final String Function(String)? transform;

  /// The address that the text links to, or null or empty for no link (OSC 8).
  /// Terminals without links show only the text.
  final String? hyperlinkUrl;

  /// Parameters of the link, such as `id=docs`, which joins the parts of a link
  /// that covers several lines. Default empty. Not used without a
  /// [hyperlinkUrl].
  final String hyperlinkParams;

  // ── Fluent builder methods ────────────────────────────────────────────────

  /// A copy with [foreground256] set.
  ///
  /// An [adaptiveForeground], [foregroundRgb], or a [foregroundComplete] with a
  /// value for the active profile still wins over it.
  Style foregroundColor256(int value) => copyWith(foreground256: value);

  /// A copy with [background256] set.
  ///
  /// An [adaptiveBackground], [backgroundRgb], or a [backgroundComplete] with a
  /// value for the active profile still wins over it.
  Style backgroundColor256(int value) => copyWith(background256: value);

  /// A copy with [foregroundRgb] set. Each part is 0 to 255.
  ///
  /// An [adaptiveForeground] or [foregroundComplete] of the style still wins
  /// over it.
  Style foregroundColorRgb(int r, int g, int b) =>
      copyWith(foregroundRgb: RgbColor(r, g, b));

  /// A copy with [backgroundRgb] set. Each part is 0 to 255.
  ///
  /// An [adaptiveBackground] or [backgroundComplete] of the style still wins
  /// over it.
  Style backgroundColorRgb(int r, int g, int b) =>
      copyWith(backgroundRgb: RgbColor(r, g, b));

  /// A copy with [foregroundComplete] set, which wins over the other text
  /// colours.
  Style withForegroundComplete(CompleteColor c) =>
      copyWith(foregroundComplete: c);

  /// A copy with [backgroundComplete] set, which wins over the other
  /// backgrounds.
  Style withBackgroundComplete(CompleteColor c) =>
      copyWith(backgroundComplete: c);

  /// A copy with [isBold] set. With false it stays off, also when the style
  /// inherits from a bold one; [unsetBold] leaves it open.
  Style bold([bool value = true]) => copyWith(isBold: value);

  /// A copy with [isDim] set. With false it stays off when inheriting.
  Style dim([bool value = true]) => copyWith(isDim: value);

  /// A copy with [isItalic] set. With false it stays off when inheriting.
  Style italic([bool value = true]) => copyWith(isItalic: value);

  /// A copy with a plain underline, or with none when [value] is false.
  ///
  /// It sets [isUnderline] and [underlineStyle], so a curly underline becomes a
  /// plain one.
  Style underline([bool value = true]) => copyWith(
        isUnderline: value,
        underlineStyle: value ? UnderlineStyle.single : UnderlineStyle.none,
      );

  /// A copy with [underlineStyle] set. [UnderlineStyle.none] turns the
  /// underline off.
  Style withUnderlineStyle(UnderlineStyle value) => copyWith(
      underlineStyle: value, isUnderline: value != UnderlineStyle.none);

  /// A copy with [underlineColor] set. It does not turn the underline on.
  Style withUnderlineColor(RgbColor value) => copyWith(underlineColor: value);

  /// A copy with [isStrikethrough] set. With false it stays off when
  /// inheriting.
  Style strikethrough([bool value = true]) => copyWith(isStrikethrough: value);

  /// A copy with [isReverse] set. With false it stays off when inheriting.
  Style reverse([bool value = true]) => copyWith(isReverse: value);

  /// A copy with [isBlink] set. With false it stays off when inheriting. Many
  /// terminals do not blink.
  Style blink([bool value = true]) => copyWith(isBlink: value);

  /// A copy with [isOverline] set. With false it stays off when inheriting.
  Style overline([bool value = true]) => copyWith(isOverline: value);

  /// A copy with [underlineSpaces] set.
  Style withUnderlineSpaces(bool value) => copyWith(underlineSpaces: value);

  /// A copy with [strikethroughSpaces] set.
  Style withStrikethroughSpaces(bool value) =>
      copyWith(strikethroughSpaces: value);

  /// A copy with [padding] set.
  Style withPadding(EdgeInsets value) => copyWith(padding: value);

  /// A copy with [margin] set.
  Style withMargin(EdgeInsets value) => copyWith(margin: value);

  /// A copy with [border] set. [Border.none] removes it.
  Style withBorder(Border value) => copyWith(border: value);

  /// A copy that shows or hides sides of its border. Sides that are left out
  /// stay as they are.
  ///
  /// It does not add a border: with [Border.none] nothing shows.
  ///
  /// ```dart
  /// style.withBorderSides(showBottom: false)
  /// ```
  Style withBorderSides({
    bool? showTop,
    bool? showRight,
    bool? showBottom,
    bool? showLeft,
  }) =>
      copyWith(
        border: border.copyWith(
          showTop: showTop,
          showRight: showRight,
          showBottom: showBottom,
          showLeft: showLeft,
        ),
      );

  /// A copy with [borderForeground] set. An [adaptiveBorderForeground] or
  /// [borderForegroundComplete] of the style still wins over it.
  Style withBorderForeground(RgbColor value) =>
      copyWith(borderForeground: value);

  /// A copy with [borderForegroundComplete] set, which wins over the other
  /// border colours.
  Style withBorderForegroundComplete(CompleteColor value) =>
      copyWith(borderForegroundComplete: value);

  /// A copy with [adaptiveBorderForeground] set. A [borderForegroundComplete]
  /// of the style still wins over it.
  Style withAdaptiveBorderForeground(AdaptiveColor value) =>
      copyWith(adaptiveBorderForeground: value);

  /// A copy with [borderBackground] set.
  Style withBorderBackground(RgbColor value) =>
      copyWith(borderBackground: value);

  /// A copy with [marginBackground] set.
  Style withMarginBackground(RgbColor value) =>
      copyWith(marginBackground: value);

  /// A copy with [borderTitle] and [borderTitleAlignment] set. Without
  /// [alignment] the title goes to the left, whatever the style had.
  Style withBorderTitle(String title, {Align alignment = Align.left}) =>
      copyWith(borderTitle: title, borderTitleAlignment: alignment);

  /// Sets [width], or removes it when [value] is null.
  Style withWidth(int? value) =>
      value == null ? _copyWithNull('width') : copyWith(width: value);

  /// Sets [height], or removes it when [value] is null.
  Style withHeight(int? value) =>
      value == null ? _copyWithNull('height') : copyWith(height: value);

  /// Sets [maxWidth], or removes it when [value] is null.
  Style withMaxWidth(int? value) =>
      value == null ? _copyWithNull('maxWidth') : copyWith(maxWidth: value);

  /// Sets [maxHeight], or removes it when [value] is null.
  Style withMaxHeight(int? value) =>
      value == null ? _copyWithNull('maxHeight') : copyWith(maxHeight: value);

  /// A copy with [align] set.
  Style withAlign(Align value) => copyWith(align: value);

  /// A copy with [alignVertical] set.
  Style withAlignVertical(AlignVertical value) =>
      copyWith(alignVertical: value);

  /// A copy with [inline] set.
  Style withInline(bool value) => copyWith(inline: value);

  /// A copy with [wordWrap] set.
  Style withWordWrap(bool value) => copyWith(wordWrap: value);

  /// A copy with [tabWidth] set.
  Style withTabWidth(int value) => copyWith(tabWidth: value);

  /// Sets [profile], or removes it when [value] is null, so that
  /// [defaultProfile] applies.
  Style withProfile(ColorProfile? value) =>
      value == null ? _copyWithNull('profile') : copyWith(profile: value);

  /// A copy with [adaptiveForeground] set. A [foregroundComplete] of the style
  /// still wins over it.
  Style withAdaptiveForeground(AdaptiveColor value) =>
      copyWith(adaptiveForeground: value);

  /// A copy with [adaptiveBackground] set. A [backgroundComplete] of the style
  /// still wins over it.
  Style withAdaptiveBackground(AdaptiveColor value) =>
      copyWith(adaptiveBackground: value);

  /// Sets [transform], or removes it when [fn] is null.
  Style withTransform(String Function(String)? fn) =>
      fn == null ? _copyWithNull('transform') : copyWith(transform: fn);

  /// A copy whose text links to [url], with [params] as the [hyperlinkParams].
  /// An empty [url] removes the link.
  Style withHyperlink(String url, {String params = ''}) =>
      copyWith(hyperlinkUrl: url, hyperlinkParams: params);

  // Unset helpers (set nullable booleans back to null for inheritance)
  /// A copy with [isBold] null, so that [inherit] can set it.
  Style unsetBold() => _copyWithNull('isBold');

  /// A copy with [isDim] null, so that [inherit] can set it.
  Style unsetDim() => _copyWithNull('isDim');

  /// A copy with [isItalic] null, so that [inherit] can set it.
  Style unsetItalic() => _copyWithNull('isItalic');

  /// A copy with [isUnderline] and [underlineStyle] null, so that [inherit] can
  /// set them.
  Style unsetUnderline() => _copyWithNull('isUnderline');

  /// A copy with [isStrikethrough] null, so that [inherit] can set it.
  Style unsetStrikethrough() => _copyWithNull('isStrikethrough');

  /// A copy with [isReverse] null, so that [inherit] can set it.
  Style unsetReverse() => _copyWithNull('isReverse');

  /// A copy with [isBlink] null, so that [inherit] can set it.
  Style unsetBlink() => _copyWithNull('isBlink');

  /// A copy with [isOverline] null, so that [inherit] can set it.
  Style unsetOverline() => _copyWithNull('isOverline');

  Style _copyWithNull(String field) {
    return Style(
      foreground256: foreground256,
      background256: background256,
      foregroundRgb: foregroundRgb,
      backgroundRgb: backgroundRgb,
      foregroundComplete: foregroundComplete,
      backgroundComplete: backgroundComplete,
      adaptiveForeground: adaptiveForeground,
      adaptiveBackground: adaptiveBackground,
      isBold: field == 'isBold' ? null : isBold,
      isDim: field == 'isDim' ? null : isDim,
      isItalic: field == 'isItalic' ? null : isItalic,
      isUnderline: field == 'isUnderline' ? null : isUnderline,
      underlineStyle: field == 'isUnderline' ? null : underlineStyle,
      underlineColor: underlineColor,
      isStrikethrough: field == 'isStrikethrough' ? null : isStrikethrough,
      isReverse: field == 'isReverse' ? null : isReverse,
      isBlink: field == 'isBlink' ? null : isBlink,
      isOverline: field == 'isOverline' ? null : isOverline,
      underlineSpaces: underlineSpaces,
      strikethroughSpaces: strikethroughSpaces,
      padding: padding,
      margin: margin,
      border: border,
      borderForeground: borderForeground,
      borderForegroundComplete: borderForegroundComplete,
      adaptiveBorderForeground: adaptiveBorderForeground,
      borderBackground: borderBackground,
      marginBackground: marginBackground,
      borderTitle: borderTitle,
      borderTitleAlignment: borderTitleAlignment,
      width: field == 'width' ? null : width,
      height: field == 'height' ? null : height,
      maxWidth: field == 'maxWidth' ? null : maxWidth,
      maxHeight: field == 'maxHeight' ? null : maxHeight,
      align: align,
      alignVertical: alignVertical,
      inline: inline,
      wordWrap: wordWrap,
      tabWidth: tabWidth,
      profile: field == 'profile' ? null : profile,
      transform: field == 'transform' ? null : transform,
      hyperlinkUrl: hyperlinkUrl,
      hyperlinkParams: hyperlinkParams,
    );
  }

  /// A copy with the given values changed.
  ///
  /// A parameter that is null or left out keeps its value, so nothing can be
  /// removed this way. [withWidth], [withHeight], [withMaxWidth],
  /// [withMaxHeight], [withProfile] and [withTransform] take null to remove a
  /// value, and [unsetBold] and its siblings remove an attribute. Colours
  /// cannot be removed: start from a style without them.
  ///
  /// A new colour does not replace one of a kind that wins over it (see
  /// [Style]). When this style already has another colour in that slot and a
  /// new one is given without a new complete colour, a
  /// [Style.foregroundComplete], [Style.backgroundComplete] or
  /// [Style.borderForegroundComplete] with only a [CompleteColor.ansi] value is
  /// dropped.
  Style copyWith({
    int? foreground256,
    int? background256,
    RgbColor? foregroundRgb,
    RgbColor? backgroundRgb,
    CompleteColor? foregroundComplete,
    CompleteColor? backgroundComplete,
    AdaptiveColor? adaptiveForeground,
    AdaptiveColor? adaptiveBackground,
    bool? isBold,
    bool? isDim,
    bool? isItalic,
    bool? isUnderline,
    UnderlineStyle? underlineStyle,
    RgbColor? underlineColor,
    bool? isStrikethrough,
    bool? isReverse,
    bool? isBlink,
    bool? isOverline,
    bool? underlineSpaces,
    bool? strikethroughSpaces,
    EdgeInsets? padding,
    EdgeInsets? margin,
    Border? border,
    RgbColor? borderForeground,
    CompleteColor? borderForegroundComplete,
    AdaptiveColor? adaptiveBorderForeground,
    RgbColor? borderBackground,
    RgbColor? marginBackground,
    String? borderTitle,
    Align? borderTitleAlignment,
    int? width,
    int? height,
    int? maxWidth,
    int? maxHeight,
    Align? align,
    AlignVertical? alignVertical,
    bool? inline,
    bool? wordWrap,
    int? tabWidth,
    ColorProfile? profile,
    String Function(String)? transform,
    String? hyperlinkUrl,
    String? hyperlinkParams,
  }) {
    return Style(
      foreground256: foreground256 ?? this.foreground256,
      background256: background256 ?? this.background256,
      foregroundRgb: foregroundRgb ?? this.foregroundRgb,
      backgroundRgb: backgroundRgb ?? this.backgroundRgb,
      foregroundComplete: foregroundComplete ??
          _slotAfter(
            this.foregroundComplete,
            old: this.foregroundRgb ??
                this.foreground256 ??
                this.adaptiveForeground,
            next: foregroundRgb ?? foreground256 ?? adaptiveForeground,
          ),
      backgroundComplete: backgroundComplete ??
          _slotAfter(
            this.backgroundComplete,
            old: this.backgroundRgb ??
                this.background256 ??
                this.adaptiveBackground,
            next: backgroundRgb ?? background256 ?? adaptiveBackground,
          ),
      adaptiveForeground: adaptiveForeground ?? this.adaptiveForeground,
      adaptiveBackground: adaptiveBackground ?? this.adaptiveBackground,
      isBold: isBold ?? this.isBold,
      isDim: isDim ?? this.isDim,
      isItalic: isItalic ?? this.isItalic,
      isUnderline: isUnderline ?? this.isUnderline,
      underlineStyle: underlineStyle ?? this.underlineStyle,
      underlineColor: underlineColor ?? this.underlineColor,
      isStrikethrough: isStrikethrough ?? this.isStrikethrough,
      isReverse: isReverse ?? this.isReverse,
      isBlink: isBlink ?? this.isBlink,
      isOverline: isOverline ?? this.isOverline,
      underlineSpaces: underlineSpaces ?? this.underlineSpaces,
      strikethroughSpaces: strikethroughSpaces ?? this.strikethroughSpaces,
      padding: padding ?? this.padding,
      margin: margin ?? this.margin,
      border: border ?? this.border,
      borderForeground: borderForeground ?? this.borderForeground,
      borderForegroundComplete: borderForegroundComplete ??
          _slotAfter(
            this.borderForegroundComplete,
            old: this.borderForeground ?? this.adaptiveBorderForeground,
            next: borderForeground ?? adaptiveBorderForeground,
          ),
      adaptiveBorderForeground:
          adaptiveBorderForeground ?? this.adaptiveBorderForeground,
      borderBackground: borderBackground ?? this.borderBackground,
      marginBackground: marginBackground ?? this.marginBackground,
      borderTitle: borderTitle ?? this.borderTitle,
      borderTitleAlignment: borderTitleAlignment ?? this.borderTitleAlignment,
      width: width ?? this.width,
      height: height ?? this.height,
      maxWidth: maxWidth ?? this.maxWidth,
      maxHeight: maxHeight ?? this.maxHeight,
      align: align ?? this.align,
      alignVertical: alignVertical ?? this.alignVertical,
      inline: inline ?? this.inline,
      wordWrap: wordWrap ?? this.wordWrap,
      tabWidth: tabWidth ?? this.tabWidth,
      profile: profile ?? this.profile,
      transform: transform ?? this.transform,
      hyperlinkUrl: hyperlinkUrl ?? this.hyperlinkUrl,
      hyperlinkParams: hyperlinkParams ?? this.hyperlinkParams,
    );
  }

  /// [complete], or null when it is only the 16-colour slot of the colour
  /// [old], which [next] replaces.
  static CompleteColor? _slotAfter(
    CompleteColor? complete, {
    required Object? old,
    required Object? next,
  }) {
    final isOnlySlot = complete != null &&
        complete.ansi != null &&
        complete.trueColor == null &&
        complete.ansi256 == null;
    return isOnlySlot && old != null && next != null ? null : complete;
  }

  /// A copy that takes from [parent] what this style does not set.
  ///
  /// Values of this style win, also when they are `false`.
  ///
  /// - The text colour counts as one property, however it is set: a style with
  ///   any text colour takes none from [parent], even when a [CompleteColor]
  ///   has no value for the terminal. The background and the border colour work
  ///   the same.
  /// - Never taken from [parent]: [padding], [margin], [border], [align],
  ///   [alignVertical], [inline], [wordWrap], [tabWidth], [underlineSpaces] and
  ///   [strikethroughSpaces]. They always have a value here.
  /// - A [width] of [parent] wins over a [maxWidth] of this style, because the
  ///   result has both and [width] goes first. The same is true for [height]
  ///   and [maxHeight].
  /// - A [borderTitle] is taken without its alignment: the
  ///   [borderTitleAlignment] of this style applies.
  /// - [hyperlinkParams] belong to [hyperlinkUrl]: when [hyperlinkUrl] is null,
  ///   both come from [parent] and parameters set here are lost. An empty URL
  ///   blocks inheriting both.
  Style inherit(Style parent) {
    final hasForeground = foreground256 != null ||
        foregroundRgb != null ||
        foregroundComplete != null ||
        adaptiveForeground != null;
    final hasBackground = background256 != null ||
        backgroundRgb != null ||
        backgroundComplete != null ||
        adaptiveBackground != null;
    final hasBorderForeground = borderForeground != null ||
        borderForegroundComplete != null ||
        adaptiveBorderForeground != null;
    final text = hasForeground ? this : parent;
    final back = hasBackground ? this : parent;
    final edge = hasBorderForeground ? this : parent;
    return Style(
      foreground256: text.foreground256,
      background256: back.background256,
      foregroundRgb: text.foregroundRgb,
      backgroundRgb: back.backgroundRgb,
      foregroundComplete: text.foregroundComplete,
      backgroundComplete: back.backgroundComplete,
      adaptiveForeground: text.adaptiveForeground,
      adaptiveBackground: back.adaptiveBackground,
      isBold: isBold ?? parent.isBold,
      isDim: isDim ?? parent.isDim,
      isItalic: isItalic ?? parent.isItalic,
      isUnderline: isUnderline ?? parent.isUnderline,
      underlineStyle: underlineStyle ??
          (isUnderline == null
              ? parent.underlineStyle
              : (isUnderline! ? UnderlineStyle.single : UnderlineStyle.none)),
      underlineColor: underlineColor ?? parent.underlineColor,
      isStrikethrough: isStrikethrough ?? parent.isStrikethrough,
      isReverse: isReverse ?? parent.isReverse,
      isBlink: isBlink ?? parent.isBlink,
      isOverline: isOverline ?? parent.isOverline,
      underlineSpaces: underlineSpaces,
      strikethroughSpaces: strikethroughSpaces,
      padding: padding,
      margin: margin,
      border: border,
      borderForeground: edge.borderForeground,
      borderForegroundComplete: edge.borderForegroundComplete,
      adaptiveBorderForeground: edge.adaptiveBorderForeground,
      borderBackground: borderBackground ?? parent.borderBackground,
      marginBackground: marginBackground ?? parent.marginBackground,
      borderTitle: borderTitle.isNotEmpty ? borderTitle : parent.borderTitle,
      borderTitleAlignment: borderTitleAlignment,
      width: width ?? parent.width,
      height: height ?? parent.height,
      maxWidth: maxWidth ?? parent.maxWidth,
      maxHeight: maxHeight ?? parent.maxHeight,
      align: align,
      alignVertical: alignVertical,
      inline: inline,
      wordWrap: wordWrap,
      tabWidth: tabWidth,
      profile: profile ?? parent.profile,
      transform: transform ?? parent.transform,
      hyperlinkUrl: hyperlinkUrl ?? parent.hyperlinkUrl,
      hyperlinkParams:
          hyperlinkUrl != null ? hyperlinkParams : parent.hyperlinkParams,
    );
  }

  /// Returns [value] with the colours, size, border and margin of this style.
  ///
  /// The steps are: tabs become spaces, [wordWrap] wraps long lines, then come
  /// padding, width cutting and alignment, height, border, margin, colours and
  /// [transform]. Every line of the result has its own codes, so it can be
  /// placed next to other text.
  ///
  /// [value] can have ANSI codes of its own. It cannot throw for any size, also
  /// not for a negative one.
  String render(String value) {
    // Expand tab characters before any other processing.
    final expanded = tabWidth > 0 && value.contains('\t')
        ? value.replaceAll('\t', ' ' * tabWidth)
        : value;
    String result;
    if (inline) {
      // Inline mode: single line, no top/bottom padding or border
      final singleLine = expanded.replaceAll('\n', ' ');
      result = _wrapAnsi(singleLine);
    } else {
      final lines = expanded.split('\n');
      final wrapped = _applyWordWrap(lines);
      // Word wrap closes every line it returns.
      final isWrapped = !identical(wrapped, lines);
      final padded = _applyPadding(wrapped);
      final sized = _applyWidth(padded, isWrapped);
      final constrained = _applyHeight(sized);
      final closed = isWrapped ? constrained : _closeLinesInFrame(constrained);
      final withBorder =
          _applyBorder(closed, closed.isEmpty ? _widestLine(sized) : 0);
      final withMargin = _applyMargin(withBorder);
      final joined = withMargin.join('\n');
      // Closed lines stay closed, unless the title or a border character opens
      // a style.
      final isClosed = (isWrapped || !identical(closed, constrained)) &&
          borderTitle.isEmpty &&
          !border._hasEscape;
      result = _wrapAnsi(
          isClosed ? joined : balanceAnsiState(joined, limitStyles: true));
    }
    return transform != null ? transform!(result) : result;
  }

  // ── Internal pipeline ─────────────────────────────────────────────────────

  /// If [wordWrap] is true, expand lines that exceed the target width. A style
  /// that spans lines is closed on each, so it does not run into the padding.
  List<String> _applyWordWrap(List<String> lines) {
    if (!wordWrap) return lines;
    final targetWidth = width ?? maxWidth;
    if (targetWidth == null) return lines;
    final padding = _nonNegative(this.padding);
    final innerWidth = targetWidth - padding.left - padding.right;
    if (innerWidth <= 0) return lines;
    return _closeLines(
      lines.expand((line) => _wordWrapLine(line, innerWidth)).toList(),
    );
  }

  static EdgeInsets _nonNegative(EdgeInsets insets) => EdgeInsets.only(
        top: insets.top < 0 ? 0 : insets.top,
        right: insets.right < 0 ? 0 : insets.right,
        bottom: insets.bottom < 0 ? 0 : insets.bottom,
        left: insets.left < 0 ? 0 : insets.left,
      );

  List<String> _applyPadding(List<String> lines) {
    final padding = _nonNegative(this.padding);
    final maxW = lines.fold<int>(
      0,
      (m, line) {
        final w = _visibleWidth(line);
        return w > m ? w : m;
      },
    );
    final innerWidth = maxW + padding.left + padding.right;

    final out = <String>[];
    for (var i = 0; i < padding.top; i++) {
      out.add(' ' * innerWidth);
    }
    for (final line in lines) {
      final vis = _visibleWidth(line);
      final padRight = maxW - vis;
      out.add(
          '${' ' * padding.left}$line${' ' * padRight}${' ' * padding.right}');
    }
    for (var i = 0; i < padding.bottom; i++) {
      out.add(' ' * innerWidth);
    }
    return out;
  }

  static int _widestLine(List<String> lines) => lines.fold<int>(0, (m, line) {
        final w = _visibleWidth(line);
        return w > m ? w : m;
      });

  List<String> _applyWidth(List<String> lines, bool isWrapped) {
    var result = lines;

    // Width constraint
    final targetWidth = width ?? maxWidth;
    if (targetWidth != null) {
      // wordWrap was already applied before padding; here just truncate
      result = isWrapped
          ? _cutClosedLines(result, targetWidth)
          : _cutLines(result, targetWidth);
    }

    // Alignment (horizontal) applied to target width
    if (align != Align.left && result.isNotEmpty) {
      final effectiveWidth = width ??
          (result.fold<int>(
            0,
            (m, l) {
              final w = _visibleWidth(l);
              return w > m ? w : m;
            },
          ));
      result = result
          .map((line) => _alignLine(line, effectiveWidth, align))
          .toList();
    } else if (width != null) {
      // Left-align: pad to width
      result = result.map((line) {
        final vis = _visibleWidth(line);
        if (vis < width!) {
          return line + ' ' * (width! - vis);
        }
        return line;
      }).toList();
    }

    return result;
  }

  List<String> _applyHeight(List<String> lines) {
    var result = lines;
    var targetHeight = height ?? maxHeight;
    if (targetHeight != null) {
      if (targetHeight < 0) targetHeight = 0;
      if (result.length > targetHeight) {
        result = result.sublist(0, targetHeight);
      } else if (height != null && result.length < height!) {
        final deficit = height! - result.length;
        result = _distributeVerticalPadding(result, deficit, alignVertical);
      }
    }

    return result;
  }

  /// Cuts lines from [_closeLines] that are wider than [width], and keeps the
  /// outer colours that it opened again at their end, before any padding.
  List<String> _cutClosedLines(List<String> lines, int width) {
    final outerOpen = _outerOpen;
    return [
      for (final line in lines)
        if (_visibleWidth(line) <= width)
          line
        else if (outerOpen.isNotEmpty && line.trimRight().endsWith(outerOpen))
          '${_truncateVisible(line, width)}$outerOpen'
        else
          _truncateVisible(line, width),
    ];
  }

  /// Cuts the lines wider than [width]. A style that a cut closes, and the
  /// codes it drops, still count for the lines below.
  List<String> _cutLines(List<String> lines, int width) {
    if (width <= 0) return List.filled(lines.length, '');
    final tooWide = [for (final line in lines) _visibleWidth(line) > width];
    if (!tooWide.contains(true)) return lines;
    final outerOpen = _outerOpen;
    final state = AnsiStateTracker();
    final out = <String>[];
    var reopen = '';
    for (final (i, line) in lines.indexed) {
      if (tooWide[i]) {
        out.add('$reopen${_truncateVisible(line, width, state, outerOpen)}');
        _limitState(state);
        reopen = state.openSequence;
      } else {
        out.add('$reopen$line');
        reopen = '';
        _acceptLine(state, line);
        _limitState(state);
      }
    }
    return out;
  }

  /// Gives every line its own complete styling when a border or margin will go
  /// around it: their resets would end a style that spans lines, and that
  /// style would colour them.
  List<String> _closeLinesInFrame(List<String> lines) {
    final hasFrame = border.enabled ||
        marginBackground != null ||
        margin.top > 0 ||
        margin.right > 0 ||
        margin.bottom > 0 ||
        margin.left > 0;
    if (!hasFrame || !lines.any((line) => line.contains('\x1b'))) return lines;
    final widths = [for (final line in lines) _visibleWidth(line)];
    final maxW = widths.fold<int>(0, (m, w) => w > m ? w : m);
    // Without a border, a margin background fills short lines itself.
    final padsLines = border.enabled || marginBackground == null;
    return _closeLines([
      for (final (i, line) in lines.indexed)
        padsLines ? '$line${' ' * (maxW - widths[i])}' : line,
    ]);
  }

  /// The codes that open the colours and attributes of this [Style].
  String get _outerOpen =>
      copyWith(hyperlinkUrl: '')._wrapAnsi('\x00').split('\x00').first;

  /// Closes the styles still open at the end of each line and opens them again
  /// on the next. The colours of this [Style] are opened again after each
  /// closed line, for the cells on its right.
  List<String> _closeLines(List<String> lines) {
    if (!lines.any((line) => line.contains('\x1b'))) return lines;
    final outerOpen = _outerOpen;
    final state = AnsiStateTracker();
    final out = <String>[];
    for (final line in lines) {
      final reopen = state.openSequence;
      _acceptLine(state, line);
      final close = state.closeSequence;
      out.add('$reopen$line$close${close.isEmpty ? '' : outerOpen}');
      _limitState(state);
    }
    return out;
  }

  static void _acceptLine(AnsiStateTracker state, String line) {
    if (!line.contains('\x1b')) return;
    for (final token in tokenizeAnsi(line)) {
      if (token.isControl) state.accept(token.value);
    }
  }

  /// Keeps text that ends its colours with `ESC[39m` and never resets from
  /// opening every earlier colour on each line. Shorter ones stay as written.
  static void _limitState(AnsiStateTracker state) {
    if (state.sgrOpenSequence.length >= 256) {
      state.dropEndedStyles(keepEnds: true);
    }
  }

  static List<String> _distributeVerticalPadding(
    List<String> lines,
    int deficit,
    AlignVertical align,
  ) {
    switch (align) {
      case AlignVertical.top:
        return [...lines, ...List.filled(deficit, '')];
      case AlignVertical.bottom:
        return [...List.filled(deficit, ''), ...lines];
      case AlignVertical.middle:
        final top = deficit ~/ 2;
        final bottom = deficit - top;
        return [...List.filled(top, ''), ...lines, ...List.filled(bottom, '')];
    }
  }

  /// Draws the border around [lines]. Without any, as with a height of 0, its
  /// edges are [emptyWidth] wide.
  List<String> _applyBorder(List<String> lines, int emptyWidth) {
    if (!border.enabled) return lines;
    final maxW = lines.isEmpty ? emptyWidth : _widestLine(lines);
    final horizontal = border.horizontal * maxW;

    // The reset after a coloured border also ends the outer style, so that
    // starts again after it.
    final bOpen = _borderAnsiOpen();
    final outerOpen = _outerOpen;
    final bClose = bOpen.isEmpty ? '' : '$_sgrReset$outerOpen';

    // Build top edge with optional title
    final topEdge = borderTitle.isNotEmpty
        ? _buildBorderTitleEdge(maxW, outerOpen, bOpen)
        : horizontal;

    final out = <String>[];

    // Top border edge
    if (border.showTop) {
      final tl = border.showLeft ? border.topLeft : '';
      final tr = border.showRight ? border.topRight : '';
      out.add('$bOpen$tl$topEdge$tr$bClose');
    }

    // Content lines with optional side borders
    for (final line in lines) {
      final vis = _visibleWidth(line);
      final pad = maxW - vis;
      final left = border.showLeft ? '$bOpen${border.vertical}$bClose' : '';
      // A reset in the text ends the outer style too.
      final reopen = _endsOuterStyle(line, outerOpen) ? outerOpen : '';
      final right =
          border.showRight ? '$reopen$bOpen${border.vertical}$bClose' : '';
      out.add('$left$line${' ' * pad}$right');
    }

    // Bottom border edge
    if (border.showBottom) {
      final bl = border.showLeft ? border.bottomLeft : '';
      final br = border.showRight ? border.bottomRight : '';
      out.add('$bOpen$bl$horizontal$br$bClose');
    }

    return out;
  }

  static final _sgrCode = RegExp('\x1b\\[[0-9;:]*m');

  /// Whether the outer style is off at the end of [line]. Lines with codes are
  /// closed: either [outerOpen] follows the last one, or a reset ended all.
  static bool _endsOuterStyle(String line, String outerOpen) =>
      outerOpen.isNotEmpty &&
      line.contains(_sgrCode) &&
      !line.trimRight().endsWith(outerOpen);

  /// Build the top border edge string with the title embedded. The styles of
  /// the edge start again after a title whose own codes can end them.
  String _buildBorderTitleEdge(int innerWidth, String outerOpen, String bOpen) {
    // Title too long — truncate it
    final title = _truncateVisible(borderTitle, innerWidth);
    // A reset in the title also ends the border's colour, and what is left in
    // [state] after it is a style that the title keeps open.
    const mark = '\x1b[39m';
    final state = AnsiStateTracker();
    var hasReset = false;
    if (bOpen.isNotEmpty && title.contains('\x1b')) {
      for (final token in tokenizeAnsi(title)) {
        final code = token.value;
        if (token.isControl &&
            code.startsWith('\x1b[') &&
            _sgrCode.hasMatch(code)) {
          if (!hasReset) {
            state
              ..accept(_sgrReset)
              ..accept(mark);
          }
          state.accept(code);
          hasReset = hasReset || !state.sgrOpenSequence.startsWith(mark);
        }
      }
    }
    final close = hasReset && state.sgrOpenSequence.isNotEmpty ? _sgrReset : '';
    // Without a border colour, a title that leaves its style open gives it to
    // the edge.
    final isEnded = outerOpen.isEmpty
        ? hasReset
        : title.contains(_sgrCode) &&
            (bOpen.isNotEmpty || balanceAnsiState(title) == title);
    final reopen = isEnded ? '$close$outerOpen$bOpen' : '';
    final availableForDashes = innerWidth - _visibleWidth(title);
    if (availableForDashes <= 0) return '$title$reopen';
    final leftDashes = switch (borderTitleAlignment) {
      Align.left => 0,
      Align.center => availableForDashes ~/ 2,
      Align.right => availableForDashes,
    };
    final rightDashes = availableForDashes - leftDashes;
    return '${border.horizontal * leftDashes}$title$reopen${border.horizontal * rightDashes}';
  }

  /// Returns ANSI open sequence for border coloring, or empty string.
  String _borderAnsiOpen() {
    final p = profile ?? defaultProfile;
    final open = StringBuffer();
    final foreground = _resolveColor(
      explicitComplete: borderForegroundComplete,
      explicitRgb: borderForeground,
      adaptive: adaptiveBorderForeground,
      isBackground: false,
    );
    if (foreground != null) {
      open.write(_colorCode(foreground, foreground: true));
    }
    if (borderBackground case final c?) open.write(_rgbSgr(c, 48, p));
    return open.toString();
  }

  List<String> _applyMargin(List<String> lines) {
    final margin = _nonNegative(this.margin);
    final maxW = lines.fold<int>(
      0,
      (m, line) {
        final w = _visibleWidth(line);
        return w > m ? w : m;
      },
    );
    final out = <String>[];
    // Build the ANSI open/close sequences for the margin background, if any.
    String mOpen = '';
    String mClose = '';
    // Its reset ends the outer style, which starts again for the text and
    // border, and stays out of the right margin.
    String outerOpen = '';
    if (marginBackground case final c?) {
      mOpen = _rgbSgr(c, 48, profile ?? defaultProfile);
      if (mOpen.isNotEmpty) {
        mClose = '\x1b[0m';
        outerOpen = _outerOpen;
      }
    }
    final textClose = outerOpen.isEmpty ? '' : mClose;
    // Total row width including left+right margins
    final totalW = margin.left + maxW + margin.right;
    final blankRow = '$mOpen${' ' * totalW}$mClose';
    for (var i = 0; i < margin.top; i++) {
      out.add(blankRow);
    }
    for (final line in lines) {
      final vis = _visibleWidth(line);
      final pad = maxW - vis;
      final left = '$mOpen${' ' * margin.left}$mClose$outerOpen';
      final right = '$textClose$mOpen${' ' * pad}${' ' * margin.right}$mClose';
      out.add('$left$line$right');
    }
    for (var i = 0; i < margin.bottom; i++) {
      out.add(blankRow);
    }
    return out;
  }

  String _wrapAnsi(String value) {
    final open = StringBuffer();

    if (isBold ?? false) open.write('\x1b[1m');
    if (isDim ?? false) open.write('\x1b[2m');
    if (isItalic ?? false) open.write('\x1b[3m');
    final effectiveUnderline = underlineStyle ??
        ((isUnderline ?? false) ? UnderlineStyle.single : UnderlineStyle.none);
    final underlineCode = switch (effectiveUnderline) {
      UnderlineStyle.none => null,
      UnderlineStyle.single => '\x1b[4m',
      UnderlineStyle.double => '\x1b[4:2m',
      UnderlineStyle.curly => '\x1b[4:3m',
      UnderlineStyle.dotted => '\x1b[4:4m',
      UnderlineStyle.dashed => '\x1b[4:5m',
    };
    if (underlineCode != null) open.write(underlineCode);
    final underlineSgr = underlineColor == null
        ? ''
        : _rgbSgr(underlineColor!, 58, profile ?? defaultProfile);
    open.write(underlineSgr);
    if (isBlink ?? false) open.write('\x1b[5m');
    if (isReverse ?? false) open.write('\x1b[7m');
    if (isStrikethrough ?? false) open.write('\x1b[9m');
    if (isOverline ?? false) open.write('\x1b[53m');

    // Resolve effective foreground/background considering CompleteColor,
    // adaptive colors, and profile.
    final effectiveFg = _resolveColor(
      explicitComplete: foregroundComplete,
      explicit256: foreground256,
      explicitRgb: foregroundRgb,
      adaptive: adaptiveForeground,
      isBackground: false,
    );
    final effectiveBg = _resolveColor(
      explicitComplete: backgroundComplete,
      explicit256: background256,
      explicitRgb: backgroundRgb,
      adaptive: adaptiveBackground,
      isBackground: true,
    );

    if (effectiveFg != null) {
      open.write(_colorCode(effectiveFg, foreground: true));
    }
    if (effectiveBg != null) {
      open.write(_colorCode(effectiveBg, foreground: false));
    }

    final safeUrl = hyperlinkUrl == null || hyperlinkUrl!.isEmpty
        ? ''
        : sanitizeOscText(hyperlinkUrl!);
    final linkOpen = safeUrl.isEmpty
        ? ''
        : '\x1b]8;${sanitizeOscText(hyperlinkParams)};$safeUrl\x1b\\';
    const linkClose = '\x1b]8;;\x1b\\';
    if (open.isEmpty && linkOpen.isEmpty) return value;

    final sgrOpen = open.toString();
    final sgrClose = open.isEmpty
        ? ''
        : '${underlineSgr.isEmpty ? '' : '\x1b[59m'}$_sgrReset';
    final close = '$sgrClose${linkOpen.isEmpty ? '' : linkClose}';
    final reOpen = '$linkOpen$sgrOpen';
    final lineBreak = '$close\n$reOpen';

    final isStruck = isStrikethrough ?? false;
    final skipsUnderline = underlineCode != null && !underlineSpaces;
    final skipsStrike = isStruck && !strikethroughSpaces;
    if (skipsUnderline || skipsStrike) {
      // Spaces inside the escape sequences of [value] are not text.
      final linesOff =
          '${skipsUnderline ? '\x1b[24m' : ''}${skipsStrike ? '\x1b[29m' : ''}';
      final linesOn =
          '${skipsUnderline ? underlineCode : ''}${skipsStrike ? '\x1b[9m' : ''}';
      // Whether more of this style than those lines shows on a space.
      final showsOnSpaces = effectiveBg != null ||
          linkOpen.isNotEmpty ||
          (isReverse ?? false) ||
          (isOverline ?? false) ||
          (underlineCode != null && !skipsUnderline) ||
          (isStruck && !skipsStrike);
      final inner = AnsiStateTracker();
      var isLinkClosed = false;
      final out = StringBuffer(reOpen);
      for (final token in tokenizeAnsi(value)) {
        if (token.isControl) {
          inner.accept(token.value);
          out.write(token.value);
          if (token.value.startsWith('\x1b]8;')) {
            isLinkClosed = inner.hyperlinkOpenSequence.isEmpty;
          }
        } else if (token.value.startsWith(' ')) {
          if (!showsOnSpaces && inner.openSequence.isEmpty) {
            out.write('$close $reOpen${token.value.substring(1)}');
            continue;
          }
          // Only the lines stop, so that a background or link has no gaps. A
          // reset in [value] ended the outer style; it starts again here.
          _limitState(inner);
          final innerOpen = inner.sgrOpenSequence;
          out.write('$sgrOpen$innerOpen$linesOff${token.value}'
              '${isLinkClosed ? linkOpen : ''}$linesOn$innerOpen');
          isLinkClosed = false;
        } else {
          out.write(token.value.replaceAll('\n', lineBreak));
        }
      }
      return '$out$close';
    }

    return '$reOpen${value.replaceAll('\n', lineBreak)}$close';
  }

  /// Resolve a color, considering [CompleteColor], adaptive colors, and
  /// profile.
  _ResolvedColor? _resolveColor({
    CompleteColor? explicitComplete,
    int? explicit256,
    RgbColor? explicitRgb,
    AdaptiveColor? adaptive,
    required bool isBackground,
  }) {
    final activeProfile = profile ?? defaultProfile;
    if (activeProfile == ColorProfile.noColor) return null;

    // CompleteColor takes precedence: pick the value for this profile tier.
    if (explicitComplete != null) {
      switch (activeProfile) {
        case ColorProfile.noColor:
          return null;
        case ColorProfile.ansi:
          final ansi = explicitComplete.ansi;
          if (ansi != null) return _ResolvedColor.ansi16(ansi);
          // Fall through to rgb/256 downgrade
          break;
        case ColorProfile.ansi256:
          final idx = explicitComplete.ansi256;
          if (idx != null) return _ResolvedColor.ansi256(idx);
          break;
        case ColorProfile.trueColor:
          final rgb = explicitComplete.trueColor;
          if (rgb != null) return _ResolvedColor.rgb(rgb);
          break;
      }
    }

    RgbColor? rgb;
    int? idx256;

    if (adaptive != null) {
      final completeBackground = backgroundComplete;
      final completeIndex = activeProfile == ColorProfile.ansi
          ? completeBackground?.ansi
          : completeBackground?.ansi256;
      final completeRgb = activeProfile == ColorProfile.trueColor
          ? completeBackground?.trueColor
          : completeIndex == null
              ? null
              : _ansi256ToRgb(completeIndex);
      final bgRgb = completeRgb ??
          backgroundRgb ??
          (background256 != null ? _ansi256ToRgb(background256!) : null);
      final isDark =
          bgRgb == null ? hasDarkBackground : _isDarkBackground(bgRgb);
      rgb = isDark ? adaptive.dark : adaptive.light;
    } else if (explicitRgb != null) {
      rgb = explicitRgb;
    } else if (explicit256 != null) {
      idx256 = explicit256;
    }

    if (rgb == null && idx256 == null) return null;

    switch (activeProfile) {
      case ColorProfile.noColor:
        return null;
      case ColorProfile.ansi:
        final ansi16 = rgb != null
            ? _nearestAnsi16(rgb)
            : _nearestAnsi16(_ansi256ToRgb(idx256!));
        return _ResolvedColor.ansi16(ansi16);
      case ColorProfile.ansi256:
        if (idx256 != null) return _ResolvedColor.ansi256(idx256);
        return _ResolvedColor.ansi256(_nearestAnsi256(rgb!));
      case ColorProfile.trueColor:
        if (rgb != null) return _ResolvedColor.rgb(rgb);
        if (idx256 != null) return _ResolvedColor.ansi256(idx256);
        return null;
    }
  }

  String _colorCode(_ResolvedColor color, {required bool foreground}) {
    final base = foreground ? 38 : 48;
    return switch (color.type) {
      _ColorType.ansi16 => _ansi16Code(color.value, foreground: foreground),
      _ColorType.ansi256 => '\x1b[$base;5;${color.value}m',
      _ColorType.rgb => '\x1b[$base;2;${color.r};${color.g};${color.b}m',
    };
  }

  static String _ansi16Code(int index, {required bool foreground}) {
    if (index < 8) {
      return foreground ? '\x1b[${30 + index}m' : '\x1b[${40 + index}m';
    } else {
      return foreground
          ? '\x1b[${90 + index - 8}m'
          : '\x1b[${100 + index - 8}m';
    }
  }
}

// ── Word wrap helpers ──────────────────────────────────────────────────────────

/// Wrap [line] to fit within [maxWidth] visible columns.
/// Returns one or more lines.
List<String> _wordWrapLine(String line, int maxWidth) {
  if (_visibleWidth(line) <= maxWidth) return [line];
  final result = <String>[];
  var current = <AnsiToken>[];
  var currentWidth = 0;
  int? lastSpace;

  void emit(List<AnsiToken> tokens) {
    result.add(tokens.map((token) => token.value).join());
  }

  void recalculate() {
    currentWidth = 0;
    lastSpace = null;
    for (var index = 0; index < current.length; index++) {
      currentWidth += current[index].width;
      if (current[index].isSpace) lastSpace = index;
    }
  }

  for (final token in tokenizeAnsi(line)) {
    current.add(token);
    currentWidth += token.width;
    if (token.isSpace) lastSpace = current.length - 1;
    if (token.isControl) continue;

    // The rest after a break at a space can still be too wide.
    while (currentWidth > maxWidth) {
      if (lastSpace case final breakAt?) {
        emit(current.sublist(0, breakAt));
        current = current.sublist(breakAt + 1);
      } else {
        final overflow = current.removeLast();
        if (!current.any((item) => item.width > 0)) {
          current.add(overflow); // Too wide for any line.
          break;
        }
        emit(current);
        current = [overflow];
      }
      recalculate();
    }
  }

  if (result.isNotEmpty && current.every((token) => token.isControl)) {
    // Codes after the last break style nothing; a line of their own would show
    // as an extra blank row.
    result.last += current.map((token) => token.value).join();
  } else if (current.isNotEmpty) {
    emit(current);
  }
  return result.isEmpty ? [''] : result;
}

// ── Color resolution helpers ──────────────────────────────────────────────────

enum _ColorType { ansi16, ansi256, rgb }

final class _ResolvedColor {
  const _ResolvedColor.ansi16(this.value)
      : type = _ColorType.ansi16,
        r = 0,
        g = 0,
        b = 0;
  const _ResolvedColor.ansi256(this.value)
      : type = _ColorType.ansi256,
        r = 0,
        g = 0,
        b = 0;
  _ResolvedColor.rgb(RgbColor c)
      : type = _ColorType.rgb,
        value = 0,
        r = c.r,
        g = c.g,
        b = c.b;

  final _ColorType type;
  final int value;
  final int r, g, b;
}

/// The SGR that sets [c] for [base] (38 foreground, 48 background, 58
/// underline) under [profile], or '' for [ColorProfile.noColor].
String _rgbSgr(RgbColor c, int base, ColorProfile profile) {
  switch (profile) {
    case ColorProfile.trueColor:
      return '\x1b[$base;2;${c.r};${c.g};${c.b}m';
    case ColorProfile.ansi256:
      return '\x1b[$base;5;${_nearestAnsi256(c)}m';
    case ColorProfile.ansi:
      final index = _nearestAnsi16(c);
      // Underline colour has no 16-colour SGR; its 256 form covers 0-15.
      if (base == 58) return '\x1b[58;5;${index}m';
      return Style._ansi16Code(index, foreground: base == 38);
    case ColorProfile.noColor:
      return '';
  }
}

bool _isDarkBackground(RgbColor c) {
  final lum = 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b;
  return lum < 128;
}

/// Map a 256-color index to approximate RGB.
RgbColor _ansi256ToRgb(int idx) {
  if (idx < 16) {
    const colors = [
      RgbColor(0, 0, 0),
      RgbColor(128, 0, 0),
      RgbColor(0, 128, 0),
      RgbColor(128, 128, 0),
      RgbColor(0, 0, 128),
      RgbColor(128, 0, 128),
      RgbColor(0, 128, 128),
      RgbColor(192, 192, 192),
      RgbColor(128, 128, 128),
      RgbColor(255, 0, 0),
      RgbColor(0, 255, 0),
      RgbColor(255, 255, 0),
      RgbColor(0, 0, 255),
      RgbColor(255, 0, 255),
      RgbColor(0, 255, 255),
      RgbColor(255, 255, 255),
    ];
    return colors[idx];
  } else if (idx < 232) {
    final i = idx - 16;
    final r = (i ~/ 36) % 6;
    final g = (i ~/ 6) % 6;
    final b = i % 6;
    int scale(int v) => v == 0 ? 0 : 55 + v * 40;
    return RgbColor(scale(r), scale(g), scale(b));
  } else {
    final v = 8 + (idx - 232) * 10;
    return RgbColor(v, v, v);
  }
}

/// The nearest of the 16 colours. Only a colour with no channel above 64
/// becomes black, so a grey line stays visible on a black background.
int _nearestAnsi16(RgbColor rgb) {
  const palette = [
    RgbColor(0, 0, 0),
    RgbColor(128, 0, 0),
    RgbColor(0, 128, 0),
    RgbColor(128, 128, 0),
    RgbColor(0, 0, 128),
    RgbColor(128, 0, 128),
    RgbColor(0, 128, 128),
    RgbColor(192, 192, 192),
    RgbColor(128, 128, 128),
    RgbColor(255, 0, 0),
    RgbColor(0, 255, 0),
    RgbColor(255, 255, 0),
    RgbColor(0, 0, 255),
    RgbColor(255, 0, 255),
    RgbColor(0, 255, 255),
    RgbColor(255, 255, 255),
  ];
  var best = 0;
  var bestDist = _colorDist(rgb, palette[0]);
  for (var i = 1; i < palette.length; i++) {
    final d = _colorDist(rgb, palette[i]);
    if (d < bestDist) {
      bestDist = d;
      best = i;
    }
  }
  return best;
}

/// The nearest of the 256 colours, without the first 16: terminal colour
/// schemes change those.
int _nearestAnsi256(RgbColor rgb) {
  var best = 16;
  var bestDist = double.infinity;
  for (var i = 16; i < 256; i++) {
    final c = _ansi256Palette[i];
    final d = _colorDist(rgb, c);
    if (d < bestDist) {
      bestDist = d;
      best = i;
    }
  }
  return best;
}

final _ansi256Palette = List<RgbColor>.generate(
  256,
  _ansi256ToRgb,
  growable: false,
);

double _colorDist(RgbColor a, RgbColor b) {
  final dr = (a.r - b.r).toDouble();
  final dg = (a.g - b.g).toDouble();
  final db = (a.b - b.b).toDouble();
  return dr * dr + dg * dg + db * db;
}

// ── Color utility functions ────────────────────────────────────────────────────

/// Mixes [c] with white. An [amount] of 0 gives [c] and 1 gives white; it is
/// clamped to 0 to 1.
RgbColor lighten(RgbColor c, double amount) {
  final t = amount.clamp(0.0, 1.0);
  return RgbColor(
    (c.r + (255 - c.r) * t).round().clamp(0, 255),
    (c.g + (255 - c.g) * t).round().clamp(0, 255),
    (c.b + (255 - c.b) * t).round().clamp(0, 255),
  );
}

/// Mixes [c] with black. An [amount] of 0 gives [c] and 1 gives black; it is
/// clamped to 0 to 1.
RgbColor darken(RgbColor c, double amount) {
  final t = amount.clamp(0.0, 1.0);
  return RgbColor(
    (c.r * (1 - t)).round().clamp(0, 255),
    (c.g * (1 - t)).round().clamp(0, 255),
    (c.b * (1 - t)).round().clamp(0, 255),
  );
}

/// Mixes [a] and [b]. A [t] of 0 gives [a] and 1 gives [b]; it is clamped to 0
/// to 1.
RgbColor blend(RgbColor a, RgbColor b, double t) {
  final s = t.clamp(0.0, 1.0);
  return RgbColor(
    (a.r + (b.r - a.r) * s).round().clamp(0, 255),
    (a.g + (b.g - a.g) * s).round().clamp(0, 255),
    (a.b + (b.b - a.b) * s).round().clamp(0, 255),
  );
}

// ── Width helpers ─────────────────────────────────────────────────────────────

/// Returns [s] without its ANSI escape sequences: colours, links and cursor
/// moves.
String stripAnsi(String s) {
  return stripAnsiSequences(s);
}

/// How many columns [s] takes in the terminal. Use it instead of `length` to
/// line things up.
///
/// ANSI codes take none, wide characters such as CJK and most emoji take two,
/// and combining marks add none (spacing marks and joined letters in scripts
/// such as Devanagari add a cell each). It is for one line: a line break counts
/// as nothing, so the lines of a longer text are added up.
int getWidth(String s) => _visibleWidth(s);

/// How many rows [s] takes: the number of line breaks plus 1. An empty string
/// has one row.
int getHeight(String s) => s.split('\n').length;

/// Keeps the first [maxWidth] columns of [s] and cuts the rest, without an
/// ellipsis.
///
/// ANSI codes are kept, and styles that are open at the cut are closed. A wide
/// character that fits only in part is left out. Returns [s] itself when it
/// fits; otherwise returns an empty string when [maxWidth] is not positive. Use
/// it for one line at a time.
String truncate(String s, int maxWidth) => _truncateVisible(s, maxWidth);

/// Keeps the last [maxWidth] columns of [s] and cuts the start.
///
/// Styles that are open at the cut start again for the text that is kept. A
/// wide character that fits only in part is left out. Returns [s] itself when
/// it fits. Use it for one line at a time.
String truncateLeft(String s, int maxWidth) {
  final totalWidth = _visibleWidth(s);
  if (totalWidth <= maxWidth) return s;
  final tokens = tokenizeAnsi(s);
  // A code inside a grapheme can make the parts wider than the whole.
  final partsWidth = tokens.fold<int>(0, (w, token) => w + token.width);
  final dropWidth = (partsWidth > totalWidth ? partsWidth : totalWidth) -
      maxWidth.clamp(0, totalWidth);
  final state = AnsiStateTracker();
  final kept = StringBuffer();
  var dropped = 0;
  var keeping = false;
  for (final token in tokens) {
    if (token.isControl) {
      state.accept(token.value);
      if (keeping) kept.write(token.value);
      continue;
    }
    // One that only partly fits is dropped whole.
    if (!keeping && (dropped < dropWidth || token.width == 0)) {
      dropped += token.width;
      continue;
    }
    if (!keeping) {
      keeping = true;
      kept.write(state.openSequence);
    }
    kept.write(token.value);
  }
  return balanceAnsiState(kept.toString(), limitStyles: true);
}

/// Visible display width of [s] (number of printable columns after stripping
/// ANSI). Handles double-width characters (CJK, full-width, emoji).
int _visibleWidth(String s) {
  return textWidth(stripAnsi(s));
}

/// Truncate [s] to at most [maxWidth] visible columns, preserving ANSI codes.
///
/// [state] holds the styles open before [s], and then those open after all of
/// it, including the part cut off. [outerOpen] follows the cut when that closes
/// only styles from before [s], so that they do not end the outer style too.
String _truncateVisible(
  String s,
  int maxWidth, [
  AnsiStateTracker? state,
  String outerOpen = '',
]) {
  if (_visibleWidth(s) <= maxWidth) return s;
  if (maxWidth <= 0) return '';
  var currentWidth = 0;
  final b = StringBuffer();
  final open = state ?? AnsiStateTracker();
  final before = open.sgrOpenSequence;
  var isCut = false;
  for (final token in tokenizeAnsi(s)) {
    if (token.isControl) {
      if (!isCut) b.write(token.value);
      open.accept(token.value);
      continue;
    }
    if (isCut) continue;
    if (currentWidth + token.width > maxWidth) {
      b.write(open.closeSequence);
      if (before.isNotEmpty && open.sgrOpenSequence == before) {
        b.write(outerOpen);
      }
      isCut = true;
      if (state == null) break;
      continue;
    }
    b.write(token.value);
    currentWidth += token.width;
  }
  // A code inside a grapheme can make the parts narrower than the whole.
  if (!isCut) b.write(open.closeSequence);
  return b.toString();
}

/// Align [line] within [maxWidth] according to [align].
String _alignLine(String line, int maxWidth, Align align) {
  final vis = _visibleWidth(line);
  if (vis >= maxWidth) return line;
  final pad = maxWidth - vis;
  return switch (align) {
    Align.left => '$line${' ' * pad}',
    Align.right => '${' ' * pad}$line',
    Align.center => '${' ' * (pad ~/ 2)}$line${' ' * (pad - pad ~/ 2)}',
  };
}

// ── Join / Place functions ────────────────────────────────────────────────────

/// Puts [blocks] side by side, without a gap.
///
/// [alignment] places the shorter blocks: at the top, in the middle or at the
/// bottom of the tallest one. When there are two or more blocks, each block is
/// filled with spaces to its own width, so the columns line up. Returns an
/// empty string for no blocks, and the single block unchanged for one.
///
/// ```dart
/// joinHorizontal(AlignVertical.top, [leftPane, rightPane])
/// ```
String joinHorizontal(AlignVertical alignment, List<String> blocks) {
  if (blocks.isEmpty) return '';
  if (blocks.length == 1) return blocks.first;

  final split = blocks.map((b) => b.split('\n')).toList();
  final maxLines = split.fold<int>(0, (m, l) => l.length > m ? l.length : m);
  final widths = split
      .map((l) => l.fold<int>(0, (m, s) {
            final w = _visibleWidth(s);
            return w > m ? w : m;
          }))
      .toList();

  final frac = alignment.fraction;

  // Pad each block to maxLines
  final padded = List.generate(split.length, (bi) {
    final lines = split[bi];
    final deficit = maxLines - lines.length;
    if (deficit == 0) return lines;
    final top = (deficit * frac).round();
    final bottom = deficit - top;
    final w = widths[bi];
    return [
      ...List.generate(top, (_) => ' ' * w),
      ...lines,
      ...List.generate(bottom, (_) => ' ' * w),
    ];
  });

  // Zip line-by-line: pad each block's line to its column width
  final result = List.generate(maxLines, (row) {
    return List.generate(split.length, (bi) {
      final line = padded[bi][row];
      final vis = _visibleWidth(line);
      final pad = widths[bi] - vis;
      return pad > 0 ? '$line${' ' * pad}' : line;
    }).join('');
  });

  return result.join('\n');
}

/// Puts [blocks] below each other.
///
/// [alignment] places each line in the width of the widest one. With
/// [Align.left] nothing is added, so the lines keep their own widths; with the
/// others they are filled with spaces. Returns an empty string for no blocks,
/// and the single block unchanged for one.
///
/// ```dart
/// joinVertical(Align.left, [topBlock, bottomBlock])
/// ```
String joinVertical(Align alignment, List<String> blocks) {
  if (blocks.isEmpty) return '';
  if (blocks.length == 1) return blocks.first;

  final allLines = blocks.expand((b) => b.split('\n')).toList();

  if (alignment == Align.left) {
    return allLines.join('\n');
  }

  final maxW = allLines.fold<int>(0, (m, l) {
    final w = _visibleWidth(l);
    return w > m ? w : m;
  });

  final align = alignment == Align.right ? Align.right : Align.center;
  return allLines.map((l) => _alignLine(l, maxW, align)).join('\n');
}

/// Places [content] in an area of [width] columns and [height] rows, for
/// example to centre it on the screen.
///
/// Content that is larger than the area is not cut. The rows above and below it
/// are empty strings, not spaces.
String place(
  int width,
  int height,
  Align hAlign,
  AlignVertical vAlign,
  String content,
) {
  return placeVertical(height, vAlign, placeHorizontal(width, hAlign, content));
}

/// Places each line of [content] in [width] columns, with spaces on both sides
/// as [align] says. Lines that are wider stay as they are.
String placeHorizontal(int width, Align align, String content) {
  final lines = content.split('\n');
  final aligned = lines.map((line) {
    final vis = _visibleWidth(line);
    if (vis >= width) return line;
    final pad = width - vis;
    final left = (pad * align.fraction).round();
    final right = pad - left;
    return '${' ' * left}$line${' ' * right}';
  });
  return aligned.join('\n');
}

/// Places [content] in [height] rows, with empty rows above and below as
/// [align] says. Content with more rows stays as it is.
String placeVertical(int height, AlignVertical align, String content) {
  final lines = content.split('\n');
  if (lines.length >= height) return content;
  final deficit = height - lines.length;
  final top = (deficit * align.fraction).round();
  final bottom = deficit - top;
  return [
    ...List.filled(top, ''),
    ...lines,
    ...List.filled(bottom, ''),
  ].join('\n');
}

// ── Supporting types ──────────────────────────────────────────────────────────

/// A number of cells for each side, for [Style.padding] and [Style.margin]:
/// rows at the top and bottom, columns at the left and right.
final class EdgeInsets {
  /// Makes insets with all four sides.
  const EdgeInsets({
    required this.top,
    required this.right,
    required this.bottom,
    required this.left,
  });

  /// The same number of cells on every side.
  const EdgeInsets.all(int value)
      : top = value,
        right = value,
        bottom = value,
        left = value;

  /// [vertical] rows at the top and bottom, and [horizontal] columns at the
  /// left and right. Both are 0 by default.
  const EdgeInsets.symmetric({int vertical = 0, int horizontal = 0})
      : top = vertical,
        right = horizontal,
        bottom = vertical,
        left = horizontal;

  /// Only the sides that are given. The others are 0.
  const EdgeInsets.only({
    this.top = 0,
    this.right = 0,
    this.bottom = 0,
    this.left = 0,
  });

  /// Rows at the top.
  final int top;

  /// Columns at the right.
  final int right;

  /// Rows at the bottom.
  final int bottom;

  /// Columns at the left.
  final int left;
}

/// The characters of a frame, and which of its sides are drawn.
///
/// Use one of the ready ones, such as [rounded] or [box], in [Style.border]. A
/// side takes one cell, and a side that is not drawn takes none.
///
/// ```dart
/// Style(border: Border.rounded.bottomOnly).render('Title')
/// ```
final class Border {
  /// Makes a border from characters of your own. Each must be one cell wide, or
  /// the box does not line up. All four sides are drawn by default.
  const Border({
    required this.enabled,
    required this.topLeft,
    required this.topRight,
    required this.bottomLeft,
    required this.bottomRight,
    required this.horizontal,
    required this.vertical,
    this.showTop = true,
    this.showRight = true,
    this.showBottom = true,
    this.showLeft = true,
  });

  bool get _hasEscape =>
      '$topLeft$topRight$bottomLeft$bottomRight$horizontal$vertical'
          .contains('\x1b');

  /// No border. It takes no cells.
  static const none = Border(
    enabled: false,
    topLeft: '',
    topRight: '',
    bottomLeft: '',
    bottomRight: '',
    horizontal: '',
    vertical: '',
  );

  /// A thin line with round corners: `╭─╮`.
  static const rounded = Border(
    enabled: true,
    topLeft: '╭',
    topRight: '╮',
    bottomLeft: '╰',
    bottomRight: '╯',
    horizontal: '─',
    vertical: '│',
  );

  /// A thin line with square corners: `┌─┐`.
  static const box = Border(
    enabled: true,
    topLeft: '┌',
    topRight: '┐',
    bottomLeft: '└',
    bottomRight: '┘',
    horizontal: '─',
    vertical: '│',
  );

  /// A thick line: `┏━┓`.
  static const thick = Border(
    enabled: true,
    topLeft: '┏',
    topRight: '┓',
    bottomLeft: '┗',
    bottomRight: '┛',
    horizontal: '━',
    vertical: '┃',
  );

  /// A double line: `╔═╗`.
  // ignore: constant_identifier_names
  static const double = Border(
    enabled: true,
    topLeft: '╔',
    topRight: '╗',
    bottomLeft: '╚',
    bottomRight: '╝',
    horizontal: '═',
    vertical: '║',
  );

  /// Spaces instead of lines. It takes the same cells as a visible border, so a
  /// box does not jump when it gets one.
  static const hidden = Border(
    enabled: true,
    topLeft: ' ',
    topRight: ' ',
    bottomLeft: ' ',
    bottomRight: ' ',
    horizontal: ' ',
    vertical: ' ',
  );

  /// ASCII characters, `+`, `-` and `|`, for terminals and logs without
  /// box-drawing characters.
  static const normal = Border(
    enabled: true,
    topLeft: '+',
    topRight: '+',
    bottomLeft: '+',
    bottomRight: '+',
    horizontal: '-',
    vertical: '|',
  );

  /// Whether there is a border. When false, nothing is drawn, whatever the
  /// other values are.
  final bool enabled;

  /// The top left corner. Drawn only when both the top and the left side are.
  final String topLeft;

  /// The top right corner. Drawn only when both the top and the right side are.
  final String topRight;

  /// The bottom left corner. Drawn only when both the bottom and the left side
  /// are.
  final String bottomLeft;

  /// The bottom right corner. Drawn only when both the bottom and the right
  /// side are.
  final String bottomRight;

  /// The character of the top and bottom edges.
  final String horizontal;

  /// The character of the left and right edges.
  final String vertical;

  /// Whether the top edge is drawn. Default true.
  final bool showTop;

  /// Whether the right edge is drawn. Default true.
  final bool showRight;

  /// Whether the bottom edge is drawn. Default true.
  final bool showBottom;

  /// Whether the left edge is drawn. Default true.
  final bool showLeft;

  /// A copy with sides shown or hidden. Sides that are left out stay as they
  /// are.
  Border copyWith({
    bool? showTop,
    bool? showRight,
    bool? showBottom,
    bool? showLeft,
  }) =>
      Border(
        enabled: enabled,
        topLeft: topLeft,
        topRight: topRight,
        bottomLeft: bottomLeft,
        bottomRight: bottomRight,
        horizontal: horizontal,
        vertical: vertical,
        showTop: showTop ?? this.showTop,
        showRight: showRight ?? this.showRight,
        showBottom: showBottom ?? this.showBottom,
        showLeft: showLeft ?? this.showLeft,
      );

  /// This border with only its top edge.
  Border get topOnly => copyWith(
      showTop: true, showRight: false, showBottom: false, showLeft: false);

  /// This border with only its bottom edge.
  Border get bottomOnly => copyWith(
      showTop: false, showRight: false, showBottom: true, showLeft: false);

  /// This border with only its left and right edges.
  Border get sidesOnly => copyWith(
      showTop: false, showRight: true, showBottom: false, showLeft: true);
}

/// A 24-bit colour. A [Style] turns it into the nearest colour that the
/// terminal has.
final class RgbColor {
  /// Makes a colour from its red, green and blue parts. Each is 0 to 255, which
  /// is not checked.
  const RgbColor(this.r, this.g, this.b);

  /// The red part, 0 to 255.
  final int r;

  /// The green part, 0 to 255.
  final int g;

  /// The blue part, 0 to 255.
  final int b;

  @override
  String toString() => 'RgbColor($r, $g, $b)';

  @override
  bool operator ==(Object other) =>
      other is RgbColor && other.r == r && other.g == g && other.b == b;

  @override
  int get hashCode => Object.hash(r, g, b);
}

/// One colour with its own value for each [ColorProfile], for when the nearest
/// colour is not the right one.
///
/// A [Style] takes the value for the profile in use. When that value is null,
/// it uses the style's adaptive, RGB or 256 colour, or no colour when it has
/// none of them.
final class CompleteColor {
  /// Makes a colour with a value for each profile. All of them are optional.
  const CompleteColor({
    this.trueColor,
    this.ansi256,
    this.ansi,
  });

  /// The colour for [ColorProfile.trueColor], or null.
  final RgbColor? trueColor;

  /// The colour for [ColorProfile.ansi256], an index of 0 to 255, or null.
  final int? ansi256;

  /// The colour for [ColorProfile.ansi], or null: 0 to 7 for the normal colours
  /// and 8 to 15 for the bright ones. The terminal's colour scheme decides how
  /// they look.
  final int? ansi;
}

/// A colour for light backgrounds and one for dark backgrounds.
///
/// A [Style] looks at its own [Style.backgroundComplete], [Style.backgroundRgb]
/// or [Style.background256] first (not [Style.adaptiveBackground] or
/// [Style.borderBackground]). Without one, it looks at the terminal's, see
/// [Style.hasDarkBackground].
final class AdaptiveColor {
  /// Makes a colour pair.
  const AdaptiveColor({required this.light, required this.dark});

  /// The colour on a light background, so usually a dark one.
  final RgbColor light;

  /// The colour on a dark background, so usually a light one.
  final RgbColor dark;
}

// ── Gradient text functions ────────────────────────────────────────────────────

/// Colours the characters of [text] from the first of [colors] to the last,
/// evenly over the whole text.
///
/// The colours step down to [Style.defaultProfile]; with [ColorProfile.noColor]
/// the text comes back plain. A line break counts as a character, so colour
/// each line on its own to give them the same gradient. [colors] needs at least
/// two entries, which only an assert checks. [text] must not have ANSI codes.
///
/// See [gradientBackground] for the background.
String gradientText(String text, List<RgbColor> colors) {
  assert(colors.length >= 2, 'gradientText requires at least 2 colors');
  final chars = text.characters.toList();
  if (chars.isEmpty) return '';
  final profile = Style.defaultProfile;
  final b = StringBuffer();
  final n = colors.length - 1;
  for (var i = 0; i < chars.length; i++) {
    final t = chars.length == 1 ? 0.0 : i / (chars.length - 1);
    final seg = (t * n).floor().clamp(0, n - 1);
    final localT = (t * n) - seg;
    final c = blend(colors[seg], colors[seg + 1], localT);
    b.write('${_rgbSgr(c, 38, profile)}${chars[i]}');
  }
  if (profile != ColorProfile.noColor) b.write('\x1b[0m');
  return b.toString();
}

/// Like [gradientText], for the background.
///
/// The gradient uses [Style.defaultProfile]. [foreground] gives the whole text
/// one text colour (using its own [Style.profile] if set) and attributes such
/// as bold. Its background, padding, border and the like are not used.
String gradientBackground(
  String text,
  List<RgbColor> colors, {
  Style? foreground,
}) {
  assert(colors.length >= 2, 'gradientBackground requires at least 2 colors');
  final chars = text.characters.toList();
  if (chars.isEmpty) return '';
  final profile = Style.defaultProfile;
  final fgCode = foreground != null ? _extractFgCode(foreground, profile) : '';
  // As in [Style.render], the spaces of such a style get no text styling.
  final plainSpaces = foreground != null &&
      (!foreground.underlineSpaces && fgCode.contains('\x1b[4') ||
          !foreground.strikethroughSpaces && fgCode.contains('\x1b[9m'));
  final b = StringBuffer();
  final n = colors.length - 1;
  for (var i = 0; i < chars.length; i++) {
    final t = chars.length == 1 ? 0.0 : i / (chars.length - 1);
    final seg = (t * n).floor().clamp(0, n - 1);
    final localT = (t * n) - seg;
    final c = blend(colors[seg], colors[seg + 1], localT);
    final bgCode = _rgbSgr(c, 48, profile);
    b.write(plainSpaces && chars[i] == ' '
        ? '\x1b[0m$bgCode '
        : '$bgCode$fgCode${chars[i]}');
  }
  if (profile != ColorProfile.noColor || fgCode.isNotEmpty) b.write('\x1b[0m');
  return b.toString();
}

/// The ANSI codes that open the text styling of [s]: its foreground and its
/// attributes, without its background, hyperlink or layout.
String _extractFgCode(Style s, ColorProfile profile) => Style(
      foreground256: s.foreground256,
      foregroundRgb: s.foregroundRgb,
      foregroundComplete: s.foregroundComplete,
      adaptiveForeground: s.adaptiveForeground,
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
      profile: s.profile ?? profile,
    )._wrapAnsi('\x00').split('\x00').first;

// ── Background detection helper ────────────────────────────────────────────────

/// Whether the colour [rgb], a number such as `0xRRGGBB` from
/// [BackgroundColorMsg.rgb], is dark.
///
/// It is when its brightness (0.2126 red + 0.7152 green + 0.0722 blue) is below
/// 128 of 255.
bool isDarkRgb(int rgb) {
  final r = (rgb >> 16) & 0xff;
  final g = (rgb >> 8) & 0xff;
  final b = rgb & 0xff;
  final lum = 0.2126 * r + 0.7152 * g + 0.0722 * b;
  return lum < 128;
}
