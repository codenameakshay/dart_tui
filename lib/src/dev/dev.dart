/// `dart_tui dev`: runs an app, reloads its code on save and redraws it.
///
/// Internal. Not exported.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../cli.dart';
import '../posix_terminal.dart'
    show posixTerminalSettings, restorePosixTerminalSettings;
import '../windows_terminal.dart'
    show restoreWindowsConsoleModes, windowsConsoleModes;
import 'service_file.dart';
import 'vm_service_client.dart';

/// `dart_tui dev [file] [-- app arguments]`.
class DevCommand extends CliCommand<int> {
  @override
  String get name => 'dev';
  @override
  String get description => 'Run an app and reload its code when you save.\n\n'
      'The app keeps its model: view() and update() changes show on the next '
      'frame, and init() does not run again. When the VM cannot apply a '
      'change (a class that changes shape, for example), the app restarts. '
      'A compile error shows a banner; the app keeps running.\n\n'
      'To watch its messages, commands and frames, run dart_tui devtools '
      'here in a second terminal.';
  @override
  String get invocation => 'dart_tui dev [file] [-- app arguments]';
  @override
  List<String> get examples => [
        'dart_tui dev',
        'dart_tui dev example/counter.dart',
        'dart_tui dev -- --name Ada',
      ];

  @override
  Future<int> run() async {
    final args = argResults!;
    final (:files, :appArgs) = splitDevArgs(args.arguments, args.rest);
    if (files.length > 1) {
      usageException('Give one file, not ${files.length}. Put the app '
          'arguments after --.');
    }
    final root = Directory.current.path;
    final target = files.firstOrNull ?? defaultDevFile(root);
    if (target == null) {
      usageException('No file given, and no pubspec.yaml here to find '
          'bin/<package>.dart in. Run it in a package, or give the file: '
          'dart_tui dev bin/app.dart');
    }
    if (!File(target).existsSync()) {
      logger.err('$target does not exist.');
      return 66;
    }
    return DevSession(root: root, file: target, appArgs: appArgs).run();
  }
}

/// Splits the `dev` command's positional arguments into the files before
/// `--` and the app's own arguments after it.
({List<String> files, List<String> appArgs}) splitDevArgs(
  List<String> arguments,
  List<String> rest,
) {
  final dash = arguments.indexOf('--');
  final appArgs = dash < 0 ? const <String>[] : arguments.sublist(dash + 1);
  return (
    files: rest.sublist(0, rest.length - appArgs.length),
    appArgs: appArgs
  );
}

/// Relative path `bin/<package>.dart` for the package in [root], or null
/// when [root] has no `pubspec.yaml` with a `name`.
String? defaultDevFile(String root) {
  final pubspec = File(p.join(root, 'pubspec.yaml'));
  if (!pubspec.existsSync()) return null;
  final name = RegExp(r'''^name:\s*(['"]?)([A-Za-z0-9_-]+)\1\s*(?:#.*)?$''',
          multiLine: true)
      .firstMatch(pubspec.readAsStringSync())?[2];
  return name == null ? null : p.join('bin', '$name.dart');
}

/// Whether a change to [path] (relative to the project) should reload: a
/// non-hidden `.dart` file outside hidden directories such as `.dart_tool`.
bool isWatchedChange(String path) =>
    path.endsWith('.dart') &&
    !p
        .split(path)
        .any((part) => part.startsWith('.') && part != '.' && part != '..');

/// Whether a directory at [path] (relative to the project) holds sources:
/// no part of it is hidden.
bool isWatchedDirectory(String path) => !p
    .split(path)
    .any((part) => part.startsWith('.') && part != '.' && part != '..');

/// Whether a watcher should watch or descend into [path]: true when its
/// basename does not start with `.`.
bool shouldWatchDirectory(String path) => !p.basename(path).startsWith('.');

/// Calls an action once no call has come for [delay].
final class Debouncer {
  /// Creates a debouncer that runs [action] after [delay] with no new call.
  Debouncer(this.delay, this.action);

  /// How long to wait after the last call.
  final Duration delay;

  /// The action to run.
  final void Function() action;
  Timer? _timer;

  /// Restarts the wait, so that [action] runs [delay] after this call.
  void call() {
    _timer?.cancel();
    _timer = Timer(delay, action);
  }

