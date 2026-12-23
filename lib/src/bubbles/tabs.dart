import '../cmd.dart';
import '../model.dart';
import '../msg.dart';
import '../view.dart';
import 'nested_style.dart';
import 'style.dart';

/// Style configuration for [TabsModel].
final class TabsStyles {
  /// Creates styles for the tabs, the dividers and the content. Each one
  /// defaults to no styling.
  const TabsStyles({
    this.activeTab = const Style(),
    this.inactiveTab = const Style(),
    this.divider = const Style(),
    this.content = const Style(),
  });

  /// Applied to the currently active tab label.
  final Style activeTab;

  /// Applied to inactive tab labels.
  final Style inactiveTab;

  /// Applied to the dividers: `│` between tabs, and the line below them.
  final Style divider;

  /// Applied to the content area below the tab bar, as one block: shorter lines
  /// are padded. By default it does nothing, and the content stays as it is, in
  /// the terminal's own colour.
  final Style content;

  /// Default styles using the Catppuccin Mocha palette.
  static const TabsStyles defaults = TabsStyles(
    activeTab: Style(
      foregroundRgb: RgbColor(203, 166, 247), // Mauve
      isBold: true,
      isUnderline: true,
    ),
    inactiveTab: Style(
      foregroundRgb: RgbColor(166, 173, 200), // Subtext0
      foregroundComplete: CompleteColor(ansi: 8),
    ),
    divider: Style(
      foregroundRgb: RgbColor(88, 91, 112), // Surface2
    ),
  );
}

/// A tabbed-interface component.
///
/// [tabs] is a list of `(label, content)` pairs. Navigate with `←/→` or `h/l`
/// (they stop at the ends), or with `Tab` and `Shift+Tab` (they wrap around).
/// The parent model should render [view] and forward [update] for all key
/// events.
///
/// Example:
/// ```dart
/// TabsModel(tabs: [
///   ('Home', 'Welcome!'),
///   ('Settings', 'Config here'),
/// ])
/// ```
final class TabsModel extends Model {
  /// Creates tabs from [tabs], with the tab at [activeTab] selected. The list
  /// must not be empty, which only an assert checks.
  TabsModel({
    required this.tabs,
    this.activeTab = 0,
    this.styles = TabsStyles.defaults,
  }) : assert(tabs.isNotEmpty, 'tabs must not be empty');

  /// The tabs as (label, content) records, in order. Labels go in the tab bar,
  /// and the content of the selected tab is drawn below it.
  final List<(String label, String content)> tabs;

  /// The 0-based index of the selected tab. A value below 0 selects the first
  /// tab, and a value past the end selects the last.
  final int activeTab;

  /// The colours of the tab bar and the content.
  final TabsStyles styles;

  int get _safeActive => activeTab.clamp(0, tabs.length - 1);

  /// This component with other [styles], for example after a change of theme.
  /// The active tab stays the same.
  TabsModel withStyles(TabsStyles styles) => TabsModel(
        tabs: tabs,
        activeTab: activeTab,
        styles: styles,
      );

  /// Moves the selection. left, h, right and l move one tab and stop at either
  /// end. tab and shift+tab move one tab and wrap around. Other keys and
  /// messages come back unchanged. Returns a [TabsModel] as [Model], so cast
  /// it. The command is always null.
  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is! KeyMsg || msg is KeyReleaseMsg) return (this, null);
    final cur = _safeActive;
    switch (msg.key) {
      case 'left':
      case 'h':
        final next = cur > 0 ? cur - 1 : 0;
        return (TabsModel(tabs: tabs, activeTab: next, styles: styles), null);
      case 'right':
      case 'l':
        final next = cur < tabs.length - 1 ? cur + 1 : tabs.length - 1;
        return (TabsModel(tabs: tabs, activeTab: next, styles: styles), null);
      case 'tab':
        final next = (cur + 1) % tabs.length;
        return (TabsModel(tabs: tabs, activeTab: next, styles: styles), null);
      case 'shift+tab':
        final next = (cur - 1 + tabs.length) % tabs.length;
        return (TabsModel(tabs: tabs, activeTab: next, styles: styles), null);
      default:
        return (this, null);
    }
  }

  /// Returns the rendered tab bar string.
  String tabBar() {
    final b = StringBuffer();
    final cur = _safeActive;
    for (var i = 0; i < tabs.length; i++) {
      final (label, _) = tabs[i];
      if (i == cur) {
        b.write(' ${styles.activeTab.render(label)} ');
      } else {
        b.write(' ${styles.inactiveTab.render(label)} ');
      }
      if (i < tabs.length - 1) {
        b.write(styles.divider.render('│'));
      }
    }
    return b.toString();
  }

  /// Returns the content for the active tab.
  String activeContent() {
    final cur = _safeActive;
    final (_, content) = tabs[cur];
    return content;
  }

  /// Draws the tab bar, a rule 40 cells long, a blank line and the content of
  /// the selected tab. The content gets the style of [TabsStyles.content] as a
  /// block when that style changes anything. Otherwise it is drawn as it is.
  @override
  View view() {
    final divider = styles.divider.render('─' * 40);
    final content = _changesNothing(styles.content)
        ? activeContent()
        : renderAround(styles.content, activeContent());
    return newView('${tabBar()}\n$divider\n\n$content');
  }
}

/// Whether [style] has no effect, so that text can stay byte for byte as it is:
/// [Style.render] pads lines and expands tab characters even then.
bool _changesNothing(Style style) =>
    style.transform == null &&
    !style.inline &&
    style.width == null &&
    style.height == null &&
    style.maxWidth == null &&
    style.maxHeight == null &&
    style.render('\x00') == '\x00';
