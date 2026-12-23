/// Tools for command-line apps: a [Logger] that prints and asks, and a
/// [CliRunner] for apps with commands.
///
/// Begin with a [Logger]. Its methods are named as in `mason_logger`. It writes
/// messages, asks questions, and shows progress and task lists. In a pipe, in
/// CI and with `ACCESSIBLE=1` it writes plain lines.
///
/// ```dart
/// import 'package:dart_tui/cli.dart';
///
/// Future<void> main() async {
///   final logger = Logger();
///   final name = await logger.prompt('Project name?', defaultValue: 'app');
///   final progress = logger.progress('Creating $name');
///   // ...
///   progress.complete();
/// }
/// ```
///
/// When the app has several commands, make a [CliRunner]. It is the
/// `CommandRunner` of `package:args` with styled help, the flags `--verbose`,
/// `--quiet`, `--color` and `--plain`, a [Logger] for every [CliCommand], exit
/// codes, and shell completions.
///
/// For a view of your own, or a prompt without a logger, use
/// `package:dart_tui/dart_tui.dart`.
library;

export 'package:args/command_runner.dart' show UsageException;

export 'src/cli.dart'
    show
        CliCommand,
        CliRunner,
        Level,
        Logger,
        Progress,
        ProgressOptions,
        Task,
        TaskContext,
        TasksFailed;
