import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:io' as io show pid;

import 'package:dart_tui/dart_tui.dart' show stripAnsi;
import 'package:path/path.dart' as p;

import 'errors.dart';
import 'pubspec.dart';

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
  Map<String, String>? environment,
  void Function(String line)? onLine,
  Cancel? cancel,
});

/// Whether [executable] needs a shell on Windows. `dart` and `flutter` on PATH
/// or an FVM `flutter.bat` are batch files, which `CreateProcess` cannot run
/// directly without `cmd.exe`.
bool needsWindowsShell(String executable, {bool? isWindows}) {
  final windows = isWindows ?? Platform.isWindows;
  if (!windows) return false;
  final context = p.windows;
  return !context.isAbsolute(executable) ||
      const {'.bat', '.cmd'}
          .contains(context.extension(executable).toLowerCase());
}

/// The path to pass to `cmd.exe` for [executable] from [workingDirectory].
/// `cmd.exe` cuts a path at `&`, `=`, `;` and more, also inside quotes, so a
/// relative path keeps the project's folder names out of it.
String windowsShellCommand(String executable, String workingDirectory,
    {p.Context? context}) {
  final ctx = context ?? p.context;
  if (workingDirectory.isEmpty ||
      !ctx.isAbsolute(executable) ||
      !needsWindowsShell(executable, isWindows: true)) {
    return executable;
  }
  bool isUnc(String path) => path.startsWith(r'\\') || path.startsWith('//');
  // cmd.exe rejects UNC cwds (defaulting to Windows\), and package:path
  // treats drive-relative paths like `D:dir` as on cwd's drive.
  final driveRelative = workingDirectory.length >= 2 &&
      workingDirectory[1] == ':' &&
      !ctx.isAbsolute(workingDirectory);
  if (driveRelative ||
      isUnc(workingDirectory) ||
      isUnc(ctx.absolute(workingDirectory))) {
    return executable;
  }
  final relative = ctx.relative(executable, from: workingDirectory);
  return !ctx.isAbsolute(relative) && ctx.dirname(relative) == '.'
      ? ctx.join('.', relative)
      : relative;
}

/// The real [RunTool]. When [cancel] is requested it stops the program and
/// everything the program started, and returns only when they are all gone, so
/// nothing can write to the project afterwards.
///
/// Throws [AppError] when [executable] is not installed.
Future<ToolResult> runTool(
  String executable,
  List<String> arguments, {
  required String workingDirectory,
  Map<String, String>? environment,
  void Function(String line)? onLine,
  Cancel? cancel,
}) async {
  if (cancel?.requested ?? false) {
    return ToolResult(ExitCode.cancelled, '', const []);
  }
  final command = Platform.isWindows
      ? windowsShellCommand(executable, workingDirectory)
      : executable;
  final Process process;
  try {
    process = await Process.start(
      command,
      arguments,
      workingDirectory: workingDirectory,
      environment: environment,
      runInShell: needsWindowsShell(executable),
    );
  } on ProcessException {
    throw AppError(
        ExitCode.unavailable,
        'Cannot run "$executable". '
        'Check that it is installed and in your PATH.');
  }
  final job = _WindowsJob.of(process.pid);
  Future<void> stop() async {
    await killTree(process.pid);
    job?.kill();
  }

  if (cancel?.requested ?? false) {
    await stop();
    await process.exitCode;
    job?.close();
    return ToolResult(ExitCode.cancelled, '', const []);
  }
  try {
    cancel?.onStart?.call(process.pid);
  } catch (_) {
    await stop();
    await process.exitCode;
    job?.close();
    rethrow;
  }
  // The child never reads the terminal.
  unawaited(process.stdin.close().catchError((Object _) {}));

  final stdout = StringBuffer();
  final lines = <String>[];
  var closed = false;
  final subs = <StreamSubscription<String>>[];
  Future<void> read(Stream<List<int>> stream, {bool keep = false}) {
    final done = Completer<void>();
    final sub = stream
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen(
      (raw) {
        if (closed) return;
        if (keep) stdout.writeln(raw);
        final line = stripAnsi(raw);
        lines.add(line);
        if (lines.length > ToolResult.maxLines) lines.removeAt(0);
        onLine?.call(line);
      },
      onError: (Object _) {
        if (!done.isCompleted) done.complete();
      },
      onDone: () {
        if (!done.isCompleted) done.complete();
      },
      cancelOnError: true,
    );
    subs.add(sub);
    return done.future;
  }

  final output =
      Future.wait([read(process.stdout, keep: true), read(process.stderr)]);

  var exited = false;
  Future<void>? killed;
  unawaited(cancel?.future.then((_) {
    if (!exited) killed ??= stop();
  }));
  var code = await process.exitCode;
  if (cancel?.requested ?? false) {
    killed ??= stop();
    await killed;
    code = ExitCode.cancelled;
  } else {
    exited = true;
  }
  job?.close();
  // A background process the tool left behind can keep its pipes open.
  await output.timeout(const Duration(seconds: 2), onTimeout: () => []);
  closed = true;
  for (final sub in subs) {
    unawaited(sub.cancel());
  }
  return ToolResult(code, '$stdout', lines);
}

