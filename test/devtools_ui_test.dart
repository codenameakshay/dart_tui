// The screen of `dart_tui devtools`, and how it reads the app's events.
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
}
