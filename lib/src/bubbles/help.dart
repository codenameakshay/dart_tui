import '../cmd.dart';
import '../model.dart';
import '../msg.dart';
import '../view.dart';
import 'key_map.dart';
import 'nested_style.dart';
import 'style.dart';

/// One line of a [HelpModel]: the key text, such as `ctrl+c`, and what it does.
typedef HelpEntry = ({String key, String description});

/// Style configuration for [HelpModel].
final class HelpStyles {
  /// Creates styles for the title, the keys, the descriptions and the rules.
  /// Each one defaults to no styling.
  const HelpStyles({
    this.title = const Style(),
    this.key = const Style(),
    this.description = const Style(),
    this.separator = const Style(),
  });

  /// Returns [dark] when [isDark] is true, and [light] otherwise.
  factory HelpStyles.forDarkBackground(bool isDark) => isDark ? dark : light;

  /// Picks [dark] or [light] from a packed RGB background colour, such as the
  /// `rgb` of `BackgroundColorMsg`. A colour with a luminance under 128 counts
  /// as dark.
  factory HelpStyles.forBackground(int rgb) =>
      HelpStyles.forDarkBackground(isDarkRgb(rgb));

  /// Applied to the title / header.
  final Style title;

  /// Applied to key binding labels.
  final Style key;

  /// Applied to key binding descriptions.
  final Style description;

  /// Applied to border separator lines (when [HelpModel.showBorder] is true).
  final Style separator;

  /// Colours for a dark terminal background.
  static const HelpStyles dark = HelpStyles(
    title: Style(
      foregroundRgb: RgbColor(203, 166, 247), // Mauve
      isBold: true,
    ),
    key: Style(
      foregroundRgb: RgbColor(203, 166, 247), // Mauve
      isBold: true,
    ),
    description: Style(
      foregroundRgb: RgbColor(166, 173, 200), // Subtext0
      foregroundComplete: CompleteColor(ansi: 8),
    ),
    separator: Style(
      foregroundRgb: RgbColor(88, 91, 112), // Surface2
    ),
  );

  /// Colours for a light terminal background.
  static const HelpStyles light = HelpStyles(
    title: Style(foregroundRgb: RgbColor(136, 57, 239), isBold: true),
    key: Style(foregroundRgb: RgbColor(136, 57, 239), isBold: true),
    description: Style(
        foregroundRgb: RgbColor(76, 79, 105),
        foregroundComplete: CompleteColor(ansi: 0)),
    separator: Style(foregroundRgb: RgbColor(108, 111, 133)),
  );

  /// Defaults remain optimized for dark terminal backgrounds.
  static const HelpStyles defaults = dark;
}

/// Draws a list of keys and what they do, one per line. It handles no messages,
/// so it is only a view.
///
/// ```dart
/// final help = HelpModel(entries: [(key: 'q', description: 'quit')]);
/// ```
final class HelpModel extends Model {
  /// Creates help for [entries] under [title]. The defaults are the title
  /// `Help`, no border and the dark styles.
  HelpModel({
    required this.entries,
    this.title = 'Help',
    this.showBorder = false,
    this.styles = HelpStyles.defaults,
  });

  /// Constructs a [HelpModel] from a [KeyMap], pulling help text from enabled
  /// bindings only. The entries are copied at this call, so later changes to
  /// the bindings need a new model.
  factory HelpModel.fromKeyMap(
    KeyMap map, {
    String title = 'Help',
    bool showBorder = false,
    HelpStyles styles = HelpStyles.defaults,
  }) {
    final entries =
        map.bindings.where((b) => b.enabled).map((b) => b.help).toList();
    return HelpModel(
      entries: entries,
      title: title,
      showBorder: showBorder,
      styles: styles,
    );
  }

  /// The keys and their descriptions, in the order shown.
  final List<HelpEntry> entries;

  /// The heading shown above the entries. The default is `Help`.
  final String title;

  /// Whether to draw a top rule with the title and a closing rule under the
  /// entries. There are no side borders, and the closing rule is always 25
  /// cells wide.
  final bool showBorder;

  /// The colours of the title, the keys, the descriptions and the rules.
  final HelpStyles styles;

  /// This help with other [styles], for example after a change of theme.
  /// Everything else stays as it is.
  HelpModel withStyles(HelpStyles styles) => HelpModel(
        entries: entries,
        title: title,
        showBorder: showBorder,
        styles: styles,
      );

  /// Returns this with a null command. A help view handles no messages.
  @override
  (Model, Cmd?) update(Msg msg) => (this, null);

  /// Draws the title, then one indented line per entry. Each key is padded with
  /// `padRight(12)`, followed by two spaces and the description. A longer key
  /// is not cut, so its description moves right. With [showBorder] the title
  /// line becomes a top rule, and a closing rule follows the entries. An empty
  /// list draws only the title, plus the rules when [showBorder] is true.
  @override
  View view() {
    final b = StringBuffer();
    if (showBorder) {
      b.writeln(
          renderAround(styles.separator, '┌─ ${styles.title.render(title)} ─'));
    } else {
      b.writeln(styles.title.render(title));
    }
    for (final entry in entries) {
      final keyStr = styles.key.render(entry.key.padRight(12));
      final descStr = styles.description.render(entry.description);
      b.writeln('  $keyStr  $descStr');
    }
    if (showBorder) {
      b.write(styles.separator.render('└${'─' * 24}'));
    }
    return newView(b.toString());
  }
}
