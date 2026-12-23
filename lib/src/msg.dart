import 'cmd.dart';

/// An event for `Model.update`: a key, a resize, a tick, the answer to a
/// command, or a message of your own.
///
/// Extend it for your own messages. Give them `final` fields and match them in
/// `update` with a `switch`.
abstract class Msg {
  /// Lets messages of your own have `const` constructors.
  const Msg();
}

/// Ends the program. `Program.run` then returns the model.
///
/// The program handles it: `update` never gets it, but a `withFilter` filter
/// does and can drop it. Send it with the `quit` command.
final class QuitMsg extends Msg {}

/// Ends the program as [QuitMsg] does. `Program.run` returns the model and does
/// not say which of the two ended it.
///
/// The program sends it on SIGINT, when `withContext` completes, when a
/// command or `View.onMouse` throws, and when reading the input fails; send it
/// yourself with `interrupt`. In raw mode Ctrl+C is not SIGINT but the key
/// `ctrl+c`, so handle that key to let the user quit. `update` never gets this
/// message; a `withFilter` filter does.
final class InterruptMsg extends Msg {}

/// Gives the terminal back and stops the process, as Ctrl+Z does in a shell.
/// `update` never gets it; a [ResumeMsg] follows when the process continues.
///
/// On Windows nothing stops: the terminal is released and taken back at once.
final class SuspendMsg extends Msg {}

/// Sent after a [SuspendMsg], when the process runs again and the view is back
/// on the screen.
final class ResumeMsg extends Msg {}

/// A tick of a clock, for timers and animations.
///
/// It comes from `withTickInterval` (without an [id]), from `tickWithId`, or
/// from a component's own tick chain.
final class TickMsg extends Msg {
  /// Makes a tick for the time [when]. Tests use it to move a component's
  /// clock.
  TickMsg(this.when, {this.id, this.tag = 0});

  /// When the tick happened.
  final DateTime when;

  /// Which component the tick is for, or null for a tick without a target
  /// (components with an id ignore it).
  final Object? id;

  /// Chain counter for models that run their own tick loop, such as
  /// `SpinnerModel` with an id. `0` means untagged. A model drops a tagged
  /// tick whose tag is not its current one, so a second chain cannot double
  /// its speed.
  final int tag;
}

/// The size of the terminal.
///
/// It is the first message of every run, and it comes again when the terminal
/// is resized. The first `view()` is drawn before it arrives, so a model needs
/// a size to start with. Without a terminal the size is 80 x 24;
/// `withWindowSize` pins it.
final class WindowSizeMsg extends Msg {
  /// Makes a size message. Tests use it to resize a model.
  WindowSizeMsg(this.width, this.height);

  /// The number of columns.
  final int width;

  /// The number of rows.
  final int height;
}

/// What the command from `batch` sends: the program runs its [cmds] at the same
/// time. `update` never gets it. Use `batch` instead of making one.
final class BatchMsg extends Msg {
  /// Wraps [cmds]. `batch` does this, and leaves out the null ones.
  BatchMsg(this.cmds);

  /// The commands to run at the same time.
  final List<Cmd> cmds;
}

/// What the command from `sequence` sends: the program runs its [cmds] one
/// after the other. `update` never gets it. Use `sequence` instead of making
/// one.
final class SequenceMsg extends Msg {
  /// Wraps [cmds]. `sequence` does this, and leaves out the null ones.
  SequenceMsg(this.cmds);

  /// The commands to run, in order.
  final List<Cmd> cmds;
}

/// Clears the screen and draws the view again. Outside the alternate screen
/// only the view is erased, not the shell history above it. `update` never gets
/// it. Send it with the `clearScreen` command.
final class ClearScreenMsg extends Msg {}

/// Writes [value] to the terminal as it is. Plain output drops it, and `update`
/// never gets it. Send it with the `raw` command.
final class RawMsg extends Msg {
  /// Makes a message that writes [value].
  RawMsg(this.value);

  /// What to write. Its `toString()` goes to the terminal unchanged, with any
  /// escape sequence in it.
  final Object value;
}

/// Runs another program and gives it the terminal. `update` never gets it. Send
/// it with the `execProcess` command, which explains the fields.
final class ExecMsg extends Msg {
  /// Makes a message that runs [cmd]. `execProcess` does this.
  ExecMsg({
    required this.cmd,
    required this.args,
    this.env,
    this.onExit,
    this.inheritStdio = true,
  });

  /// The executable: a path, or a name to find on `PATH`.
  final String cmd;

  /// The arguments, without a shell between: nothing is expanded or split.
  final List<String> args;

