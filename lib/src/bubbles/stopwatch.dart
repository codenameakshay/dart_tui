import '../cmd.dart';
import '../model.dart';
import '../msg.dart';
import '../view.dart';

/// Elapsed-time stopwatch bubble. Driven by [TickMsg].
///
/// It counts up without a limit. It does not send ticks itself, so the program
/// must send them, for example with `withTickInterval` or `tickWithId`.
///
/// ```dart
/// var watch = StopwatchModel().start();
/// watch = watch.update(msg).$1 as StopwatchModel;
/// ```
final class StopwatchModel extends Model {
  /// Creates a stopwatch. By default it is stopped, [elapsed] is
  /// [Duration.zero], and [lastTick] and [id] are null.
  StopwatchModel({
    this.elapsed = Duration.zero,
    this.running = false,
    this.lastTick,
    this.id,
  });

  /// The time counted so far.
  final Duration elapsed;

  /// Whether ticks advance the stopwatch.
  final bool running;

  /// The time of the last tick that was counted, or null. The next tick counts
  /// the time since it. [start] keeps this value, so the time spent stopped is
  /// counted on the next tick, unless `copyWith(clearLastTick: true)` clears it
  /// first.
  final DateTime? lastTick;

  /// The tick id this stopwatch listens to. A tick with another id is ignored.
  /// When null, every tick counts, with or without an id.
  final Object? id;

  /// Returns a copy with the given fields changed. A parameter that is left
  /// out, or null, keeps the current value. [id] cannot be set back to null.
  /// [clearLastTick] sets [lastTick] back to null.
  StopwatchModel copyWith({
    Duration? elapsed,
    bool? running,
    DateTime? lastTick,
    Object? id,
    bool clearLastTick = false,
  }) =>
      StopwatchModel(
        elapsed: elapsed ?? this.elapsed,
        running: running ?? this.running,
        lastTick: clearLastTick ? null : (lastTick ?? this.lastTick),
        id: id ?? this.id,
      );

  /// Returns a stopwatch that is running, keeping the elapsed time. It does not
  /// send a tick.
  ///
  /// After [stop] the next tick also counts the time it was stopped, because
  /// [lastTick] is kept. To leave that time out, resume with
  /// `watch.copyWith(running: true, clearLastTick: true)`.
  StopwatchModel start() => copyWith(running: true);

  /// Returns a stopwatch that is stopped, keeping the elapsed time.
  StopwatchModel stop() => copyWith(running: false);

  /// Returns a stopped stopwatch at zero with no last tick. The id is kept.
  StopwatchModel reset() =>
      copyWith(elapsed: Duration.zero, clearLastTick: true, running: false);

  /// Adds the time since the last tick on a [TickMsg] while running. The tick's
  /// id must match [id], or any id counts when [id] is null. A tick with no
  /// earlier tick to measure from adds nothing. Returns a [StopwatchModel] as
  /// [Model], so cast it. The command is always null. Other messages come back
  /// unchanged.
  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is TickMsg) {
      if (id != null && msg.id != id) return (this, null);
      if (!running) return (this, null);
      final last = lastTick ?? msg.when;
      final delta = msg.when.difference(last);
      return (copyWith(elapsed: elapsed + delta, lastTick: msg.when), null);
    }
    return (this, null);
  }

  /// Draws the elapsed time as `mm:ss.cc`, with hundredths of a second. Minutes
  /// and seconds wrap at 60, so an hour shows as `00:00.00`.
  @override
  View view() {
    final minutes = elapsed.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = elapsed.inSeconds.remainder(60).toString().padLeft(2, '0');
    final millis = (elapsed.inMilliseconds.remainder(1000) ~/ 10)
        .toString()
        .padLeft(2, '0');
    return newView('$minutes:$seconds.$millis');
  }
}
