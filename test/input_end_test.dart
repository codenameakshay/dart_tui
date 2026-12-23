import 'dart:convert';

import 'package:dart_tui/cli.dart';
import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/testing.dart';
import 'package:test/test.dart';

/// Prompts that draw a TUI and whose input stream closes.
void main() {
  List<ProgramOption> input(String keys) => [
        withInput(
            Stream.fromIterable([if (keys.isNotEmpty) utf8.encode(keys)])),
        withOutput(CaptureSink()),
        withEnvironment(const {}),
        withoutSignalHandler(),
      ];

  test('the end of the input cancels a prompt', () async {
    expect(await promptSelect(['a', 'b'], options: input('')), isNull);
    expect(await promptMultiSelect(['a', 'b'], options: input(' ')), isNull);
    expect(await promptConfirm('Ok?', options: input('')), isNull);
    expect(await promptInput('Name?', options: input('Ada')), isNull);
    expect(await filter(['a', 'b'], options: input('b')), isNull);
    await pager('text', options: input(''));
    expect(
      await DialogModel(
        title: 'Delete?',
        buttons: const [('Yes', true), ('No', false)],
      ).run(options: input('')),
      isNull,
    );
  }, timeout: const Timeout(Duration(seconds: 10)));

  test('keys that came before it still count', () async {
    expect(await promptSelect(['a', 'b'], options: input('\x1b[B\r')), 'b');
    expect(await promptInput('Name?', options: input('Ada\r')), 'Ada');
    expect(await filter(['a', 'b'], options: input('b\r')), 'b');
    final dialog = DialogModel(
      title: 'Delete?',
      buttons: const [('Yes', true), ('No', false)],
    );
    expect(await dialog.run(options: input('\r')), isTrue);
    expect(await dialog.run(options: input('\x1b[C\r')), isFalse);
  }, timeout: const Timeout(Duration(seconds: 10)));

  test('a Logger prompt exits with 130, as after Esc', () async {
    final logger = Logger(
      stdin: const Stream.empty(),
      stdout: CaptureSink(),
      environment: const {},
      exit: (code) => throw StateError('exit $code'),
    );
    await expectLater(
      logger.chooseOne('Which?', choices: ['a', 'b']),
      throwsA(isStateError.having((e) => e.message, 'message', 'exit 130')),
    );
  }, timeout: const Timeout(Duration(seconds: 10)));

  test('a program of your own goes on without its input', () async {
    final result = await Program(options: input('')).run(_Later());
    expect((result as _Later).done, isTrue);
  });

  test('the error about stdin says what to do in a test', () async {
    // Tests run outside the main isolate.
    await expectLater(
      promptSelect([
        'a'
      ], options: [
        withPlainMode(false),
        withOutput(CaptureSink()),
      ]),
      throwsA(isStateError.having((e) => e.message, 'message',
          allOf(contains('Logger(stdin:'), contains('TuiTester.run')))),
    );
  });
}

final class _Later extends Model {
  _Later([this.done = false]);
  final bool done;
  @override
  Cmd? init() => tick(const Duration(milliseconds: 100), TickMsg.new);
  @override
  (Model, Cmd?) update(Msg msg) =>
      msg is TickMsg ? (_Later(true), quit) : (this, null);
  @override
  View view() => newView('');
}