  /// Variables to add to the environment of this process, or null for none.
  final Map<String, String>? env;

  /// Makes the message that `update` gets when the process has ended, from its
  /// exit code. The code is 127 when it is not found and 126 when it cannot be
  /// run. Null, or a null result, sends nothing.
  final Msg? Function(int exitCode)? onExit;

  /// Whether the process gets the real stdin, stdout and stderr. When false,
  /// its output is read and thrown away.
  final bool inheritStdio;
}

/// The colours that this run uses. Sent once, right after the first
/// [WindowSizeMsg].
final class ColorProfileMsg extends Msg {
  /// Makes a message for [profile].
  ColorProfileMsg(this.profile);

  /// The profile of this run: the one from `withColorProfile`, the detected
  /// one for stdout, or [ColorProfile.trueColor] for a custom `withOutput`.
  final ColorProfile profile;
}

/// How many colours the terminal shows. `Style` turns each colour into the
/// nearest one that the profile has.
///
/// The values are in order, so a higher [index] means more colours.
/// `detectColorProfile` finds the one for this terminal.
enum ColorProfile {
  /// No colours. Bold, underline and the other attributes stay.
  noColor,

  /// The 16 colours that the terminal's colour scheme defines.
  ansi,

  /// The 256 colours of the xterm palette.
  ansi256,

  /// 24-bit colours, written as they are.
  trueColor,
}

/// The terminal's default text colour: the answer to `requestForegroundColor`.
/// A terminal that does not know the question sends nothing.
final class ForegroundColorMsg extends Msg {
  /// Makes a message for the colour [rgb].
  ForegroundColorMsg(this.rgb);

  /// The colour as `0xRRGGBB`, or `0xFFFFFF` when the program has no input.
  final int rgb;
}

/// The terminal's background colour.
///
/// Outside plain mode, every program that reads input asks for it once at the
/// start, and `requestBackgroundColor` asks again. A terminal that does not
/// know the question sends nothing; without input (`withInput(null)`),
/// `requestBackgroundColor` answers with `0x000000` and leaves
/// `Style.hasDarkBackground` alone. Otherwise the program updates
/// `Style.hasDarkBackground` before `update` gets this message; `isDarkRgb`
/// tells whether [rgb] is dark.
final class BackgroundColorMsg extends Msg {
  /// Makes a message for the colour [rgb]. Tests use it to try a light
  /// terminal.
  BackgroundColorMsg(this.rgb);

  /// The colour as `0xRRGGBB`.
  final int rgb;
}

/// The colour of the terminal's cursor: the answer to `requestCursorColor`. A
/// terminal that does not know the question sends nothing.
final class CursorColorMsg extends Msg {
  /// Makes a message for the colour [rgb].
  CursorColorMsg(this.rgb);

  /// The colour as `0xRRGGBB`, or `0xFFFFFF` when the program has no input.
  final int rgb;
}

/// The text of the clipboard: the answer to `readClipboard` or
/// `readPrimaryClipboard`.
///
/// Many terminals refuse to give the clipboard to a program and send nothing.
final class ClipboardMsg extends Msg {
  /// Makes a message with clipboard text.
  ClipboardMsg({
    required this.content,
    required this.selection,
  });

  /// The text of the clipboard.
  final String content;

  /// Which clipboard: 0 for the system clipboard, 1 for the primary selection
  /// of X11 and Wayland (the text that was selected last).
  final int selection;
}

/// Text that the user pasted into the terminal, in one piece instead of as key
/// presses.
///
/// It comes between a [PasteStartMsg] and a [PasteEndMsg]. A terminal without
/// bracketed paste, or a view with `disableBracketedPasteMode`, sends the text
/// as keys.
final class PasteMsg extends Msg {
  /// Makes a message with pasted text.
  PasteMsg(this.content);

  /// The text as the terminal sent it. Line breaks can be `\r`, `\n` or both.
  final String content;
}

/// A paste begins. A [PasteMsg] with the whole text follows when it ends.
final class PasteStartMsg extends Msg {}

/// A paste has ended. The [PasteMsg] with its text came just before.
final class PasteEndMsg extends Msg {}

/// The terminal window got the focus. Sent only with `withReportFocus` or a
/// view with `reportFocus`, by terminals that report it.
final class FocusMsg extends Msg {}

/// The terminal window lost the focus. Sent under the same conditions as
/// [FocusMsg].
final class BlurMsg extends Msg {}