/// Everything a program starts on Windows, in a job object. `taskkill /T` lists
/// the processes once, and misses a child that starts while it stops them:
/// `flutter.bat` starts Dart, which starts pub.
final class _WindowsJob {
  _WindowsJob._(this._handle);
  final int _handle;

  static final _k32 = DynamicLibrary.open('kernel32.dll');
  static final _close = _k32
      .lookupFunction<Int32 Function(IntPtr), int Function(int)>('CloseHandle');

  /// Puts process [pid] and what it starts from now on in a job. Null when
  /// that fails, and off Windows.
  static _WindowsJob? of(int pid) {
    if (!Platform.isWindows) return null;
    // PROCESS_TERMINATE | PROCESS_SET_QUOTA
    final process = _k32.lookupFunction<IntPtr Function(Uint32, Int32, Uint32),
        int Function(int, int, int)>('OpenProcess')(0x0101, 0, pid);
    if (process == 0) return null;
    final job = _k32.lookupFunction<
        IntPtr Function(Pointer<Void>, Pointer<Void>),
        int Function(Pointer<Void>, Pointer<Void>)>('CreateJobObjectW')(
      nullptr,
      nullptr,
    );
    final assigned = job != 0 &&
        _k32.lookupFunction<Int32 Function(IntPtr, IntPtr),
                int Function(int, int)>('AssignProcessToJobObject')(
              job,
              process,
            ) !=
            0;
    _close(process);
    if (assigned) return _WindowsJob._(job);
    if (job != 0) _close(job);
    return null;
  }

  /// Ends every process in the job.
  void kill() => _k32.lookupFunction<Int32 Function(IntPtr, Uint32),
      int Function(int, int)>('TerminateJobObject')(_handle, 1);

  /// Lets go of the job. What still runs in it goes on.
  void close() => _close(_handle);
}

/// Whether [commandLine] matches a tool run with [arguments] (and optional
/// executable basename [tool]).
bool matchesCommandLine(String commandLine, String arguments, {String? tool}) {
  if (arguments.isEmpty) return false;
  final argsPattern = RegExp('(?:^|\\s)${RegExp.escape(arguments)}(?:\\s|\$)');
  if (!argsPattern.hasMatch(commandLine)) return false;
  if (tool != null && tool.isNotEmpty) {
    // flutter is a script that becomes `dart .../flutter_tools.snapshot`, so
    // the name can go on after a `_`, but not with a letter or a digit.
    final toolPattern = RegExp(
      '(?:^|[\\s/\\\\"\'])${RegExp.escape(tool)}(?![a-z0-9])',
      caseSensitive: false,
    );
    if (!toolPattern.hasMatch(commandLine)) return false;
  }
  return true;
}

