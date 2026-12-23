import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/src/program.dart'
    show SyncPromptInput, promptExitKey, syncPromptInputKey;
import 'package:dart_tui/testing.dart';
import 'package:test/test.dart';

const _space = TeaKey(code: KeyCode.rune, text: ' ');
const _down = TeaKey(code: KeyCode.down);

const _aPress = '\x1b[97;1:1u';
const _aRelease = '\x1b[97;1:3u';
const _yPress = '\x1b[121;1:1u';
const _enterPress = '\x1b[13;1:1u';
const _enterRelease = '\x1b[13;1:3u';
const _escRelease = '\x1b[27;1:3u';
const _spacePress = '\x1b[32;1:1u';
const _spaceRelease = '\x1b[32;1:3u';
const _downPress = '\x1b[1;1:1B';
const _downRelease = '\x1b[1;1:3B';
const _ctrlCRelease = '\x1b[99;5:3u';

List<ProgramOption> _input(String keys) => [
      withInput(Stream.value(utf8.encode(keys))),
      withOutput(CaptureSink()),
      withoutRenderer(),
      withPlainMode(false),
      withEnvironment(const {}),
      withoutSignalHandler(),
    ];

final class _SyncInput implements SyncPromptInput {
  _SyncInput(String keys) : _bytes = utf8.encode(keys);

  final List<int> _bytes;
  int _index = 0;

  @override
  int readByte() => _index < _bytes.length ? _bytes[_index++] : -1;

  @override
  bool waitForByte(Duration timeout) => _index < _bytes.length;
}