/// The environment variables of the program. Sent once at the start, after the
/// first [WindowSizeMsg] and the [ColorProfileMsg].
final class EnvMsg extends Msg {
  /// Makes a message with [environment].
  EnvMsg(this.environment);

  /// The variables of `withEnvironment`, or those of the process.
  final Map<String, String> environment;
}

/// A capability of the terminal: the answer to `requestCapability`. A terminal
/// that does not know the question sends nothing.
final class CapabilityMsg extends Msg {
  /// Makes a message with [content].
  CapabilityMsg(this.content);

  /// The capability as `name=value`, or only its name when the terminal gives
  /// no value. `<name>=unknown` when the program has no input.
  final String content;
}

/// The terminal's type and version numbers: the answer to
/// `requestTerminalVersion`.
final class TerminalVersionMsg extends Msg {
  /// Makes a message with [name].
  TerminalVersionMsg(this.name);

  /// The numbers of the terminal's reply (secondary device attributes), such as
  /// `0;276;0`: its type, its version and a third number. It is not a readable
  /// name. `unknown` when the program has no input.
  final String name;
}

/// Whether the terminal has a mode, and whether it is on (the answer to
/// DECRQM).
///
/// Outside plain mode, every program that reads input asks for modes 2026
/// (synchronized output) and 2027 (grapheme clusters) at the start and turns
/// them on when supported (values 1 or 2 for 2026; 1, 2 or 3 for 2027), so
/// `update` can get two of these that the app did not ask for.
final class ModeReportMsg extends Msg {
  /// Makes a message about [mode].
  ModeReportMsg({
    required this.mode,
    required this.value,
  });

  /// The number of the mode, such as 2026.
  final int mode;

  /// The state: 0 the terminal does not know the mode, 1 on, 2 off, 3 always
  /// on, 4 always off.
  final int value;
}

/// Prints a line above the view. `update` never gets it. Send it with the
/// `println` or `printf` command, or with `Program.println` or
/// `Program.printf`.
final class PrintLineMsg extends Msg {
  /// Makes a message that prints [messageBody].
  PrintLineMsg(this.messageBody);

  /// The text to print. It can have several lines.
  final String messageBody;
}

/// Where the terminal's cursor is: the answer to `requestCursorPosition`.
/// Reports `(0, 0)` when the program has no input.
final class CursorPositionMsg extends Msg {
  /// Makes a message for the cell at [x], [y].
  CursorPositionMsg({
    required this.x,
    required this.y,
  });

  /// The column, counted from 0 at the left of the terminal.
  final int x;

  /// The row, counted from 0 at the top of the terminal.
  final int y;
}

/// Which parts of the Kitty keyboard protocol are on.
///
/// The renderer turns the protocol on with the first frame (and again when
/// `View.keyboardEnhancements` or the screen changes), and a terminal that
/// supports it answers with this message. Without a reply, Kitty-only features
/// such as [KeyReleaseMsg] and [TeaKey.isRepeat] are not reported.
final class KeyboardEnhancementsMsg extends Msg {
  /// Makes a message for [flags].
  KeyboardEnhancementsMsg(this.flags);

  /// The flags that are on: a sum of [kittyDisambiguateEscapeCodes] and the
  /// other `kitty` constants. 0 means that the terminal has the protocol but
  /// has turned nothing on.
  final int flags;

  /// Whether any flag is on, so that keys such as `ctrl+i` and `tab` differ.
  bool get supportsKeyDisambiguation => flags > 0;

  /// Whether [KeyReleaseMsg] and [TeaKey.isRepeat] are reported.
  bool get supportsEventTypes => (flags & kittyReportEventTypes) != 0;

  /// Whether [TeaKey.shiftedCode] and [TeaKey.baseCode] are reported.
  bool get supportsAlternateKeys => (flags & kittyReportAlternateKeys) != 0;

  /// Whether text keys and modifier keys are reported as key codes.
  bool get supportsAllKeysAsEscapeCodes =>
      (flags & kittyReportAllKeysAsEscapeCodes) != 0;

  /// Whether [TeaKey.associatedText] is reported.
  bool get supportsAssociatedText => (flags & kittyReportAssociatedText) != 0;
}

/// Kitty keyboard flag 1: disambiguates keys such as `esc`, `alt` and `ctrl`
/// combinations, and keypad keys. The renderer always asks for it.
const int kittyDisambiguateEscapeCodes = 1;

/// Kitty keyboard flag 2: reports key repeats and releases. See
/// `KeyboardEnhancements.reportEventTypes`.
const int kittyReportEventTypes = 1 << 1;

