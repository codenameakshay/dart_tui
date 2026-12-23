import 'dart:async';
import 'dart:io';

/// Writes lines with a time to a file, for debugging.
///
/// A running [Program] owns the terminal, so `print()` damages the view. Write
/// to a file instead, and watch it in another terminal with `tail -f`:
///
/// ```dart
/// final log = FileLog('debug.log');
/// log('got message: $msg');
/// await log.close();
/// ```
///
/// [FileLog.none] gives a log that writes nothing, so that the calls can stay
/// in the code.
final class FileLog {
  /// Opens the file at [path] and adds to its end. It is created when it does
  /// not exist; its folder must exist.
  ///
  /// Nothing is thrown when the file cannot be opened or written: a message on
  /// stderr says so once, and the app goes on without the log.
  ///
  /// [clock] gives the times, by default [DateTime.now]. Pass a fixed one
  /// in tests.
  FileLog(String path, {DateTime Function()? clock})
      : _sink = openLogFile(File(path)),
        _clock = clock ?? DateTime.now;

  FileLog._none()
      : _sink = null,
        _clock = DateTime.now;

  /// A log that writes nothing and needs no file.
  factory FileLog.none() = FileLog._none;

  final IOSink? _sink;
  final DateTime Function() _clock;

  /// Writes [message] on a line of its own, after the time in ISO 8601:
  /// `[2030-01-31T12:00:00.000] text`.
  ///
  /// Call the log itself: `log('text')`. It returns before the line is on the
  /// disk. On a file-backed log, it throws a [StateError] after [close].
  void call(Object? message) {
    _sink?.writeln('[${_clock().toIso8601String()}] $message');
  }

  /// Writes what is left and closes the file.
  ///
  /// Lines can be missing from the file when the process ends without it.
  Future<void> close() async {
    try {
      await _sink?.close();
    } catch (_) {
      // openLogFile has said it.
    }
  }
}

/// Internal: opens [file] for lines at its end. When that or a write fails, it
/// says so once on stderr, and the sink drops what comes after.
///
/// `File.openWrite` opens the file later, so its error would otherwise reach
/// the app as an unhandled one.
IOSink openLogFile(File file) {
  final sink = file.openWrite(mode: FileMode.append);
  unawaited(sink.done.then((_) {}, onError: (Object error) {
    try {
      stderr.writeln('The log is not written: $error');
    } catch (_) {}
  }));
  // Attach open() to sink.done now, even if nothing is written first.
  sink.add(const []);
  return sink;
}
