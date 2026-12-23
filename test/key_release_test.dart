import 'package:dart_tui/dart_tui.dart';
import 'package:test/test.dart';

const _space = TeaKey(code: KeyCode.rune, text: ' ');
const _down = TeaKey(code: KeyCode.down);

/// Models get releases once a view sets `reportEventTypes`.
void main() {
  test('components act on a key press and not on its release', () {
    final ten = [for (var i = 0; i < 10; i++) '$i'];
    for (final (model, key) in <(Model, TeaKey)>[
      (
        MultiSelectModel(items: const [MultiSelectItem(label: 'a')]),
        _space,
      ),
      (SelectListModel(items: ten), _down),
      (ListModel(items: [for (final t in ten) ListItem(title: t)]), _down),
      (
        ViewportModel(content: ten.join('\n'), width: 5, height: 3),
        _down,
      ),
      (
        TreeModel(
            root: const TreeNode(label: 'r', children: [TreeNode(label: 'c')])),
        _space,
      ),
      (
        TableModel(
          columns: const [TableColumn(title: 'a', width: 3)],
          rows: [
            for (final t in ten) [t]
          ],
        ),
        _down,
      ),
      (
        TabsModel(tabs: const [('a', '1'), ('b', '2'), ('c', '3')]),
        const TeaKey(code: KeyCode.right),
      ),
      (
        PaginatorModel(page: 0, totalPages: 5),
        const TeaKey(code: KeyCode.right),
      ),
      (TextInputModel(), _space),
      (TextAreaModel(), const TeaKey(code: KeyCode.enter)),
      (
        FilePickerModel(currentDir: '.', loading: false),
        const TeaKey(code: KeyCode.rune, text: 'h'),
      ),
      (
        Form([
          Group([
            Field.input(key: 'a', title: 'A'),
            Field.input(key: 'b', title: 'B'),
            Field.input(key: 'c', title: 'C'),
          ])
        ]),
        const TeaKey(code: KeyCode.tab),
      ),
    ]) {
      final name = '${model.runtimeType}';
      final pressed = model.update(KeyPressMsg(key)).$1;
      expect(identical(pressed, model), isFalse, reason: '$name, press');
      final (released, cmd) = pressed.update(KeyReleaseMsg(key));
      expect(released, same(pressed), reason: '$name, release');
      expect(cmd, isNull, reason: name);
    }
  });
}
