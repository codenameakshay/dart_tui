import 'cmd.dart';
import 'msg.dart';

/// What a model shows: the text, and how the terminal behaves while it is on
/// the screen.
///
/// `Model.view` returns a new one for each frame, and the program compares it
/// with the last one. So a setting such as [altScreen] or [mouseMode] lasts as
/// long as the views have it. Most views need only [newView].
///
/// ```dart
/// @override
/// View view() => View(
///       content: 'Name: $source',
///       cursor: Cursor(x: 6 + getWidth(source), y: 0),
///       altScreen: true,
///     );
/// ```
final class View {
  /// Makes a view. All settings are off or empty unless you give them.
  View({
    this.content = '',
    this.onMouse,
    this.cursor,
    this.backgroundColor,
    this.foregroundColor,
    this.windowTitle = '',
    this.progressBar,
    this.altScreen = false,
    this.reportFocus = false,
    this.disableBracketedPasteMode = false,
    this.mouseMode = MouseMode.none,
    this.keyboardEnhancements = const KeyboardEnhancements(),
  });

  /// The text to show, with a `\n` between rows and ANSI codes for styles.
  ///
  /// In the alternate screen it starts at the top left, and rows below the
  /// bottom of the terminal are not drawn. Otherwise it starts at the row of
  /// the cursor, its last rows show when it is too tall, and rows are cut at
  /// the width of the terminal.
  String content;

  /// Called with each mouse event while this view is the last one drawn, before
  /// `update` gets the event.
  ///
  /// The program runs the command that it returns. Null, the default, does
  /// nothing. It needs mouse events to be on, see [mouseMode].
  Cmd? Function(MouseMsg msg)? onMouse;

  /// Where the terminal's cursor is, or null for none.
  ///
  /// Null, the default, hides the cursor. With `withHideCursor(false)` it stays
  /// visible wherever the last write left it.
  Cursor? cursor;

  /// The terminal's background colour as `0xRRGGBB`, or null for its own.
  ///
  /// It colours the whole window, not only the view. The terminal's own colour
  /// comes back when a later view has null here, and when the program ends.
  int? backgroundColor;

  /// The terminal's text colour as `0xRRGGBB`, or null for its own. It works
  /// like [backgroundColor], for text without a colour of its own.
  int? foregroundColor;

  /// The title of the terminal window or tab. Control characters are removed.
  ///
  /// Empty, the default, leaves the title as it is. The old title does not come
  /// back when the program ends.
  String windowTitle;

  /// Progress for the terminal's tab or the taskbar, or null for none. It goes
  /// away when a later view has null here, and when the program ends.
  ProgressBar? progressBar;

  /// Whether to use the alternate screen: an empty screen that leaves the shell
  /// history alone and disappears at the end. Default false.
  ///
  /// `withAltScreen` turns it on for every view, also for those with false
  /// here.
  bool altScreen;

  /// Whether the terminal reports a [FocusMsg] and a [BlurMsg]. Default false.
  /// `withReportFocus` turns it on for every view.
  bool reportFocus;

  /// Whether pasted text arrives as key presses instead of one [PasteMsg].
  /// Default false.
  bool disableBracketedPasteMode;

  /// Which mouse events to report. Default [MouseMode.none].
  ///
  /// `withMouseCellMotion` and `withMouseAllMotion` set the least for every
  /// view; a view can ask for more, not for less. While the mouse is on, the
  /// terminal does not select text on a drag; many let the user hold Shift for
  /// that.
  MouseMode mouseMode;

  /// What to ask of a terminal with the Kitty keyboard protocol. Default: only
  /// its basic level.
  KeyboardEnhancements keyboardEnhancements;
}

/// A [View] that shows the text [s], with every other setting at its default.
View newView(String s) => View(content: s);

/// Which mouse events the terminal sends. The values are in order: each one
/// reports more than the one before.
enum MouseMode {
  /// No mouse events.
  none,

  /// Clicks, releases, the wheel, and motion while a button is held.
  cellMotion,

  /// As [cellMotion], and motion without a button, for hover effects. The
  /// terminal sends a message for every cell that the pointer crosses.
  allMotion,
}

/// The look of a [ProgressBar].
enum ProgressBarState {
  /// No progress. The same as a null [View.progressBar].
  none,

  /// Normal progress.
  normal,

  /// Progress that has failed, often shown in red.
  error,

  /// Busy without a known end. [ProgressBar.value] is not used.
  indeterminate,

  /// Progress that is paused or needs attention, often shown in yellow.
  warning,
}

/// Progress that the terminal shows itself, on its tab or in the taskbar (OSC
/// 9;4).
///
/// Windows Terminal, Ghostty, ConEmu and some others show it; the rest ignore
/// it. For a bar inside the view, use a `ProgressModel`.
final class ProgressBar {
  /// Makes a progress value for [View.progressBar].
  const ProgressBar({
    required this.state,
    required this.value,
  });

  /// How the bar looks.
  final ProgressBarState state;

  /// The percentage; clamped to 0 to 100 when sent to the terminal.
  final int value;
}

/// The shape of the terminal's cursor.
enum CursorShape {
  /// A filled cell.
  block,

  /// A line at the bottom of the cell.
  underline,

  /// A thin line at the left of the cell.
  bar,
}

/// The terminal's own cursor: where it is and how it looks.
///
/// Set it as [View.cursor] where the user types, so that input methods and
/// screen readers find the place. `CursorModel` draws a cursor as text instead.
final class Cursor {
  /// Makes a cursor at the column [x] and the row [y].
  const Cursor({
    required this.x,
    required this.y,
    this.color,
    this.shape = CursorShape.block,
    this.blink = true,
  });

  /// The column in the view, in cells and counted from 0. A wide character
  /// takes two, so use `getWidth` and not the length of a string. A negative
  /// value counts as 0.
  final int x;

  /// The row in the view, counted from 0. A negative value counts as 0.
  final int y;

  /// The colour as `0xRRGGBB`, or null for the terminal's own.
  final int? color;

  /// The shape. Default [CursorShape.block].
  final CursorShape shape;

  /// Whether the cursor blinks. Default true.
  final bool blink;
}

/// What to ask of a terminal with the Kitty keyboard protocol, beyond its basic
/// level, which is always asked for.
///
/// The answer is a [KeyboardEnhancementsMsg]. Other terminals ignore the
/// request and send the old key codes.
final class KeyboardEnhancements {
  /// Makes a request. All four parts are off by default.
  const KeyboardEnhancements({
    this.reportEventTypes = false,
    this.reportAlternateKeys = false,
    this.reportAllKeysAsEscapeCodes = false,
    this.reportAssociatedText = false,
  });

  /// Whether to report releases as [KeyReleaseMsg] and repeats with
  /// [TeaKey.isRepeat]. An app that matches [KeyMsg] instead of [KeyPressMsg]
  /// then acts twice for each key.
  final bool reportEventTypes;

  /// Whether to report [TeaKey.shiftedCode] and [TeaKey.baseCode], for
  /// shortcuts that do not depend on the keyboard layout.
  final bool reportAlternateKeys;

  /// Whether to report text keys as key codes too, and modifier keys on their
  /// own, such as [KeyCode.leftShift].
  final bool reportAllKeysAsEscapeCodes;

  /// Whether to report [TeaKey.associatedText]. The protocol defines it only
  /// together with [reportAllKeysAsEscapeCodes].
  final bool reportAssociatedText;
}
