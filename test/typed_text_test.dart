import 'dart:async';
import 'dart:convert';

import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/src/dev/devtools_model.dart';
import 'package:dart_tui/src/dev/inspect_log.dart';
import 'package:dart_tui/src/input_decoder.dart';
import 'package:dart_tui/src/program.dart'
    show SyncPromptInput, syncPromptInputKey;
import 'package:dart_tui/testing.dart' show CaptureSink;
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

/// [field] after editing it with the Kitty keyboard [bytes].
FormField _editField(FormField field, String bytes) {
  var current = field;
  for (final msg in TerminalInputDecoder().feed(utf8.encode(bytes))) {
    current = current.updateEditor(msg);
  }
  return current;
}

/// Byte source for a synchronous prompt test.
final class _SyncKeys implements SyncPromptInput {
  _SyncKeys(String bytes) : _bytes = utf8.encode(bytes);

  final List<int> _bytes;
  int _index = 0;

  @override
  int readByte() => _index < _bytes.length ? _bytes[_index++] : -1;

  @override
  bool waitForByte(Duration timeout) => true;
}

Future<bool?> _confirmAsync(String bytes, {bool defaultValue = false}) =>
    promptConfirm(
      'Continue?',
      defaultValue: defaultValue,
      options: [
        withInput(Stream.value(utf8.encode(bytes))),
        withoutRenderer(),
      ],
    );

