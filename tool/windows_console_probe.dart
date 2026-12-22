// The app under test in tool/windows_console_test.py. It runs in a real
// Windows console and writes what it gets to a log file, one event per line.
import 'dart:async';
import 'dart:io';

import 'package:dart_tui/cli.dart';
import 'package:dart_tui/dart_tui.dart';

late final File _log;

/// The command `r` runs: the arguments after `--child`.
List<String> _child = const [];

void log(String line) =>
    _log.writeAsStringSync('$line\n', mode: FileMode.append, flush: true);

Future<void> main(List<String> args) async {
  _log = File(args[0]);
  var rest = args.sublist(2);
  final child = rest.indexOf('--child');
  if (child >= 0) {
    _child = rest.sublist(child + 1);
    rest = rest.sublist(0, child);
  }
  switch (args[1]) {
    case 'program':
      await Program(options: [
        if (rest.contains('alt')) withAltScreen(),
        if (rest.contains('mouse')) withMouseCellMotion(),
        if (rest.contains('cell')) withCellRenderer(),
        if (rest.contains('fixed-size')) withWindowSize(33, 11),
      ]).run(EventModel());
      log('done');
    case 'prompt':
      final value = await _prompt(rest[0], sync: rest[1] == 'sync');
      log('result:$value');
    case 'logger':
      final value = rest[0] == 'sync'
          ? Logger().chooseOneSync('PROMPT', choices: const ['A', 'B'])
          : await Logger().chooseOne('PROMPT', choices: const ['A', 'B']);
      log('result:$value');
    case 'chain':
      // Each step starts raw mode again after the one before it left it.
      log('sync1:${promptSelectSync(const ['A', 'B'], title: 'STEP1')}');
      log('async:${await promptConfirm('STEP2')}');
      log('sync2:${promptInputSync('STEP3')}');
      await Program().run(EventModel());
      log('sync3:${promptConfirmSync('STEP5')}');
    case 'end':
      final program = Program();
      if (rest[0] == 'kill') {
        Timer(const Duration(milliseconds: 500), program.kill);
      }
      try {
        await program.run(rest[0] == 'kill' ? EventModel() : _Thrower());
      } on StateError catch (error) {
        log('caught:${error.message}');
      }
      log('ended:${rest[0]}');
    case 'type-ahead':
      // The keys of each step are typed while nothing reads.
      Future<void> gap(int n) {
        log('gap$n');
        return Future<void>.delayed(const Duration(seconds: 1));
      }
      log('async:${await promptConfirm('STEP1')}');
      await gap(1);
      log('sync:${promptConfirmSync('STEP2')}');
      await gap(2);
      await Program().run(EventModel());
      await gap(3);
      log('async:${await promptConfirm('STEP4')}');
    case 'handover':
      // The test answers the sync prompt as soon as the async one is done.
      for (var i = 0; i < 20; i++) {
        log('async$i:${await promptConfirm('ASYNC$i')}');
        log('sync$i:${promptConfirmSync('SYNC$i')}');
      }
    case 'instant':
      // The program is over before its stdin reader has started.
      await Program().run(_Instant());
      log('sync:${promptConfirmSync('STEP')}');
    case 'plain':
      final plain = [withPlainMode()];
      log('async:${await promptInput('FIRST:', options: plain)}');
      log('sync:${promptInputSync('SECOND:', options: plain)}');
    case 'cooked-quit':
      // Line mode: a half-typed line must not keep the process alive.
      final program = Program(options: [withoutRenderer()]);
      Timer(const Duration(seconds: 2), program.quit);
      await program.run(EventModel());
      log('done');
      if (rest.contains('then-sync')) {
        log('sync:${promptInputSync('NEXT:', options: [withPlainMode()])}');
      }
    default:
      throw ArgumentError(args[1]);
  }
}

Future<Object?> _prompt(String kind, {required bool sync}) async {
  const choices = ['A', 'B', 'C'];
  return switch (kind) {
    'select' => sync
        ? promptSelectSync(choices, title: 'PROMPT')
        : await promptSelect(choices, title: 'PROMPT'),
    'multi' => sync
        ? promptMultiSelectSync(choices, title: 'PROMPT')
        : await promptMultiSelect(choices, title: 'PROMPT'),
    'confirm' =>
      sync ? promptConfirmSync('PROMPT') : await promptConfirm('PROMPT'),
    'input' => sync ? promptInputSync('PROMPT') : await promptInput('PROMPT'),
    'hidden' => sync
        ? promptInputSync('PROMPT', hidden: true)
        : await promptInput('PROMPT', hidden: true),
    _ => throw ArgumentError(kind),
  };
}

final class _Instant extends EventModel {
  @override
  Cmd? init() => () => quit();
}

final class _Thrower extends EventModel {
  @override
  (Model, Cmd?) update(Msg msg) => throw StateError('boom');
}

final class _ExecDone extends Msg {
  _ExecDone(this.code);
  final int code;
}

/// Logs every event. `q` and Ctrl+C quit, `x` throws, `e` calls exit(7), and
/// `r` runs a child process.
final class EventModel extends Model {
  EventModel([this.count = 0, this.size = '']);

  final int count;
  final String size;

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case WindowSizeMsg():
        log('size:${msg.width}x${msg.height}');
        return (EventModel(count, '${msg.width}x${msg.height}'), null);
      case PasteMsg():
        log('paste:${_hex(msg.content)}');
      case _ExecDone():
        log('exec:${msg.code}');
        return (EventModel(count + 1, size), null);
      case MouseMsg():
        log('${msg.runtimeType}:${msg.mouse}');
      case KeyMsg():
        log('key:${msg.key}:${_hex(msg.keyEvent.text)}');
        switch (msg.key) {
          case 'q' || 'ctrl+c':
            return (this, () => quit());
          case 'x':
            throw StateError('boom');
          case 'e':
            exit(7);
          case 'r':
            return (
              this,
              execProcess(_child.first, _child.sublist(1),
                  onExit: _ExecDone.new),
            );
        }
        return (EventModel(count + 1, size), null);
      default:
    }
    return (this, null);
  }

  @override
  View view() => newView('READY count=$count size=$size \u00e9\u4e16');
}

String _hex(String text) =>
    text.runes.map((rune) => rune.toRadixString(16)).join(',');
