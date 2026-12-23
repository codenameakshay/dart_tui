/// The file through which `dart_tui dev` tells `dart_tui devtools` where the
/// app's VM service is.
///
/// The URI holds the service's auth token, and whoever has it can run code
/// in the app. So only the user who runs the app can open the file: mode 600
/// on POSIX, an access list with that one user on Windows. Where that is not
/// possible, such as on a FAT drive, there is no file.
///
/// Someone who can write to the project directory can still replace the file
/// and name another loopback address.
///
/// Internal. Not exported.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'windows_private_file.dart';

/// The service file of the project in [root].
String serviceFilePath(String root) =>
    p.join(root, '.dart_tool', 'dart_tui', 'service.json');

/// What a service file says. `uri` is null while the app starts.
typedef ServiceFile = ({String session, Uri? uri});

/// Whether [error] says that Windows has the file locked
/// (ERROR_SHARING_VIOLATION), which passes. A file that the user may not open
/// gives ERROR_ACCESS_DENIED instead.
bool isLocked(FileSystemException error) =>
    Platform.isWindows && error.osError?.errorCode == 32;

/// Reads the service file of the project in [root]; null when there is none,
/// it cannot be read, it is not valid, or Windows keeps it locked. Only an
/// `http` loopback URI with a port (and no userinfo, query or fragment)
/// counts: `dart_tui dev` never writes another address.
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

/// One `dart_tui dev` run's hold on the service file. Two runs in a project
/// share the file: the last one to write it owns it, and only the owner
/// deletes it.
final class ServiceFileWriter {
  /// [writePrivate] creates the file on Windows; for tests.
  ServiceFileWriter(this.root,
      {bool Function(String path, Uint8List bytes) writePrivate =
          writePrivateWindowsFile})
      : _writePrivate = writePrivate;

  final bool Function(String path, Uint8List bytes) _writePrivate;

  static int _nextSession = 0;

  /// The project directory whose service file this run writes.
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
    FileSystemEntity? temp;
    try {
      final file = File(serviceFilePath(root));
      file.parent.createSync(recursive: true);
      final text = jsonEncode({'session': _session, 'uri': uri?.toString()});
      // Written on the same disk as the target, so that the rename replaces
      // that in one step.
      final File next;
      if (Platform.isWindows) {
        temp = next = File(p.join(file.parent.path, _unusedName()));
        if (!_writePrivate(next.path, utf8.encode(text))) return;
      } else {
        // A temporary directory is private to the user (mkdtemp), so nobody
        // can open the file before chmod runs.
        final dir = temp = file.parent.createTempSync('.service');
        next = File(p.join(dir.path, 'service.json'))..createSync();
        // The one of macOS: GNU's chmod, often first in PATH, has no -N. Linux
        // can have it anywhere.
        final command = Platform.isMacOS ? '/bin/chmod' : 'chmod';
        // On macOS, access rules inherited from the folder outrank the mode.
        if (Platform.isMacOS) {
          final rules = await Process.run(command, ['-N', next.path]);
          if (rules.exitCode != 0) return;
        }
        final chmod = await Process.run(command, ['600', next.path]);
        // On a FAT drive, chmod can succeed and change nothing. The address is
        // written only after this check.
        if (chmod.exitCode != 0 || next.statSync().mode & 0x1ff != 0x180) {
          return;
        }
        next.writeAsStringSync(text);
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
        // Best effort, or it is in place now.
      }
    }
  }

  /// A name that nobody can guess and create first.
  static String _unusedName() {
    final random = Random.secure();
    return '.service${[
      for (var i = 0; i < 4; i++)
        random.nextInt(1 << 32).toRadixString(16).padLeft(8, '0'),
    ].join()}';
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
