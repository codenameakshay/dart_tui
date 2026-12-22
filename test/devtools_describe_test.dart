// The redaction rules of `dart_tui devtools`, for every message class.
import 'dart:io';

import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/src/dev/describe.dart';
import 'package:dart_tui/testing.dart';
import 'package:test/test.dart';

const _secret = 'hunter2';

final class _TokenMsg extends Msg {
  @override
  String toString() => 'token=$_secret';
}

final class _PlainMsg extends Msg {}

final class _BrokenMsg extends Msg {
  @override
  String toString() => throw StateError(_secret);
}

final class _SecretError {
  @override
  String toString() => _secret;
}

final class _ThrowingKeyMsg implements KeyMsg {
  @override
  TeaKey get keyEvent => throw StateError(_secret);
  @override
  String get key => throw StateError(_secret);
  @override
  String keystroke() => throw StateError(_secret);
}

const _mouse = Mouse(x: 3, y: 4, button: MouseButton.left);

/// Every message class: an instance, with [_secret] in each free-text field,
/// and its default summary.
final Map<Msg, String> _all = {
  QuitMsg(): '',
  InterruptMsg(): '',
  SuspendMsg(): '',
  ResumeMsg(): '',
  TickMsg(DateTime(2026), id: _secret, tag: 2): 'tag 2',
  WindowSizeMsg(80, 24): '80x24',
  BatchMsg([quit, () => SetClipboardMsg(_secret)]): '2 commands',
  SequenceMsg([quit]): '1 command',
  ClearScreenMsg(): '',
  RawMsg(_secret): hiddenText,
  ExecMsg(
    cmd: '/bin/$_secret',
    args: ['--password', _secret],
    env: {'TOKEN': _secret},
  ): hiddenText,
  ColorProfileMsg(ColorProfile.ansi): 'ansi',
  ForegroundColorMsg(0xabcdef): '#abcdef',
  BackgroundColorMsg(1): '#000001',
  CursorColorMsg(0xffffff): '#ffffff',
  ClipboardMsg(content: _secret, selection: 99): hiddenText,
  PasteMsg(_secret): hiddenText,
  PasteStartMsg(): '',
  PasteEndMsg(): '',
  FocusMsg(): '',
  BlurMsg(): '',
  EnvMsg({'API_TOKEN': _secret}): '1 variable $hiddenText',
  CapabilityMsg(_secret): hiddenText,
  TerminalVersionMsg(_secret): hiddenText,
  ModeReportMsg(mode: 2026, value: 2): 'mode 2026 = 2',
  PrintLineMsg(_secret): hiddenText,
  CursorPositionMsg(x: 1, y: 2): '1,2',
  KeyboardEnhancementsMsg(3): 'flags 3',
  KeyPressMsg(const TeaKey(code: KeyCode.rune, text: 'h')): hiddenText,
  KeyReleaseMsg(const TeaKey(code: KeyCode.enter)): 'enter',
  MouseClickMsg(_mouse): 'left at 3,4',
  MouseReleaseMsg(_mouse): 'left at 3,4',
  MouseWheelMsg(_mouse): 'left at 3,4',
  MouseMotionMsg(_mouse): 'left at 3,4',
  ValidationFailedMsg(_secret): hiddenText,
  RequestWindowSizeMsg(): '',
  RequestTerminalVersionMsg(): '',
  RequestForegroundColorMsg(): '',
  RequestBackgroundColorMsg(): '',
  RequestCursorColorMsg(): '',
  RequestCursorPositionMsg(): '',
  RequestCapabilityMsg(_secret): hiddenText,
  SetClipboardMsg(_secret): hiddenText,
  ReadClipboardMsg(): '',
  SetPrimaryClipboardMsg(_secret): hiddenText,
  ReadPrimaryClipboardMsg(): '',
  EnterAltScreenMsg(): '',
  ExitAltScreenMsg(): '',
  HideCursorMsg(): '',
  ShowCursorMsg(): '',
  SetWindowTitleMsg(_secret): hiddenText,
  ClearScrollAreaMsg(): '',
  ScrollMsg(2, up: true): 'up 2',
  _TokenMsg(): '',
  _PlainMsg(): '',
  _BrokenMsg(): '',
};

