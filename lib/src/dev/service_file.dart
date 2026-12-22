/// The file through which `dart_tui dev` tells `dart_tui devtools` where the
/// app's VM service is.
///
/// The URI holds the service's auth token, and whoever has it can run code
/// in the app. So only the user who runs the app can open the file: mode 600
/// on POSIX, an access list with that one user on Windows. Where that is not
/// possible, such as on a FAT drive, there is no file.
///
/// Internal. Not exported.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// The service file of the project in [root].
String serviceFilePath(String root) =>
    p.join(root, '.dart_tool', 'dart_tui', 'service.json');

/// What a service file says. [uri] is null while the app starts.
typedef ServiceFile = ({String session, Uri? uri});

/// Whether [error] says that Windows has the file locked
/// (ERROR_SHARING_VIOLATION), which passes. A file that the user may not open
/// gives ERROR_ACCESS_DENIED instead.
bool isLocked(FileSystemException error) =>
    Platform.isWindows && error.osError?.errorCode == 32;

/// Reads the service file of the project in [root]; null when there is none,
/// it is not valid, or Windows keeps it locked. Only a loopback URI counts:
/// the file never names another machine, so one that does was not written by
/// `dart_tui dev`.
ServiceFile? readServiceFile(String root) {
  final file = File(serviceFilePath(root));
  final clock = Stopwatch()..start();
  while (true) {
    try {
      final json = jsonDecode(file.readAsStringSync());
      if (json
          case {'session': final String session, 'uri': final Object? uri}) {
        if (uri == null) return (session: session, uri: null);
        final parsed = uri is String ? Uri.tryParse(uri) : null;
        if (parsed != null &&
            parsed.isScheme('http') &&
            const {'127.0.0.1', 'localhost', '::1'}.contains(parsed.host) &&
            parsed.hasPort &&
            parsed.userInfo.isEmpty &&
            !parsed.hasQuery &&
            !parsed.hasFragment) {
          return (session: session, uri: parsed);
        }
      }
    } on FileSystemException catch (error) {
      // While `dart_tui dev` renames over the file, Windows locks it
      // (ERROR_SHARING_VIOLATION, 32): 3 to 12 ms as a rule, 60 ms at times.
      // This blocks the inspector's screen, so it gives up after about 50 ms,
      // the last sleep included. `dart_tui devtools` reads again after a miss;
      // [ServiceFileWriter.close] does not.
      if (isLocked(error) && clock.elapsedMilliseconds < 35) {
        sleep(const Duration(milliseconds: 5));
        continue;
      }
      // None, or being replaced.
    } on FormatException {
      // Not ours.
    }
    return null;
  }
}

/// Runs a system tool and returns its result.
typedef RunTool = Future<ProcessResult> Function(
    String tool, List<String> arguments);

/// One `dart_tui dev` run's hold on the service file. Two runs in a project
/// share the file: the last one to write it owns it, and only the owner
/// deletes it.
final class ServiceFileWriter {
  /// [run] starts the system's tools, `chmod` or `icacls`; for tests.
  ServiceFileWriter(this.root, {RunTool run = _runTool}) : _run = run;

  static Future<ProcessResult> _runTool(String tool, List<String> arguments) =>
      // latin1 reads any output: the tools write in the console's code page.
      Process.run(tool, arguments,
          stdoutEncoding: latin1, stderrEncoding: latin1);

  final RunTool _run;

  static int _nextSession = 0;

  final String root;
  final String _session =
      '$pid-${DateTime.now().microsecondsSinceEpoch}-${++_nextSession}';
  Future<void> _last = Future.value();
  bool _closed = false;

  /// Writes [uri], after any earlier write. Null says that the app is
  /// starting. Without the file only `dart_tui devtools` misses the app, so
  /// errors are ignored.
  Future<void> write(Uri? uri) => _last = _last.then((_) => _write(uri));