  /// Cancels the pending run of [action], if there is one.
  void cancel() => _timer?.cancel();
}

/// The first line of [message] with `: Error: `, shortened to `: ` (such
/// as `bin/app.dart:3:9: Expected ';' after this.`), or its first line.
String firstErrorLine(String message) {
  final lines = message.split(RegExp(r'\r?\n'));
  return lines
      .firstWhere((line) => line.contains(': Error: '),
          orElse: () => lines.first)
      .replaceFirst(': Error: ', ': ')
      .replaceAll('\r', '');
}

/// The exit code a shell would report for a child's [code] (`-N` = signal N).
/// On Windows a negative code is an NTSTATUS, not a signal: it stays as it is.
int shellExitCode(int code) =>
    code < 0 && !Platform.isWindows ? 128 - code : code;

/// Turns off what a dart_tui app may leave on when it dies without
/// restoring the terminal: a hidden cursor, mouse and focus reports,
/// bracketed paste, keyboard enhancements and the alternate screen. The next
/// output starts on its own line.
///
/// Nothing here knows which screen the app was on, and `?1049l` alone moves
/// the cursor when it was the normal one: tmux goes back to where the last
/// full-screen program started. So the end is a new line, then `?1049h` and
/// `?1049l`. On the normal screen, `?1049h` saves the cursor that `?1049l`
/// restores. On the alternate screen, the new line is lost with that screen,
/// `?1049h` keeps the shell's saved cursor, and `?1049l` restores it.
const terminalResetSequence = '\x1b[?25h\x1b[?1000l\x1b[?1002l\x1b[?1003l'
    '\x1b[?1006l\x1b[?1004l\x1b[?2004l\x1b[>4m\x1b[=0;1u'
    '\r\n\x1b[?1049h\x1b[?1049l';

/// Starts the app's process, as `Process.start` does.
typedef DevProcessStarter = Future<Process> Function(
  String executable,
  List<String> arguments, {
  required String workingDirectory,
  required ProcessStartMode mode,
});

/// One `dart_tui dev` run: the child app, the file watchers and the reloads.
final class DevSession {
  /// Creates a session that runs [file] in the project at [root]. [appArgs]
  /// are the app's own arguments, and [debounce] is the quiet time after a
  /// file change before the app is reloaded. The other parameters replace
  /// the process, VM service and signal code.
  DevSession({
    required this.root,
    required this.file,
    this.appArgs = const [],
    this.debounce = const Duration(milliseconds: 100),
    DevProcessStarter? processStarter,
    Future<VmServiceClient> Function(Uri)? vmServiceConnector,
    Stream<ProcessSignal> Function(ProcessSignal)? signalStream,
  })  : _processStarter = processStarter ?? _startProcess,
        _vmServiceConnector = vmServiceConnector ?? VmServiceClient.connect,
        _signalStream = signalStream ?? _watchSignal;

  /// The project directory. `dart_tui dev` passes the current directory.
  final String root;

  /// The app's entry file, relative to [root] or absolute.
  final String file;

  /// The arguments for the app, given after `--`.
  final List<String> appArgs;

  /// The quiet time after a file change before the app is reloaded.
  final Duration debounce;
  final DevProcessStarter _processStarter;
  final Future<VmServiceClient> Function(Uri) _vmServiceConnector;
  final Stream<ProcessSignal> Function(ProcessSignal) _signalStream;

  late final Directory _temp;
  late final String _logPath =
      p.join(root, '.dart_tool', 'dart_tui', 'dev.log');
  final List<StreamSubscription<Object?>> _subs = [];
  final Set<String> _watchedDirs = {};
  final Map<String, StreamSubscription<FileSystemEvent>> _dirWatchSubs = {};
  late final Debouncer _changes = Debouncer(debounce, _reloadAll);

  /// Tells `dart_tui devtools` where the app is.
  late final ServiceFileWriter _serviceFile = ServiceFileWriter(root);

  Process? _child;
  int _generation = 0;
  Future<Uri?>? _serviceUri;
  Future<(VmServiceClient, String)?>? _connecting;
  VmServiceClient? _client;
  String? _isolateId;
  bool _reloading = false;
  bool _again = false;
  String? _restartReason;
  bool _stopping = false;
  int _bannerRevision = 0;