/// Kitty keyboard flag 4: reports the shifted key and the key of the standard
/// layout too. See `KeyboardEnhancements.reportAlternateKeys`.
const int kittyReportAlternateKeys = 1 << 2;

/// Kitty keyboard flag 8: reports text keys, and modifier keys on their own, as
/// key codes too. See `KeyboardEnhancements.reportAllKeysAsEscapeCodes`.
const int kittyReportAllKeysAsEscapeCodes = 1 << 3;

/// Kitty keyboard flag 16: reports the text that a key types. See
/// `KeyboardEnhancements.reportAssociatedText`.
const int kittyReportAssociatedText = 1 << 4;

/// All five Kitty keyboard flags together.
const int kittyAllKeyboardEnhancements = kittyDisambiguateEscapeCodes |
    kittyReportEventTypes |
    kittyReportAlternateKeys |
    kittyReportAllKeysAsEscapeCodes |
    kittyReportAssociatedText;

/// A modifier that is held, or a lock that is on, while a key is pressed.
///
/// Terminals without the Kitty keyboard protocol report only [shift], [alt] and
/// [ctrl], and not for every key.
enum KeyMod {
  /// Shift. Without [kittyReportAllKeysAsEscapeCodes], a typed capital letter
  /// has no [shift] and arrives as `A`.
  shift,

  /// Alt, or Option on a Mac when the terminal sends it as Alt.
  alt,

  /// Control.
  ctrl,

  /// Meta. Only the Kitty keyboard protocol reports it.
  meta,

  /// Hyper. Only the Kitty keyboard protocol reports it.
  hyper,

  /// The Windows key, or Command on a Mac. Named `super` in a keystroke. Only
  /// the Kitty keyboard protocol reports it.
  superKey,

  /// Caps Lock is on. It is not part of a keystroke.
  capsLock,

  /// Num Lock is on. It is not part of a keystroke.
  numLock,

  /// Scroll Lock is on. The input decoder does not report it, and it is not
  /// part of a keystroke.
  scrollLock,
}

/// One key with its modifiers and the text that it types.
///
/// Most apps match `KeyMsg.key`, the name that [keystroke] gives, and read
/// [text] only for typed input.
final class TeaKey {
  /// Makes a key, for tests and for messages that an app sends itself. A letter
  /// is `TeaKey(code: KeyCode.rune, text: 'a')`.
  const TeaKey({
    required this.code,
    this.text = '',
    this.modifiers = const <KeyMod>{},
    this.codePoint,
    this.baseCode,
    this.shiftedCode,
    this.associatedText = '',
    this.isRepeat = false,
  });

  /// Which key it is. A key that types a character is [KeyCode.rune], with the
  /// character in [text].
  final KeyCode code;

  /// The character of a [KeyCode.rune] key, and empty for keys such as Enter.
  ///
  /// With Ctrl or Alt it is still set (`c` for `ctrl+c`), so look at
  /// [modifiers] before you insert it. From the Kitty keyboard protocol it can
  /// be empty then; [codePoint] has the character.
  final String text;

  /// The modifiers that were held and the locks that were on.
  final Set<KeyMod> modifiers;

  /// The key's Unicode or Kitty code point from CSI-u or xterm
  /// `modifyOtherKeys`, or null when the terminal did not send one.
  final int? codePoint;

  /// The code point of the same key on the standard (US) layout, or null.
  /// Reported only with [kittyReportAlternateKeys].
  final int? baseCode;

  /// The code point of the key with Shift, or null. Reported only with
  /// [kittyReportAlternateKeys].
  final int? shiftedCode;

  /// The text that the key types, or empty. Reported only with
  /// [kittyReportAssociatedText].
  final String associatedText;

  /// Whether the key repeats because it is held. Reported only with
  /// [kittyReportEventTypes]; without it every repeat looks like a new press.
  final bool isRepeat;

  /// The name of the key with its modifiers, such as `ctrl+c`, `shift+tab`,
  /// `up` or `a`.
  ///
  /// The modifiers come in the order ctrl, alt, shift, meta, hyper, super. The
  /// space bar is `space`. Locks are left out.
  String keystroke() {
    final parts = <String>[];
    if (modifiers.contains(KeyMod.ctrl)) parts.add('ctrl');
    if (modifiers.contains(KeyMod.alt)) parts.add('alt');
    if (modifiers.contains(KeyMod.shift)) parts.add('shift');
    if (modifiers.contains(KeyMod.meta)) parts.add('meta');
    if (modifiers.contains(KeyMod.hyper)) parts.add('hyper');
    if (modifiers.contains(KeyMod.superKey)) parts.add('super');
    parts.add(_codeName(code, text, codePoint));
    return parts.join('+');
  }

