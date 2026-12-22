import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dart_tui/dart_tui.dart' show stripAnsi;
import 'package:path/path.dart' as p;

import 'errors.dart';

/// Asks a running tool to stop, and tells who is running.
final class Cancel {
  Cancel({this.onStart});

  /// Called with the process id of each tool that starts.
  final void Function(int pid)? onStart;

  final _completer = Completer<void>();
  bool get requested => _completer.isCompleted;
  Future<void> get future => _completer.future;
  void request() {
    if (!requested) _completer.complete();
  }
}

final class ToolResult {
  ToolResult(this.exitCode, this.stdout, this.lines);
  final int exitCode;
  final String stdout;

  /// stdout and stderr in the order they came, without escape codes. Only the
  /// last [maxLines].
  final List<String> lines;

  static const maxLines = 2000;
}

/// Runs a program and waits for it. Tests replace it.
typedef RunTool = Future<ToolResult> Function(
  String executable,
  List<String> arguments, {
  required String workingDirectory,
  void Function(String line)? onLine,
  Cancel? cancel,
});

/// The real [RunTool]. When [cancel] is requested it stops the program and
/// everything the program started, and returns only when they are all gone, so
/// nothing can write to the project afterwards.
///
/// Throws [AppError] when [executable] is not installed.
Future<ToolResult> runTool(
  String executable,
  List<String> arguments, {
  required String workingDirectory,
  void Function(String line)? onLine,
  Cancel? cancel,
}) async {
  final Process process;
  try {
    process = await Process.start(
      executable,
      arguments,
      workingDirectory: workingDirectory,
      // dart and flutter can be .bat files on Windows, which need a shell.
      runInShell: Platform.isWindows && !p.isAbsolute(executable),
    );
  } on ProcessException {
    throw AppError(
        ExitCode.unavailable,
        'Cannot run "$executable". '
        'Check that it is installed and in your PATH.');
  }
  cancel?.onStart?.call(process.pid);
  // The child never reads the terminal.
  unawaited(process.stdin.close().catchError((Object _) {}));

  final stdout = StringBuffer();
  final lines = <String>[];
  Future<void> read(Stream<List<int>> stream, {bool keep = false}) => stream
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .forEach((raw) {
        if (keep) stdout.writeln(raw);
        final line = stripAnsi(raw);
        lines.add(line);
        if (lines.length > ToolResult.maxLines) lines.removeAt(0);
        onLine?.call(line);
      });
  final output =
      Future.wait([read(process.stdout, keep: true), read(process.stderr)]);

  Future<void>? killed;
  unawaited(cancel?.future.then((_) => killed = killTree(process.pid)));
  var code = await process.exitCode;
  if (cancel?.requested ?? false) {
    await killed;
    code = ExitCode.cancelled;
  }
  // A background process the tool left behind can keep its pipes open.
  await output.timeout(const Duration(seconds: 2), onTimeout: () => []);
  return ToolResult(code, '$stdout', lines);
}

/// Whether process [pid] runs a command with [arguments]. Process ids are used
/// again, so check before stopping one from an earlier run.
Future<bool> isRunning(int pid, String arguments) async {
  final result = Platform.isWindows
      ? await Process.run('powershell', [
          '-NoProfile',
          '-Command',
          '(Get-CimInstance Win32_Process -Filter "ProcessId=$pid").CommandLine',
        ])
      : await Process.run('ps', ['-ww', '-p', '$pid', '-o', 'command=']);
  return '${result.stdout}'.contains(arguments);
}

/// Stops [pid] and every process below it, and waits until they are gone.
/// `flutter pub get` runs pub in a child process that outlives its parent.
Future<void> killTree(int pid) async {
  if (Platform.isWindows) {
    await Process.run('taskkill', ['/PID', '$pid', '/T', '/F']);
    return;
  }
  var tree = {pid};
  final clock = Stopwatch()..start();
  final signalled = <int>{};
  while (true) {
    final processes = <int, int>{};
    final ps = await Process.run('ps', ['-A', '-o', 'pid=,ppid=,stat=']);
    for (final line in const LineSplitter().convert('${ps.stdout}')) {
      final [id, parent, stat, ...] = line.trim().split(RegExp(r'\s+'));
      // A zombie has ended; only its exit code is left.
      if (!stat.startsWith('Z')) processes[int.parse(id)] = int.parse(parent);
    }
    for (var before = -1; before != tree.length;) {
      before = tree.length;
      tree = {
        ...tree,
        for (final MapEntry(key: id, value: parent) in processes.entries)
          if (tree.contains(parent)) id,
      };
    }
    final alive = tree.where(processes.containsKey).toList();
    if (alive.isEmpty) return;
    final force = clock.elapsed > const Duration(seconds: 3);
    for (final id in alive) {
      if (force) {
        Process.killPid(id, ProcessSignal.sigkill);
      } else if (signalled.add(id)) {
        Process.killPid(id);
      }
    }
    // ponytail: a process stuck in the kernel ignores even SIGKILL; stop
    // waiting for it.
    if (clock.elapsed > const Duration(seconds: 6)) return;
    await Future<void>.delayed(const Duration(milliseconds: 40));
  }
}

/// The `dart` or `flutter` to run for the project in [root].
String sdkTool(String root, {required bool flutter}) {
  if (flutter) {
    // The project's own SDK, when fvm manages it.
    final fvm = p.join(root, '.fvm', 'flutter_sdk', 'bin',
        Platform.isWindows ? 'flutter.bat' : 'flutter');
    return File(fvm).existsSync() ? fvm : 'flutter';
  }
  final exe = Platform.resolvedExecutable;
  return p.basenameWithoutExtension(exe) == 'dart' ? exe : 'dart';
}
