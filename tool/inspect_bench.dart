// Frame time with `dart_tui devtools` attached and detached.
//
//   dart --enable-vm-service=0 -DSILENT_VM_SERVICE=true tool/inspect_bench.dart
//
// It runs a full-screen program at 100 messages a second in this isolate and
// a real inspector connection in a second one. Blocks of frames with and
// without the inspector alternate, so both see the same machine load. A
// frame is one message through update(), its command, view() and the
// renderer, without the terminal (the output is dropped) and without the
// frame-rate wait. The app builds and posts the events between frames, every
// 100 ms; that time is shown apart, divided by the number of frames.
import 'dart:async';
import 'dart:developer' show Service;
import 'dart:isolate';

import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/src/dev/inspect_log.dart';
import 'package:dart_tui/src/dev/inspector_link.dart';
import 'package:dart_tui/src/program.dart' show setDevHooksForTesting;
import 'package:dart_tui/testing.dart';

const _blocks = 100;
const _framesPerBlock = 25;

/// A table that scrolls and a status line: about what a real app redraws.
final class _Dashboard extends Model {
  int frame = 0;

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is TickMsg) {
      frame++;
      return (this, () => null);
    }
    return (this, null);
  }

  @override
  View view() {
    const title = Style(foregroundRgb: RgbColor(203, 166, 247), isBold: true);
    final table = TableModel(
      columns: const [
        TableColumn(title: 'Service', width: 20),
        TableColumn(title: 'Status', width: 12),
        TableColumn(title: 'Requests', width: 12),
        TableColumn(title: 'Latency', width: 12),
      ],
      rows: [
        for (var i = 0; i < 18; i++)
          [
            'service-$i',
            (frame + i) % 7 == 0 ? 'degraded' : 'healthy',
            '${frame * 31 + i * 977}',
            '${(frame * 7 + i * 13) % 400} ms',
          ],
      ],
      cursor: frame % 18,
      height: 18,
    );
    return newView('${title.render('Dashboard')}  frame $frame\n\n'
        '${table.view().content}');
  }
}

/// The inspector side: connects and disconnects when told.
Future<void> _inspector((SendPort, Uri) start) async {
  final (main, uri) = start;
  final commands = ReceivePort();
  main.send(commands.sendPort);
  InspectorLink? link;
  await for (final attach in commands) {
    if (attach == true) {
      final log = InspectLog();
      final fresh = link = InspectorLink(log: log, uri: uri);
      final connected = Completer<void>();
      fresh.onChange = (_) {
        if (log.state == LinkState.connected && !connected.isCompleted) {
          connected.complete();
        }
      };
      fresh.start();
      await connected.future;
      main.send(0);
    } else {
      final log = link!.log;
      await link.close();
      main.send(log.entries(LogTab.frames).length);
    }
  }
}

double _median(List<int> values) {
  final sorted = [...values]..sort();
  return sorted[sorted.length ~/ 2].toDouble();
}

Future<void> main() async {
  final uri = (await Service.getInfo()).serverUri;
  if (uri == null) {
    print('Run it with: dart --enable-vm-service=0 tool/inspect_bench.dart');
    return;
  }
  final posting = Stopwatch();
  setDevHooksForTesting(flushClock: posting);

  final out = CaptureSink();
  final program = Program(options: [
    withInput(null),
    withOutput(out),
    withWindowSize(80, 24),
    withFps(120),
    withAltScreen(),
    withoutSignalHandler(),
  ]);
  final done = program.run(_Dashboard());

  final replies = ReceivePort();
  final fromInspector = StreamIterator<Object?>(replies);
  final isolate = await Isolate.spawn(_inspector, (replies.sendPort, uri));
  await fromInspector.moveNext();
  final inspector = fromInspector.current! as SendPort;

  final off = <int>[];
  final on = <int>[];
  final flushes = <double>[];
  var seen = 0;
  for (var block = -10; block < _blocks; block++) {
    final attached = block.isOdd;
    if (attached) {
      inspector.send(true);
      await fromInspector.moveNext();
    }
    posting.reset();
    for (var i = 0; i < _framesPerBlock; i++) {
      // Longer than a frame at 120 fps, so render() never waits.
      await Future<void>.delayed(const Duration(milliseconds: 10));
      out.clear();
      final clock = Stopwatch()..start();
      program.send(TickMsg(DateTime(2026)));
      // The whole frame runs in microtasks, before this timer.
      await Future<void>.delayed(Duration.zero);
      final micros = clock.elapsedMicroseconds;
      if (block >= 0) (attached ? on : off).add(micros); // below 0: warm-up
    }
    if (attached) {
      if (block >= 0) {
        flushes.add(posting.elapsedMicroseconds / _framesPerBlock);
      }
      inspector.send(false);
      await fromInspector.moveNext();
      seen = fromInspector.current! as int;
    }
  }
  isolate.kill();
  replies.close();
  program.quit();
  await done;

  final post = flushes.reduce((a, b) => a + b) / flushes.length;
  final base = _median(off);
  final attached = _median(on);
  String us(double value) => '${value.toStringAsFixed(1)} µs';
  String more(double value) =>
      '+${us(value)}, ${(value / base * 100).toStringAsFixed(1)} %';
  print('frames: ${off.length} detached, ${on.length} attached '
      '($seen arrived in the last block)');
  print('detached: ${us(base)} median frame');
  print('attached: ${us(attached)} median frame (${more(attached - base)})');
  print('between frames: ${us(post)} per frame to build and post the events');
  print('all work: ${more(attached - base + post)}');
}