  @override
  String toString() => _codeName(code, text, codePoint);
}

/// Which key was pressed.
///
/// The comment of each value gives its name in `KeyMsg.key`. Keys that type a
/// character are all [rune]. The keypad, media, lock, modifier, Print Screen,
/// Pause and Menu keys, and F21 to F35, are reported only by terminals with
/// the Kitty keyboard protocol; others send a keypad key as the character or
/// arrow that it stands for.
///
/// On the keypad, Enter, the arrows, Page Up, Page Down, Home, End, Insert and
/// Delete have the name of the normal key, so `enter` matches both. Compare
/// [TeaKey.code] to tell them apart.
enum KeyCode {
  /// A key of the Kitty keyboard protocol that has no value here. Named
  /// `kitty+<code point>`, or `extended` without a [TeaKey.codePoint].
  extended,

  /// The up arrow. Named `up`.
  up,

  /// The down arrow. Named `down`.
  down,

  /// The right arrow. Named `right`.
  right,

  /// The left arrow. Named `left`.
  left,

  /// Home. Named `home`.
  home,

  /// End. Named `end`.
  end,

  /// Page Up. Named `pgup`.
  pageUp,

  /// Page Down. Named `pgdown`.
  pageDown,

  /// Insert. Named `insert`.
  insert,

  /// Delete, which removes the character after the cursor. Named `delete`.
  delete,

  /// Backspace. Named `backspace`.
  backspace,

  /// Tab. Named `tab`.
  tab,

  /// Enter. Named `enter`.
  enter,

  /// Escape. Named `esc`.
  escape,

  /// The space key. Named `space`. The space bar alone arrives as [rune] with
  /// text `' '`; the decoder also uses this value for Kitty code point 0 (NUL)
  /// without text, with [KeyMod.ctrl] added.
  space,

  /// F1. Named `f1`.
  f1,

  /// F2. Named `f2`.
  f2,

  /// F3. Named `f3`.
  f3,

  /// F4. Named `f4`.
  f4,

  /// F5. Named `f5`.
  f5,

  /// F6. Named `f6`.
  f6,

  /// F7. Named `f7`.
  f7,

  /// F8. Named `f8`.
  f8,

  /// F9. Named `f9`.
  f9,

  /// F10. Named `f10`.
  f10,

  /// F11. Named `f11`.
  f11,

  /// F12. Named `f12`.
  f12,

  /// F13. Named `f13`.
  f13,

  /// F14. Named `f14`.
  f14,

  /// F15. Named `f15`.
  f15,

  /// F16. Named `f16`.
  f16,

  /// F17. Named `f17`.
  f17,

  /// F18. Named `f18`.
  f18,

  /// F19. Named `f19`.
  f19,

  /// F20. Named `f20`.
  f20,

  /// F21. Named `f21`.
  f21,

  /// F22. Named `f22`.
  f22,

  /// F23. Named `f23`.
  f23,

  /// F24. Named `f24`.
  f24,

  /// F25. Named `f25`.
  f25,

  /// F26. Named `f26`.
  f26,

  /// F27. Named `f27`.
  f27,

  /// F28. Named `f28`.
  f28,

  /// F29. Named `f29`.
  f29,

  /// F30. Named `f30`.
  f30,

  /// F31. Named `f31`.
  f31,

  /// F32. Named `f32`.
  f32,

  /// F33. Named `f33`.
  f33,

  /// F34. Named `f34`.
  f34,

  /// F35. Named `f35`.
  f35,

  /// F36. Named `f36`. The input decoder does not report it.
  f36,

  /// F37. Named `f37`. The input decoder does not report it.
  f37,

  /// F38. Named `f38`. The input decoder does not report it.
  f38,

  /// F39. Named `f39`. The input decoder does not report it.
  f39,

  /// F40. Named `f40`. The input decoder does not report it.
  f40,

  /// F41. Named `f41`. The input decoder does not report it.
  f41,

  /// F42. Named `f42`. The input decoder does not report it.
  f42,

  /// F43. Named `f43`. The input decoder does not report it.
  f43,

  /// F44. Named `f44`. The input decoder does not report it.
  f44,

  /// F45. Named `f45`. The input decoder does not report it.
  f45,

  /// F46. Named `f46`. The input decoder does not report it.
  f46,

  /// F47. Named `f47`. The input decoder does not report it.
  f47,

  /// F48. Named `f48`. The input decoder does not report it.
  f48,

