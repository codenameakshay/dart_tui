import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/testing.dart';
import 'package:test/test.dart';

import '../example/app_chrome.dart';

void main() {
  late TuiTester t;
  setUp(() => t = TuiTester(ReaderDemo(), width: 72, height: 14));
  tearDown(() => t.dispose());

  ReaderDemo model() => t.model! as ReaderDemo;
  Mouse at(int x, int y) => Mouse(x: x, y: y, button: MouseButton.left);
  Future<void> click(int x, int y) async {
    await t.send(MouseClickMsg(at(x, y)));
    await t.send(MouseReleaseMsg(at(x, y)));
  }

  Future<void> drag(List<(int, int)> path) async {
    await t.send(MouseClickMsg(at(path.first.$1, path.first.$2)));
    for (final (x, y) in path.skip(1)) {
      await t.send(MouseMotionMsg(at(x, y)));
    }
    await t.send(MouseReleaseMsg(at(path.last.$1, path.last.$2)));
  }

  test('looks the same after a tiny window', () async {
    await t.press('down');
    expectScreen(t.screen, 'test/goldens/app_chrome.txt');
    await t.resize(30, 6);
    expectScreen(t.screen, 'test/goldens/app_chrome_small.txt');
    for (final (w, h) in [(8, 3), (1, 1), (0, 0), (3, 40), (200, 1)]) {
      await t.resize(w, h);
      expect(t.styledScreen, isNot(contains('dart-tui-zone')));
    }
    await t.resize(72, 14);
    expectScreen(t.screen, 'test/goldens/app_chrome.txt');
  });

  test('chapters and buttons can be clicked, also after a drag', () async {
    await click(5, 3);
    expect(model().chapter, 2);
    await click(8, 13);
    expect(model().chapter, 3);
    await click(1, 13);
    await click(1, 13);
    await click(1, 13);
    await click(1, 13);
    expect(model().chapter, 4);
    await click(5, 0); // The heading.
    await click(5, 9); // Below the list.
    expect(model().chapter, 4);

    await drag([(22, 5), (16, 60), (15, 0)]);
    expect(t.screen.split('\n')[2].indexOf('│'), 15);
    await click(14, 2);
    expect(model().chapter, 1);
    await click(16, 3); // Now part of the text.
    expect(model().chapter, 1);
  });

  test('the scrollbar drags the text to both ends', () async {
    await drag([(71, 0), (71, 5), (3, 90)]);
    expect(model().text.atBottom, isTrue);
    expect(t.screen, contains('100%'));
    await drag([(71, 12), (71, -5)]);
    expect(model().text.atTop, isTrue);
    await t.send(
        MouseWheelMsg(const Mouse(x: 40, y: 3, button: MouseButton.wheelDown)));
    expect(model().text.yOffset, 3);
  });

  test('words stay whole, and the scrollbar follows the new rows', () async {
    for (final (from, to) in [(22, 51), (51, 40), (40, 30)]) {
      await drag([(from, 5), (to, 5)]);
      final text = model().text;
      expect(text.width, 72 - to - 3);
      List<String> words(String s) => s.trim().split(RegExp(r'\s+'));
      final shown = words(stripAnsi(text.view().content));
      expect(words(text.content).take(shown.length), shown);
      await drag([(71, 0), (71, 99)]);
      final bar = model().scrollbar.follow(text);
      expect(model().text.yOffset, bar.maxOffset);
      expect(bar.total, model().text.totalLines);
      expect(t.screen, contains('100%'));
      await drag([(71, 12), (71, -9)]);
      expect(model().text.yOffset, 0);
    }
    final total = model().text.totalLines;
    await t.resize(60, 14);
    expect(model().text.totalLines, isNot(total));
    await t.resize(72, 14);
    expect(model().text.totalLines, total);
  });

  test('reads without colour, and has its colours with a profile', () async {
    expect(t.styledScreen, isNot(matches(RegExp(r'\x1b\[(?:[34]8|[349]\d)'))));
    await t.dispose();
    t = TuiTester(ReaderDemo(),
        width: 72, height: 14, profile: ColorProfile.trueColor);
    await t.press('down');
    expect(t.styledScreen, contains('\x1b[48;2;203;166;247m'));
  });

  test('mouse wheel only scrolls over the text and scrollbar pane', () async {
    Future<void> wheel(int x, int y,
            [MouseButton button = MouseButton.wheelDown]) =>
        t.send(MouseWheelMsg(Mouse(x: x, y: y, button: button)));

    await wheel(5, 3);
    expect(model().text.yOffset, 0);
    await wheel(5, 13);
    expect(model().text.yOffset, 0);
    await wheel(40, 3);
    expect(model().text.yOffset, 3);
    await wheel(71, 3);
    expect(model().text.yOffset, 6);
    await wheel(71, 3, MouseButton.wheelUp);
    expect(model().text.yOffset, 3);
  });

  test('resize key binding matches shift+left and shift+right', () {
    final resize = ReaderDemo().bindings[2];
    expect(resize.matches(keyPressFor('shift+left')), isTrue);
    expect(resize.matches(keyPressFor('shift+right')), isTrue);
  });
}
