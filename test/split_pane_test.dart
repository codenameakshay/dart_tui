import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/testing.dart';
import 'package:test/test.dart';

CellLayout _pane(String char) =>
    CellLayout(id: char, (w, h) => List.filled(h, char * w).join('\n'));

String _draw(SplitPaneModel split, int width, int height) =>
    stripAnsi(split.layout(_pane('a'), _pane('b')).render(width, height));

SplitPaneModel _send(SplitPaneModel split, List<Msg> msgs) =>
    msgs.fold(split, (s, msg) => s.update(msg).$1);

Mouse _at(int x, int y, [MouseButton button = MouseButton.left]) =>
    Mouse(x: x, y: y, button: button);

void main() {
  const wide = CellRect(0, 0, 41, 5);

  test('draws two panes and a divider', () {
    expect(_draw(SplitPaneModel(), 9, 2), 'aaaaa│bbb\naaaaa│bbb');
    expect(_draw(SplitPaneModel(ratio: 0.25), 9, 1), 'aa│bbbbbb');
    expect(
        _draw(SplitPaneModel(stacked: true), 3, 5), 'aaa\naaa\naaa\n───\nbbb');
    expect(_draw(SplitPaneModel(ascii: true), 5, 1), 'aaa|b');
    expect(
        _draw(SplitPaneModel(ascii: true, stacked: true), 2, 3), 'aa\n--\nbb');
    expect(
        stripAnsi(
            SplitPaneModel(rect: const CellRect(0, 0, 5, 1)).view().content),
        '   │ ');
  });

  test('every position can be reached with the mouse, exactly', () {
    for (final stacked in [false, true]) {
      for (final total in [5, 80, 211, 9999]) {
        final rect =
            stacked ? CellRect(3, 7, 9, total) : CellRect(3, 7, total, 9);
        var split = SplitPaneModel(stacked: stacked, rect: rect);
        Mouse at(int cell) => stacked ? _at(4, 7 + cell) : _at(3 + cell, 8);
        int divider() {
          final rects = split
              .layout(_pane('a'), _pane('b'))
              .rects(rect.width, rect.height);
          final first = rects['a']!;
          return stacked ? first.height : first.width;
        }

        split = _send(split, [MouseClickMsg(at(divider()))]);
        expect(split.isDragging, isTrue);
        for (var cell = 1; cell < total - 1; cell += total > 999 ? 7 : 1) {
          split = _send(split, [MouseMotionMsg(at(cell))]);
          expect(divider(), cell, reason: '$stacked $total');
        }
      }
    }
  });

  test('a drag goes on when the pointer leaves, until the release', () {
    var split = _send(SplitPaneModel(rect: wide, minFirst: 5, minSecond: 10), [
      MouseClickMsg(_at(21, 2)),
      MouseMotionMsg(_at(12, 400)),
    ]);
    expect(split.layout(_pane('a'), _pane('b')).rects(41, 5)['a']!.width, 12);
    expect(_draw(split, 41, 1), contains('┃'));
    split = _send(split, [MouseMotionMsg(_at(0, 0))]);
    expect(split.layout(_pane('a'), _pane('b')).rects(41, 5)['a']!.width, 5);
    split = _send(split, [MouseMotionMsg(_at(500, 0))]);
    expect(split.layout(_pane('a'), _pane('b')).rects(41, 5)['b']!.width, 10);
    split = _send(split, [MouseReleaseMsg(_at(500, 0))]);
    expect(split.isDragging, isFalse);
    expect(_send(split, [MouseMotionMsg(_at(9, 0))]).ratio, split.ratio);
  });

  test('only the left button on the divider starts a drag', () {
    final split = SplitPaneModel(rect: wide);
    for (final msg in [
      MouseClickMsg(_at(20, 2)),
      MouseClickMsg(_at(22, 2)),
      MouseClickMsg(_at(21, 5)),
      MouseClickMsg(_at(21, 2, MouseButton.right)),
      MouseMotionMsg(_at(21, 2)),
      MouseReleaseMsg(_at(21, 2)),
    ]) {
      expect(_send(split, [msg]), same(split));
    }
    final lost = _send(split, [
      MouseClickMsg(_at(21, 2)),
      MouseMotionMsg(_at(9, 2, MouseButton.none)),
    ]);
    expect(lost.isDragging, isFalse);
    expect(lost.ratio, 0.5);
  });

  test('keys move the divider by a step, up to the minimum', () {
    var split = SplitPaneModel(rect: wide, step: 3, minFirst: 4);
    int first() =>
        split.layout(_pane('a'), _pane('b')).rects(41, 5)['a']!.width;
    expect(first(), 21);
    split = _send(split, [keyPressFor('shift+right')]);
    expect(first(), 24);
    split = _send(split, List.filled(9, keyPressFor('shift+left')));
    expect(first(), 4);
    expect(_send(split, [keyPressFor('left'), keyPressFor('shift+up')]),
        same(split));

    final own = SplitPaneModel(
      rect: wide,
      shrink: const KeyBinding(
          keys: ['<'], help: (key: '<', description: 'narrower')),
      grow:
          const KeyBinding(keys: ['>'], help: (key: '>', description: 'wider')),
    );
    expect(_send(own, [keyPressFor('>')]).ratio, greaterThan(0.5));
    expect(HelpModel.fromKeyMap(own).entries.map((e) => e.key), ['<', '>']);
    expect(
        HelpModel.fromKeyMap(SplitPaneModel(stacked: true))
            .entries
            .map((e) => e.key),
        ['shift+↑', 'shift+↓']);
  });

  test('the ratio survives a tiny window, also with keys and drags there', () {
    var split = SplitPaneModel(minFirst: 10, minSecond: 10, ratio: 0.7)
        .copyWith(rect: const CellRect(0, 0, 100, 9));
    final before = _draw(split, 100, 1);
    for (final width in [30, 21, 20, 12, 5, 1, 0, 1, 15]) {
      split = split.copyWith(rect: CellRect(0, 0, width, 1));
      if (width <= 21) {
        split = _send(split, [keyPressFor('shift+left')]);
        for (var x = 0; x < width; x++) {
          split = _send(split, [MouseClickMsg(_at(x, 0))]);
          expect(split.isDragging, isFalse, reason: 'width=$width x=$x');
        }
        split = _send(split, [
          MouseMotionMsg(_at(1, 0)),
          MouseReleaseMsg(_at(1, 0)),
        ]);
      }
      final line = _draw(split, width, 1);
      expect(getWidth(line), width);
    }
    expect(split.ratio, 0.7);
    expect(_draw(split, 100, 1), before);
  });

  test('without room, the second pane goes first, then the divider', () {
    final split = SplitPaneModel(minFirst: 4, minSecond: 4);
    expect(_draw(split, 9, 1), 'aaaa│bbbb');
    expect(_draw(split, 7, 1), 'aaaa│bb');
    expect(_draw(split, 5, 1), 'aaaa│');
    expect(_draw(split, 4, 1), 'aaaa');
    expect(_draw(split, 2, 1), 'aa');
    expect(_draw(split, 0, 1), '');
    expect(SplitPaneModel(minFirst: 0, ratio: 0).ratio, 0);
    expect(_draw(SplitPaneModel(minFirst: 0, ratio: 0), 4, 1), '│bbb');
  });

  test('odd ratios count as the nearest one', () {
    expect(SplitPaneModel(ratio: -1).ratio, 0);
    expect(SplitPaneModel(ratio: 7).ratio, 1);
    expect(SplitPaneModel(ratio: double.nan).ratio, 0.5);
    expect(SplitPaneModel(ratio: 0.3).copyWith(ratio: double.nan).ratio, 0.3);
  });

  test('nested splits each move their own divider', () {
    var outer = SplitPaneModel(id: 'outer', ratio: 0.5);
    var inner = SplitPaneModel(id: 'inner', stacked: true);
    CellLayout screen() =>
        outer.layout(_pane('a'), inner.layout(_pane('b'), _pane('c')));
    void send(Msg msg) {
      final rects = screen().rects(21, 7);
      outer = outer.copyWith(rect: rects['outer']).update(msg).$1;
      inner = inner.copyWith(rect: rects['inner']).update(msg).$1;
    }

    expect(stripAnsi(screen().render(21, 7)).split('\n')[4],
        '${'a' * 11}│${'─' * 9}');
    send(MouseClickMsg(_at(14, 4)));
    expect((outer.isDragging, inner.isDragging), (false, true));
    send(MouseMotionMsg(_at(2, 1)));
    send(MouseReleaseMsg(_at(2, 1)));
    send(MouseClickMsg(_at(11, 6)));
    expect((outer.isDragging, inner.isDragging), (true, false));
    send(MouseMotionMsg(_at(5, 1)));
    send(MouseReleaseMsg(_at(5, 1)));
    final rects = screen().rects(21, 7);
    expect(rects['a'], const CellRect(0, 0, 5, 7));
    expect(rects['b'], const CellRect(6, 0, 15, 1));
    expect(rects['c'], const CellRect(6, 2, 15, 5));
  });

  test('negative minFirst, minSecond and step count as 0', () {
    final split = SplitPaneModel(
      minFirst: -5,
      minSecond: -3,
      step: -2,
      rect: const CellRect(0, 0, 10, 3),
    );
    expect((split.minFirst, split.minSecond, split.step), (0, 0, 0));
    expect(_send(split, [keyPressFor('shift+left')]), same(split));
    expect(_send(split, [keyPressFor('shift+right')]), same(split));

    final dragged = _send(split, [MouseClickMsg(_at(5, 1))]);
    expect(dragged.isDragging, isTrue);
    final left = _send(dragged, [MouseMotionMsg(_at(-10, 1))]);
    expect(left.ratio, 0);
    expect(_draw(left, 10, 1), '┃bbbbbbbbb');
    final right = _send(dragged, [MouseMotionMsg(_at(100, 1))]);
    expect(right.ratio, 0.9);
    expect(_draw(right, 10, 1), 'aaaaaaaaa┃');
  });

  test('empty rect ignores keys, resizeBy and mouse even with non-zero axis',
      () {
    final flat = SplitPaneModel(rect: const CellRect(0, 0, 40, 0));
    expect(flat.resizeBy(2), same(flat));
    expect(flat.resizeBy(-2), same(flat));
    expect(_send(flat, [keyPressFor('shift+right')]), same(flat));
    expect(_send(flat, [keyPressFor('shift+left')]), same(flat));
    expect(_send(flat, [MouseClickMsg(_at(20, 0))]), same(flat));

    final narrow =
        SplitPaneModel(stacked: true, rect: const CellRect(0, 0, 0, 40));
    expect(narrow.resizeBy(2), same(narrow));
    expect(narrow.resizeBy(-2), same(narrow));
    expect(_send(narrow, [keyPressFor('shift+down')]), same(narrow));
    expect(_send(narrow, [keyPressFor('shift+up')]), same(narrow));
    expect(_send(narrow, [MouseClickMsg(_at(0, 20))]), same(narrow));

    final draggingThenEmpty = _send(
      SplitPaneModel(rect: wide),
      [MouseClickMsg(_at(21, 2))],
    ).copyWith(rect: const CellRect(0, 0, 40, 0));
    expect(
      _send(draggingThenEmpty, [MouseMotionMsg(_at(5, 0))]),
      same(draggingThenEmpty),
    );
  });

  test('resizeBy clamps extreme steps without overflow and step 1 is exact',
      () {
    const maxInt = 0x7fffffffffffffff;
    const minInt = ~0x7fffffffffffffff;
    final split = SplitPaneModel(rect: wide, minFirst: 5, minSecond: 10);

    final grown = split.resizeBy(maxInt);
    expect(grown.layout(_pane('a'), _pane('b')).rects(41, 5)['a']!.width, 30);
    final shrunk = split.resizeBy(minInt);
    expect(shrunk.layout(_pane('a'), _pane('b')).rects(41, 5)['a']!.width, 5);

    final hugeStep = SplitPaneModel(
      rect: wide,
      minFirst: 5,
      minSecond: 10,
      step: maxInt,
    );
    expect(
      _send(hugeStep, [keyPressFor('shift+right')])
          .layout(_pane('a'), _pane('b'))
          .rects(41, 5)['a']!
          .width,
      30,
    );
    expect(
      _send(hugeStep, [keyPressFor('shift+left')])
          .layout(_pane('a'), _pane('b'))
          .rects(41, 5)['a']!
          .width,
      5,
    );

    for (final stacked in [false, true]) {
      const total = 25;
      final rect = stacked
          ? const CellRect(0, 0, 5, total)
          : const CellRect(0, 0, total, 5);
      final shrinkKey = keyPressFor(stacked ? 'shift+up' : 'shift+left');
      final growKey = keyPressFor(stacked ? 'shift+down' : 'shift+right');
      var stepped = SplitPaneModel(
        stacked: stacked,
        minFirst: 3,
        minSecond: 4,
        step: 1,
        rect: rect,
      ).resizeBy(minInt);
      int pos() {
        final first = stepped
            .layout(_pane('a'), _pane('b'))
            .rects(rect.width, rect.height)['a']!;
        return stacked ? first.height : first.width;
      }

      expect(pos(), 3);
      expect(_send(stepped, [shrinkKey]), same(stepped));
      for (var expected = 4; expected <= total - 1 - 4; expected++) {
        stepped = _send(stepped, [growKey]);
        expect(pos(), expected, reason: 'grow stacked=$stacked');
      }
      expect(_send(stepped, [growKey]), same(stepped));
      for (var expected = total - 1 - 5; expected >= 3; expected--) {
        stepped = _send(stepped, [shrinkKey]);
        expect(pos(), expected, reason: 'shrink stacked=$stacked');
      }
    }
  });

  test('clicking an immovable divider does not start a drag', () {
    for (final stacked in [false, true]) {
      for (final total in [21, 15]) {
        final rect =
            stacked ? CellRect(0, 0, 5, total) : CellRect(0, 0, total, 5);
        final split = SplitPaneModel(
          stacked: stacked,
          minFirst: 10,
          minSecond: 10,
          rect: rect,
        );
        final hit = stacked ? _at(2, 10) : _at(10, 2);
        final next = _send(split, [MouseClickMsg(hit)]);
        expect(next.isDragging, isFalse,
            reason: 'stacked=$stacked total=$total');
        expect(next, same(split));
      }
      final movableRect =
          stacked ? const CellRect(0, 0, 5, 22) : const CellRect(0, 0, 22, 5);
      final movable = SplitPaneModel(
        stacked: stacked,
        minFirst: 10,
        minSecond: 10,
        rect: movableRect,
      );
      final hit = stacked ? _at(2, 11) : _at(11, 2);
      expect(_send(movable, [MouseClickMsg(hit)]).isDragging, isTrue);
    }
  });

  test('lost release in cell-motion mode clears drag on next click', () {
    final split = SplitPaneModel(rect: wide);
    final dragging = _send(split, [MouseClickMsg(_at(21, 2))]);
    expect(dragging.isDragging, isTrue);

    final offDivider = _send(dragging, [MouseClickMsg(_at(5, 2))]);
    expect(offDivider.isDragging, isFalse);
    expect(offDivider.ratio, 0.5);
    expect(_send(offDivider, [MouseMotionMsg(_at(10, 2))]), same(offDivider));

    final outside = _send(dragging, [MouseClickMsg(_at(80, 20))]);
    expect(outside.isDragging, isFalse);

    var outer = SplitPaneModel(id: 'outer', ratio: 0.5);
    var inner = SplitPaneModel(id: 'inner', stacked: true);
    CellLayout screen() =>
        outer.layout(_pane('a'), inner.layout(_pane('b'), _pane('c')));
    void send(Msg msg) {
      final rects = screen().rects(21, 7);
      outer = outer.copyWith(rect: rects['outer']).update(msg).$1;
      inner = inner.copyWith(rect: rects['inner']).update(msg).$1;
    }

    send(MouseClickMsg(_at(11, 2)));
    expect((outer.isDragging, inner.isDragging), (true, false));
    send(MouseClickMsg(_at(14, 4)));
    expect((outer.isDragging, inner.isDragging), (false, true));
    send(MouseMotionMsg(_at(3, 1)));
    expect(outer.ratio, 0.5);
    expect(screen().rects(21, 7)['b']!.height, 1);
  });

  test('non-left releases are ignored and non-left motions end a drag', () {
    final dragging =
        _send(SplitPaneModel(rect: wide), [MouseClickMsg(_at(21, 2))]);
    expect(dragging.isDragging, isTrue);

    for (final button in [MouseButton.right, MouseButton.middle]) {
      expect(
        _send(dragging, [MouseReleaseMsg(_at(21, 2, button))]),
        same(dragging),
      );
    }
    final moved = _send(dragging, [MouseMotionMsg(_at(15, 2))]);
    expect(moved.isDragging, isTrue);
    expect(moved.layout(_pane('a'), _pane('b')).rects(41, 5)['a']!.width, 15);

    final legacyReleased =
        _send(moved, [MouseReleaseMsg(_at(15, 2, MouseButton.none))]);
    expect(legacyReleased.isDragging, isFalse);

    for (final button in [
      MouseButton.none,
      MouseButton.right,
      MouseButton.middle,
    ]) {
      final stopped = _send(dragging, [MouseMotionMsg(_at(9, 2, button))]);
      expect(stopped.isDragging, isFalse, reason: '$button');
      expect(stopped.ratio, 0.5, reason: '$button');
    }
  });

  test('layout wraps panes along the split axis for non-default child sizes',
      () {
    CellLayout fixedPane(String id, int cells) => CellLayout(
          id: id,
          size: LayoutSize.fixed(cells),
          (w, h) => List.filled(h, id * w).join('\n'),
        );

    final sideBySide = SplitPaneModel()
        .layout(fixedPane('a', 2), fixedPane('b', 3))
        .rects(10, 6);
    expect(sideBySide['a'], const CellRect(0, 0, 2, 6));
    expect(sideBySide['b'], const CellRect(6, 0, 3, 6));

    final stacked = SplitPaneModel(stacked: true)
        .layout(fixedPane('a', 2), fixedPane('b', 3))
        .rects(10, 10);
    expect(stacked['a'], const CellRect(0, 0, 10, 2));
    expect(stacked['b'], const CellRect(0, 6, 10, 3));
  });

  test('stacked split handles keys and drags leaving the pane', () {
    const tall = CellRect(0, 0, 5, 21);
    var split = SplitPaneModel(
      stacked: true,
      rect: tall,
      step: 3,
      minFirst: 4,
      minSecond: 5,
    );
    int firstHeight() =>
        split.layout(_pane('a'), _pane('b')).rects(5, 21)['a']!.height;

    expect(firstHeight(), 11);
    split = _send(split, [keyPressFor('shift+down')]);
    expect(firstHeight(), 14);
    split = _send(split, [keyPressFor('shift+up')]);
    expect(firstHeight(), 11);
    expect(
      _send(split, [keyPressFor('shift+left'), keyPressFor('shift+right')]),
      same(split),
    );

    split = _send(split, [
      MouseClickMsg(_at(2, 11)),
      MouseMotionMsg(_at(400, 7)),
    ]);
    expect(split.isDragging, isTrue);
    expect(firstHeight(), 7);
    split = _send(split, [MouseMotionMsg(_at(-50, 0))]);
    expect(firstHeight(), 4);
    split = _send(split, [MouseMotionMsg(_at(99, 500))]);
    expect(split.layout(_pane('a'), _pane('b')).rects(5, 21)['b']!.height, 5);
    split = _send(split, [MouseReleaseMsg(_at(99, 500))]);
    expect(split.isDragging, isFalse);
  });

  test('NO_COLOR omits escapes while active glyphs stay distinct', () {
    final saved = Style.defaultProfile;
    addTearDown(() => Style.defaultProfile = saved);
    Style.defaultProfile = ColorProfile.noColor;

    final cases = [
      (stacked: false, ascii: false, idle: '│', active: '┃'),
      (stacked: true, ascii: false, idle: '─', active: '━'),
      (stacked: false, ascii: true, idle: '|', active: '#'),
      (stacked: true, ascii: true, idle: '-', active: '#'),
    ];
    for (final c in cases) {
      const rect = CellRect(0, 0, 5, 5);
      final idle = SplitPaneModel(
        stacked: c.stacked,
        ascii: c.ascii,
        rect: rect,
      );
      final active = _send(idle, [
        MouseClickMsg(c.stacked ? _at(2, 3) : _at(3, 2)),
      ]);
      expect(active.isDragging, isTrue);

      final idleOut = idle.layout(_pane('a'), _pane('b')).render(5, 5);
      final activeOut = active.layout(_pane('a'), _pane('b')).render(5, 5);
      expect(idleOut, isNot(contains('\x1b')));
      expect(activeOut, isNot(contains('\x1b')));
      expect(idleOut, contains(c.idle));
      expect(activeOut, contains(c.active));
      expect(activeOut, isNot(equals(idleOut)));
    }
  });
}