  /// F49. Named `f49`. The input decoder does not report it.
  f49,

  /// F50. Named `f50`. The input decoder does not report it.
  f50,

  /// F51. Named `f51`. The input decoder does not report it.
  f51,

  /// F52. Named `f52`. The input decoder does not report it.
  f52,

  /// F53. Named `f53`. The input decoder does not report it.
  f53,

  /// F54. Named `f54`. The input decoder does not report it.
  f54,

  /// F55. Named `f55`. The input decoder does not report it.
  f55,

  /// F56. Named `f56`. The input decoder does not report it.
  f56,

  /// F57. Named `f57`. The input decoder does not report it.
  f57,

  /// F58. Named `f58`. The input decoder does not report it.
  f58,

  /// F59. Named `f59`. The input decoder does not report it.
  f59,

  /// F60. Named `f60`. The input decoder does not report it.
  f60,

  /// F61. Named `f61`. The input decoder does not report it.
  f61,

  /// F62. Named `f62`. The input decoder does not report it.
  f62,

  /// F63. Named `f63`. The input decoder does not report it.
  f63,

  /// Begin: the middle key of the keypad without Num Lock. Named `begin`. The
  /// input decoder reports that key as [keypadBegin].
  begin,

  /// The Caps Lock key itself. Named `capsLock`.
  capsLock,

  /// The Scroll Lock key itself. Named `scrollLock`.
  scrollLock,

  /// The Num Lock key itself. Named `numLock`.
  numLock,

  /// Print Screen. Named `printScreen`.
  printScreen,

  /// Pause. Named `pause`.
  pause,

  /// The menu key, which opens a context menu. Named `menu`.
  menu,

  /// Enter on the keypad. Named `enter`.
  keypadEnter,

  /// `=` on the keypad. Named `keypadEqual`.
  keypadEqual,

  /// `*` on the keypad. Named `keypadMultiply`.
  keypadMultiply,

  /// `+` on the keypad. Named `keypadPlus`.
  keypadPlus,

  /// The separator on the keypad. Named `keypadSeparator`.
  keypadSeparator,

  /// `-` on the keypad. Named `keypadMinus`.
  keypadMinus,

  /// The decimal point on the keypad. Named `keypadDecimal`.
  keypadDecimal,

  /// `/` on the keypad. Named `keypadDivide`.
  keypadDivide,

  /// The digit 0 on the keypad. Named `keypad0`.
  keypad0,

  /// The digit 1 on the keypad. Named `keypad1`.
  keypad1,

  /// The digit 2 on the keypad. Named `keypad2`.
  keypad2,

  /// The digit 3 on the keypad. Named `keypad3`.
  keypad3,

  /// The digit 4 on the keypad. Named `keypad4`.
  keypad4,

  /// The digit 5 on the keypad. Named `keypad5`.
  keypad5,

  /// The digit 6 on the keypad. Named `keypad6`.
  keypad6,

  /// The digit 7 on the keypad. Named `keypad7`.
  keypad7,

  /// The digit 8 on the keypad. Named `keypad8`.
  keypad8,

  /// The digit 9 on the keypad. Named `keypad9`.
  keypad9,

  /// Left arrow on the keypad. Named `left`.
  keypadLeft,

  /// Right arrow on the keypad. Named `right`.
  keypadRight,

  /// Up arrow on the keypad. Named `up`.
  keypadUp,

  /// Down arrow on the keypad. Named `down`.
  keypadDown,

  /// Page Up on the keypad. Named `pgup`.
  keypadPageUp,

  /// Page Down on the keypad. Named `pgdown`.
  keypadPageDown,

  /// Home on the keypad. Named `home`.
  keypadHome,

  /// End on the keypad. Named `end`.
  keypadEnd,

  /// Insert on the keypad. Named `insert`.
  keypadInsert,

  /// Delete on the keypad. Named `delete`.
  keypadDelete,

  /// The middle key without Num Lock on the keypad. Named `keypadBegin`.
  keypadBegin,

  /// The media key for play. Named `mediaPlay`.
  mediaPlay,

  /// The media key for pause. Named `mediaPause`.
  mediaPause,

  /// The media key that plays or pauses. Named `mediaPlayPause`.
  mediaPlayPause,

  /// The media key for reverse. Named `mediaReverse`.
  mediaReverse,

  /// The media key for stop. Named `mediaStop`.
  mediaStop,

  /// The media key for fast forward. Named `mediaFastForward`.
  mediaFastForward,

  /// The media key for rewind. Named `mediaRewind`.
  mediaRewind,

