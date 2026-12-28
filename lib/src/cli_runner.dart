part of 'cli.dart';

typedef _Paint = String Function(Style style, String text);

String _noPaint(Style style, String text) => text;

const _heading = Style(isBold: true);
const _accent = Style(foreground256: 6);
const _errorStyle = Style(foreground256: 9, isBold: true);

/// A [CommandRunner] with styled help, a [Logger] and standard flags.
///
/// It is a drop-in replacement: rename `CommandRunner` to [CliRunner] and
/// `Command` to [CliCommand], and the app runs as before.
///
/// What it adds:
///
/// * [logger], shared by every [CliCommand] as [CliCommand.logger].
/// * Global flags: `-v, --verbose` ([Level.verbose]), `-q, --quiet`
///   ([Level.quiet]), `--[no-]color` (see below), `--plain` (the
///   logger's prompts ask plain line questions, see [withPlainMode]), and
///   `--version` when [version] is set. They apply while [run] runs and are
///   restored after. A global flag is not added when the runner's [argParser]
///   or any command's parser already defines an option with the same name (or
///   `no-color` for `--color`); the user's option wins. An abbreviation that
///   is already taken is left out.
///   `--quiet` also hides what a command writes with [Logger.err]. An error
///   that ends the command, or a usage error, still shows.
///   `--no-color` turns colour off. `--color` turns it on, also in a pipe and
///   with `--plain`: at least 16 colours, and more when `TERM`, `COLORTERM` or
///   `FORCE_COLOR` asks for them. It counts for the [logger], the help and, as
///   [Style.defaultProfile], for every [Style].
/// * Help in the layout of Cobra and gh, wrapped to `usageLineLength`: the
///   description, `Usage:`, commands grouped by [Command.category] in
///   aligned columns, flags with their defaults and allowed values,
///   [CliCommand.examples], and the footer. Colour follows the logger:
///   none in pipes, with `NO_COLOR`, `--no-color` or in plain mode, unless
///   `--color`, `FORCE_COLOR` or `CLICOLOR_FORCE` asks for it.
/// * [runAndExit], which prints errors and exits with a standard code.
/// * Shell completions for bash, zsh and fish, when [completions] is true
///   and the runner has a command: a `completion` command that prints,
///   installs and uninstalls the script, and a hidden `__complete` command
///   the script calls on each Tab. It completes commands, flags and the
///   `allowed` values of options; [CliCommand.completeValue] adds values
///   only the app knows. As with the global flags, a command of yours with
///   the same name wins.
///
/// ```dart
/// Future<void> main(List<String> args) async {
///   final runner = CliRunner<int>('greet', 'Says hello.');
///   await runner.runAndExit(args);
/// }
/// ```
class CliRunner<T> extends CommandRunner<T> {
  /// [usageLineLength] defaults to the terminal width, or 80 without a
  /// terminal. [logger] defaults to a new [Logger].
  CliRunner(
    super.executableName,
    super.description, {
    this.version,
    Logger? logger,
    int? usageLineLength,
    super.suggestionDistanceLimit,
    this.completions = true,
  })  : logger = logger ?? Logger(),
        super(
          usageLineLength: usageLineLength ??
              (io.stdout.hasTerminal ? io.stdout.terminalColumns : 80),
        ) {
    _helpCommand = commands['help'];
  }

  late final Command<T>? _helpCommand;
  bool _completingValues = false;

  /// Printed by `--version` as `<executableName> version <version>`. The
  /// flag exists only when this is set.
  final String? version;

  /// The logger every [CliCommand] uses.
  final Logger logger;

  /// Whether the runner adds the `completion` and `__complete` commands.
  final bool completions;

  /// The global flags this runner added. Added on first use, so options and
  /// commands added after the constructor are seen by the clash check;
  /// ones added after the first [usage], [parse] or [run] are not.
  late final Set<String> _globals = _addGlobalFlags();