  /// When the app last read its sources: at its start or its last reload.
  DateTime _sourcesReadAt = DateTime.now();

  /// Runs the app, restarting it when a reload requires a restart, and
  /// returns its [shellExitCode] when it exits.
  Future<int> run() async {
    _temp = Directory.systemTemp.createTempSync('dart_tui_dev');
    // Ctrl+C reaches the whole foreground process group. The app decides
    // what it means; this process exits when the app does.
    _subs.add(_signalStream(ProcessSignal.sigint).listen((_) {}));
    if (!Platform.isWindows) {
      // A Program quits on SIGTERM and restores the terminal; on SIGHUP
      // it would just die, so the app gets SIGTERM for both.
      for (final signal in [ProcessSignal.sigterm, ProcessSignal.sighup]) {
        _subs.add(_signalStream(signal).listen((_) => _stop()));
      }
    }
    final terminal = posixTerminalSettings();
    final console = windowsConsoleModes();
    try {
      _watchSources();
      String? banner;
      while (true) {
        final child = await _start();
        if (_stopping) _kill();
        if (banner != null) unawaited(_showBanner(banner, _generation));
        final code = await child.exitCode;
        // An app that calls exit() itself, or is killed, skips its own
        // restore. Windows has no SIGTERM, so a restart always kills it. Put
        // the terminal back only if it changed.
        if ((terminal != null && restorePosixTerminalSettings(terminal)) ||
            (console != null && restoreWindowsConsoleModes(console))) {
          stdout.write(terminalResetSequence);
        }
        final reason = _restartReason;
        if (reason == null || _stopping) return shellExitCode(code);
        _restartReason = null;
        banner = 'restarted: $reason';
      }
    } finally {
      _stopping = true;
      _generation++;
      final child = _child;
      if (child != null) await child.exitCode;
      await _serviceFile.close();
      _changes.cancel();
      // A copy: an event can still drop a directory's watcher meanwhile.
      for (final sub in _subs.toList()) {
        await sub.cancel();
      }
      await _client?.close();
      try {
        _temp.deleteSync(recursive: true);
      } on FileSystemException {
        // Best effort.
      }
    }
  }

  static String get _dart {
    final exe = Platform.resolvedExecutable;
    // An AOT-compiled dart_tui is not the dart tool.
    return p.basenameWithoutExtension(exe) == 'dart' ? exe : 'dart';
  }

  static Future<Process> _startProcess(
    String executable,
    List<String> arguments, {
    required String workingDirectory,
    required ProcessStartMode mode,
  }) =>
      Process.start(
        executable,
        arguments,
        workingDirectory: workingDirectory,
        mode: mode,
      );

  Future<Process> _start() async {
    final generation = ++_generation;
    final info = File(p.join(_temp.path, 'service-$generation.json'));
    final oldClient = _client;
    _client = null;
    _isolateId = null;
    _connecting = null;
    final serviceUri = Completer<Uri?>();
    _serviceUri = serviceUri.future;
    unawaited(_serviceFile.write(null));
    unawaited(serviceUri.future.then((uri) {
      if (uri != null && generation == _generation && !_stopping) {
        return _serviceFile.write(uri);
      }
    }));
    try {
      await oldClient?.close();
      _sourcesReadAt = DateTime.now();
      final child = _child = await _processStarter(
        _dart,
        [
          'run',
          '--enable-vm-service=0',
          '--no-dds',
          '-DSILENT_VM_SERVICE=true',
          '--write-service-info=${Uri.file(info.path)}',
          file,
          ...appArgs,
        ],
        workingDirectory: root,
        // The app owns the terminal; this process never reads stdin.
        mode: ProcessStartMode.inheritStdio,
      );
      serviceUri.complete(_readServiceInfo(info, child));
      return child;
    } on Object {
      serviceUri.complete(null);
      rethrow;
    }
  }

