import 'package:dart_tui/dart_tui.dart';
import 'package:test/test.dart';

void main() {
  group('TimerModel', () {
    test('does not advance when not running', () {
      final timer = TimerModel(duration: const Duration(seconds: 10));
      final (next, _) = timer.update(TickMsg(DateTime.now()));
      expect((next as TimerModel).elapsed, Duration.zero);
    });

    test('advances elapsed when running', () {
      final start = DateTime(2024, 1, 1, 0, 0, 0);
      final later = start.add(const Duration(seconds: 3));
      final timer = TimerModel(
        duration: const Duration(seconds: 10),
        running: true,
        lastTick: start,
      );
      final (next, _) = timer.update(TickMsg(later));
      expect((next as TimerModel).elapsed, const Duration(seconds: 3));
    });

    test('clamps elapsed at duration', () {
      final start = DateTime(2024, 1, 1);
      // ignore: non_constant_identifier_names
      final way_later = start.add(const Duration(seconds: 100));
      final timer = TimerModel(
        duration: const Duration(seconds: 5),
        running: true,
        lastTick: start,
      );
      final (next, _) = timer.update(TickMsg(way_later));
      expect((next as TimerModel).elapsed, const Duration(seconds: 5));
      expect((next).finished, isTrue);
    });

    test('ignores TickMsg with wrong id', () {
      final start = DateTime(2024, 1, 1);
      final later = start.add(const Duration(seconds: 2));
      final timer = TimerModel(
        duration: const Duration(seconds: 10),
        running: true,
        lastTick: start,
        id: 'timer-1',
      );
      final (next, _) = timer.update(TickMsg(later, id: 'timer-2'));
      expect((next as TimerModel).elapsed, Duration.zero);
    });

    test('remaining is correct', () {
      final timer = TimerModel(
        duration: const Duration(seconds: 10),
        elapsed: const Duration(seconds: 3),
      );
      expect(timer.remaining, const Duration(seconds: 7));
    });
  });

  group('StopwatchModel', () {
    test('advances when running', () {
      final start = DateTime(2024, 1, 1);
      final later = start.add(const Duration(milliseconds: 500));
      final sw = StopwatchModel(running: true, lastTick: start);
      final (next, _) = sw.update(TickMsg(later));
      expect(
          (next as StopwatchModel).elapsed, const Duration(milliseconds: 500));
    });

    test('does not advance when stopped', () {
      final sw = StopwatchModel();
      final (next, _) = sw.update(TickMsg(DateTime.now()));
      expect((next as StopwatchModel).elapsed, Duration.zero);
    });

    test('reset clears elapsed', () {
      final sw = StopwatchModel(
        elapsed: const Duration(seconds: 5),
        running: true,
      );
      final reset = sw.reset();
      expect(reset.elapsed, Duration.zero);
      expect(reset.running, isFalse);
    });
  });

  test('the time that a timer or stopwatch is stopped does not count', () {
    final start = DateTime(2030);
    TickMsg at(int seconds) => TickMsg(start.add(Duration(seconds: seconds)));

    Model watch = StopwatchModel().start();
    for (final msg in [at(0), at(1)]) {
      watch = watch.update(msg).$1;
    }
    watch = (watch as StopwatchModel).stop();
    watch = watch.update(at(5)).$1;
    watch = (watch as StopwatchModel).start();
    for (final msg in [at(11), at(13)]) {
      watch = watch.update(msg).$1;
    }
    expect((watch as StopwatchModel).elapsed, const Duration(seconds: 3));

    Model timer = TimerModel(duration: const Duration(minutes: 1)).start();
    for (final msg in [at(0), at(1)]) {
      timer = timer.update(msg).$1;
    }
    timer = (timer as TimerModel).stop().start();
    for (final msg in [at(11), at(13)]) {
      timer = timer.update(msg).$1;
    }
    expect((timer as TimerModel).elapsed, const Duration(seconds: 3));
    // The way around it still works, and so does a start time of your own.
    expect(timer.copyWith(clearLastTick: true).lastTick, isNull);
    final own = StopwatchModel().copyWith(lastTick: start).start();
    expect((own.update(at(4)).$1 as StopwatchModel).elapsed,
        const Duration(seconds: 4));
  });

  test('a time below zero shows as zero', () {
    const ten = Duration(seconds: 10);
    expect(
        TimerModel(duration: ten, elapsed: ten * 2).view().content, '00:00 ✓');
    expect(StopwatchModel(elapsed: -ten).view().content, '00:00.00');
  });
}
