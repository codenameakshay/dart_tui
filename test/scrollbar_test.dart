import 'dart:math';

import 'package:dart_tui/dart_tui.dart';
import 'package:test/test.dart';

const _plain = ScrollbarStyles();

ScrollbarModel _bar({
  int total = 100,
  int visible = 10,
  int offset = 0,
  int length = 10,
  bool horizontal = false,
  bool ascii = true,
}) =>
    ScrollbarModel(
      total: total,
      visible: visible,
      offset: offset,
      horizontal: horizontal,
      ascii: ascii,
      rect: horizontal ? CellRect(5, 3, length, 1) : CellRect(5, 3, 1, length),
      styles: _plain,
    );

String _line(ScrollbarModel bar) =>
    stripAnsi(bar.view().content).replaceAll('\n', '');

Mouse _at(int x, int y, [MouseButton button = MouseButton.left]) =>
    Mouse(x: x, y: y, button: button);

ScrollbarModel _send(ScrollbarModel bar, List<Msg> msgs) =>
    msgs.fold(bar, (b, msg) => b.update(msg).$1);

void main() {
  test('the thumb shows size and position', () {
    expect(_line(_bar(total: 20)), '#####|||||');
    expect(_line(_bar(total: 20, offset: 5)), '|||#####||');
    expect(_line(_bar(total: 20, offset: 10)), '|||||#####');
    expect(_line(_bar(horizontal: true, total: 20, offset: 10)), '-----#####');
    expect(_line(_bar(ascii: false, total: 20)), '█████│││││');
    expect(
      _line(_bar(horizontal: true, ascii: false, total: 20)),
      '█████─────',
    );
    expect(
      _line(_bar(horizontal: true, ascii: false, total: 20, offset: 5)),
      '───█████──',
    );
    expect(
      _line(_bar(horizontal: true, ascii: false, total: 20, offset: 10)),
      '─────█████',
    );
  });

  test('it never disappears, and touches an end only at that end', () {
    for (final total in [11, 12, 19, 100, 1000, 1000000]) {
      for (final length in [1, 2, 3, 4, 10, 37]) {
        final last = total - 10;
        for (final offset in {0, 1, last ~/ 2, last - 1, last}) {
          final line =
              _line(_bar(total: total, offset: offset, length: length));
          final reason = '$total, $length, $offset: $line';
          expect(line.length, length, reason: reason);
          expect(line, matches(RegExp(r'^\|*#+\|*$')), reason: reason);
          if (length < 2) continue;
          expect(line, contains('|'), reason: reason);
          if (offset == 0) expect(line, startsWith('#'), reason: reason);
          if (offset == last) expect(line, endsWith('#'), reason: reason);
          final room = '|'.allMatches(line).length;
          if (room > 1 && offset > 0 && offset < last) {
            expect(line, startsWith('|'), reason: reason);
            expect(line, endsWith('|'), reason: reason);
          }
        }
      }
    }
  });

  test('fills the bar when everything fits, and ignores the mouse', () {
    for (final total in [0, 5, 10]) {
      final bar = _bar(total: total);
      expect(_line(bar), '##########');
      expect(_send(bar, [MouseClickMsg(_at(5, 8))]).isDragging, isFalse);
    }
  });

  test('odd numbers do not throw', () {
    expect(_bar(total: -4, visible: -3, offset: -2).offset, 0);
    expect(_bar(offset: 1000).offset, 90);
    expect(_bar().copyWith(total: 20).copyWith(offset: 15).offset, 10);
    expect(_bar().render(0), '');
    expect(_bar().render(-1), '');
    expect(ScrollbarModel().view().content, '');
    expect(
        ScrollbarModel(total: 9).update(MouseClickMsg(_at(0, 0))).$1.offset, 0);
  });

  test('a drag moves over the whole content and ends exactly', () {
    for (final horizontal in [false, true]) {
      Mouse at(int cell) => horizontal ? _at(5 + cell, 3) : _at(5, 3 + cell);
      for (final total in [11, 15, 100, 12345]) {
        var bar = _bar(total: total, horizontal: horizontal);
        bar = _send(bar, [MouseClickMsg(at(0))]);
        expect(bar.isDragging, isTrue);
        expect(bar.offset, 0, reason: 'a press on the thumb does not scroll');
        var last = 0;
        for (var cell = 0; cell < 10; cell++) {
          bar = _send(bar, [MouseMotionMsg(at(cell))]);
          expect(bar.offset, greaterThanOrEqualTo(last));
          last = bar.offset;
        }
        expect(bar.offset, bar.maxOffset);
        bar = _send(bar, [MouseMotionMsg(at(0))]);
        expect(bar.offset, 0);
      }
    }
  });

  test('a press on the thumb keeps an offset between two cells', () {
    final bar = _bar(total: 1000, offset: 523);
    final thumb = _line(bar).indexOf('#');
    final held = _send(bar, [
      MouseClickMsg(_at(5, 3 + thumb)),
      MouseMotionMsg(_at(9, 3 + thumb)),
    ]);
    expect(held.isDragging, isTrue);
    expect(held.offset, 523);
  });

  test('the pointer can leave the bar until the button is released', () {
    var bar = _send(_bar(), [
      MouseClickMsg(_at(5, 3)),
      MouseMotionMsg(_at(60, 8)),
    ]);
    final middle = bar.offset;
    expect(middle, greaterThan(0));
    bar = _send(bar, [MouseMotionMsg(_at(0, 500))]);
    expect(bar.offset, 90);
    bar = _send(bar, [MouseMotionMsg(_at(0, 0)), MouseReleaseMsg(_at(0, 0))]);
    expect(bar.offset, 0);
    expect(bar.isDragging, isFalse);
    expect(_send(bar, [MouseMotionMsg(_at(5, 9))]).offset, 0);
  });

  test('a press on the track moves the thumb there and drags on', () {
    final bar = _send(_bar(total: 20), [MouseClickMsg(_at(5, 3 + 6))]);
    expect(_line(bar), '||||#####|');
    expect(_send(bar, [MouseMotionMsg(_at(5, 3 + 7))]).offset, bar.maxOffset);
    expect(_send(_bar(), [MouseClickMsg(_at(5, 12))]).offset, 90);
  });

  test('a bar without room for a step still drags to both ends', () {
    for (final length in [1, 2]) {
      var bar = _bar(offset: 3, length: length);
      bar = _send(bar, [MouseClickMsg(_at(5, 3)), MouseMotionMsg(_at(5, 1))]);
      expect(bar.offset, 0);
      expect(_send(bar, [MouseMotionMsg(_at(5, 9))]).offset, 90);
    }
  });

  test('other buttons, other cells and a lost release do not drag', () {
    final bar = _bar();
    for (final msg in [
      MouseClickMsg(_at(5, 5, MouseButton.right)),
      MouseClickMsg(_at(4, 5)),
      MouseClickMsg(_at(5, 13)),
      MouseWheelMsg(_at(5, 5, MouseButton.wheelDown)),
      KeyPressMsg(const TeaKey(code: KeyCode.down)),
    ]) {
      expect(_send(bar, [msg]), same(bar));
    }
    final lost = _send(bar, [
      MouseClickMsg(_at(5, 3)),
      MouseMotionMsg(_at(5, 9, MouseButton.none)),
    ]);
    expect(lost.isDragging, isFalse);
    expect(lost.offset, 0);
  });

  test('follows the wrapped rows of a viewport', () {
    final text = ViewportModel(
      content: List.filled(10, 'word ' * 8).join('\n'),
      width: 10,
      height: 8,
    );
    expect(text.logicalLineCount, 10);
    final bar = ScrollbarModel().follow(text.scrollTo(7));
    expect((bar.total, bar.visible, bar.offset), (40, 8, 7));
    expect(bar.maxOffset, 32);
    expect(text.scrollTo(bar.maxOffset).atBottom, isTrue);
  });

  test('follows the columns of a viewport without wrapping', () {
    final text = ViewportModel(
      content: 'short\n${'日本' * 10}',
      width: 12,
      height: 2,
      softWrap: false,
      gutterBuilder: (_) => '> ',
    ).scrollToColumn(9);
    final bar = ScrollbarModel(horizontal: true).follow(text);
    expect((bar.total, bar.visible, bar.offset), (40, 10, 9));
    final wrapped = ViewportModel(content: 'x' * 99, width: 12);
    expect(ScrollbarModel(horizontal: true).follow(wrapped).maxOffset, 0);
    expect(wrapped.scrollToColumn(5).xOffset, 0);
  });

  test('a drag goes on when the content changes', () {
    final random = Random(2);
    var bar = _send(_bar(), [MouseClickMsg(_at(5, 3))]);
    for (var i = 0; i < 500; i++) {
      bar = bar
          .copyWith(
            total: random.nextInt(60),
            visible: random.nextInt(20),
            rect: CellRect(5, 3, 1, random.nextInt(8)),
          )
          .update(MouseMotionMsg(_at(5, random.nextInt(20))))
          .$1;
      expect(bar.isDragging, isTrue);
      expect(bar.offset, inInclusiveRange(0, bar.maxOffset));
    }
  });

  test('track click near a clamped end drags back immediately', () {
    final bottom = _send(_bar(total: 20), [MouseClickMsg(_at(5, 3 + 9))]);
    expect(bottom.isDragging, isTrue);
    expect(bottom.offset, 10);
    final up = _send(bottom, [MouseMotionMsg(_at(5, 3 + 8))]);
    expect(up.offset, 8);
    expect(_line(up), '||||#####|');

    final top =
        _send(_bar(total: 20, offset: 10), [MouseClickMsg(_at(5, 3 + 0))]);
    expect(top.isDragging, isTrue);
    expect(top.offset, 0);
    final down = _send(top, [MouseMotionMsg(_at(5, 3 + 1))]);
    expect(down.offset, 2);
    expect(_line(down), '|#####||||');
  });

  test('shrinking the thumb or rect mid-drag clamps and persists the grab cell',
      () {
    var bar = _send(_bar(total: 20), [MouseClickMsg(_at(5, 3 + 4))]);
    bar = _send(bar.copyWith(total: 100), [MouseMotionMsg(_at(5, 3 + 9))]);
    expect(bar.isDragging, isTrue);
    expect(bar.offset, 90);
    bar = _send(bar.copyWith(total: 20), [MouseMotionMsg(_at(5, 3 + 4))]);
    expect(bar.offset, 8);

    var shrunk = _send(_bar(total: 20), [MouseClickMsg(_at(5, 3 + 4))]);
    shrunk = _send(
      shrunk.copyWith(rect: const CellRect(5, 3, 1, 4)),
      [MouseMotionMsg(_at(5, 3 + 3))],
    );
    expect(shrunk.isDragging, isTrue);
    expect(shrunk.offset, 10);
  });

  test('collapsing the rect mid-drag preserves offset and dragging state', () {
    final start = _bar(total: 100, offset: 50);
    final thumb = _line(start).indexOf('#');
    var bar = _send(start, [MouseClickMsg(_at(5, 3 + thumb))]);
    for (final collapsed in const [
      CellRect(5, 3, 1, 0),
      CellRect(5, 3, 0, 10),
    ]) {
      final moved = _send(
        bar.copyWith(rect: collapsed),
        [MouseMotionMsg(_at(5, 0)), MouseMotionMsg(_at(5, 20))],
      );
      expect(moved.isDragging, isTrue);
      expect(moved.offset, 50);
    }
  });

  test('cell-motion lost release and non-left mouse buttons', () {
    final dragged = _send(_bar(), [MouseClickMsg(_at(5, 3))]);
    expect(dragged.isDragging, isTrue);

    final outsideClick = _send(dragged, [MouseClickMsg(_at(0, 0))]);
    expect(outsideClick.isDragging, isFalse);
    expect(outsideClick.offset, 0);
    expect(_send(outsideClick, [MouseMotionMsg(_at(5, 9))]).offset, 0);

    final fitsClick = _send(
      dragged.copyWith(total: 10),
      [MouseClickMsg(_at(5, 5))],
    );
    expect(fitsClick.isDragging, isFalse);

    for (final button in [MouseButton.right, MouseButton.middle]) {
      final afterRelease = _send(dragged, [MouseReleaseMsg(_at(5, 3, button))]);
      expect(afterRelease.isDragging, isTrue);
      expect(
        _send(afterRelease, [MouseMotionMsg(_at(5, 9))]).offset,
        greaterThan(0),
      );
    }

    expect(
      _send(dragged, [MouseReleaseMsg(_at(5, 3, MouseButton.none))]).isDragging,
      isFalse,
    );
    expect(
      _send(dragged, [MouseReleaseMsg(_at(5, 3, MouseButton.left))]).isDragging,
      isFalse,
    );

    for (final button in [MouseButton.right, MouseButton.middle]) {
      final motion = _send(dragged, [MouseMotionMsg(_at(5, 9, button))]);
      expect(motion.isDragging, isFalse);
      expect(motion.offset, 0);
    }
  });

  test('64-bit extremes do not overflow and length-2 press keeps offset', () {
    const minInt64 = -0x8000000000000000;
    final neg = ScrollbarModel(total: minInt64, visible: 10, offset: 5);
    expect((neg.total, neg.visible, neg.offset, neg.maxOffset), (0, 10, 0, 0));

    const large = 1 << 61;
    expect(
      _line(_bar(total: large, visible: large ~/ 2, offset: 0)),
      '#####|||||',
    );
    expect(
      _line(_bar(total: large, visible: large ~/ 2, offset: large ~/ 4)),
      '|||#####||',
    );
    expect(
      _line(_bar(total: large, visible: large ~/ 2, offset: large ~/ 2)),
      '|||||#####',
    );

    final huge = _bar(total: large + 17, visible: 10);
    final mid = _send(huge, [
      MouseClickMsg(_at(5, 3)),
      MouseMotionMsg(_at(5, 3 + 5)),
    ]);
    expect(mid.offset, greaterThan(0));
    expect(mid.offset, lessThan(huge.maxOffset));
    final end = _send(mid, [MouseMotionMsg(_at(5, 3 + 9))]);
    expect(end.offset, huge.maxOffset);
    expect(_send(end, [MouseMotionMsg(_at(5, 3))]).offset, 0);

    final short = _bar(total: 100, visible: 10, offset: 1, length: 2);
    final held = _send(short, [
      MouseClickMsg(_at(5, 3)),
      MouseMotionMsg(_at(5, 3)),
    ]);
    expect(held.isDragging, isTrue);
    expect(held.offset, 1);
    final toEnd = _send(held, [MouseMotionMsg(_at(5, 4))]);
    expect(toEnd.offset, 90);
    expect(_send(toEnd, [MouseMotionMsg(_at(5, 3))]).offset, 0);
  });

  test('empty rects with zero or negative cross-axis draw nothing', () {
    for (final rect in const [
      CellRect(5, 3, 0, 10),
      CellRect(5, 3, -1, 10),
    ]) {
      final vertical = ScrollbarModel(total: 100, visible: 10, rect: rect);
      expect(vertical.view().content, '');
      expect(_send(vertical, [MouseClickMsg(_at(5, 5))]).isDragging, isFalse);
    }
    for (final rect in const [
      CellRect(5, 3, 10, 0),
      CellRect(5, 3, 10, -1),
    ]) {
      final horizontal = ScrollbarModel(
        total: 100,
        visible: 10,
        horizontal: true,
        rect: rect,
      );
      expect(horizontal.view().content, '');
      expect(_send(horizontal, [MouseClickMsg(_at(7, 3))]).isDragging, isFalse);
    }
  });

  test('viewport horizontal helpers handle zero and negative widths', () {
    for (final width in [0, -5]) {
      final unwrapped = ViewportModel(
        content: 'abcdef',
        width: width,
        height: 2,
        softWrap: false,
        gutterBuilder: (_) => '> ',
      );
      expect(unwrapped.visibleColumns, 0);
      expect(unwrapped.totalColumns, 6);
      expect(unwrapped.scrollToColumn(3).xOffset, 3);
      expect(unwrapped.scrollToColumn(99).xOffset, 6);
      expect(unwrapped.scrollToColumn(-1).xOffset, 0);

      final wrapped = ViewportModel(
        content: 'abcdef',
        width: width,
        height: 2,
        gutterBuilder: (_) => '> ',
      );
      expect(wrapped.visibleColumns, 0);
      expect(wrapped.totalColumns, 0);
      expect(wrapped.scrollToColumn(3), same(wrapped));
    }

    final plainNegWrapped = ViewportModel(content: 'abcdef', width: -5);
    expect(plainNegWrapped.visibleColumns, 0);
    expect(plainNegWrapped.totalColumns, 0);

    final plainNegUnwrapped = ViewportModel(
      content: 'abcdef',
      width: -5,
      softWrap: false,
    ).scrollToColumn(3);
    expect(plainNegUnwrapped.visibleColumns, 0);
    expect(plainNegUnwrapped.totalColumns, 6);
    final bar = ScrollbarModel(horizontal: true).follow(plainNegUnwrapped);
    expect((bar.total, bar.visible, bar.offset), (6, 0, 3));
  });

  test('ScrollbarStyles.defaults styles thumb, activeThumb, and track', () {
    final saved = Style.defaultProfile;
    addTearDown(() => Style.defaultProfile = saved);
    Style.defaultProfile = ColorProfile.trueColor;

    final idle = ScrollbarModel(
      total: 20,
      visible: 10,
      rect: const CellRect(5, 3, 1, 4),
    );
    final idleView = idle.view().content;
    final thumbCell = ScrollbarStyles.defaults.thumb.render('█');
    final activeCell = ScrollbarStyles.defaults.activeThumb.render('█');
    final trackCell = ScrollbarStyles.defaults.track.render('│');
    expect(idleView, [thumbCell, thumbCell, trackCell, trackCell].join('\n'));
    expect(idleView, isNot(contains(activeCell)));

    final dragging = _send(idle, [MouseClickMsg(_at(5, 3))]);
    expect(dragging.isDragging, isTrue);
    final dragView = dragging.view().content;
    expect(dragView, [activeCell, activeCell, trackCell, trackCell].join('\n'));
    expect(dragView, isNot(contains(thumbCell)));

    final horizontal = ScrollbarModel(
      total: 20,
      visible: 10,
      horizontal: true,
      rect: const CellRect(5, 3, 4, 1),
    );
    expect(
      horizontal.view().content,
      '${ScrollbarStyles.defaults.thumb.render('██')}'
      '${ScrollbarStyles.defaults.track.render('──')}',
    );
    final hDrag = _send(horizontal, [MouseClickMsg(_at(5, 3))]);
    expect(
      hDrag.view().content,
      '${ScrollbarStyles.defaults.activeThumb.render('██')}'
      '${ScrollbarStyles.defaults.track.render('──')}',
    );
  });

  test('NO_COLOR leaves no escape sequences and keeps glyphs readable', () {
    final saved = Style.defaultProfile;
    addTearDown(() => Style.defaultProfile = saved);
    Style.defaultProfile = ColorProfile.noColor;

    final vertical = ScrollbarModel(
      total: 20,
      visible: 10,
      rect: const CellRect(5, 3, 1, 4),
    );
    expect(vertical.view().content, '█\n█\n│\n│');
    expect(
      _send(vertical, [MouseClickMsg(_at(5, 3))]).view().content,
      '█\n█\n│\n│',
    );

    final horizontal = ScrollbarModel(
      total: 20,
      visible: 10,
      horizontal: true,
      rect: const CellRect(5, 3, 4, 1),
    );
    expect(horizontal.view().content, '██──');
    expect(
      _send(horizontal, [MouseClickMsg(_at(5, 3))]).view().content,
      '██──',
    );
  });
}
