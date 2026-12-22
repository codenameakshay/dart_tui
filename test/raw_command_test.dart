import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/testing.dart';
import 'package:test/test.dart';

final class _App extends Model {
  _App(this.seen);
  final List<Msg> seen;

  @override
  Cmd? init() => sequence([raw('\x1b[5n'), quit]);

  @override
  (Model, Cmd?) update(Msg msg) {
    seen.add(msg);
    return (this, null);
  }

  @override
  View view() => newView('text');
}

void main() {
  Future<String> run(List<ProgramOption> options, [List<Msg>? seen]) async {
    final out = CaptureSink();
    await Program(options: [
      withOutput(out),
      withInput(null),
      withoutSignalHandler(),
      ...options,
    ]).run(_App(seen ?? []));
    return out.text;
  }

  test('raw writes its value to the terminal, once', () async {
    for (final options in [
      <ProgramOption>[],
      [withCellRenderer()],
      [withAltScreen()],
      [withoutRenderer()],
    ]) {
      final seen = <Msg>[];
      final text = await run(options, seen);
      expect('\x1b[5n'.allMatches(text), hasLength(1));
      expect(seen.whereType<RawMsg>(), isEmpty);
    }
  });

  test('plain output drops raw', () async {
    expect(await run([withPlainMode()]), 'text\n');
  });
}