  Set<String> _addGlobalFlags() {
    final taken = <String>{};
    final abbreviations = <String>{};
    void scan(ArgParser parser) {
      for (final option in parser.options.values) {
        if (option.abbr != null) abbreviations.add(option.abbr!);
        taken
          ..add(option.name)
          ..addAll(option.aliases);
      }
    }

    void walk(Iterable<Command<T>> commands) {
      for (final command in commands) {
        scan(command.argParser);
        walk(command.subcommands.values);
      }
    }

    scan(argParser);
    walk(commands.values);

    final added = <String>{};
    void add(String name, String help, {String? abbr, bool negatable = false}) {
      if (taken.contains(name) || (negatable && taken.contains('no-$name'))) {
        return;
      }
      argParser.addFlag(
        name,
        abbr: abbr != null && !abbreviations.contains(abbr) ? abbr : null,
        negatable: negatable,
        defaultsTo: negatable ? null : false,
        help: help,
      );
      added.add(name);
    }

    add('verbose', 'Show all log output, and stack traces on errors.',
        abbr: 'v');
    add('quiet', 'Hide log output and logged errors.', abbr: 'q');
    add('color', 'Force colour on, even in pipes, or off with --no-color.',
        negatable: true);
    add('plain', 'Ask prompts as plain lines, without the terminal UI.');
    if (version != null) add('version', 'Print the version and exit.');

    // After the scan: the completion command's own flags are not user flags.
    // args adds `help` itself, so it does not count.
    if (completions && commands.keys.any((name) => name != 'help')) {
      if (!commands.containsKey('__complete')) addCommand(_CompleteCommand());
      if (!commands.containsKey('completion')) {
        addCommand(_CompletionCommand());
      }
    }
    return added;
  }

  _Paint get _stdoutPaint => logger._painter(logger._out);

  @override
  String get usage => _runnerHelp(_stdoutPaint, withDescription: true);

  String _runnerHelp(_Paint paint, {required bool withDescription}) {
    _globals;
    return _help(
      paint: paint,
      width: argParser.usageLineLength ?? 80,
      description: withDescription ? description : null,
      invocation: invocation,
      commands: commands,
      commandsTitle: 'Commands',
      flags: [('Flags', argParser, null)],
      hint: 'Run "$executableName help <command>" for more information '
          'about a command.',
      footer: usageFooter,
    );
  }

  String _commandHelp(
    Command<T> command,
    _Paint paint, {
    required bool withDescription,
  }) {
    _globals;
    return _help(
      paint: paint,
      width: argParser.usageLineLength ?? 80,
      description: withDescription ? command.description : null,
      invocation: command.invocation,
      commands: command.subcommands,
      commandsTitle: 'Subcommands',
      flags: [
        ('Flags', command.argParser, null),
        ('Global flags', argParser, 'help'),
      ],
      examples: command is CliCommand<T> ? command.examples : const [],
      footer: command.usageFooter,
    );
  }

  @override
  void printUsage() => logger._emit(logger._out, '$usage\n');

  @override
  Never usageException(String message) => throw _CliUsageException(
        message,
        (paint) => _runnerHelp(paint, withDescription: false),
      );

  @override
  ArgResults parse(Iterable<String> args) {
    _globals;
    return super.parse(args);
  }

  /// Parses [args], applies the global flags and runs the command, as
  /// [CommandRunner.run] does. Errors are thrown, not printed; see
  /// [runAndExit].
  @override
  Future<T?> run(Iterable<String> args) async {
    if (_completing(args)) {
      await _printCompletions(args.skip(1).toList());
      return null;
    }
    return _scoped(args, runCommand);
  }

  /// `__complete` skips the normal parse, so a mandatory option or a
  /// half-typed flag never turns into an error.
  bool _completing(Iterable<String> args) {
    if (args.isEmpty || args.first != '__complete') return false;
    _globals; // adds the completion commands
    return commands['__complete'] is _CompleteCommand;
  }

  /// Prints the candidates for [words], or nothing on any error.
  Future<void> _printCompletions(List<String> words) async {
    final previous = _completingValues;
    _completingValues = true;
    try {
      logger._out.write(await _completions(this, words));
    } catch (_) {
    } finally {
      _completingValues = previous;
    }
  }

