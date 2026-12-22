/// The file through which `dart_tui dev` tells `dart_tui devtools` where the
/// app's VM service is.
///
/// The URI holds the service's auth token, and whoever has it can run code
/// in the app. So on POSIX the file is readable only by its owner. Windows
/// has no such mode: there the file inherits the access rules of the project
/// directory. Inside the user's profile folder those are private to the user.
/// On a shared drive, or in a folder made at the root of a drive (`C:\src`),
/// every user of the machine can read the file.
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
      if (Platform.isWindows &&
          error.osError?.errorCode == 32 &&
          clock.elapsedMilliseconds < 35) {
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

/// One `dart_tui dev` run's hold on the service file. Two runs in a project
/// share the file: the last one to write it owns it, and only the owner
/// deletes it.
final class ServiceFileWriter {
  ServiceFileWriter(this.root);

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
      // A temporary directory is private to the user (mkdtemp), so nobody
      // can open the file before chmod runs. It is on the same disk as the
      // target, so the rename replaces that in one step.
      temp = file.parent.createTempSync('.service');
      final next = File(p.join(temp.path, 'service.json'))
        ..writeAsStringSync(
            jsonEncode({'session': _session, 'uri': uri?.toString()}));
      if (!Platform.isWindows) {
        final chmod = await Process.run('chmod', ['600', next.path]);
        if (chmod.exitCode != 0) return;
      }
      await _whileOpen(() {
        if (!_closed) next.renameSync(file.path);
      });
    } on IOException {
      // Read-only project, no chmod, ...
    } finally {
      try {
        temp?.deleteSync(recursive: true);
      } on FileSystemException {
        // Best effort.
      }
    }
  }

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
    try {
      await _whileOpen(() {
        if (readServiceFile(root)?.session == _session) {
          File(serviceFilePath(root)).deleteSync();
        }
      });
    } on FileSystemException {
      // Best effort.
    }
  }
}
