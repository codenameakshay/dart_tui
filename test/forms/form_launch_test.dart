import 'package:dart_tui/dart_tui.dart';
import 'package:test/test.dart';

void main() {
  test('a select without initial starts on the first option', () {
    Object? value(FormField field) => field.value;
    expect(value(Field.select(key: 's', options: ['A', '', 'B'])), 'A');
    expect(value(Field.select(key: 's', options: ['A', ''], initial: '')), '');
  });

  test('a form without a visible page shows no title', () {
    final form = Form([
      Group([Field.input(key: 'a')], title: 'Secret page', hidden: (_) => true),
    ]);
    expect(form.view().content, isNot(contains('Secret page')));
  });
}