  @override
  Future<T?> runCommand(ArgResults topLevelResults) async {
    if (_globals.contains('version') && topLevelResults.flag('version')) {
      logger._emit(logger._out, '$executableName version $version\n');
      return null;
    }
    // Its run() cannot return null for a non-nullable T, so it runs here.
    final results = topLevelResults.command;
    final command = results == null ? null : commands[results.name];
    if (command is _CompletionCommand<T> &&
        !topLevelResults.flag('help') &&
        !results!.flag('help')) {
      await command._run(results);
      return null;
    }
    return super.runCommand(topLevelResults);
  }

  /// Runs [args] like [run], then sets [io.exitCode], flushes [logger] and
  /// its output, and exits.
  ///
  /// Exit codes: the command's result when it is an `int`, else 0; 64 for a
  /// [UsageException], with a one-line error, "did you mean" suggestions and
  /// the command's usage on stderr; 70 for any other error, with a one-line
  /// error (and the stack trace with `--verbose`) on stderr.
  ///
  /// When the reader of a pipe goes away, as in `my_app | head`, Dart ends the
  /// program at its next write to stdout, with a stack trace and exit code 255.
  /// For work that must not stop halfway, call `stdout.done.ignore()` and
  /// `stderr.done.ignore()` before this. The output is then lost, but the
  /// command runs on, so do not do it in a command that prints forever.
  Future<Never> runAndExit(Iterable<String> args) async {
    if (_completing(args)) {
      await _printCompletions(args.skip(1).toList());
      try {
        await logger._out.flush();
      } catch (_) {}
      logger._exit(0);
    }
    int finish(int code) {
      io.exitCode = code;
      logger.flush();
      return code;
    }

    int report(Object error, StackTrace stack) => finish(_report(error, stack));
    int code;
    try {
      code = await _scoped(args, (results) async {
        try {
          final result = await runCommand(results);
          return finish(result is int ? result : 0);
        } catch (error, stack) {
          // Inside the scope, so --no-color and --verbose apply.
          return report(error, stack);
        }
      });
    } catch (error, stack) {
      final profile = logger._profile;
      final styleProfile = Style.defaultProfile;
      try {
        if (_colorFlagBeforeError(args) case final on?) _applyColorProfile(on);
        code = report(error, stack);
      } finally {
        logger._profile = profile;
        Style.defaultProfile = styleProfile;
      }
    }
    for (final sink in [logger._out, logger._err]) {
      try {
        await sink.flush();
      } catch (_) {}
    }
    logger._exit(code);
  }

  Future<R> _scoped<R>(
    Iterable<String> args,
    Future<R> Function(ArgResults results) body,
  ) async {
    final results = parse(args);
    final level = logger.level;
    final profile = logger._profile;
    final plain = logger._forcePlain;
    final styleProfile = Style.defaultProfile;
    try {
      bool on(String flag) => _globals.contains(flag) && results.flag(flag);
      if (on('quiet')) logger.level = Level.quiet;
      if (on('verbose')) logger.level = Level.verbose;
      if (_globals.contains('color') && results.wasParsed('color')) {
        _applyColorProfile(results.flag('color'));
      }
      if (on('plain')) logger._forcePlain = true;
      return await body(results);
    } finally {
      logger
        ..level = level
        .._profile = profile
        .._forcePlain = plain;
      Style.defaultProfile = styleProfile;
    }
  }

  void _applyColorProfile(bool on) {
    // --color is FORCE_COLOR=1: at least 16 colours, more when the
    // terminal says so, or when the environment forces more.
    var forced = ColorProfile.noColor;
    if (on) {
      final out = logger._out;
      final asked = detectColorProfileLazy(
          environment: logger._env, isTerminal: () => false);
      final ansi = detectColorProfileLazy(
        environment: {...logger._env, 'FORCE_COLOR': '1'},
        isTerminal: () =>
            out is io.Stdout &&
            (identical(out, io.stdout) ? stdoutIsTerminal() : out.hasTerminal),
      );
      forced = asked.index > ansi.index ? asked : ansi;
    }
    logger._profile = forced;
    Style.defaultProfile = forced;
  }