bool? _confirmSync(String bytes, {bool defaultValue = false}) => runZoned(
      () => promptConfirmSync(
        'Continue?',
        defaultValue: defaultValue,
        options: [withOutput(CaptureSink())],
      ),
      zoneValues: {syncPromptInputKey: _SyncKeys(bytes)},
    );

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

  test('confirm prompts accept Kitty Shift and lock keys, not Ctrl or Alt',
      () async {
    // Shift+y, Shift+n, Caps Lock y, Num Lock y.
    expect(await _confirmAsync('\x1b[121;2u'), isTrue);
    expect(await _confirmAsync('\x1b[110;2u', defaultValue: true), isFalse);
    expect(await _confirmAsync('\x1b[121;65u'), isTrue);
    expect(await _confirmAsync('\x1b[121;129u'), isTrue);
    expect(await _confirmAsync('\x1b[110;65u', defaultValue: true), isFalse);
    expect(await _confirmAsync('\x1b[110;129u', defaultValue: true), isFalse);

    // Ctrl+y, Alt+y, Ctrl+n, and Alt+n do not confirm.
    expect(await _confirmAsync('\x1b[121;5u'), isNull);
    expect(await _confirmAsync('\x1b[121;3u'), isNull);
    expect(await _confirmAsync('\x1b[110;5u', defaultValue: true), isNull);
    expect(await _confirmAsync('\x1b[110;3u', defaultValue: true), isNull);

    // Sync confirm prompt uses the same model.
    expect(_confirmSync('\x1b[121;2u'), isTrue);
    expect(_confirmSync('\x1b[110;2u', defaultValue: true), isFalse);
    expect(_confirmSync('\x1b[121;65u'), isTrue);
    expect(_confirmSync('\x1b[121;129u'), isTrue);
    expect(_confirmSync('\x1b[121;5u'), isNull);
    expect(_confirmSync('\x1b[121;3u'), isNull);
  });

  test('Field.confirm accepts Kitty Shift+Y and Shift+N, not Ctrl or Alt', () {
    final field = Field.confirm(key: 'ok');
    expect(_editField(field, '\x1b[121;2u').value, isTrue);
    expect(_editField(field, '\x1b[121;65u').value, isTrue);
    expect(_editField(field, '\x1b[121;129u').value, isTrue);
    expect(_editField(field, '\x1b[121;5u').value, isFalse);
    expect(_editField(field, '\x1b[121;3u').value, isFalse);

    final yesField = Field.confirm(key: 'ok', initial: true);
    expect(_editField(yesField, '\x1b[110;2u').value, isFalse);
    expect(_editField(yesField, '\x1b[110;5u').value, isTrue);
    expect(_editField(yesField, '\x1b[110;3u').value, isTrue);
  });

  test('ListModel jumps to bottom on Kitty Shift+G, not Ctrl or Alt', () {
    final list = ListModel(
      items: const [
        ListItem(title: 'first'),
        ListItem(title: 'second'),
        ListItem(title: 'third'),
      ],
    );
    expect(_after(list, '\x1b[103;5u').cursor, 0);
    expect(_after(list, '\x1b[103;3u').cursor, 0);
    expect(_after(list, '\x1b[103;2u').cursor, 2);
  });

  test('ViewportModel jumps to bottom on Kitty Shift+G, not Ctrl or Alt', () {
    final lines = [for (var i = 0; i < 10; i++) 'line $i'].join('\n');
    final viewport = ViewportModel(content: lines, width: 20, height: 3);
    expect(_after(viewport, '\x1b[103;5u').yOffset, 0);
    expect(_after(viewport, '\x1b[103;3u').yOffset, 0);
    expect(_after(viewport, '\x1b[103;2u').yOffset, 7);
  });

  test('DevtoolsModel jumps to bottom on Kitty Shift+G, not Ctrl or Alt', () {
    final log = InspectLog()..state = LinkState.connected;
    final start = DateTime(2026, 1, 2, 3, 4, 5).microsecondsSinceEpoch;
    log.addBatch({
      'version': 1,
      'run': 1,
      'events': [
        for (var i = 0; i < 10; i++)
          {
            'kind': 'msg',
            'at': start + i * 1000,
            'program': 1,
            'id': i,
            'type': 'TestMsg',
            'text': 'entry-$i',
            'us': 10,
          },
      ],
      'dropped': 0,
    });
    var devtools = DevtoolsModel(log: log);
    devtools = devtools.update(WindowSizeMsg(80, 7)).$1 as DevtoolsModel;
    devtools = devtools.update(KeyPressMsg(const TeaKey(code: KeyCode.home))).$1
        as DevtoolsModel;
    expect(devtools.view().content, contains('entry-0'));
    expect(devtools.view().content, isNot(contains('entry-9')));

    devtools = _after(devtools, '\x1b[103;5u\x1b[103;3u');
    expect(devtools.view().content, contains('entry-0'));
    expect(devtools.view().content, isNot(contains('entry-9')));

    devtools = _after(devtools, '\x1b[103;2u');
    expect(devtools.view().content, contains('entry-9'));
  });

  test('Field.date accepts Kitty digits, separators, and Shift/lock space', () {
    // Num Lock digits 2, 0, 2, 6, 1; shifted '/' separator; Num Lock 5.
    const kittyDate = '\x1b[50;129u\x1b[48;129u\x1b[50;129u\x1b[54;129u'
        '\x1b[49;129u\x1b[55:47;2u\x1b[53;129u';
    expect(
      _editField(Field.date(key: 'd'), kittyDate).value,
      CalendarDate(2026, 1, 5),
    );

    // Ctrl and Alt digits do not type into the field.
    expect(
        _editField(Field.date(key: 'd'), '\x1b[50;5u\x1b[50;3u').value, isNull);

    // Prepare year 2026 and partial month '1', then test KeyCode.space.
    final yearAndOne = _editField(Field.date(key: 'd'), '20261');

    // Shift, Caps Lock, Num Lock, and Scroll Lock on KeyCode.space advance.
    for (final mod in const [
      KeyMod.shift,
      KeyMod.capsLock,
      KeyMod.numLock,
      KeyMod.scrollLock,
    ]) {
      final afterSpace = yearAndOne.updateEditor(
        KeyPressMsg(TeaKey(code: KeyCode.space, modifiers: {mod})),
      );
      expect(
        _editField(afterSpace, '5').value,
        CalendarDate(2026, 1, 5),
        reason: 'KeyCode.space with $mod should act as a separator',
      );
    }

    // Kitty Shift+space also acts as a separator.
    expect(
      _editField(yearAndOne, '\x1b[32;2u5').value,
      CalendarDate(2026, 1, 5),
    );

    // Ctrl+space and Alt+space do not advance to day, so '2' completes month.
    for (final mod in const [KeyMod.ctrl, KeyMod.alt]) {
      final afterSpace = yearAndOne.updateEditor(
        KeyPressMsg(TeaKey(code: KeyCode.space, modifiers: {mod})),
      );
      final done = _editField(afterSpace, '215');
      expect(
        done.value,
        CalendarDate(2026, 12, 15),
        reason: 'KeyCode.space with $mod should be ignored',
      );
    }
  });

  test('keypad keys that come as key codes type their text', () {
    // Keypad 1 with Num Lock, keypad 2 with Ctrl, keypad Enter.
    const keys = '\x1b[57400;129;49u\x1b[57401;5u';
    expect(_after(TextInputModel(), keys).value, '1');
    expect(_after(TextAreaModel(), keys).value, '1');
  });
}
