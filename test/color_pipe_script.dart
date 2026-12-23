// Run by cli_color_pipe_test.dart as a process of its own, so that stdout is
// a real pipe.
import 'package:dart_tui/cli.dart';

class _Go extends CliCommand<int> {
  _Go() {
    argParser.addOption('mode', allowed: ['fast']);
  }

  @override
  String get name => 'go';
  @override
  String get description => 'Writes one of everything.';

  @override
  Future<int> run() async {
    logger
      ..success('hello')
      ..write('\x1b[2J\x1b[31mraw\x1b[0m\x1b]0;title\x07\n')
      ..err('oops');
    logger.progress('work').complete();
    await logger.tasks([Task('step', (task) => task.log('line'))]);
    logger.info(await logger.prompt('Name?', defaultValue: 'app'));
    return 0;
  }
}

Future<void> main(List<String> args) =>
    (CliRunner<int>('tool', 'Test.')..addCommand(_Go())).runAndExit(args);
