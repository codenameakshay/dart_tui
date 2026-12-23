import '../cmd.dart';
import '../model.dart';
import '../msg.dart';
import '../view.dart';

/// Countdown timer bubble. Driven by [TickMsg] (optionally filtered by [id]).
///
/// The timer does not schedule ticks itself. Something must send [TickMsg]s,
/// for example `withTickInterval` or `tickWithId`.
///
/// ```dart
/// var timer = TimerModel(duration: const Duration(minutes: 1)).start();
/// timer = timer.update(msg).$1 as TimerModel;
/// ```
final class TimerModel extends Model {
  /// Creates a timer that counts down from [duration]. By default it is
  /// stopped, [elapsed] is [Duration.zero], and [lastTick] and [id] are null.
  TimerModel({
    required this.duration,
    this.elapsed = Duration.zero,
    this.running = false,
    this.lastTick,
    this.id,
  });

  /// The length of the countdown.
  final Duration duration;

  /// The time counted so far. A tick never raises it above [duration]. The
  /// constructor accepts a larger value, and then [remaining] is negative.
  final Duration elapsed;

  /// Whether ticks advance the timer.
  final bool running;

  /// The time of the last tick that was counted, or null. The next tick counts
  /// the time since it. [start] keeps this value, so the time spent stopped is
  /// counted on the next tick, unless `copyWith(clearLastTick: true)` clears it
  /// first.
  final DateTime? lastTick;

  /// Optional discriminator. Only [TickMsg]s with a matching [id] advance
  /// this timer. Set to `null` to respond to all tick messages.
  final Object? id;

  /// The time left: [duration] minus [elapsed]. It is negative only when
  /// elapsed is above duration.
  Duration get remaining => duration - elapsed;

  /// Whether [elapsed] has reached [duration].
  bool get finished => elapsed >= duration;

  /// Returns a copy with the given fields changed. A parameter that is left
  /// out, or null, keeps the current value. [id] cannot be set back to null.
  /// [clearLastTick] sets [lastTick] back to null.
  TimerModel copyWith({
    Duration? duration,
    Duration? elapsed,
    bool? running,
    DateTime? lastTick,
    Object? id,
    bool clearLastTick = false,
  }) =>
      TimerModel(
        duration: duration ?? this.duration,
        elapsed: elapsed ?? this.elapsed,
        running: running ?? this.running,
        lastTick: clearLastTick ? null : (lastTick ?? this.lastTick),
        id: id ?? this.id,
      );

  /// Returns a timer that is running, keeping the elapsed time. It does not
  /// send a tick, so the program must send [TickMsg]s.
  ///
  /// After [stop] the next tick also counts the time it was stopped, because
  /// [lastTick] is kept. To leave that time out, resume with
  /// `timer.copyWith(running: true, clearLastTick: true)`.
  TimerModel start() => copyWith(running: true);

  /// Returns a timer that is stopped. The elapsed time is kept.
  TimerModel stop() => copyWith(running: false);

  /// Returns a stopped timer with no elapsed time and no last tick. The
  /// duration and the id are kept.
  TimerModel reset() =>
      copyWith(elapsed: Duration.zero, clearLastTick: true, running: false);

  /// Counts time on a [TickMsg] while the timer is running and not finished.
  /// The tick must have this timer's [id], or any id when [id] is null. A tick
  /// with no earlier tick to measure from counts nothing. Returns a
  /// [TimerModel] as [Model], so cast it. The command is always null. Other
  /// messages come back unchanged.
  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is TickMsg) {
      if (id != null && msg.id != id) return (this, null);
      if (!running || finished) return (this, null);
      final last = lastTick ?? msg.when;
      final delta = msg.when.difference(last);
      final newElapsed = elapsed + delta;
      return (
        copyWith(
          elapsed: newElapsed > duration ? duration : newElapsed,
          lastTick: msg.when,
        ),
        null,
      );
    }
    return (this, null);
  }

  /// Draws the remaining time as `mm:ss`. Minutes and seconds wrap at 60, so a
  /// duration of 90 minutes shows `30:00`. A finished timer adds a check mark.
  @override
  View view() {
    final rem = remaining;
    final minutes = rem.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = rem.inSeconds.remainder(60).toString().padLeft(2, '0');
    return newView('$minutes:$seconds${finished ? ' ✓' : ''}');
  }
}
