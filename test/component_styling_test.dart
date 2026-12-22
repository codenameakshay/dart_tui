import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/testing.dart';
import 'package:test/test.dart';

void main() {
  setUp(() {
    final profile = Style.defaultProfile;
    Style.defaultProfile = ColorProfile.trueColor;
    addTearDown(() => Style.defaultProfile = profile);
  });

  // The files hold the escape codes, with ␛ for ESC, so a change of colour
  // shows in the diff.
  group('default styles match the golden:', () {
    void golden(String name, Model model) => test(name, () {
          expectScreen(model.view().content.replaceAll('\x1b', '␛'),
              'test/goldens/styling/$name.txt');
        });

    golden(
        'tabs', TabsModel(tabs: const [('One', 'first\nline 2'), ('Two', '')]));
    golden(
      'table',
      TableModel(columns: const [
        TableColumn(title: 'Name', width: 6),
        TableColumn(title: 'Load', width: 4),
      ], rows: const [
        ['api', '42%'],
        ['日本', '87%'],
      ]),
    );
    golden(
      'tree',
      TreeModel(
        cursor: 2,
        root: const TreeNode(label: 'root', children: [
          TreeNode(label: 'open', children: [TreeNode(label: 'leaf')]),
          TreeNode(
              label: 'closed',
              isExpanded: false,
              children: [TreeNode(label: 'leaf')]),
        ]),
      ),
    );
    golden(
      'help',
      HelpModel(
        showBorder: true,
        entries: const [(key: 'q', description: 'quit')],
      ),
    );
  });
}
