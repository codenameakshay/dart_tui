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
      (30, 3),
      (30, 2),
      (17, 24),
      (15, 24),
      (10, 24),
      (8, 4),
      (5, 5),
      (1, 1),
    ]) {
      await t.resize(width, height);
      final lines = t.styledScreen.split('\n');
      expect(lines, hasLength(height), reason: '${width}x$height');
      for (final line in lines) {
        expect(getWidth(line), lessThanOrEqualTo(width),
            reason: '${width}x$height');
      }
    }
    expect(DashboardModel(width: 0, height: 0).view().content, '');
    expect(DashboardModel(width: 80, height: 0).view().content, '');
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
    expect(t.screen, matches(RegExp(r'^[\n\x20-\x7e]*$')));
    await t.press('q');
    await t.done();
  });

  test('wraps the sample index safely', () {
    final (wrapped, _) =
        DashboardModel(now: 999).update(TickMsg(DateTime(2026)));
    expect((wrapped as DashboardModel).now, 0);
    expect(wrapped.plainText(), DashboardModel(now: 0).plainText());

    const maxInt = 0x7fffffffffffffff;
    final atMax = DashboardModel(now: maxInt, width: 80, height: 24);
    expect(atMax.view().content.split('\n'), hasLength(24));
    final (afterMax, _) = atMax.update(TickMsg(DateTime(2026)));
    expect((afterMax as DashboardModel).now, (maxInt % 1000 + 1) % 1000);
  });

  test('has a text form', () {
    expect(DashboardModel().plainText(), contains('us-east: latest '));
  });

  test('shows the same data whatever was drawn first', () {
    DashboardModel(width: 20, height: 5).view();
    expect(
      DashboardModel().plainText(),
      allOf(
        contains('Requests per second: 1128'),
        contains('us-east: latest 26, min 21, max 74, 90 values'),
      ),
    );
  });
}
