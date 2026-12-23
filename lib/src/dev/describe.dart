/// What `dart_tui devtools` may show of a message, a command result and a
/// model. This is the redaction boundary: text leaves the app only through
/// here.
///
/// The rule: a summary holds numbers, enum names and keys that cannot reveal
/// typed text. Text that a user, the app or the environment supplied is
/// hidden, and so is the `toString()` of a class dart_tui does not know.
/// Only `raw` shows it, except environment values, which are never shown.
///
/// Internal. Not exported.
library;

import '../cmd.dart';
import '../msg.dart';

/// Stands in for text that is not shown.
const hiddenText = '[hidden]';

/// Maximum UTF-16 units kept from a message, command result or error summary
/// before clipping with `…`.
const maxSummary = 300;

/// Maximum UTF-16 units kept from a model's text before clipping with `…`.
const maxModelText = 20000;

/// [msg]'s fields as a short summary without its type, clipped to
/// [maxSummary] UTF-16 units. Empty when there is nothing to add to the type.
///
/// Without [raw], typed characters, pasted text and other free text come back
/// as [hiddenText], and an unknown class gives an empty string. With [raw],
/// free text may span multiple lines, while environment values still stay
/// hidden (only variable names are shown). Never throws.
String describeMsg(Msg msg, {bool raw = false}) {
  try {
    return clip(_describe(msg, raw), maxSummary);
  } catch (_) {
    return '';
  }
}

String _describe(Msg msg, bool raw) {
  String text(String value) => raw ? value : hiddenText;
  return switch (msg) {
    KeyMsg() => raw ? msg.keyEvent.keystroke() : describeKey(msg.keyEvent),
    MouseMsg(:final mouse) => [
        for (final mod in mouse.modifiers) '${mod.name}+',
        '${mouse.button.name} at ${mouse.x},${mouse.y}',
      ].join(),
    // The id is any object the app chose, so it stays out.
    TickMsg(:final tag) => tag == 0 ? '' : 'tag $tag',
    WindowSizeMsg(:final width, :final height) => '${width}x$height',
    BatchMsg(:final cmds) ||
    SequenceMsg(:final cmds) =>
      _count(cmds, 'command'),
    ColorProfileMsg(:final profile) => profile.name,
    ForegroundColorMsg(:final rgb) ||
    BackgroundColorMsg(:final rgb) ||
    CursorColorMsg(:final rgb) =>
      '#${(rgb & 0xffffff).toRadixString(16).padLeft(6, '0')}',
    ModeReportMsg(:final mode, :final value) => 'mode $mode = $value',
    CursorPositionMsg(:final x, :final y) => '$x,$y',
    KeyboardEnhancementsMsg(:final flags) => 'flags $flags',
    ScrollMsg(:final lines, :final up) => '${up ? 'up' : 'down'} $lines',
    // Free text.
    PasteMsg(:final content) || ClipboardMsg(:final content) => text(content),
    SetClipboardMsg(:final value) ||
    SetPrimaryClipboardMsg(:final value) ||
    ValidationFailedMsg(:final value) =>
      text(value),
    RawMsg(:final value) => raw ? safeToString(value) : hiddenText,
    PrintLineMsg(:final messageBody) => text(messageBody),
    SetWindowTitleMsg(:final title) => text(title),
    CapabilityMsg(:final content) => text(content),
    TerminalVersionMsg(:final name) ||
    RequestCapabilityMsg(:final name) =>
      text(name),
    // Environment values are never shown, also not with raw: they hold
    // tokens, and nobody turns raw on to read them.
    EnvMsg(:final environment) => raw
        ? environment.keys.join(' ')
        : '${_count(environment.keys, 'variable')} $hiddenText',
    ExecMsg(:final cmd, :final args, :final env) => raw
        ? [
            cmd,
            ...args,
            if (env != null && env.isNotEmpty) '(sets ${env.keys.join(' ')})',
          ].join(' ')
        : hiddenText,
    // Classes without fields.
    QuitMsg() ||
    InterruptMsg() ||
    SuspendMsg() ||
    ResumeMsg() ||
    ClearScreenMsg() ||
    PasteStartMsg() ||
    PasteEndMsg() ||
    FocusMsg() ||
    BlurMsg() ||
    RequestWindowSizeMsg() ||
    RequestTerminalVersionMsg() ||
    RequestForegroundColorMsg() ||
    RequestBackgroundColorMsg() ||
    RequestCursorColorMsg() ||
    RequestCursorPositionMsg() ||
    ReadClipboardMsg() ||
    ReadPrimaryClipboardMsg() ||
    EnterAltScreenMsg() ||
    ExitAltScreenMsg() ||
    HideCursorMsg() ||
    ShowCursorMsg() ||
    ClearScrollAreaMsg() =>
      '',
    // The app's own message: its toString can hold anything.
    _ => raw ? _ownText(msg) : '',
  };
}