  /// Scans [args] before the first command or `--` for `--[no-]color`.
  bool? _colorFlagBeforeError(Iterable<String> args) {
    if (!_globals.contains('color')) return null;
    bool? value;
    final it = args.iterator;
    while (it.moveNext()) {
      final arg = it.current;
      if (arg == '--' || arg == '-' || !arg.startsWith('-')) break;
      if (arg == '--color' || arg == '--no-color') {
        value = arg == '--color';
      } else {
        final opt = arg.startsWith('--') && !arg.contains('=')
            ? argParser.findByNameOrAlias(arg.substring(2))
            : arg.length == 2
                ? argParser.findByAbbreviation(arg[1])
                : null;
        if (opt != null && !opt.isFlag) it.moveNext();
      }
    }
    return value;
  }

  /// Prints [error] to stderr and returns its exit code.
  int _report(Object error, StackTrace stack) {
    final paint = logger._painter(logger._err);
    final out = StringBuffer(paint(_errorStyle, 'Error:'));
    if (error is! UsageException) {
      out.writeln(' ${_singleLine('$error')}');
      if (logger.level == Level.verbose) out.writeln('$stack'.trimRight());
      logger._emit(logger._err, '$out');
      return 70;
    }
    // args appends its suggestions to the message; show them as a list.
    const marker = 'Did you mean one of these?';
    final lines = error.message.split('\n');
    final cut = lines.indexOf(marker);
    out.writeln(
        ' ${_singleLine((cut < 0 ? lines : lines.take(cut)).join(' ')).trim()}');
    if (cut >= 0) {
      final names = [
        for (final line in lines.skip(cut + 1))
          if (line.trim().isNotEmpty) line.trim(),
      ];
      out
        ..writeln()
        ..writeln(
            paint(_heading, names.length == 1 ? 'Did you mean this?' : marker));
      for (final name in names) {
        out.writeln('  ${paint(_accent, name)}');
      }
    }
    final usage =
        error is _CliUsageException ? error.render(paint) : error.usage;
    out
      ..writeln()
      ..writeln(usage);
    logger._emit(logger._err, '$out');
    return 64;
  }
}

/// A [Command] for a [CliRunner], with its [logger], styled help and
/// [examples].
///
/// ```dart
/// final class BuildCommand extends CliCommand<int> {
///   BuildCommand() {
///     argParser.addFlag('release', help: 'Optimise the output.');
///   }
///
///   @override
///   String get name => 'build';
///   @override
///   String get description => 'Compile the project.';
///   @override
///   List<String> get examples => ['tool build --release'];
///
///   @override
///   int run() {
///     final release = argResults!.flag('release');
///     logger.info(release ? 'Release build' : 'Debug build');
///     return 0; // the exit code
///   }
/// }
/// ```
abstract class CliCommand<T> extends Command<T> {
  /// The runner's [CliRunner.logger].
  Logger get logger => _cliRunner.logger;

  bool get _completingValues =>
      runner is CliRunner<T> && (runner as CliRunner<T>)._completingValues;

  @override
  ArgResults? get argResults => _completingValues ? null : super.argResults;

  @override
  ArgResults? get globalResults =>
      _completingValues ? null : super.globalResults;

  /// Example invocations, shown under "Examples:" in [usage].
  List<String> get examples => const [];

  /// Values for shell completion that only the app knows, such as note ids.
  ///
  /// [option] is the name of the option whose value is being completed, or
  /// empty for a positional argument. [partial] is what is typed so far;
  /// the runner keeps only the values that start with it. An entry can add
  /// a description after a tab: `'42\tBuy milk'`. Options with `allowed`
  /// values never reach this. Return nothing to get the shell's file
  /// completion (for options, and for positional arguments when the command
  /// takes arguments and has no subcommands). It runs on every Tab: keep it
  /// fast, and never prompt, read stdin or write output.
  FutureOr<Iterable<String>> completeValue(String option, String partial) =>
      const [];

  CliRunner<T> get _cliRunner {
    final runner = this.runner;
    if (runner is CliRunner<T>) return runner;
    throw StateError('Command "$name" is not added to a CliRunner.');
  }

  @override
  String get usage => _cliRunner._commandHelp(this, _cliRunner._stdoutPaint,
      withDescription: true);

