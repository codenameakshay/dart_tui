import 'dart:io';

import 'package:dart_tui/dart_tui.dart';
import 'package:test/test.dart';

/// The rows of [model] on screen, without the head of a table or picker.
List<String> _rows(Model model) => [
      for (final line in stripAnsi(model.view().content).split('\n'))
        if (RegExp(r'r\d+').firstMatch(line)?[0] case final row?)
          line.contains(RegExp('[›>]')) ? '>$row' : row,
    ];

TableModel _table({int cursor = 10, int height = 12, int scrollOffset = 0}) =>
    TableModel(
      columns: const [TableColumn(title: 'Name', width: 5)],
      rows: [
        for (var i = 0; i < 12; i++) ['r$i']
      ],
      cursor: cursor,
      height: height,
      scrollOffset: scrollOffset,
    );

MouseClickMsg _click(int y) =>
    MouseClickMsg(Mouse(x: 0, y: y, button: MouseButton.left));

void main() {
  test('a table that gets smaller still shows the selected row', () {
    for (final table in [_table().copyWith(height: 4), _table(height: 4)]) {
      expect(_rows(table), ['r7', 'r8', 'r9', '>r10']);
      // A click takes the row that is there: head and rule, then the rows.
      expect((table.update(_click(3)).$1 as TableModel).cursor, 8);
      final up = table.update(KeyPressMsg(const TeaKey(code: KeyCode.up))).$1;
      expect(_rows(up), ['r7', 'r8', '>r9', 'r10']);
    }
  });

  test('a table keeps its place while the selected row shows', () {
    expect(_rows(_table(cursor: 5, height: 4, scrollOffset: 3)),
        ['r3', 'r4', '>r5', 'r6']);
    expect(_rows(_table(cursor: 0, height: 3, scrollOffset: 5)),
        ['>r0', 'r1', 'r2']);
    // Without a selected row it scrolls freely.
    expect(_rows(_table(cursor: -1, height: 2, scrollOffset: 5)), ['r5', 'r6']);
    expect(
        _rows(_table(cursor: -1, height: 2, scrollOffset: -5)), ['r0', 'r1']);
    expect(_rows(_table(height: 0)), isEmpty);
  });

  test('a tree can change its height and still shows the selected row', () {
    final tree = TreeModel(
      root: TreeNode(label: 'r0', children: [
        for (var i = 1; i < 12; i++) TreeNode(label: 'r$i'),
      ]),
      cursor: 10,
      height: 12,
    );
    final small = tree.copyWith(height: 4);
    expect(_rows(small), ['r7', 'r8', 'r9', 'r10']);
    final clicked = small.update(_click(1)).$1 as TreeModel;
    expect(clicked.cursor, 8);
    expect(_rows(clicked), ['r7', 'r8', 'r9', 'r10']);
    expect(clicked.scrollOffset, 7);
    expect(_rows(small.copyWith(cursor: 0)), ['r0', 'r1', 'r2', 'r3']);
    final past = tree.copyWith(cursor: 0, scrollOffset: 5, height: 4);
    expect(_rows(past), ['r0', 'r1', 'r2', 'r3']);
    final pastClicked = past.update(_click(2)).$1 as TreeModel;
    expect(pastClicked.cursor, 2);
    expect(_rows(pastClicked), ['r0', 'r1', 'r2', 'r3']);
    expect(pastClicked.scrollOffset, 0);
    final other = small.copyWith(root: const TreeNode(label: 'r99'));
    expect(_rows(other), ['r99']);
    expect(other.height, 4);
  });

  test('a file picker that gets smaller still shows the selected entry', () {
    final picker = FilePickerModel(
      currentDir: '.',
      entries: [for (var i = 0; i < 12; i++) File('r$i')],
      cursor: 10,
      height: 12,
      loading: false,
    );
    for (final small in [
      picker.copyWith(height: 4),
      picker.copyWith(height: 4, scrollOffset: 0),
    ]) {
      expect(_rows(small), ['r7', 'r8', 'r9', '>r10']);
      expect(small.scrollOffset, 7);
    }
  });

  test('the rows come back when the window grows', () {
    final table = _table(cursor: 11, height: 3, scrollOffset: 9);
    expect(_rows(table), ['r9', 'r10', '>r11']);
    expect(_rows(table.copyWith(height: 5)), ['r7', 'r8', 'r9', 'r10', '>r11']);
    expect(_rows(table.copyWith(height: 20)), hasLength(12));
    // Without a selected row the app scrolls, also past the end.
    expect(_rows(table.copyWith(height: 5, cursor: -1)), ['r9', 'r10', 'r11']);

    final tree = TreeModel(
      root: TreeNode(label: 'r0', children: [
        for (var i = 1; i < 12; i++) TreeNode(label: 'r$i'),
      ]),
      cursor: 11,
      scrollOffset: 9,
      height: 3,
    );
    expect(_rows(tree), hasLength(3));
    final tall = tree.copyWith(height: 20);
    expect(_rows(tall), hasLength(12));
    expect((tall.update(_click(2)).$1 as TreeModel).cursor, 2);

    final picker = FilePickerModel(
      currentDir: '.',
      entries: [for (var i = 0; i < 12; i++) File('r$i')],
      cursor: 11,
      height: 3,
      loading: false,
    );
    expect(_rows(picker), hasLength(3));
    expect(_rows(picker.copyWith(height: 20)), hasLength(12));
  });

  test('expanding or collapsing a tree node keeps the visible rows anchored',
      () {
    final tree = TreeModel(
      root: TreeNode(label: 'r0', children: [
        for (var i = 1; i < 8; i++) TreeNode(label: 'r$i'),
        TreeNode(
          label: 'r8',
          isExpanded: false,
          children: [for (var i = 10; i < 14; i++) TreeNode(label: 'r$i')],
        ),
        const TreeNode(label: 'r9'),
      ]),
      cursor: 8,
      scrollOffset: 7,
      height: 3,
    );
    expect(_rows(tree), ['r7', 'r8', 'r9']);

    final tall = tree.copyWith(height: 6);
    expect(_rows(tall), ['r4', 'r5', 'r6', 'r7', 'r8', 'r9']);

    for (final key in [KeyCode.enter, KeyCode.right]) {
      final expanded =
          tall.update(KeyPressMsg(TeaKey(code: key))).$1 as TreeModel;
      expect(_rows(expanded), ['r4', 'r5', 'r6', 'r7', 'r8', 'r10']);
      expect(expanded.scrollOffset, 4);
    }

    final bottom = TreeModel(
      root: TreeNode(label: 'r0', children: [
        for (var i = 1; i < 8; i++) TreeNode(label: 'r$i'),
        TreeNode(
          label: 'r8',
          isExpanded: true,
          children: [for (var i = 9; i < 12; i++) TreeNode(label: 'r$i')],
        ),
      ]),
      cursor: 8,
      scrollOffset: 7,
      height: 5,
    );
    expect(_rows(bottom), ['r7', 'r8', 'r9', 'r10', 'r11']);

    for (final (collapseKey, expandKey) in [
      (KeyCode.left, KeyCode.right),
      (KeyCode.enter, KeyCode.enter),
    ]) {
      final collapsed =
          bottom.update(KeyPressMsg(TeaKey(code: collapseKey))).$1 as TreeModel;
      expect(_rows(collapsed), ['r4', 'r5', 'r6', 'r7', 'r8']);
      final expanded = collapsed.update(KeyPressMsg(TeaKey(code: expandKey))).$1
          as TreeModel;
      expect(_rows(expanded), ['r4', 'r5', 'r6', 'r7', 'r8']);
      expect(expanded.scrollOffset, 4);
    }
  });
}