/// Whether process [pid] runs a command with [arguments]. Process ids are used
/// again, so check before stopping one from an earlier run.
Future<bool> isRunning(int pid, String arguments, {String? tool}) async {
  if (pid <= 0 || arguments.isEmpty) return false;
  if (Platform.isLinux) {
    final command = readProcCommandLine(pid);
    if (command != null) {
      return matchesCommandLine(command, arguments, tool: tool);
    }
  }
  try {
    final result = Platform.isWindows
        ? await Process.run('powershell', [
            '-NoProfile',
            '-Command',
            '(Get-CimInstance Win32_Process -Filter "ProcessId=$pid").CommandLine',
          ])
        : await Process.run('ps', ['-ww', '-p', '$pid', '-o', 'command=']);
    if (result.exitCode != 0) return false;
    return matchesCommandLine('${result.stdout}', arguments, tool: tool);
  } on ProcessException {
    return false;
  }
}

/// Reads the command line of [pid] from Linux `/proc`, or null if unavailable.
String? readProcCommandLine(int pid, {String procPath = '/proc'}) {
  if (pid <= 0) return null;
  try {
    final bytes = File(p.join(procPath, '$pid', 'cmdline')).readAsBytesSync();
    return utf8.decode([for (final b in bytes) b == 0 ? 0x20 : b],
        allowMalformed: true).trim();
  } on FileSystemException {
    return null;
  }
}

final _procPid = RegExp(r'^[1-9]\d*$');

/// Reads `pid ppid stat` lines from Linux `/proc`, or null if unavailable.
/// Avoids relying on `ps` options that BusyBox does not support.
String? readProcProcesses({String procPath = '/proc'}) {
  final dir = Directory(procPath);
  if (!dir.existsSync()) return null;
  final List<FileSystemEntity> entries;
  try {
    entries = dir.listSync(followLinks: false);
  } on FileSystemException {
    return null;
  }
  final out = StringBuffer();
  for (final entry in entries) {
    final name = p.basename(entry.path);
    if (!_procPid.hasMatch(name)) continue;
    final List<int> bytes;
    try {
      bytes = File(p.join(entry.path, 'stat')).readAsBytesSync();
    } on FileSystemException {
      continue;
    }
    // The process name in parentheses can hold spaces, `)` and any byte.
    final end = bytes.lastIndexOf(0x29);
    if (end < 0) continue;
    final rest =
        latin1.decode(bytes.sublist(end + 1)).trimLeft().split(RegExp(r'\s+'));
    if (rest.length < 2) continue;
    final stat = rest[0];
    final parent = int.tryParse(rest[1]);
    if (stat.isEmpty || parent == null) continue;
    out.writeln('$name $parent $stat');
  }
  return out.isEmpty ? null : '$out';
}

bool _isDead(String stat) => stat.startsWith('Z') || stat.startsWith('X');
bool _isStopped(String stat) => stat.startsWith('T') || stat.startsWith('t');

