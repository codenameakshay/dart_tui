import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/testing.dart';
import 'package:test/test.dart';

import '../dashboard.dart';

void main() {
  test('fills every window size, and never more', () async {
    final t = TuiTester(DashboardModel(), width: 100, height: 30);
    addTearDown(t.dispose);
    await t.waitFor((screen) => screen.contains('CPU by core'));
    for (final (width, height) in [
      (100, 30),
      (120, 40),
      (60, 18),
      (30, 8),
      (8, 4),
      (1, 1),
    ]) {
      await t.resize(width, height);
      final lines = t.styledScreen.split('\n');
      expect(lines, hasLength(height));
      for (final line in lines) {
        expect(getWidth(line), lessThanOrEqualTo(width));
      }
    }
  });

  test('ticks move the data, space pauses, a switches to ASCII', () async {
    final t = TuiTester(DashboardModel(), width: 100, height: 30);
    addTearDown(t.dispose);
    final first = await t.waitFor((screen) => screen.contains('⠒'));
    await t.send(TickMsg(DateTime(2026)));
    final second = t.screen;
    expect(second, isNot(first));
    await t.press('space');
    await t.send(TickMsg(DateTime(2026)));
    expect(t.screen, second.replaceFirst('space pause', 'space resume'));
    await t.press('a');
    expect(t.screen.replaceAll('·', ''), matches(RegExp(r'^[\n\x20-\x7e]*$')));
    await t.press('q');
    await t.done();
  });

  test('has a text form', () {
    expect(DashboardModel().plainText(), contains('us-east: latest '));
  });
}