void main() {
  test('no summary holds free text, for every message class', () {
    for (final MapEntry(key: msg, value: summary) in _all.entries) {
      expect(describeMsg(msg), summary, reason: '${msg.runtimeType}');
      expect(describeMsg(msg), isNot(contains(_secret)));
    }
  });

  test('the table above has every message class of the package', () {
    final declared = {
      for (final file in ['lib/src/msg.dart', 'lib/src/cmd.dart'])
        for (final match in RegExp(
                r'^final class (\w+) (?:extends (?:Key)?Msg|implements (?:Mouse)?Msg)\b',
                multiLine: true)
            .allMatches(File(file).readAsStringSync()))
          match[1]!,
    };
    expect(declared, hasLength(greaterThan(40)));
    expect({for (final msg in _all.keys) '${msg.runtimeType}'},
        containsAll(declared));
  });

  test('keys that type a character are hidden, whatever they are', () {
    for (final typed in [
      'a', 'Z', '7', '!', 'é', '界', '👍', 'space', //
      'alt+a', 'ctrl+alt+a', 'alt+space',
    ]) {
      final msg = typed == 'space'
          ? KeyPressMsg(const TeaKey(code: KeyCode.rune, text: ' '))
          : keyPressFor(typed);
      expect(describeMsg(msg), hiddenText, reason: typed);
    }
    for (final key in const [
      TeaKey(code: KeyCode.space),
      TeaKey(code: KeyCode.rune, text: 'A', modifiers: {KeyMod.shift}),
      TeaKey(code: KeyCode.keypad5),
      TeaKey(code: KeyCode.keypadDecimal),
      TeaKey(code: KeyCode.extended, codePoint: 0x68),
      TeaKey(code: KeyCode.capsLock),
      TeaKey(code: KeyCode.leftShift),
      TeaKey(code: KeyCode.leftAlt),
      TeaKey(code: KeyCode.rightAlt),
      TeaKey(code: KeyCode.enter, associatedText: 'x'),
      TeaKey(code: KeyCode.rune, codePoint: 0x68),
      TeaKey(
          code: KeyCode.rune,
          text: 'é',
          codePoint: 0x65,
          modifiers: {KeyMod.ctrl}),
      TeaKey(
          code: KeyCode.rune,
          text: 'h',
          associatedText: 'h',
          modifiers: {KeyMod.ctrl}),
    ]) {
      expect(describeMsg(KeyPressMsg(key)), hiddenText, reason: '${key.code}');
      expect(describeMsg(KeyReleaseMsg(key)), hiddenText);
    }
  });

  test('keys that type nothing show their name', () {
    for (final name in [
      'enter', 'tab', 'shift+tab', 'esc', 'backspace', 'delete', 'up', //
      'alt+left', 'pgdown', 'f5', 'ctrl+c', 'ctrl+x',
    ]) {
      expect(describeMsg(keyPressFor(name)), name);
    }
    expect(
      describeMsg(KeyPressMsg(const TeaKey(
          code: KeyCode.rune,
          text: 'c',
          codePoint: 3,
          modifiers: {KeyMod.ctrl}))),
      'ctrl+c',
    );
  });

  test('raw shows text, but never environment values', () {
    String raw(Msg msg) => describeMsg(msg, raw: true);
    expect(raw(keyPressFor('a')), 'a');
    expect(raw(PasteMsg(_secret)), _secret);
    expect(raw(_TokenMsg()), 'token=$_secret');
    expect(raw(_PlainMsg()), '');
    expect(raw(_BrokenMsg()), 'toString threw StateError');
    expect(raw(EnvMsg({'API_TOKEN': _secret, 'HOME': '/x'})), 'API_TOKEN HOME');
    expect(
      raw(ExecMsg(cmd: 'git', args: ['status'], env: {'TOKEN': _secret})),
      'git status (sets TOKEN)',
    );
    expect(raw(RawMsg(_SecretError())), _secret);
  });

  test('long text is cut between characters', () {
    final long = describeMsg(PasteMsg('${'x' * 299}👍👍'), raw: true);
    expect(long, '${'x' * 299}…');
    expect(clip('abc', 3), 'abc');
    expect(clip('abc', 0), '');
    expect(clip('abc', -1), '');
  });

  test('describeMsg never throws when a custom Msg getter throws', () {
    expect(describeMsg(_ThrowingKeyMsg()), '');
    expect(describeMsg(_ThrowingKeyMsg(), raw: true), '');
  });
}
