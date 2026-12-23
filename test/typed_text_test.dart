import 'dart:convert';

import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/src/input_decoder.dart';
import 'package:test/test.dart';

/// [model] after the keys that a terminal with the Kitty keyboard protocol
/// sends as [bytes].
T _after<T extends Model>(T model, String bytes) {
  Model current = model;
  for (final msg in TerminalInputDecoder().feed(utf8.encode(bytes))) {
    current = current.update(msg).$1;
  }
  return current as T;
}

void main() {
  // Shift+a, Caps Lock b, Num Lock c, Shift+Space, then Ctrl+d and Alt+e.
  const keys = '\x1b[97;2u\x1b[98;65u\x1b[99;129u\x1b[32;2u'
      '\x1b[100;5u\x1b[101;3u';

  test('text fields take letters with Shift and the locks as key codes', () {
    expect(_after(TextInputModel(), keys).value, 'ABc ');
    expect(_after(TextAreaModel(), keys).value, 'ABc ');
    final list = ListModel(items: const [], filterMode: true);
    expect(_after(list, keys).filter, 'ABc ');
    final palette = CommandPaletteModel<int>(
        commands: const [PaletteCommand('ABc '), PaletteCommand('other')]);
    expect(_after(palette, keys).view().content, isNot(contains('other')));
  });

  test('a prompt takes them too', () async {
    final answer = await promptInput('Name?', options: [
      withInput(Stream.value(utf8.encode('$keys\r'))),
      withoutRenderer(),
    ]);
    expect(answer, 'ABc ');
  });
}