/// Models get releases once a view sets `reportEventTypes`.
void main() {
  test('components act on a key press and not on its release', () {
    final ten = [for (var i = 0; i < 10; i++) '$i'];
    for (final (model, key) in <(Model, TeaKey)>[
      (
        MultiSelectModel(items: const [MultiSelectItem(label: 'a')]),
        _space,
      ),
      (SelectListModel(items: ten), _down),
      (ListModel(items: [for (final t in ten) ListItem(title: t)]), _down),
      (
        ViewportModel(content: ten.join('\n'), width: 5, height: 3),
        _down,
      ),
      (
        TreeModel(
            root: const TreeNode(label: 'r', children: [TreeNode(label: 'c')])),
        _space,
      ),
      (
        TableModel(
          columns: const [TableColumn(title: 'a', width: 3)],
          rows: [
            for (final t in ten) [t]
          ],
        ),
        _down,
      ),
      (
        TabsModel(tabs: const [('a', '1'), ('b', '2'), ('c', '3')]),
        const TeaKey(code: KeyCode.right),
      ),
      (
        PaginatorModel(page: 0, totalPages: 5),
        const TeaKey(code: KeyCode.right),
      ),
      (TextInputModel(), _space),
      (TextAreaModel(), const TeaKey(code: KeyCode.enter)),
      (
        FilePickerModel(currentDir: '.', loading: false),
        const TeaKey(code: KeyCode.rune, text: 'h'),
      ),
      (
        Form([
          Group([
            Field.input(key: 'a', title: 'A'),
            Field.input(key: 'b', title: 'B'),
            Field.input(key: 'c', title: 'C'),
          ])
        ]),
        const TeaKey(code: KeyCode.tab),
      ),
    ]) {
      final name = '${model.runtimeType}';
      final pressed = model.update(KeyPressMsg(key)).$1;
      expect(identical(pressed, model), isFalse, reason: '$name, press');
      final (released, cmd) = pressed.update(KeyReleaseMsg(key));
      expect(released, same(pressed), reason: '$name, release');
      expect(cmd, isNull, reason: name);
    }
  });

  group('async prompts ignore key release events', () {
    test('promptInput ignores key release', () async {
      final value = await promptInput(
        'Name',
        options: _input('$_aPress$_aRelease$_enterPress'),
      );
      expect(value, 'a');
    });

    test('promptSelect ignores key release', () async {
      final value = await promptSelect(
        ['a', 'b', 'c'],
        options: _input('$_downPress$_downRelease$_enterPress'),
      );
      expect(value, 'b');
    });

    test('promptMultiSelect ignores stale release events', () async {
      final value = await promptMultiSelect(
        ['a', 'b', 'c'],
        options: _input(
          '$_spacePress$_spaceRelease$_enterRelease'
          '$_downPress$_spacePress$_enterPress',
        ),
      );
      expect(value, ['a', 'b']);
    });

    test('promptConfirm ignores Enter release', () async {
      final value = await promptConfirm(
        'Ok?',
        options: _input('$_enterRelease$_yPress'),
      );
      expect(value, isTrue);
    });
  });

  group('gum helpers ignore key release events', () {
    test('filter ignores Enter and Esc releases', () async {
      final afterEnter = await filter(
        ['alpha', 'beta'],
        options: _input('${_enterRelease}b\r'),
      );
      expect(afterEnter, 'beta');

      final afterEsc = await filter(
        ['alpha', 'beta'],
        options: _input('${_escRelease}b\r'),
      );
      expect(afterEsc, 'beta');
    });

    test('pager stays open on key release and quits on q press', () async {
      final t = TuiTester.run(() => pager('hi'));
      addTearDown(t.dispose);

      await t.send(
        KeyReleaseMsg(const TeaKey(code: KeyCode.rune, text: 'q')),
      );
      await pumpEventQueue();
      expect(t.isRunning, isTrue);

      await t.send(KeyReleaseMsg(const TeaKey(code: KeyCode.escape)));
      await pumpEventQueue();
      expect(t.isRunning, isTrue);

      await t.send(
        KeyReleaseMsg(const TeaKey(
          code: KeyCode.rune,
          text: 'c',
          modifiers: {KeyMod.ctrl},
        )),
      );
      await pumpEventQueue();
      expect(t.isRunning, isTrue);

      await t.press('q');
      await t.done();
    });
  });

  test('promptInputSync ignores key and Ctrl+C releases', () {
    var exited = false;
    final value = runZoned(
      () => promptInputSync('Name', options: [
        withOutput(CaptureSink()),
        withoutRenderer(),
        withPlainMode(false),
        withEnvironment(const {}),
      ]),
      zoneValues: {
        syncPromptInputKey: _SyncInput(
          '$_aPress$_aRelease$_ctrlCRelease$_enterPress',
        ),
        promptExitKey: (int code) {
          exited = true;
          throw StateError('exit $code');
        },
      },
    );
    expect(exited, isFalse);
    expect(value, 'a');
  });

  test('FormField.updateEditor acts on press and ignores release', () {
    for (final (field, key) in <(FormField, TeaKey)>[
      (Field.select(key: 's', options: ['a', 'b', 'c']), _down),
      (Field.multiSelect(key: 'm', options: ['a', 'b']), _space),
      (
        Field.confirm(key: 'c', initial: false),
        const TeaKey(code: KeyCode.right),
      ),
      (
        Field.date(key: 'd', initial: CalendarDate(2026, 3, 14)),
        const TeaKey(code: KeyCode.up),
      ),
      (
        Field.time(key: 't', initial: ClockTime(10, 0)),
        const TeaKey(code: KeyCode.up),
      ),
    ]) {
      final pressed = field.updateEditor(KeyPressMsg(key));
      expect(identical(pressed, field), isFalse, reason: '${field.key}, press');
      expect(
        pressed.value,
        isNot(equals(field.value)),
        reason: '${field.key}, value',
      );
      final released = pressed.updateEditor(KeyReleaseMsg(key));
      expect(released, same(pressed), reason: '${field.key}, release');
    }
  });

  test('Form with AsyncCheck ignores key release while waiting', () async {
    final answer = Completer<String?>();
    var calls = 0;
    final check = AsyncCheck<String>(
      (_) {
        calls++;
        return answer.future;
      },
      debounce: const Duration(hours: 1),
    );
    final form = Form([
      Group([
        Field.input(
          key: 'name',
          title: 'Name',
          initial: 'ada',
          validateAsync: check,
        ),
      ]),
    ]);
    final t = TuiTester(form);
    addTearDown(t.dispose);

    await t.press('enter');
    expect(calls, 1);
    expect(t.screen, contains('checking… · esc cancel'));
    final waiting = t.model;

    await t.send(KeyReleaseMsg(const TeaKey(code: KeyCode.escape)));
    await t.send(KeyReleaseMsg(const TeaKey(code: KeyCode.rune, text: 'x')));
    await t.send(
      KeyReleaseMsg(
        const TeaKey(code: KeyCode.tab, modifiers: {KeyMod.shift}),
      ),
    );
    expect(t.model, same(waiting));
    expect(t.screen, contains('checking… · esc cancel'));

    answer.complete(null);
    final result = await t.done();
    expect((result.outcome as FormValues).get<String>('name'), 'ada');
    expect(calls, 1);
  });

  test('Form with Field.file ignores key release events', () async {
    final dir = Directory.systemTemp.createTempSync('key_release_file_');
    addTearDown(() => dir.deleteSync(recursive: true));
    File('${dir.path}/a.txt').writeAsStringSync('a');
    File('${dir.path}/b.txt').writeAsStringSync('b');
    File('${dir.path}/c.txt').writeAsStringSync('c');

    final form = Form([
      Group([
        Field.file(key: 'file', title: 'File', initialDir: dir.path),
      ]),
    ]);
    final t = TuiTester(form);
    addTearDown(t.dispose);

    await t.waitFor((s) => s.contains('a.txt') && s.contains('c.txt'));
    await t.press('down');
    final before = t.model;

    await t.send(KeyReleaseMsg(_down));
    await t.send(KeyReleaseMsg(const TeaKey(code: KeyCode.enter)));
    await pumpEventQueue();
    expect(t.isRunning, isTrue);
    expect(t.model, same(before));

    await t.press('enter');
    final values = (await t.done()).outcome as FormValues;
    expect(values.get<String>('file'), endsWith('b.txt'));
  });
}