/// Stops [pid] and every process below it, and waits until they are gone.
/// `flutter pub get` runs pub in a child process that outlives its parent.
Future<void> killTree(
  int pid, {
  Future<ProcessResult> Function() ps = _ps,
  bool Function(int pid, ProcessSignal signal) kill = Process.killPid,
}) async {
  if (pid <= 0 || pid == io.pid) return;
  if (Platform.isWindows) {
    try {
      await Process.run('taskkill', ['/PID', '$pid', '/T', '/F']);
    } on ProcessException {
      kill(pid, ProcessSignal.sigkill);
    }
    return;
  }
  // A process can start another one between the list and its own end. That one
  // has a new parent then, and is never found. So first freeze them all, and
  // list again until nothing is new. A frozen process also dies without running
  // its SIGTERM handler: flutter starts pub in there.
  var tree = {pid};
  final cantStop = <int>{};
  if (!kill(pid, ProcessSignal.sigstop)) cantStop.add(pid);
  var isFrozen = false;
  var wasStopped = false;
  var failures = 0;
  final clock = Stopwatch()..start();
  while (true) {
    ProcessResult? list;
    try {
      list = await ps();
    } on ProcessException {
      // Tried again below.
    }
    if (list == null || list.exitCode != 0) {
      if (++failures < 5) {
        await Future<void>.delayed(const Duration(milliseconds: 40));
        continue;
      }
      for (final id in tree.toList().reversed) {
        kill(id, ProcessSignal.sigkill);
      }
      return;
    }
    final processes = <int, ({int parent, String stat})>{};
    for (final line in const LineSplitter().convert('${list.stdout}')) {
      final parts = line.trim().split(RegExp(r'\s+'));
      if (parts.length < 3) continue;
      final id = int.tryParse(parts[0]);
      final parent = int.tryParse(parts[1]);
      if (id != null && id > 0 && parent != null) {
        processes[id] = (parent: parent, stat: parts[2]);
      }
    }
    final previous = tree;
    for (var size = -1; size != tree.length;) {
      size = tree.length;
      tree = {
        ...tree,
        for (final MapEntry(key: id, value: process) in processes.entries)
          if (tree.contains(process.parent) && id != io.pid) id,
      };
    }
    // Drop dead PIDs so a reused PID cannot be pulled into the tree. A zombie
    // (Z) or dead (X) process has ended; only its exit code is left.
    tree = {
      for (final id in tree)
        if (id != io.pid &&
            processes[id] != null &&
            !_isDead(processes[id]!.stat))
          id,
    };
    cantStop.retainAll(tree);
    if (tree.isEmpty) return;
    if (!isFrozen) {
      final added = tree.any((id) => !previous.contains(id));
      var stopped = true;
      for (final id in tree) {
        if (cantStop.contains(id) || _isStopped(processes[id]!.stat)) continue;
        stopped = false;
        if (!kill(id, ProcessSignal.sigstop)) cantStop.add(id);
      }
      // Wait for one clean list after everything is already stopped, because
      // `ps` is not atomic and can miss a wrapped-around child PID forked right
      // before its parent stopped. One busy in the kernel (or a vfork parent
      // waiting on a frozen child) stops later or never, so cap the wait.
      if (clock.elapsed > const Duration(seconds: 1) ||
          (stopped && wasStopped && !added)) {
        isFrozen = true;
      } else {
        wasStopped = stopped;
        if (!stopped) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        continue;
      }
    }
    var killedAny = false;
    // Children before parents, so killing a parent does not orphan a stopped
    // child's process group and wake it with SIGCONT before its own SIGKILL.
    for (final id in tree.toList().reversed) {
      if (kill(id, ProcessSignal.sigkill)) killedAny = true;
    }
    // ponytail: a process stuck in the kernel ignores even SIGKILL; stop
    // waiting for it. Also stop when no remaining process can be signalled
    // (already gone or permission denied).
    if (!killedAny || clock.elapsed > const Duration(seconds: 6)) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

Future<ProcessResult> _ps() async {
  if (Platform.isLinux) {
    final proc = readProcProcesses();
    if (proc != null) return ProcessResult(0, 0, proc, '');
  }
  return Process.run('ps', ['-A', '-o', 'pid=,ppid=,stat=']);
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

const _maxFvmrcBytes = 64 * 1024;

/// What to say when [project] asks fvm for a Flutter version and
/// `.fvm/flutter_sdk` is missing, so [sdkTool] takes the one on PATH; null
/// when all is well.
String? fvmNotice(Project project) {
  final root = project.root;
  if (sdkTool(root, flutter: project.usesFlutter) != 'flutter') return null;
  final path = p.join(root, '.fvmrc');
  try {
    final stat = FileStat.statSync(path);
    if (stat.type != FileSystemEntityType.file || stat.size > _maxFvmrcBytes) {
      return null;
    }
    final file = File(path).openSync();
    final List<int> bytes;
    try {
      bytes = file.readSync(_maxFvmrcBytes + 1);
    } finally {
      file.closeSync();
    }
    if (bytes.length > _maxFvmrcBytes) return null;
    final json = jsonDecode(utf8.decode(bytes)) as Object?;
    if (json case {'flutter': final String version}
        when RegExp(r'^[\w.+@/-]{1,40}$').hasMatch(version)) {
      return 'fvm asks for Flutter $version; this is the one on PATH. '
          'Run `fvm install`.';
    }
  } on Exception {
    // No .fvmrc, or not a valid one.
  }
  return null;
}
