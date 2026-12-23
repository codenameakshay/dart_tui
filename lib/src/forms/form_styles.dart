import '../bubbles/style.dart';
import '../bubbles/text_area.dart';
import '../bubbles/text_input.dart';

/// Styling for a [Form] and its fields. Catppuccin Mocha defaults.
///
/// `Theme.formStyles` makes one from a theme.
///
/// ```dart
/// Form(
///   groups,
///   styles: FormStyles.forDarkBackground(false),
/// )
/// ```
final class FormStyles {
  /// Styles for a form. Each style defaults to no styling, so use [dark] or
  /// [light] for colours. [input] and [textArea] are null by default, which
  /// means [InputStyles.defaults] and [TextAreaStyles.defaults].
  const FormStyles({
    this.title = const Style(),
    this.activeTitle = const Style(),
    this.description = const Style(),
    this.error = const Style(),
    this.cursor = const Style(),
    this.option = const Style(),
    this.selectedOption = const Style(),
    this.checkedBox = const Style(),
    this.uncheckedBox = const Style(),
    this.help = const Style(),
    this.pageIndicator = const Style(),
    this.input,
    this.textArea,
  });

  /// [dark] when [isDark] is true, otherwise [light].
  factory FormStyles.forDarkBackground(bool isDark) => isDark ? dark : light;

  /// [dark] or [light], by whether the background colour [rgb] (`0xRRGGBB`)
  /// is dark.
  factory FormStyles.forBackground(int rgb) =>
      FormStyles.forDarkBackground(isDarkRgb(rgb));

  /// The title of an input field that does not have the focus.
  final Style title;

  /// The title of the focused field, a note, or a single visible page.
  final Style activeTitle;

  /// The description below a field, the text of a note, the `checking…` label
  /// and the date note of a date field.
  final Style description;

  /// The inline validation error of a field.
  final Style error;

  /// The focus marker, `›`, in front of the focused field's title.
  final Style cursor;

  /// An unchosen option in a select or confirm field, and every option label
  /// in a multi-select.
  final Style option;

  /// The chosen option in a select, confirm or file field, and the active part
  /// of a date or time field.
  final Style selectedOption;

  /// The `[x]` of a checked option of a multi-select.
  final Style checkedBox;

  /// The `[ ]` of an option that is not checked.
  final Style uncheckedBox;

  /// The help line at the bottom of the form.
  final Style help;

  /// The line above the fields when the form has several visible pages: the
  /// title of the page, or `Step` without one, and its number, such as `Step
  /// 2/3`. The title of an only page has the style [activeTitle].
  final Style pageIndicator;

  /// Typed text and placeholder of input, password, date and time fields. Null,
  /// the default, means [InputStyles.defaults], which is for a dark background.
  final InputStyles? input;

  /// Typed text of multi-line text fields. Null, the default, means
  /// [TextAreaStyles.defaults], which is for a dark background.
  final TextAreaStyles? textArea;

  /// Colours for a dark terminal background, in Catppuccin Mocha.
  static const FormStyles dark = FormStyles(
    title: Style(foregroundRgb: RgbColor(205, 214, 244)),
    activeTitle: Style(foregroundRgb: RgbColor(203, 166, 247), isBold: true),
    description: Style(
        foregroundRgb: RgbColor(166, 173, 200),
        foregroundComplete: CompleteColor(ansi: 8)),
    error: Style(foregroundRgb: RgbColor(243, 139, 168)),
    cursor: Style(foregroundRgb: RgbColor(203, 166, 247), isBold: true),
    option: Style(foregroundRgb: RgbColor(205, 214, 244)),
    selectedOption: Style(foregroundRgb: RgbColor(166, 227, 161), isBold: true),
    checkedBox: Style(foregroundRgb: RgbColor(166, 227, 161)),
    uncheckedBox: Style(foregroundRgb: RgbColor(108, 112, 134)),
    help: Style(foregroundRgb: RgbColor(108, 112, 134)),
    pageIndicator: Style(foregroundRgb: RgbColor(137, 180, 250), isBold: true),
  );

  /// Colours for a light terminal background, in Catppuccin Latte.
  static const FormStyles light = FormStyles(
    title: Style(
        foregroundRgb: RgbColor(76, 79, 105),
        foregroundComplete: CompleteColor(ansi: 0)),
    activeTitle: Style(foregroundRgb: RgbColor(136, 57, 239), isBold: true),
    description: Style(foregroundRgb: RgbColor(108, 111, 133)),
    error: Style(foregroundRgb: RgbColor(210, 15, 57)),
    cursor: Style(foregroundRgb: RgbColor(136, 57, 239), isBold: true),
    option: Style(
        foregroundRgb: RgbColor(76, 79, 105),
        foregroundComplete: CompleteColor(ansi: 0)),
    selectedOption: Style(foregroundRgb: RgbColor(64, 160, 43), isBold: true),
    checkedBox: Style(foregroundRgb: RgbColor(64, 160, 43)),
    uncheckedBox: Style(foregroundRgb: RgbColor(108, 111, 133)),
    help: Style(foregroundRgb: RgbColor(108, 111, 133)),
    pageIndicator: Style(foregroundRgb: RgbColor(30, 102, 245), isBold: true),
    input: InputStyles.light,
    textArea: TextAreaStyles.light,
  );

  /// Defaults remain optimized for dark terminal backgrounds.
  static const FormStyles defaults = dark;
}
