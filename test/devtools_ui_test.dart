// The screen of `dart_tui devtools`, and how it reads the app's events.
import 'dart:async';

import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/src/dev/devtools.dart';
import 'package:dart_tui/src/dev/devtools_model.dart';
import 'package:dart_tui/src/dev/inspect_log.dart';
import 'package:dart_tui/testing.dart';
import 'package:test/test.dart';

final _start = DateTime(2026, 1, 2, 3, 4, 5).microsecondsSinceEpoch;

Map<String, Object?> _msg(int id, String type, String text,
        {int? us = 12, String? filter}) =>
    {
      'kind': 'msg',
      'at': _start + id * 1000,
      'program': 1,
      'id': id,
      'type': type,
      'text': text,
      if (us != null) 'us': us,
      if (filter != null) 'filter': filter,
    };

Map<String, Object?> _cmd(int byId, String by,
        {String? result, String? error}) =>
    {
      'kind': 'cmd',
      'at': _start + 500000,
      'program': 1,
      'us': 301234,
      'by': by,
      'byId': byId,
      if (result != null) 'result': result,
      if (error != null) 'error': error,
    };

Map<String, Object?> _frame({int us = 420, int bytes = 1234}) => {
      'kind': 'frame',
      'at': _start + 600000,
      'program': 1,
      'viewUs': 80,
      'us': us,
      'bytes': bytes,
    };

void _add(InspectLog log, List<Map<String, Object?>> events,
        {int run = 1, int dropped = 0}) =>
    log.addBatch({
      'version': 1,
      'run': run,
      'events': events,
      'dropped': dropped,
    });

InspectLog _sample() {
  final log = InspectLog()
    ..state = LinkState.connected
    ..app = 'LoginModel';
  _add(log, [
    {
      'kind': 'program',
      'at': _start,
      'program': 1,
      'what': 'start',
      'type': 'LoginModel',
    },
    _msg(1, 'WindowSizeMsg', '80x24'),
    _msg(2, 'KeyPressMsg', '[hidden]'),
    _msg(3, 'KeyPressMsg', 'enter', us: 1800),
    _msg(4, 'PrintLineMsg', '[hidden]', us: null),
    _msg(5, 'FocusMsg', '', us: null, filter: 'dropped'),
    _cmd(3, 'KeyPressMsg enter', result: 'BatchMsg 2 commands'),
    _cmd(3, 'KeyPressMsg enter', error: 'SocketException [hidden]'),
    _frame(),
    _frame(us: 21000, bytes: 90),
  ]);
  return log;
}

