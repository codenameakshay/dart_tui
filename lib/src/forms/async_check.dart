import 'dart:async';

/// A validator that needs time, for example to ask a server or read a disk.
///
/// Pass it as `validateAsync` to a field. It returns an error message, or null
/// when the value is good:
///
/// ```dart
/// Field.input(
///   key: 'name',
///   validate: (name) => name.isEmpty ? 'Enter a name.' : null,
///   validateAsync: AsyncCheck(
///     (name) async => await isTaken(name) ? 'That name is taken.' : null,
///   ),
/// )
/// ```
///
/// It runs [debounce] after the last change, or at once when the user leaves
/// the field, and only when `validate` passes and there is a value (a date or
/// file that is not set yet is not checked). The field shows `checking…`
/// meanwhile, and the user can go on to the next field. The last field of a
/// page waits for the checks of that page, and submitting waits for all of
/// them. Then the form goes on by itself, or goes to the field with the error.
/// A key other than next (or the end of the form) stops that wait. A passed
/// value is not checked again until it changes, and the answer for a value that
/// has changed is dropped.
///
/// An error, exception or timeout shows on the field. Leaving the field again
/// (with Enter, Tab or ctrl+d) runs a failed check again.
///
/// In plain mode the form writes `Checking <title>…` (or `Checking…` without a
/// title) and waits after each answer.
///
/// A check cannot be cancelled: when the user cancels the form its result is
/// ignored, but the request goes on until it ends.
final class AsyncCheck<T> {
  /// A check that runs [check] on the value of a field. It waits [debounce]
  /// (400 milliseconds by default) after each change, and gives up after
  /// [timeout] (10 seconds by default).
  const AsyncCheck(
    this.check, {
    this.debounce = const Duration(milliseconds: 400),
    this.timeout = const Duration(seconds: 10),
    this.onError,
  });

  /// Returns an error message for the value, or null when it is good.
  final FutureOr<String?> Function(T value) check;

  /// How long the value must stay the same before the check runs while the
  /// user types (default 400 ms).
  final Duration debounce;

  /// How long to wait for [check] (default 10 seconds).
  final Duration timeout;

  /// Makes the message for an exception from [check], or for a
  /// [TimeoutException] when it took longer than [timeout]. The default says
  /// what happened and that enter tries again.
  final String Function(Object error)? onError;

  /// Checks [value] as a form does. Never throws: `error` is the message to
  /// show, or null when the value is good. `ran` is false when [check] threw or
  /// timed out, so the value may still be good.
  Future<({String? error, bool ran})> run(T value) async {
    try {
      final error = await Future.sync(() => check(value)).timeout(timeout);
      return (error: error, ran: true);
    } catch (error) {
      return (error: _describe(error), ran: false);
    }
  }

  String _describe(Object error) {
    try {
      if (onError case final onError?) return onError(error);
    } catch (_) {
      // Fall back to the default message.
    }
    return error is TimeoutException
        ? 'The check took too long. Press enter to try again.'
        : 'The check failed: $error. Press enter to try again.';
  }
}
