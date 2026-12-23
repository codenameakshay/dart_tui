import 'msg.dart';

const _typing = {
  KeyMod.shift,
  KeyMod.capsLock,
  KeyMod.numLock,
  KeyMod.scrollLock,
};

/// The text that [key] types into a field, or null when it types none, such as
/// an arrow or a key with Ctrl or Alt. The Kitty keyboard protocol sends Shift
/// and the locks with the letter; its text already follows them.
///
/// Keypad keys that come as key codes type their text too.
String? typedText(TeaKey key) =>
    (key.code == KeyCode.rune || key.code.name.startsWith('keypad')) &&
            key.text.isNotEmpty &&
            _typing.containsAll(key.modifiers)
        ? key.text
        : null;