void main() {
  TuiTester open(InspectLog log,
      {int width = 80,
      int height = 12,
      bool raw = false,
      Future<List<(String, String?)>?> Function()? fetch}) {
    final t = TuiTester(
      DevtoolsModel(log: log, raw: raw, fetchModels: fetch),
      width: width,
      height: height,
    );
    addTearDown(t.dispose);
    return t;
  }

  test('messages, commands and frames', () async {
    final t = open(_sample());
    await t.send(const LogChangedMsg());
    expectScreen(t.screen, 'test/goldens/devtools/messages.txt');
    await t.press('tab');
    expectScreen(t.screen, 'test/goldens/devtools/commands.txt');
    await t.press('3');
    expectScreen(t.screen, 'test/goldens/devtools/frames.txt');
  });

  test('details of a message list the commands it caused', () async {
    final t = open(_sample(), height: 16);
    await t.press('up');
    await t.press('up');
    await t.press('enter');
    expectScreen(t.screen, 'test/goldens/devtools/detail.txt');
    await t.press('esc');
    expect(t.screen, contains('› 03:04:05.003'));
  });

  test('message ids of an earlier run of the app do not match', () async {
    final log = _sample();
    _add(log, [_msg(3, 'BlurMsg', '')], run: 2);
    final t = open(log);
    await t.press('enter');
    expect(t.screen, contains('No finished commands.'));
  });

  test('follows new entries; a selection stays where it is', () async {
    final log = _sample();
    final t = open(log, height: 7); // three rows
    await t.press('up');
    expect(t.screen, contains('› 03:04:05.004'));
    for (var i = 10; i < 30; i++) {
      _add(log, [_msg(i, 'NewMsg', '$i')]);
    }
    await t.send(const LogChangedMsg());
    expect(t.screen, contains('› 03:04:05.004'));
    await t.press('end');
    expect(t.screen, contains('NewMsg 29'));
    _add(log, [_msg(30, 'NewMsg', '30')]);
    await t.send(const LogChangedMsg());
    expect(t.screen, contains('NewMsg 30'));
    await t.press('home');
    expect(t.screen, contains('program started'));
    await t.press('pgdown');
    expect(t.screen, contains('› 03:04:05.003'));
  });

  test('pause keeps the lists; resume catches up', () async {
    final log = _sample();
    final t = open(log);
    await t.press('p');
    _add(log, [_msg(9, 'LateMsg', '')]);
    await t.send(const LogChangedMsg());
    expect(t.screen, contains('PAUSED'));
    expect(t.screen, isNot(contains('LateMsg')));
    await t.press('p');
    expect(t.screen, contains('LateMsg'));
    expect(t.screen, isNot(contains('PAUSED')));
  });

  test('filter, then clear', () async {
    final log = _sample();
    final t = open(log);
    await t.press('/');
    await t.type('KEYpress q');
    expect(t.screen, contains('Filter: KEYpress q'));
    expect(t.screen, contains('Nothing matches "KEYpress q".'));
    for (var i = 0; i < 2; i++) {
      await t.press('backspace');
    }
    await t.paste('MSG enter');
    await t.press('enter');
    expect(t.screen, contains('KeyPressMsg enter'));
    expect(t.screen, isNot(contains('WindowSizeMsg')));
    await t.press('esc');
    expect(t.screen, contains('WindowSizeMsg'));
    await t.press('c');
    expect(t.screen, contains('No messages yet.'));
    await t.press('enter'); // nothing to open
    await t.press('up');
    expect(t.screen, contains('No messages yet.'));
  });

  test('the model tab fetches the model, and hides its text by default',
      () async {
    var fetches = 0;
    final t = open(_sample(), fetch: () async {
      fetches++;
      return [('LoginModel', null), ('Other', 'Other(count: $fetches)')];
    });
    await t.press('4');
    await t.waitFor((screen) => screen.contains('Other(count: 1)'));
    expect(t.screen, contains("The model's text is hidden"));
    await t.waitFor((screen) => screen.contains('Other(count: 2)'));
    await t.press('shift+tab');
    expect(t.screen, contains('Render'));
  });

  test('says raw, dropped events and every connection state', () async {
    final log = _sample()..dropped = 7;
    final t = open(log, width: 130, raw: true);
    await t.send(const LogChangedMsg());
    expect(t.screen, contains('RAW: shows typed text'));
    expect(t.screen, contains('7 dropped'));
    for (final state in LinkState.values) {
      log.state = state;
      await t.send(const LogChangedMsg());
      expect(t.screen, contains(state.text));
    }
  });

  for (final (width, height) in [(1, 1), (10, 3), (30, 6), (200, 50)]) {
    test('fits ${width}x$height on every tab', () async {
      final log = _sample();
      _add(log, [_msg(9, '日本語Msg', '👩‍👩‍👧‍👦 wide 界' * 20)]);
      final t = open(log,
          width: width,
          height: height,
          fetch: () async => [('M', '日本語\n' * 100)]);
      void check() {
        final lines = t.screen.split('\n');
        expect(lines.length, lessThanOrEqualTo(height));
        for (final line in lines) {
          expect(getWidth(line), lessThanOrEqualTo(width), reason: line);
        }
      }

      for (final key in ['1', 'enter', 'esc', '/', 'x', 'esc', '2', '3', '4']) {
        await t.press(key);
        check();
      }
      await t.press('1');
      await t.resize(width + 3, height + 2);
      await t.resize(width, height);
      check();
    });
  }

  test('draws nothing before the size is known', () {
    expect(DevtoolsModel(log: _sample()).view().content, '');
  });

  test("the app's escape codes and text direction controls never draw",
      () async {
    final log = InspectLog()..state = LinkState.connected;
    _add(log, [
      _msg(
          1,
          'Evil\x1b[31mMsg',
          'a\x1b]52;c;aGk=\x07b\x1b[2J\x9b2Jc\rd\ne\u202ef'
              '\x1b'),
      _cmd(1, 'x\x1b[?1049l', result: '\x1b]0;title\x07ok'),
    ]);
    final entry = log.entries(LogTab.messages).single;
    expect(entry.title, 'EvilMsg ab2Jcd ef');
    for (final tab in [LogTab.messages, LogTab.commands]) {
      for (final entry in log.entries(tab)) {
        final all = [
          entry.title,
          for (final (name, value) in entry.fields) '$name$value',
        ].join();
        expect(all, isNot(matches(RegExp('[\x00-\x1f\x7f-\x9f\u202e]'))));
      }
    }
    expect(cleanText('a\r\nb\tc'), 'a\nb  c');
  });

  test('skips what it cannot read', () {
    final log = InspectLog();
    log.addBatch(const {});
    log.addBatch(const {'events': 3, 'dropped': 'x'});
    log.addBatch({
      'events': [
        null,
        'x',
        <String, Object?>{},
        {'kind': 'new', 'at': 1},
        {'kind': 'msg', 'at': 'x'},
        {'kind': 'msg', 'at': _start, 'type': 4, 'us': -1, 'id': 'x'},
        {'kind': 'cmd', 'at': _start},
        {'kind': 'frame', 'at': _start},
      ],
    });
    expect(log.entries(LogTab.messages), hasLength(1));
    expect(log.entries(LogTab.commands).single.title, '? → no message');
    expect(log.entries(LogTab.frames), hasLength(1));
  });

  test('the history is bounded', () {
    final log = InspectLog(limit: 10);
    _add(log, [for (var i = 0; i < 25; i++) _msg(i, 'M', '$i')]);
    final kept = log.entries(LogTab.messages);
    expect(kept, hasLength(10));
    expect(kept.first.title, 'M 15');
  });

  test('plain lines', () {
    final log = _sample();
    expect(plainLine(log.entries(LogTab.messages)[3]),
        '03:04:05.003 msg   KeyPressMsg enter (1.8 ms)');
    expect(plainLine(log.entries(LogTab.commands).last),
        '03:04:05.500 cmd   KeyPressMsg enter → error: SocketException [hidden] (301.2 ms)');
    expect(plainLine(log.entries(LogTab.frames).first),
        '03:04:05.600 frame view 80 µs · 1.2 kB (420 µs)');
    expect(formatMicros(4200000), '4.2 s');
  });

  test('the output keeps no colour codes without colour', () async {
    final t = open(_sample());
    await t.press('up');
    expect(t.styledScreen, isNot(contains('38;')));
    expect(t.screen, contains('›'));
  });

  test('no control character survives, also from cut-off and 8-bit sequences',
      () {
    for (final text in [
      '\x1b_Gi=1;AAAA\x1b\\ok', '\x1b^p\x1b\\ok', '\x1b(0hi\x1b(B', //
      '\x1bOPhi\x1b7\x1bc', '\x9b31mhi', '\x9d0;title\x9chi', '\x1b',
      '\x90foo\x07bar\x9cok', '\x1b[38;2;25…', '\x1b]52;c;abc…',
      '\x1b[31\x1b[32mhi', '\x1b\x1b[31m[32mhi', '\x1b]0;title\x9chi',
    ]) {
      expect(cleanLine(text), isNot(matches(RegExp('[\x00-\x1f\x7f-\x9f]'))));
    }
    expect(cleanText('\x1b[31mred\x1b[0m'), 'red');
    expect(cleanText('a\u2028b\u2029c'), 'a\nb\nc');
    expect(cleanLine('a\u2028b\u2029c'), 'a b c');
  });

  test('the raw warning shows at 80 columns in every state', () async {
    final log = _sample();
    final t = open(log, raw: true);
    for (final state in LinkState.values) {
      log.state = state;
      await t.send(const LogChangedMsg());
      expect(t.screen, contains('RAW: shows typed text'), reason: '$state');
    }
  });

  test('validates limit, dropped count and event timestamp range', () {
    expect(() => InspectLog(limit: -1), throwsRangeError);
    final zero = InspectLog(limit: 0);
    _add(zero, [_msg(1, 'Dropped', '')]);
    expect(zero.entries(LogTab.messages), isEmpty);

    final log = InspectLog()..dropped = 5;
    log.addBatch({
      'run': 1,
      'dropped': -3,
      'events': [
        {'kind': 'msg', 'at': 9000000000000000000, 'type': 'TooFar'},
        _msg(1, 'ValidMsg', 'ok'),
      ],
    });
    expect(log.dropped, 5);
    expect(
      log.entries(LogTab.messages).map((entry) => entry.title),
      ['ValidMsg ok'],
    );
  });

  test('pasting into the filter sanitizes text and clears selection', () async {
    final log = InspectLog()..state = LinkState.connected;
    _add(log, [
      _msg(1, 'Msg', 'foobar first'),
      _msg(2, 'Msg', 'foobar second'),
    ]);
    final t = open(log);
    await t.press('up');
    expect(t.screen, contains('› 03:04:05.001'));

    await t.press('/');
    await t.paste('foo\u202e\x1b[31mbar');
    expect(t.screen, contains('Filter: foobar'));
    expect(t.styledScreen, isNot(contains('\u202e')));
    expect(t.styledScreen, isNot(contains('31m')));
    expect(t.screen, isNot(contains('›')));
  });

  test('detail opens the highlighted entry after selection is evicted',
      () async {
    final log = InspectLog(limit: 3)..state = LinkState.connected;
    _add(log, [_msg(1, 'M', '1'), _msg(2, 'M', '2'), _msg(3, 'M', '3')]);
    final t = open(log);
    await t.press('home');
    expect(t.screen, contains('› 03:04:05.001'));

    _add(log, [_msg(4, 'M', '4'), _msg(5, 'M', '5')]);
    await t.send(const LogChangedMsg());
    expect(t.screen, contains('› 03:04:05.003'));

    await t.press('enter');
    expect(t.screen, contains('Value      3'));
    expect(t.screen, isNot(contains('Value      1')));
  });

  test(
      'detail formats commands with arrows in cause, missing arrows and null time',
      () async {
    final log = InspectLog()..state = LinkState.connected;
    _add(log, [
      _msg(1, 'KeyPressMsg', 'go'),
      {
        'kind': 'cmd',
        'at': _start + 500000,
        'program': 1,
        'us': 2500,
        'by': 'Step1 → Step2',
        'byId': 1,
        'result': 'FinalResult',
      },
      {
        'kind': 'cmd',
        'at': _start + 500001,
        'program': 1,
        'by': 'KeyPressMsg go',
        'byId': 1,
        'result': 'NoTimeResult',
      },
    ]);
    log.add(LogEntry(
      tab: LogTab.commands,
      at: DateTime.fromMicrosecondsSinceEpoch(_start + 500002),
      title: 'ManualCommand',
      micros: 42,
      causeId: '1/1',
    ));

    final t = open(log, height: 16);
    await t.press('enter');
    expect(t.screen, contains('    2.5 ms  → FinalResult'));
    expect(t.screen, isNot(contains('Step2 → FinalResult')));
    expect(t.screen, contains('            → NoTimeResult'));
    expect(t.screen, isNot(contains('0 µs')));
    expect(t.screen, contains('     42 µs  → ManualCommand'));
  });

  test('model tab ignores stale visits and clears stale text on disconnect',
      () async {
    final first = Completer<List<(String, String?)>?>();
    final second = Completer<List<(String, String?)>?>();
    var calls = 0;
    final log = _sample();
    final model = DevtoolsModel(
      log: log,
      fetchModels: () {
        calls++;
        if (calls == 1) return first.future;
        if (calls == 2) return second.future;
        return Future.error(StateError('disconnect'));
      },
    );
    model.update(WindowSizeMsg(80, 12));

    final (_, cmd1) = model.update(keyPressFor('4'));
    model.update(keyPressFor('1'));
    final (_, cmd2) = model.update(keyPressFor('4'));
    expect(cmd1, isNotNull);
    expect(cmd2, isNotNull);

    final f1 = cmd1!();
    final f2 = cmd2!();
    second.complete([('FreshModel', 'v2')]);
    final msg2 = await f2;
    final (_, refresh2) = model.update(msg2!);
    expect(refresh2, isNotNull);
    expect(plainScreen(model.view().content), contains('FreshModel'));

    first.complete([('StaleModel', 'v1')]);
    final msg1 = await f1;
    final (_, refresh1) = model.update(msg1!);
    expect(refresh1, isNull);
    final afterStale = plainScreen(model.view().content);
    expect(afterStale, contains('FreshModel'));
    expect(afterStale, isNot(contains('StaleModel')));

    final (_, cmd3) = model.update(keyPressFor('4'));
    final msg3 = await cmd3!();
    model.update(msg3!);
    expect(plainScreen(model.view().content), contains('Waiting for the app…'));

    model.update(ModelsMsg([('Loaded', 'state')]));
    expect(plainScreen(model.view().content), contains('Loaded'));
    model.update(ModelsMsg(null));
    expect(plainScreen(model.view().content), contains('Waiting for the app…'));

    model.update(ModelsMsg([('Loaded', 'state')]));
    expect(plainScreen(model.view().content), contains('Loaded'));
    log.state = LinkState.ended;
    model.update(const LogChangedMsg());
    final disconnected = plainScreen(model.view().content);
    expect(disconnected, contains('Waiting for the app…'));
    expect(disconnected, isNot(contains('Loaded')));

    log.state = LinkState.connected;
    model.update(ModelsMsg([('Loaded', 'state')]));
    expect(plainScreen(model.view().content), contains('Loaded'));
    model.update(keyPressFor('1'));
    log.state = LinkState.ended;
    model.update(const LogChangedMsg());
    final (_, cmd4) = model.update(keyPressFor('4'));
    expect(cmd4, isNotNull);
    final reopened = plainScreen(model.view().content);
    expect(reopened, contains('Waiting for the app…'));
    expect(reopened, isNot(contains('Loaded')));
  });

  test('active filter bar hides on the model tab and reappears on tab 1',
      () async {
    final t = open(_sample(), fetch: () async => [('LoginModel', 'state')]);
    await t.press('/');
    await t.type('enter');
    await t.press('enter');
    expect(t.screen, contains('Filter: enter'));

    await t.press('4');
    await t.waitFor((screen) => screen.contains('LoginModel'));
    expect(t.screen, isNot(contains('Filter: enter')));

    await t.press('1');
    expect(t.screen, contains('Filter: enter'));
    expect(t.screen, contains('KeyPressMsg enter'));
    expect(t.screen, isNot(contains('WindowSizeMsg')));
  });

  test('space scrolls detail and model views instead of toggling pause',
      () async {
    final log = InspectLog()..state = LinkState.connected;
    _add(log, [
      _msg(1, 'KeyPressMsg', 'go'),
      for (var i = 0; i < 8; i++) _cmd(1, 'KeyPressMsg go', result: 'cmd-$i'),
    ]);
    final t = open(
      log,
      height: 8,
      fetch: () async => [
        ('BigModel', [for (var i = 1; i <= 20; i++) 'line-$i'].join('\n')),
      ],
    );

    await t.press('enter');
    expect(t.screen, contains('Message    KeyPressMsg'));
    expect(t.screen, isNot(contains('Commands:')));
    await t.press('space');
    expect(t.screen, isNot(contains('PAUSED')));
    expect(t.screen, contains('Commands:'));
    expect(t.screen, isNot(contains('Message    KeyPressMsg')));
    await t.press('p');
    expect(t.screen, isNot(contains('PAUSED')));

    await t.press('4');
    await t.waitFor((screen) => screen.contains('line-1'));
    expect(t.screen, isNot(contains('line-5')));
    await t.press('space');
    expect(t.screen, isNot(contains('PAUSED')));
    expect(t.screen, contains('line-5'));
    expect(t.screen, isNot(contains('line-1')));
    await t.press('p');
    expect(t.screen, isNot(contains('PAUSED')));
  });

  test('filter cursor is placed at y = 4 when editing at height 5', () async {
    final t = open(_sample(), width: 40, height: 5);
    await t.press('/');
    await t.type('ab');
    final view = t.model!.view();
    expect(view.cursor, isNotNull);
    expect(view.cursor!.y, 4);
    expect(view.cursor!.x, 'Filter: ab'.length);
    expect(view.cursor!.shape, CursorShape.bar);

    await t.resize(40, 4);
    expect(t.model!.view().cursor, isNull);
  });

  test('the key to quit shows at 60 columns, also while paused', () async {
    final t = open(_sample(), width: 60);
    await t.waitFor((screen) => screen.contains('enter details'));
    expect(t.screen, contains('q quit'));
    await t.press('p');
    expect(t.screen, contains('PAUSED'));
    expect(t.screen, contains('q quit'));
  });

  test('a hidden model is not told to have a toString', () async {
    final t = open(_sample(), fetch: () async => [('AppModel', null)]);
    await t.press('4');
    await t.waitFor((screen) => screen.contains('--raw'));
    final text = t.screen.replaceAll(RegExp(r'\s+'), ' ');
    expect(text, contains("It shows what the model's toString() returns."));
    expect(text, isNot(contains('give the model one')));
  });

  test('the colours follow the background', () {
    final savedProfile = Style.defaultProfile;
    final savedDark = Style.hasDarkBackground;
    addTearDown(() {
      Style.defaultProfile = savedProfile;
      Style.hasDarkBackground = savedDark;
    });
    Style.defaultProfile = ColorProfile.trueColor;
    String frame({required bool dark}) {
      Style.hasDarkBackground = dark;
      final model = DevtoolsModel(log: _sample())
        ..update(WindowSizeMsg(80, 12));
      return model.view().content;
    }

    final light = frame(dark: false), night = frame(dark: true);
    expect(stripAnsi(light), stripAnsi(night));
    // Theme.auto's accent: a dark purple on light, a pale one on dark.
    String accent() => Theme.auto.accent.render('dart_tui devtools');
    expect(night, startsWith(accent()));
    Style.hasDarkBackground = false;
    expect(light, startsWith(accent()));
    expect(light.split('\n')[1], isNot(night.split('\n')[1]));
  });
}