  /// Waits for the child to write its service URI; null if it exits first.
  Future<Uri?> _readServiceInfo(File info, Process child) async {
    var exited = false;
    unawaited(child.exitCode.then((_) => exited = true));
    while (!exited) {
      try {
        final uri = (jsonDecode(info.readAsStringSync()) as Map)['uri'];
        if (uri is String) return Uri.parse(uri);
      } on Object {
        // Not written yet, or half written.
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    return null;
  }

  Future<(VmServiceClient, String)?> _connect() {
    final client = _client;
    final isolate = _isolateId;
    if (client != null && !client.isClosed && isolate != null) {
      return Future.value((client, isolate));
    }
    final connecting = _connecting;
    if (connecting != null) return connecting;
    final generation = _generation;
    late final Future<(VmServiceClient, String)?> pending;
    pending = _connectFresh(generation).whenComplete(() {
      if (identical(_connecting, pending)) _connecting = null;
    });
    _connecting = pending;
    return pending;
  }

  Future<(VmServiceClient, String)?> _connectFresh(int generation) async {
    final uri = await _serviceUri;
    if (uri == null || generation != _generation) return null;
    final old = _client;
    final fresh = await _vmServiceConnector(uri);
    final String? id;
    try {
      id = await fresh.mainIsolateId();
    } on Object {
      await fresh.close();
      rethrow;
    }
    if (generation != _generation || _stopping || fresh.isClosed) {
      await fresh.close();
      return null;
    }
    unawaited(old?.close());
    _client = fresh;
    _isolateId = id;
    return id == null ? null : (fresh, id);
  }

  void _watchSources() {
    final target = p.normalize(p.absolute(root, file));
    final watched = <String>[];
    for (final name in ['lib', 'bin']) {
      final dir = Directory(p.join(root, name));
      if (dir.existsSync()) {
        _watchTree(dir);
        watched.add(dir.path);
      }
    }
    _subs.add(Directory(root).watch().listen((event) {
      // Windows reports a change inside lib/ as a change to lib itself; the
      // lib/ watcher handles those.
      if (event is FileSystemModifyEvent) return;
      final paths = [
        event.path,
        if (event case FileSystemMoveEvent(:final destination?)) destination,
      ];
      for (final path in paths) {
        if (!['lib', 'bin'].contains(p.basename(path))) continue;
        if (Directory(path).existsSync()) {
          if (event is FileSystemMoveEvent || event is FileSystemCreateEvent) {
            _forgetDirectoryWatch(path);
          }
          _watchTree(Directory(path));
          _changes();
        } else if (event is FileSystemDeleteEvent ||
            event is FileSystemMoveEvent) {
          _forgetDirectoryWatch(path);
        }
      }
    }, onError: (Object _) {}));
    if (!watched.any((dir) => p.isWithin(dir, target))) {
      final parent = Directory(p.dirname(target));
      _subs.add(parent.watch().listen((event) {
        final movedToTarget = event is FileSystemMoveEvent &&
            event.destination != null &&
            p.normalize(p.absolute(event.destination!)) == target;
        if (p.normalize(p.absolute(event.path)) == target || movedToTarget) {
          _changes();
        }
      }, onError: (Object _) {}));
    }
  }

  /// Watches [dir] and every directory below it. Linux has no recursive
  /// watch, so there each directory gets its own.
  void _watchTree(Directory dir) {
    if (_stopping || !dir.existsSync()) return;
    if (!shouldWatchDirectory(dir.path)) return;
    final path = p.normalize(p.absolute(dir.path));
    if (!_watchedDirs.add(path)) return;
    final native = !Platform.isLinux;
    var failed = false;
    try {
      final sub = dir.watch(recursive: native).listen((event) {
        // The end of [dir] itself: the stream closes next.
        if (event is FileSystemDeleteEvent && p.equals(event.path, path)) {
          return;
        }
        // A directory of sources created or moved in is a change everywhere.
        if (event is FileSystemCreateEvent &&
            event.isDirectory &&
            isWatchedDirectory(p.relative(event.path, from: root))) {
          _changes();
        }
        if (!native && event is FileSystemCreateEvent && event.isDirectory) {
          final created = Directory(event.path);
          if (created.existsSync() && shouldWatchDirectory(event.path)) {
            _watchTree(created);
            _changes();
          }
        }
        if (!native && event is FileSystemMoveEvent) {
          _forgetDirectoryWatch(event.path);
          final destination = event.destination;
          if (destination != null &&
              shouldWatchDirectory(destination) &&
              Directory(destination).existsSync()) {
            _watchTree(Directory(destination));
            _changes();
          }
        }
        if (!native && event is FileSystemDeleteEvent) {
          _forgetDirectoryWatch(event.path);
        }
        for (final path in [
          event.path,
          if (event case FileSystemMoveEvent(:final destination?)) destination,
        ]) {
          if (isWatchedChange(p.relative(path, from: root))) _changes();
        }
      }, onError: (Object _) {
        failed = true;
      }, onDone: () {
        // One that failed, as when Linux has no watches left, fails again.
        if (!failed) _watchEnded(path);
      });
      _dirWatchSubs[path] = sub;
      _subs.add(sub);
    } on FileSystemException {
      _watchedDirs.remove(path);
      return;
    }
    if (native) return;
    try {
      for (final entry in dir.listSync()) {
        if (entry is Directory && shouldWatchDirectory(entry.path)) {
          _watchTree(entry);
        }
      }
    } on FileSystemException {
      _forgetDirectoryWatch(path);
    }
  }

  /// Watches [path] again when its watcher ended but it is still there.
  ///
  /// After a directory is replaced by a rename, macOS reports that rename to
  /// the new directory's watcher too. Dart takes it for the end of the
  /// watched directory and closes the stream, so every later save was lost.
  void _watchEnded(String path) {
    if (_stopping) return;
    _forgetDirectoryWatch(path);
    // Not at once: the same rename could end the next watcher as well.
    Timer(const Duration(milliseconds: 100), () {
      final dir = Directory(path);
      if (_stopping || _watchedDirs.contains(path) || !dir.existsSync()) return;
      _watchTree(dir);
      if (_changedSinceRead(dir)) _changes();
    });
  }

  /// Whether a source below [dir] changed after the app last read them.
  bool _changedSinceRead(Directory dir) {
    // Linux file times come from a clock that lags by up to 10 ms.
    final since = _sourcesReadAt.subtract(const Duration(milliseconds: 10));
    try {
      return dir.listSync(recursive: true).any((entry) {
        if (!isWatchedChange(p.relative(entry.path, from: root))) return false;
        final stat = entry.statSync();
        // `changed` also moves for a file put here with an old `modified`.
        return stat.modified.isAfter(since) || stat.changed.isAfter(since);
      });
    } on FileSystemException {
      return true; // It changed while it was read.
    }
  }

  void _forgetDirectoryWatch(String path) {
    final normalized = p.normalize(p.absolute(path));
    for (final watched in _watchedDirs.toList()) {
      if (watched == normalized || p.isWithin(normalized, watched)) {
        _watchedDirs.remove(watched);
        final sub = _dirWatchSubs.remove(watched);
        if (sub != null) {
          _subs.remove(sub);
          unawaited(sub.cancel());
        }
      }
    }
  }

  /// Reloads, and again if more files change while it runs.
  Future<void> _reloadAll() async {
    if (_reloading) {
      _again = true;
      return;
    }
    _reloading = true;
    try {
      do {
        _again = false;
        await _reload();
        if (_again && !_stopping) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
      } while (_again && !_stopping);
    } finally {
      _reloading = false;
    }
  }

  Future<void> _reload() async {
    if (_stopping || _restartReason != null) return;
    final generation = _generation;
    VmServiceClient? activeClient;
    try {
      // Null while a new child starts; it compiles the new code anyway.
      final connection = await _connect();
      if (connection == null) {
        if (generation == _generation && !_stopping) _again = true;
        return;
      }
      if (generation != _generation || _stopping) return;
      final (client, isolate) = connection;
      activeClient = client;
      _sourcesReadAt = DateTime.now();
      // This reload reads every change that was reported so far.
      _changes.cancel();
      _again = false;
      final result = await client.reloadSources(isolate);
      if (generation != _generation || _stopping) return;
      switch (result) {
        case ReloadSuccess():
          await _setBanner(client, isolate, '', generation);
          await _ignoreMissing(
            client.callExtension('ext.dart_tui.reassemble', isolate),
          );
        case ReloadCompileError(:final message):
          final log = _writeLog('Compile error', message);
          await _setBanner(
            client,
            isolate,
            'Compile error: ${firstErrorLine(message)} ($log)',
            generation,
          );
        case ReloadRejected(:final reason):
          _writeLog('Restarted', reason);
          _restart(reason);
      }
    } on TimeoutException catch (error) {
      // The app stopped answering, for example stuck in a loop.
      if (generation != _generation || _stopping) return;
      _writeLog('Restarted', '$error');
      _restart('reload timed out');
    } on Object catch (error) {
      // The app is exiting or restarting; its exit decides what happens.
      _writeLog('Reload failed', '$error');
      if (activeClient != null && identical(_client, activeClient)) {
        unawaited(activeClient.close());
        _client = null;
        _isolateId = null;
      }
    }
  }

  Future<void> _setBanner(
    VmServiceClient client,
    String isolate,
    String text,
    int generation,
  ) async {
    if (generation != _generation || _stopping) return;
    final revision = ++_bannerRevision;
    try {
      await client
          .callExtension('ext.dart_tui.devStatus', isolate, {'text': text});
    } on RpcException catch (error) {
      if (!error.methodNotFound) rethrow;
      if (text.isNotEmpty && generation == _generation && !_stopping) {
        unawaited(_tryShowBanner(text, generation, revision));
      }
      return;
    }
    if (generation != _generation || _stopping || revision != _bannerRevision) {
      return;
    }
  }

  /// Shows [text] once the restarted app registers its extensions.
  Future<void> _showBanner(String text, int generation) async {
    final revision = ++_bannerRevision;
    await _tryShowBanner(text, generation, revision);
  }

  Future<void> _tryShowBanner(
    String text,
    int generation,
    int revision,
  ) async {
    final deadline = DateTime.now().add(const Duration(seconds: 10));
    while (!_stopping &&
        generation == _generation &&
        revision == _bannerRevision &&
        DateTime.now().isBefore(deadline)) {
      VmServiceClient? activeClient;
      try {
        // Until the app's Program runs there is no main isolate yet, or no
        // extension, or the isolate is not runnable: try again.
        final connection = await _connect();
        if (_stopping ||
            generation != _generation ||
            revision != _bannerRevision) {
          return;
        }
        if (connection case (final client, final isolate)) {
          activeClient = client;
          try {
            await client.callExtension(
              'ext.dart_tui.devStatus',
              isolate,
              {'text': text},
            );
            return;
          } on RpcException {
            // The app answered, so keep the connection: a reload may be
            // using it. Only the isolate can be the wrong one.
            final current = await client.mainIsolateId();
            if (current != null && identical(_client, client)) {
              _isolateId = current;
            }
          }
        } else if (await _serviceUri == null) {
          return; // the app exited
        }
      } on TimeoutException {
        // Slow, or stuck: the reload decides that. Keep its connection.
      } on Object {
        if (activeClient != null && identical(_client, activeClient)) {
          unawaited(activeClient.close());
          _client = null;
          _isolateId = null;
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  static Stream<ProcessSignal> _watchSignal(ProcessSignal signal) =>
      signal.watch();

  Future<void> _ignoreMissing(Future<Object?> call) async {
    try {
      await call;
    } on RpcException catch (error) {
      // No Program has run yet, so the extensions are not there.
      if (!error.methodNotFound) rethrow;
    }
  }

  /// Writes [message] to the log file and returns its path for the banner.
  String _writeLog(String title, String message) {
    try {
      File(_logPath)
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('$title at ${DateTime.now()}:\n\n$message\n');
    } on FileSystemException {
      // The banner still shows the first line.
    }
    return p.relative(_logPath);
  }

  void _restart(String reason) {
    _restartReason = reason;
    unawaited(_serviceFile.write(null));
    _kill();
  }

  void _stop() {
    _stopping = true;
    _kill();
  }

  /// Asks the child to quit, so it restores the terminal, and kills it if
  /// it has not exited after 5 seconds.
  void _kill([ProcessSignal signal = ProcessSignal.sigterm]) {
    final child = _child;
    if (child == null) return;
    child.kill(signal);
    final generation = _generation;
    unawaited(child.exitCode.timeout(const Duration(seconds: 5), onTimeout: () {
      if (generation == _generation) child.kill(ProcessSignal.sigkill);
      return 0;
    }));
  }
}