/// [key]'s keystroke when it cannot reveal typed text (such as `enter`,
/// `ctrl+c` or `shift+up`), else [hiddenText].
String describeKey(TeaKey key) =>
    _typesText(key) ? hiddenText : key.keystroke();

/// Whether [key] can stand for a character the user typed. Modifiers do not
/// show either then: shift alone tells the case of a letter.
bool _typesText(TeaKey key) {
  if (key.associatedText.isNotEmpty) return true;
  switch (key.code) {
    case KeyCode.rune:
      // Ctrl+letter is a command. With alt it can be AltGr, which types.
      // Judge the character that keystroke() would print.
      final runes = key.text.runes;
      final point = runes.isEmpty
          ? key.codePoint ?? -1
          : runes.length == 1
              ? runes.single
              : -1;
      final letter =
          point >= 0x61 && point <= 0x7a || point >= 0x41 && point <= 0x5a;
      return !(letter &&
          key.modifiers.contains(KeyMod.ctrl) &&
          !key.modifiers.contains(KeyMod.alt));
    case KeyCode.space:
    case KeyCode.extended: // Its name holds the code point.
    case KeyCode.unknown:
    // As keys of their own (Kitty protocol) these tell a letter's case or
    // AltGr / Option composition.
    case KeyCode.capsLock:
    case KeyCode.leftShift:
    case KeyCode.rightShift:
    case KeyCode.leftAlt:
    case KeyCode.rightAlt:
    case KeyCode.isoLevel3Shift:
    case KeyCode.isoLevel5Shift:
    case KeyCode.keypadEqual:
    case KeyCode.keypadMultiply:
    case KeyCode.keypadPlus:
    case KeyCode.keypadSeparator:
    case KeyCode.keypadMinus:
    case KeyCode.keypadDecimal:
    case KeyCode.keypadDivide:
    case KeyCode.keypad0:
    case KeyCode.keypad1:
    case KeyCode.keypad2:
    case KeyCode.keypad3:
    case KeyCode.keypad4:
    case KeyCode.keypad5:
    case KeyCode.keypad6:
    case KeyCode.keypad7:
    case KeyCode.keypad8:
    case KeyCode.keypad9:
      return true;
    default:
      return false;
  }
}

/// [value]'s own text, or an empty string for the default
/// `Instance of 'X'`, which only repeats the type.
String _ownText(Object value) {
  final text = safeToString(value);
  return text == "Instance of '${value.runtimeType}'" ? '' : text;
}

/// `value.toString()`, or `'toString threw <type>'` when it throws: an app's
/// `toString` must not break the app because someone looks at it.
String safeToString(Object value) {
  try {
    return value.toString();
  } catch (error) {
    return 'toString threw ${error.runtimeType}';
  }
}

/// Up to the first [max] UTF-16 units of [text], followed by `…` when
/// truncated. Returns an empty string when [max] is 0 or less, and backs up
/// one unit to avoid splitting a surrogate pair.
String clip(String text, int max) {
  if (max <= 0) return '';
  if (text.length <= max) return text;
  // Do not split a surrogate pair.
  final cut = text.codeUnitAt(max - 1) & 0xfc00 == 0xd800 ? max - 1 : max;
  return '${text.substring(0, cut)}…';
}

String _count(Iterable<Object?> items, String noun) =>
    '${items.length} $noun${items.length == 1 ? '' : 's'}';