  @override
  void printUsage() => logger._emit(logger._out, '$usage\n');

  @override
  Never usageException(String message) => throw _CliUsageException(
        message,
        (paint) => _cliRunner._commandHelp(this, paint, withDescription: false),
      );
}

/// The hidden command the completion scripts call. [CliRunner.run] and
/// [CliRunner.runAndExit] answer it before parsing.
final class _CompleteCommand<T> extends Command<T> {
  @override
  String get name => '__complete';
  @override
  String get description => 'Print completion candidates for the words.';
  @override
  bool get hidden => true;
  @override
  final argParser = ArgParser.allowAnything();

  @override
  Null run() => null; // coverage:ignore-line
}

/// A [UsageException] that can draw its usage again for another output.
final class _CliUsageException extends UsageException {
  _CliUsageException(String message, this.render)
      : super(message, render(_noPaint));

  final String Function(_Paint paint) render;
}

typedef _Words = List<(String, Style?)>;

_Words _words(String text, [Style? style]) => [
      for (final word in text.split(' '))
        if (word.isNotEmpty) (word, style),
    ];

/// Lays [words] out in lines of at most [width] columns. A word longer
/// than [width] gets a line of its own.
List<String> _wrap(_Words words, int width, _Paint paint) {
  final lines = <String>[];
  var line = StringBuffer();
  var used = 0;
  for (final (word, style) in words) {
    final w = textWidth(word);
    if (used > 0 && used + 1 + w > width) {
      lines.add('$line');
      line = StringBuffer();
      used = 0;
    }
    if (used > 0) {
      line.write(' ');
      used++;
    }
    line.write(style == null ? word : paint(style, word));
    used += w;
  }
  if (used > 0 || lines.isEmpty) lines.add('$line');
  return lines;
}

/// [text] wrapped to [width], keeping its line breaks and the indent of
/// each line, then indented by [indent].
List<String> _paragraph(String text, int width, _Paint paint,
    {int indent = 0}) {
  final out = <String>[];
  for (final line in text.split('\n')) {
    final body = line.trimLeft();
    if (body.isEmpty) {
      out.add('');
      continue;
    }
    final pad = indent + line.length - body.length;
    for (final wrapped in _wrap(_words(body), max(width - pad, 1), paint)) {
      out.add('${' ' * pad}$wrapped');
    }
  }
  return out;
}

/// Rows of `  left   right`, the right column wrapped to [width] and
/// aligned at [column] (default: after the widest left cell). Each entry
/// of a row's right side starts a new line.
List<String> _table(
  List<(String, List<_Words>)> rows,
  int width,
  _Paint paint, {
  int? column,
}) {
  final col =
      column ?? rows.fold<int>(0, (w, row) => max(w, textWidth(row.$1)));
  final stacked = 2 + col + 3 > width - 20;
  final start = stacked ? 4 : 2 + col + 3;
  final out = <String>[];
  for (final (left, right) in rows) {
    final lines = [
      for (final words in right) ..._wrap(words, max(width - start, 1), paint),
    ];
    final cell = '  ${paint(_accent, left)}';
    if (stacked) {
      out.addAll(_paragraph(left, width, paint, indent: 2)
          .map((line) => paint(_accent, line)));
      out.addAll(lines
          .where((line) => line.isNotEmpty)
          .map((line) => '${' ' * start}$line'));
      continue;
    }
    out.add(lines.first.isEmpty
        ? cell
        : '$cell${' ' * (start - 2 - textWidth(left))}${lines.first}');
    for (final line in lines.skip(1)) {
      out.add(line.isEmpty ? '' : '${' ' * start}$line');
    }
  }
  return out;
}

const _dim = Style(foreground256: 8);