  /// The media key for the next track. Named `mediaNext`.
  mediaNext,

  /// The media key for the previous track. Named `mediaPrevious`.
  mediaPrevious,

  /// The media key for record. Named `mediaRecord`.
  mediaRecord,

  /// Volume down. Named `volumeDown`.
  volumeDown,

  /// Volume up. Named `volumeUp`.
  volumeUp,

  /// Mute. Named `volumeMute`.
  volumeMute,

  /// The left Shift key on its own. Named `leftShift`.
  leftShift,

  /// The left Control key on its own. Named `leftControl`.
  leftControl,

  /// The left Alt key on its own. Named `leftAlt`.
  leftAlt,

  /// The left Super key on its own. Named `leftSuper`.
  leftSuper,

  /// The left Hyper key on its own. Named `leftHyper`.
  leftHyper,

  /// The left Meta key on its own. Named `leftMeta`.
  leftMeta,

  /// The right Shift key on its own. Named `rightShift`.
  rightShift,

  /// The right Control key on its own. Named `rightControl`.
  rightControl,

  /// The right Alt key on its own. Named `rightAlt`.
  rightAlt,

  /// The right Super key on its own. Named `rightSuper`.
  rightSuper,

  /// The right Hyper key on its own. Named `rightHyper`.
  rightHyper,

  /// The right Meta key on its own. Named `rightMeta`.
  rightMeta,

  /// AltGr on many European layouts (ISO level 3 shift). Named
  /// `isoLevel3Shift`.
  isoLevel3Shift,

  /// The ISO level 5 shift key of some layouts. Named `isoLevel5Shift`.
  isoLevel5Shift,

  /// A key that types a character. Named by its [TeaKey.text] (or
  /// [TeaKey.codePoint] when text is empty, else `rune`), such as `a`, `A` or
  /// `ü`; a space is named `space`.
  rune,

  /// An escape sequence or byte that names no known key. Named `unknown`.
  unknown,
}

String _codeName(KeyCode code, String text, int? codePoint) {
  if (code == KeyCode.rune) {
    if (text == ' ') return 'space';
    if (text.isNotEmpty) return text;
    // Ctrl+Space from the Kitty keyboard protocol has no text.
    if (codePoint == 0x20) return 'space';
    if (codePoint != null && codePoint >= 0 && codePoint <= 0x10ffff) {
      return String.fromCharCode(codePoint);
    }
    return 'rune';
  }
  return switch (code) {
    KeyCode.up || KeyCode.keypadUp => 'up',
    KeyCode.down || KeyCode.keypadDown => 'down',
    KeyCode.right || KeyCode.keypadRight => 'right',
    KeyCode.left || KeyCode.keypadLeft => 'left',
    KeyCode.home || KeyCode.keypadHome => 'home',
    KeyCode.end || KeyCode.keypadEnd => 'end',
    KeyCode.pageUp || KeyCode.keypadPageUp => 'pgup',
    KeyCode.pageDown || KeyCode.keypadPageDown => 'pgdown',
    KeyCode.insert || KeyCode.keypadInsert => 'insert',
    KeyCode.delete || KeyCode.keypadDelete => 'delete',
    KeyCode.backspace => 'backspace',
    KeyCode.tab => 'tab',
    KeyCode.enter || KeyCode.keypadEnter => 'enter',
    KeyCode.escape => 'esc',
    KeyCode.space => 'space',
    KeyCode.f1 => 'f1',
    KeyCode.f2 => 'f2',
    KeyCode.f3 => 'f3',
    KeyCode.f4 => 'f4',
    KeyCode.f5 => 'f5',
    KeyCode.f6 => 'f6',
    KeyCode.f7 => 'f7',
    KeyCode.f8 => 'f8',
    KeyCode.f9 => 'f9',
    KeyCode.f10 => 'f10',
    KeyCode.f11 => 'f11',
    KeyCode.f12 => 'f12',
    KeyCode.extended => codePoint == null ? 'extended' : 'kitty+$codePoint',
    KeyCode.unknown => 'unknown',
    _ => code.name,
  };
}

/// A key event: a [KeyPressMsg] or, when the app asked for them, a
/// [KeyReleaseMsg].
///
/// Match [KeyPressMsg] in `update`. An app that matches [KeyMsg] acts twice for
/// each key once `KeyboardEnhancements.reportEventTypes` is on.
///
/// ```dart
/// case KeyPressMsg(key: 'q' || 'ctrl+c'):
///   return (this, quit);
/// ```
abstract class KeyMsg extends Msg {
  /// Wraps [keyEvent].
  KeyMsg(this.keyEvent);

