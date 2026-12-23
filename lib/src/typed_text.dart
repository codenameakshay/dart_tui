import 'msg.dart';

const _typing = {
  KeyMod.shift,
  KeyMod.capsLock,
  KeyMod.numLock,
  KeyMod.scrollLock,
};

const _keypadText = {
  KeyCode.keypad0,
  KeyCode.keypad1,
  KeyCode.keypad2,
  KeyCode.keypad3,
  KeyCode.keypad4,
  KeyCode.keypad5,
  KeyCode.keypad6,
  KeyCode.keypad7,
  KeyCode.keypad8,
  KeyCode.keypad9,
  KeyCode.keypadDecimal,
  KeyCode.keypadDivide,
  KeyCode.keypadMultiply,
  KeyCode.keypadMinus,
  KeyCode.keypadPlus,
  KeyCode.keypadEqual,
  KeyCode.keypadSeparator,
};

/// The text that [key] types into a field, or null when it types none, such as
/// an arrow or a key with Ctrl or Alt. The Kitty keyboard protocol sends Shift
/// and the locks with the letter; its text already follows them.
///
/// Keypad digit and operator keys that come as key codes type their text too.
String? typedText(TeaKey key) =>
    (key.code == KeyCode.rune || _keypadText.contains(key.code)) &&
            key.text.isNotEmpty &&
            _typing.containsAll(key.modifiers)
        ? key.text
        : null;