/// The usage rows of [parser], leaving out [skip] and hidden options.
// ponytail: ArgParser.addSeparator text is not public, so separators are
// dropped; render them if args exposes them.
List<(String, List<_Words>)> _flagRows(ArgParser parser, String? skip) {
  final rows = <(String, List<_Words>)>[];
  for (final option in parser.options.values) {
    if (option.hide || option.name == skip) continue;
    final abbr = option.abbr == null ? '    ' : '-${option.abbr}, ';
    final name = option.isFlag && option.negatable == true
        ? '--[no-]${option.name}'
        : '--${option.name}';
    final value = option.isFlag ? '' : '=<${option.valueHelp ?? 'value'}>';
    final helpLines = (option.help ?? '').split('\n').map(_words).toList();
    final help = helpLines.last;
    final allowed = option.allowed;
    final allowedHelp = option.allowedHelp;
    if (allowed != null && allowedHelp == null) {
      help.add(('[${allowed.join(', ')}]', _dim));
    }
    final defaults = option.defaultsTo;
    final shown = switch (defaults) {
      true when option.isFlag => 'on',
      Iterable<Object?> list when list.isNotEmpty => list.join(', '),
      String text when text.isNotEmpty => text,
      _ => null,
    };
    // One unit each, so a line break never splits them.
    if (shown != null) help.add(('(default: $shown)', _dim));
    if (option.mandatory) help.add(('(required)', _dim));
    final right = helpLines;
    if (allowedHelp != null) {
      final keys = allowed ?? allowedHelp.keys.toList();
      final pad = keys.fold<int>(0, (w, k) => max(w, textWidth(k) + 2));
      for (final key in keys) {
        final lines = (allowedHelp[key] ?? '').split('\n');
        for (var i = 0; i < lines.length; i++) {
          right.add([
            (
              i == 0 ? '[$key]${' ' * (pad - textWidth(key) - 2)}' : ' ' * pad,
              _accent
            ),
            ..._words(lines[i]),
          ]);
        }
      }
    }
    rows.add(('$abbr$name$value', right));
  }
  return rows;
}

String _title(String text) => text.endsWith(':') ? text : '$text:';

/// The command list, grouped by category as `CommandRunner.usage` does:
/// sorted by name, uncategorised first, hidden ones left out unless all
/// are hidden.
List<String> _commandList(
  Map<String, Command<Object?>> commands,
  String title,
  int width,
  _Paint paint,
) {
  var names = commands.keys
      .where((name) => !commands[name]!.aliases.contains(name))
      .toList();
  final visible = names.where((name) => !commands[name]!.hidden).toList();
  if (visible.isNotEmpty) names = visible;
  names.sort();
  final byCategory = SplayTreeMap<String, List<String>>();
  for (final name in names) {
    byCategory.putIfAbsent(commands[name]!.category, () => []).add(name);
  }
  final column = names.fold<int>(0, (w, name) => max(w, textWidth(name)));
  final out = <String>[];
  for (final MapEntry(key: category, value: group) in byCategory.entries) {
    if (out.isNotEmpty) out.add('');
    out.add(paint(_heading, _title(category.isEmpty ? title : category)));
    out.addAll(_table(
      [
        for (final name in group) (name, [_words(commands[name]!.summary)]),
      ],
      width,
      paint,
      column: column,
    ));
  }
  return out;
}

String _help({
  required _Paint paint,
  required int width,
  required String? description,
  required String invocation,
  required Map<String, Command<Object?>> commands,
  required String commandsTitle,
  required List<(String, ArgParser, String?)> flags,
  List<String> examples = const [],
  String? hint,
  String? footer,
}) {
  final sections = <List<String>>[
    if (description != null && description.isNotEmpty)
      _paragraph(description, width, paint),
    [
      paint(_heading, 'Usage:'),
      ..._paragraph(invocation, width, paint, indent: 2),
    ],
    if (commands.isNotEmpty)
      _commandList(commands, commandsTitle, width, paint),
    for (final (title, parser, skip) in flags)
      if (_flagRows(parser, skip) case final rows when rows.isNotEmpty)
        [paint(_heading, _title(title)), ..._table(rows, width, paint)],
    if (examples.isNotEmpty)
      [
        paint(_heading, 'Examples:'),
        for (final example in examples)
          ..._paragraph(example, width, paint, indent: 2),
      ],
    if (hint != null) _paragraph(hint, width, paint),
    if (footer != null && footer.isNotEmpty) _paragraph(footer, width, paint),
  ];
  return sections.map((lines) => lines.join('\n')).join('\n\n');
}