  Future<void> _write(Uri? uri) async {
    if (_closed) return;
    Directory? temp;
    try {
      final file = File(serviceFilePath(root));
      file.parent.createSync(recursive: true);
      // It is on the same disk as the target, so the rename replaces that in
      // one step.
      temp = file.parent.createTempSync('.service');
      final next = File(p.join(temp.path, 'service.json'));
      if (Platform.isWindows && !await _createPrivate(temp, next)) return;
      next.writeAsStringSync(
          jsonEncode({'session': _session, 'uri': uri?.toString()}));
      if (!Platform.isWindows) {
        // The temporary directory is private to the user (mkdtemp), so nobody
        // can open the file before this runs.
        final chmod = await _run('chmod', ['600', next.path]);
        if (chmod.exitCode != 0) return;
      }
      await _whileOpen(() {
        if (!_closed) next.renameSync(file.path);
      });
    } on IOException {
      // Read-only project, no chmod or icacls, ...
    } finally {
      try {
        temp?.deleteSync(recursive: true);
      } on FileSystemException {
        // Best effort.
      }
    }
  }

  /// Creates [file] in [dir], both open to this user only. Returns false when
  /// that is not possible, or not needed any more. Windows only.
  Future<bool> _createPrivate(Directory dir, File file) async {
    final sid = await _sid;
    if (sid == null || _closed) return false;
    // The directory first: it comes with the access rules of the project, so
    // others could open the file before its own rules are set, and read the
    // token through that handle later.
    if (!await _icacls(
        [dir.path, '/inheritance:r', '/grant:r', '*$sid:(OI)(CI)F'])) {
      return false;
    }
    file.createSync(exclusive: true);
    // Its own rules, not inherited ones: those are replaced when the access
    // rules of the project change after the rename.
    if (!await _icacls([file.path, '/inheritance:r', '/grant:r', '*$sid:F'])) {
      return false;
    }
    // Windows can report success on a disk that has no access rules, so read
    // them back: protected from inheritance (P), with one entry for full
    // access (FA). The file is UTF-16.
    final saved = File(p.join(dir.path, 'access'));
    if (!await _icacls([file.path, '/save', saved.path])) return false;
    final rules = String.fromCharCodes(
        saved.readAsBytesSync().where((byte) => byte != 0));
    return RegExp(r'\bD:P[A-Z]*\(A;;FA;;;[^;()]+\)\s*$').hasMatch(rules);
  }

  Future<bool> _icacls(List<String> arguments) async =>
      !_closed && (await _run(_system32('icacls'), arguments)).exitCode == 0;

  /// The current user's security identifier. Names are localized and can hold
  /// spaces and a domain.
  late final Future<String?> _sid = () async {
    final result =
        await _run(_system32('whoami'), ['/user', '/fo', 'csv', '/nh']);
    return RegExp(r'"(S-1-[0-9-]+)"\s*$').firstMatch('${result.stdout}')?[1];
  }();

  /// A tool of Windows by its full path, so that PATH cannot replace it.
  static String _system32(String tool) => p.join(
      Platform.environment['SystemRoot'] ?? r'C:\Windows',
      'System32',
      '$tool.exe');

  /// Runs [change], and on Windows tries again for 200 ms: there a file cannot
  /// be replaced or deleted while `dart_tui devtools` has it open to read it.
  static Future<void> _whileOpen(void Function() change) async {
    for (var attempt = 1;; attempt++) {
      try {
        return change();
      } on FileSystemException {
        if (!Platform.isWindows || attempt == 20) rethrow;
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  /// Stops writing, and deletes the file if it is still this run's.
  Future<void> close() async {
    _closed = true;
    await _last;
    final file = File(serviceFilePath(root));
    try {
      await _whileOpen(() {
        final String text;
        try {
          text = file.readAsStringSync();
        } on FileSystemException catch (error) {
          // Locked: it can still be this run's, so look again. Otherwise it is
          // gone, or another user's.
          if (isLocked(error)) rethrow;
          return;
        }
        if (jsonDecode(text) case {'session': final String session}
            when session == _session) {
          file.deleteSync();
        }
      });
    } on FileSystemException {
      // Best effort.
    } on FormatException {
      // Not ours.
    }
  }
}
