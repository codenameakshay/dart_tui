import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/testing.dart';
import 'package:test/test.dart';

void main() {
  test('form applies configured active title and error styles', () {
    const styles = FormStyles(
      activeTitle: Style(isBold: true),
      error: Style(isUnderline: true),
    );
    final form = Form([
      Group([
        Field.input(key: 'name', title: 'Name').withError('required'),
      ]),
    ], styles: styles);

    final output = form.view().content;
    expect(output, contains('\x1b[1mName\x1b[0m'));
    expect(output, contains('\x1b[4m✗ required\x1b[0m'));
  });

  test('without colour, blanks, descriptions and notes are faint', () {
    final saved = Style.defaultProfile;
    addTearDown(() => Style.defaultProfile = saved);

    String page(ColorProfile profile, FormStyles styles, String typed) {
      Style.defaultProfile = profile;
      Model form = Form([
        Group([
          Field.date(key: 'day', title: 'Day', description: 'When you leave'),
          Field.input(
            key: 'code',
            title: 'Code',
            validateAsync: AsyncCheck((_) async => null),
          ),
        ]),
      ], styles: styles);
      form = form.update(WindowSizeMsg(60, 20)).$1;
      for (final key in [...typed.split(''), 'tab', 'x', 'shift+tab']) {
        form = form.update(keyPressFor(key)).$1;
      }
      return form.view().content;
    }

    for (final styles in [
      FormStyles.defaults,
      FormStyles.light,
      for (final theme in Theme.builtIn) theme.formStyles,
    ]) {
      // Faint, with no reset before the text.
      Matcher faint(String text) =>
          matches(RegExp('\x1b\\[2m(\x1b\\[[1-9][0-9;]*m)*$text'));
      final part = page(ColorProfile.noColor, styles, '2027');
      for (final text in ['-', 'MM', 'DD', 'When you leave']) {
        expect(part, faint(text));
      }
      final full = page(ColorProfile.noColor, styles, '20270126');
      expect(full, faint('Tue 26 Jan'));
      expect(full, faint('checking…'));
      for (final typed in ['2027', '20270126']) {
        expect(page(ColorProfile.trueColor, styles, typed),
            isNot(contains('\x1b[2m')));
      }
    }
  });
}
