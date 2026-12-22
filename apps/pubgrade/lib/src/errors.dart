/// The app's name: in messages, in help and as its folder in `.dart_tool`.
/// To rename the app, change this, the package name and `bin/`.
const appName = 'pubgrade';

/// The exit codes, as listed in the README.
abstract final class ExitCode {
  static const success = 0;

  /// pub get or the tests failed, and the files were restored.
  static const rolledBack = 1;

  /// pub get or the tests failed, and the changes were kept.
  static const failedKept = 2;

  /// Bad flags or arguments (EX_USAGE).
  static const usage = 64;

  /// A pubspec.yaml cannot be read or edited safely (EX_DATAERR).
  static const badPubspec = 65;

  /// No pubspec.yaml (EX_NOINPUT).
  static const noPubspec = 66;

  /// `pub outdated` failed, or dart / flutter is missing (EX_UNAVAILABLE).
  static const unavailable = 69;

  /// Reading or writing a file failed (EX_IOERR).
  static const io = 74;

  /// An unfinished or running upgrade is in the way (EX_TEMPFAIL).
  static const busy = 75;

  /// Ctrl+C. Any changes were rolled back.
  static const cancelled = 130;
}

/// An expected failure: a [message] for the user and the [exitCode] it ends
/// the app with.
final class AppError implements Exception {
  AppError(this.exitCode, this.message);
  final int exitCode;
  final String message;
  @override
  String toString() => message;
}