  /// The key, its modifiers and its text.
  final TeaKey keyEvent;

  /// The name of the key with its modifiers, such as `ctrl+c` or `up`. See
  /// [TeaKey.keystroke].
  String get key => keyEvent.keystroke();

  /// The same as [key].
  String keystroke() => keyEvent.keystroke();
}

/// A key was pressed, or repeats because it is held (see [TeaKey.isRepeat]).
///
/// Match it by [key]: `up`, `enter`, `ctrl+c`, `shift+tab`, `a`, `A`, `space`.
final class KeyPressMsg extends KeyMsg {
  /// Makes a key press. Tests can use `TuiTester.press` instead.
  KeyPressMsg(super.keyEvent);
  @override
  String toString() => key;
}

/// A key was released. Sent only when the view sets
/// `KeyboardEnhancements.reportEventTypes` and the terminal has the Kitty
/// keyboard protocol.
final class KeyReleaseMsg extends KeyMsg {
  /// Makes a key release.
  KeyReleaseMsg(super.keyEvent);
  @override
  String toString() => key;
}

/// A mouse button or a direction of the wheel.
enum MouseButton {
  /// No button: the mouse moved without one, or a release did not name one.
  none,

  /// The left button.
  left,

  /// The middle button, or the wheel when it is pressed.
  middle,

  /// The right button.
  right,

  /// The wheel turned up.
  wheelUp,

  /// The wheel turned down.
  wheelDown,

  /// The wheel turned or tilted left.
  wheelLeft,

  /// The wheel turned or tilted right.
  wheelRight,

  /// The side button that goes back in a browser.
  backward,

  /// The side button that goes forward in a browser.
  forward,

  /// An extra button that some mice have.
  button10,

  /// An extra button that some mice have.
  button11,
}

/// Where a mouse event happened, and with which button.
final class Mouse {
  /// Makes a mouse state, for tests and for messages that an app sends itself.
  const Mouse({
    required this.x,
    required this.y,
    required this.button,
    this.modifiers = const <KeyMod>{},
  });

  /// The column, counted from 0 at the left of the terminal.
  final int x;

  /// The row, counted from 0 at the top of the terminal, not of the view. In
  /// the alternate screen the two are always the same.
  final int y;

  /// The button of the event, or [MouseButton.none].
  final MouseButton button;

  /// The modifiers that were held: [KeyMod.shift], [KeyMod.alt] and
  /// [KeyMod.ctrl]. Many terminals keep clicks with Shift for text selection.
  final Set<KeyMod> modifiers;

  @override
  String toString() => '$button@$x,$y';
}

/// A mouse event: [MouseClickMsg], [MouseReleaseMsg], [MouseWheelMsg] or
/// [MouseMotionMsg].
///
/// Sent only with `withMouseCellMotion`, `withMouseAllMotion` or a
/// `View.mouseMode` other than `MouseMode.none`. The program first gives it to
/// `View.onMouse` of the last view, then to `update`.
abstract interface class MouseMsg implements Msg {
  /// Where it happened, and with which button.
  Mouse get mouse;
}

/// A mouse button was pressed.
final class MouseClickMsg extends Msg implements MouseMsg {
  /// Makes a click. Tests use it to click on a cell.
  MouseClickMsg(this.mouse);
  @override
  final Mouse mouse;
}

/// A mouse button was released.
final class MouseReleaseMsg extends Msg implements MouseMsg {
  /// Makes a release.
  MouseReleaseMsg(this.mouse);
  @override
  final Mouse mouse;
}

/// The wheel was turned by one step. [Mouse.button] gives the direction.
final class MouseWheelMsg extends Msg implements MouseMsg {
  /// Makes a wheel step.
  MouseWheelMsg(this.mouse);
  @override
  final Mouse mouse;
}

/// The mouse moved to another cell.
///
/// In `MouseMode.cellMotion` (`withMouseCellMotion`) it comes only while a
/// button is held, which [Mouse.button] names. In `MouseMode.allMotion`
/// (`withMouseAllMotion`) it also comes without one, as [MouseButton.none].
final class MouseMotionMsg extends Msg implements MouseMsg {
  /// Makes a motion event.
  MouseMotionMsg(this.mouse);
  @override
  final Mouse mouse;
}

/// Sent by a `TextInputModel` when the user presses Enter and its `validate`
/// function refuses the value.
final class ValidationFailedMsg extends Msg {
  /// Makes a message for [value].
  ValidationFailedMsg(this.value);

  /// The text that was refused.
  final String value;
}
