import 'dart:async';
import 'dart:io';

import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/testing.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

Form sized(Form form, int width, int height) =>
    form.update(WindowSizeMsg(width, height)).$1 as Form;

Form press(Form form, List<String> keys) =>
    keys.fold(form, (form, key) => form.update(keyPressFor(key)).$1 as Form);

List<String> lines(Form form) => plainScreen(form.view().content).split('\n');

/// The text from the cursor on.
String atCursor(Form form) {
  final view = form.view();
  final line = stripAnsi(view.content.split('\n')[view.cursor!.y]);
  // Only for text with one cell per character.
  return line.padRight(view.cursor!.x).substring(view.cursor!.x).trimRight();
}

Form booking({String? Function(String)? validate}) => Form([
      Group.rows([
        [Field.input(key: 'name', title: 'Name', initial: 'Ada')],
        [
          Field.date(
              key: 'day', title: 'Day', initial: CalendarDate(2026, 3, 14)),
          Field.select(key: 'room', title: 'Room', options: ['A', 'B', 'C']),
        ],
        [Field.input(key: 'code', title: 'Code', validate: validate)],
        [Field.confirm(key: 'ok', title: 'OK?')],
      ], title: 'Booking'),
    ]);

void main() {
  group('columns', () {
    test('draws rows side by side, and tab keeps the field order', () {
      var form = sized(booking(), 80, 24);
      expectScreen(
          lines(form).join('\n'), p.join('test', 'goldens', 'form_rows.txt'));
      expect(form.view().content.split('\n').map(getWidth),
          everyElement(lessThanOrEqualTo(80)));
      for (final title in ['Name', 'Day', 'Room', 'Code', 'OK?']) {
        expect(lines(form).join('\n'), contains('› $title'));
        form = press(form, ['tab']);
      }
      expect(form.submitted, isTrue);
    });

    test('puts the cursor in the right column', () {
      final form = Form([
        Group.rows([
          [
            Field.input(key: 'a', title: 'A', initial: 'left'),
            Field.input(key: 'b', title: 'B', initial: 'right'),
          ],
        ]),
      ]);
      final wide = press(sized(form, 80, 24), ['tab', 'home']);
      expect(atCursor(wide), 'right');
      expect(wide.view().cursor!.y, 1);
      final narrow = press(sized(form, 40, 24), ['tab', 'home']);
      expect(atCursor(narrow), 'right');
      expect(narrow.view().cursor!.y, 3);
    });

    test('goes to one column when it is narrow, and back', () {
      bool isSideBySide(Form form) =>
          lines(form).any((l) => l.contains('Day') && l.contains('Room'));
      expect(isSideBySide(booking()), isFalse, reason: 'size not known');
      expect(isSideBySide(sized(booking(), 50, 24)), isTrue);
      expect(isSideBySide(sized(booking(), 49, 24)), isFalse);
      expect(isSideBySide(sized(sized(booking(), 20, 24), 80, 24)), isTrue);
    });

    test('an error moves only what is below it, by its own height', () {
      final form = Form([
        Group.rows([
          [
            Field.input(
                key: 'a', title: 'A', validate: (_) => 'Not good enough.'),
            Field.select(key: 'b', title: 'B', options: ['1', '2', '3']),
          ],
          [Field.input(key: 'c', title: 'C')],
        ]),
      ]);
      final before = sized(form, 60, 24);
      final after = press(before, ['tab']);
      expect(lines(after).join('\n'), contains('✗ Not good enough.'));
      int rowOf(Form form, String text) =>
          lines(form).indexWhere((l) => l.contains(text));
      for (final text in ['(•) 1', '( ) 3', '  C']) {
        expect(rowOf(after, text), rowOf(before, text), reason: text);
      }
    });

    test('hidden fields leave their space, and all hidden leave no row', () {
      Form form(bool Function(FormValues) hidden) => sized(
          Form([
            Group.rows([
              [
                Field.input(key: 'a', title: 'A'),
                Field.input(key: 'b', title: 'B', hidden: hidden),
              ],
              [Field.input(key: 'c', title: 'C', hidden: hidden)],
            ]),
          ]),
          60,
          24);
      expect(lines(form((_) => true)), hasLength(3));
      expect(lines(form((_) => false)), hasLength(5));
    });
  });

  group('cursor', () {
    test('is where text goes, and only in text fields', () {
      var form = Form([
        Group([
          Field.input(key: 'a', title: 'A', placeholder: 'type here'),
          Field.password(key: 'b', title: 'B', initial: '日本'),
          Field.text(key: 'c', title: 'C', initial: 'one\ntwo'),
          Field.confirm(key: 'd', title: 'D'),
        ], title: 'Page'),
      ]);
      (int, int) at() => (form.view().cursor!.x, form.view().cursor!.y);
      expect(at(), (4, 2));
      form = form.update(PasteMsg('日本x')).$1 as Form;
      expect(at(), (4 + 5, 2), reason: 'wide characters take two cells');
      form = press(form, ['tab']);
      expect(at(), (4 + 2, 4), reason: 'a bullet takes one cell');
      form = press(form, ['tab']);
      expect(at(), (4 + 3, 7));
      form = press(form, ['tab']);
      expect(form.view().cursor, isNull);
    });

    test('long text scrolls to it', () {
      final text = 'abcdefghijklmnopqrstuvwxyz';
      var form = sized(
          Form([
            Group([
              Field.input(key: 'a', initial: text),
              Field.input(key: 'b', initial: '日本語日本語日本語日本語'),
            ]),
          ]),
          20,
          10);
      expect(lines(form)[1], '    lmnopqrstuvwxyz');
      expect(form.view().cursor!.x, 19);
      form = press(form, ['home']);
      expect(atCursor(form), text.substring(0, 16));
      form = press(form, ['tab']);
      expect(lines(form)[1], '    abcdefghijklmno…');
      expect(form.view().cursor!.x, lessThan(20));
    });

    test('a text area wraps to the width, and up moves by rows', () {
      var form = sized(
          Form([
            Group([Field.text(key: 'a', initial: 'x' * 40, maxHeight: 2)]),
          ]),
          20,
          10);
      expect(lines(form)[1].trim(), 'x' * 15);
      expect(form.view().cursor!.y, 2);
      form = press(form, ['up', 'up']);
      expect(form.view().cursor!.y, 1);
      form = form.update(keyPressFor('Y')).$1 as Form;
      expect(form.values.get<String>('a')!.indexOf('Y'), 10);
    });
  });

  group('small terminals', () {
    Form tall() => Form([
          Group([
            for (var i = 0; i < 12; i++)
              Field.input(
                key: 'f$i',
                title: 'Field $i',
                description: 'About field $i.',
                validate: (v) => v == 'bad' ? 'Try again.' : null,
              ),
            Field.select(key: 's', title: 'Select', options: [
              for (var i = 0; i < 40; i++) 'Option $i',
            ]),
          ], title: 'Tall'),
        ]);

    test('a tall form keeps the active field on screen, both ways', () {
      var form = sized(tall(), 80, 12);
      void check(int i) {
        final screen = lines(form);
        expect(screen.length, lessThanOrEqualTo(12));
        expect(
            screen, containsAllInOrder(['› Field $i', '    About field $i.']),
            reason: screen.join('\n'));
        expect(screen.first, 'Tall');
        expect(form.view().cursor!.y, screen.indexOf('› Field $i') + 1);
      }

      for (var i = 0; i < 12; i++) {
        check(i);
        if (i < 11) form = press(form, ['tab']);
      }
      expect(lines(form).last, startsWith('↑↓ more · tab next'));
      for (var i = 11; i >= 0; i--) {
        check(i);
        form = press(form, ['shift+tab']);
      }
      expect(lines(form).last, startsWith('↓ more · tab next'));
    });

    test('a list longer than the screen follows the choice', () {
      var form = press(sized(tall(), 80, 12), List.filled(12, 'tab'));
      for (var i = 0; i < 40; i++) {
        expect(lines(form).join('\n'), contains('(•) Option $i\n'));
        form = press(form, ['down']);
      }
    });

    test('the error of a list longer than the screen is visible', () {
      for (final height in [3, 5, 12]) {
        final form = press(
            sized(
                Form([
                  Group([
                    Field.select(
                      key: 's',
                      title: 'Select',
                      options: [for (var i = 0; i < 40; i++) 'Option $i'],
                      validate: (_) => 'Sold out.',
                    ),
                  ]),
                ]),
                80,
                height),
            ['enter']);
        expect(lines(form).join('\n'),
            allOf(contains('✗ Sold out.'), contains('(•) Option 0')),
            reason: '$height rows');
      }
    });

    test('20x5 shows the field, its text, its help and its error', () {
      final form = press(sized(tall(), 20, 5), ['b', 'a', 'd', 'enter']);
      expect(lines(form), [
        'Tall',
        '› Field 0',
        '    bad',
        '    About field 0.',
        '    ✗ Try again.',
      ]);
      expect(form.view().cursor!.y, 2);
    });

    test('no size makes it throw or leave the screen', () {
      Form everything() => Form([
            Group.rows([
              [
                Field.input(
                    key: 'a', title: '名前 👩‍👩‍👧', initial: '日本 👍🏽 x'),
                Field.password(key: 'b', title: 'B', initial: 'pw'),
              ],
              [
                Field.date(key: 'c', title: 'C', description: '説明 text'),
                Field.time(key: 'd', title: 'D', initial: ClockTime(9, 0)),
                Field.confirm(
                    key: 'e',
                    title: 'E',
                    affirmative: 'Yes, please do',
                    negative: 'No, never'),
              ],
              [Field.text(key: 'f', title: 'F', initial: '日本語\n👍🏽')],
              [Field.note(title: 'Note', description: 'Long ' * 20)],
              [
                Field.select(key: 'g', options: ['one', '二', '👍🏽']),
                Field.multiSelect(key: 'h', options: ['one', '二']),
                Field.file(key: 'i', title: 'I'),
              ],
            ], title: 'ページ'),
            Group([Field.confirm(key: 'z')]),
          ]);
      for (final (width, height) in [
        for (final w in [1, 2, 3, 5, 9, 20, 51, 80])
          for (final h in [1, 2, 3, 5, 24]) (w, h),
      ]) {
        var form = sized(everything(), width, height);
        for (var i = 0; i < 12; i++) {
          final view = form.view();
          final rows = view.content.split('\n');
          final where = '$width x $height, field ${form.fieldIndex}';
          expect(rows.length, lessThanOrEqualTo(height), reason: where);
          expect(rows.map(getWidth), everyElement(lessThanOrEqualTo(width)),
              reason: where);
          if (view.cursor case final cursor?) {
            expect(cursor.x, inInclusiveRange(0, width - 1), reason: where);
            expect(cursor.y, inInclusiveRange(0, rows.length - 1),
                reason: where);
          }
          form = press(form, i.isEven ? ['up', 'tab'] : ['tab']);
        }
      }
    });
  });

  test('a style keeps its width and horizontal padding, and the cursor fits',
      () {
    const pad = Style(padding: EdgeInsets.symmetric(horizontal: 2));
    var form = Form(
      [
        Group([
          Field.confirm(key: 'a', title: 'A'),
          Field.select(key: 'b', title: 'B', options: ['x', 'y']),
          Field.input(key: 'c', title: 'C', initial: 'text'),
          Field.date(key: 'd', title: 'D', initial: CalendarDate(2026, 3, 14)),
          Field.text(key: 'e', title: 'E', initial: 'area'),
        ]),
      ],
      styles: const FormStyles(
        selectedOption: pad,
        option: Style(width: 12),
        input: InputStyles(text: pad),
        textArea: TextAreaStyles(text: pad),
      ),
    );
    expect(lines(form)[1], '     Yes            ‹No›');
    expect(lines(form)[3], '      (•) x');
    form = press(form, ['tab', 'tab', 'home']);
    expect(atCursor(form), 'text');
    form = press(form, ['tab', 'right']);
    expect(atCursor(form), startsWith('03'));
    form = press(form, ['tab', 'home']);
    expect(atCursor(form), 'area');
  });

  group('errors', () {
    test('a confirm shows the error of its validator', () {
      var form = Form([
        Group([
          Field.confirm(
            key: 'terms',
            title: 'Accept the terms?',
            description: 'Read them first.',
            validate: (v) => v ? null : 'You have to accept them.',
          ),
        ]),
      ]);
      form = press(form, ['enter']);
      expect(form.submitted, isFalse);
      expect(
          lines(form), containsAllInOrder(['    ✗ You have to accept them.']));
      expect(lines(form), contains('    Read them first.'));
      form = press(form, ['y']);
      expect(lines(form).join('\n'), isNot(contains('✗')));
      expect(press(form, ['enter']).submitted, isTrue);
    });

    test('every kind of field shows an error it is given', () {
      for (final field in [
        Field.input(key: 'x'),
        Field.text(key: 'x'),
        Field.file(key: 'x'),
        Field.select(key: 'x', options: ['a']),
        Field.multiSelect(key: 'x', options: ['a']),
        Field.confirm(key: 'x'),
        Field.date(key: 'x'),
      ]) {
        expect(
            field
                .withError('Nope.')
                .render(true, const FormStyles(), FormValues.empty),
            contains('✗ Nope.'));
      }
    });

    test('a new size or another message keeps the error', () {
      var form = Form([
        Group([
          Field.input(key: 'a', validate: (_) => 'Nope.'),
          Field.text(key: 'b'),
        ]),
      ]);
      form = press(form, ['enter']);
      form = sized(form, 60, 20);
      form = form.update(FocusMsg()).$1 as Form;
      expect(lines(form).join('\n'), contains('✗ Nope.'));
    });

    test('no-op keys keep errors on confirm, select and multi-select', () {
      var confirm = Form([
        Group([
          Field.confirm(
              key: 'c',
              title: 'C',
              initial: false,
              validate: (v) => v ? null : 'Must accept.'),
        ]),
      ]);
      confirm = press(confirm, ['enter', 'n']);
      expect(lines(confirm).join('\n'), contains('✗ Must accept.'));

      var select = Form([
        Group([
          Field.select(
              key: 's',
              title: 'S',
              options: ['only'],
              validate: (_) => 'Sold out.'),
        ]),
      ]);
      select = press(select, ['enter', 'down']);
      expect(lines(select).join('\n'), contains('✗ Sold out.'));

      var multi = Form([
        Group([
          Field.multiSelect(
                  key: 'm',
                  title: 'M',
                  options: ['a', 'b'],
                  initial: {'a'},
                  limit: 1)
              .withError('Pick another.'),
        ]),
      ]);
      multi = press(multi, ['down', 'space']);
      expect(lines(multi).join('\n'), contains('✗ Pick another.'));
    });

    test('note-only page and empty select stay inside tiny heights', () {
      final notePage = sized(
        Form([
          Group([Field.input(key: 'h')], hidden: (_) => true),
          Group([Field.note(title: 'Info', description: 'Body')],
              title: 'Header'),
        ]),
        40,
        1,
      );
      expect(lines(notePage).length, lessThanOrEqualTo(1));

      var emptySelect = sized(
        Form([
          Group([
            Field.input(key: 'a', title: 'A'),
            Field.selectOf<String>(key: 's', title: 'Pick', options: const []),
            Field.input(key: 'c', title: 'C'),
          ]),
        ]),
        40,
        1,
      );
      emptySelect = press(emptySelect, ['tab']);
      expect(lines(emptySelect), ['› Pick']);
    });

    test('styles with borders and padding keep size, cursor and pinned error',
        () {
      const bordered = FormStyles(
        title: Style(border: Border.rounded),
        activeTitle: Style(border: Border.rounded, padding: EdgeInsets.all(1)),
        cursor: Style(padding: EdgeInsets.all(1)),
        description: Style(border: Border.rounded),
        error: Style(border: Border.rounded),
        option: Style(padding: EdgeInsets.all(1)),
        selectedOption: Style(border: Border.rounded),
        checkedBox: Style(border: Border.rounded),
        uncheckedBox: Style(padding: EdgeInsets.all(1)),
        help: Style(border: Border.rounded, wordWrap: true, maxWidth: 14),
        pageIndicator: Style(border: Border.rounded),
        input: InputStyles(
          text: Style(
              border: Border.rounded,
              padding: EdgeInsets.symmetric(horizontal: 1)),
          placeholder: Style(border: Border.rounded),
        ),
        textArea: TextAreaStyles(
          text: Style(border: Border.rounded),
          placeholder: Style(border: Border.rounded),
        ),
      );

      for (final (w, h) in [(30, 5), (20, 4), (60, 12), (5, 1)]) {
        var form = sized(
          Form([
            Group.rows([
              [
                Field.input(
                    key: 'a', title: 'Name', initial: 'Ada', description: 'D'),
                Field.date(
                    key: 'd', title: 'Day', initial: CalendarDate(2026, 3, 14)),
              ],
              [Field.text(key: 't', title: 'Bio', initial: 'one\ntwo')],
              [
                Field.select(key: 's', title: 'Pick', options: ['x', 'y']),
                Field.multiSelect(key: 'm', title: 'Tags', options: ['1', '2']),
                Field.confirm(key: 'c', title: 'OK?'),
              ],
            ], title: 'Page'),
            Group([Field.confirm(key: 'z', title: 'End')]),
          ], styles: bordered),
          w,
          h,
        );
        for (var i = 0; i < 6; i++) {
          final view = form.view();
          final rows = view.content.split('\n');
          final where = '$w x $h field $i';
          expect(rows.length, lessThanOrEqualTo(h), reason: where);
          expect(rows.map(getWidth), everyElement(lessThanOrEqualTo(w)),
              reason: where);
          if (view.cursor case final cursor?) {
            expect(cursor.x, inInclusiveRange(0, w - 1), reason: where);
            expect(cursor.y, inInclusiveRange(0, rows.length - 1),
                reason: where);
            if (w >= 30 && i == 0) {
              expect(stripAnsi(rows[cursor.y]), contains('Ada'),
                  reason: 'cursor must sit on the text row');
            }
          }
          form = press(form, ['tab']);
        }
      }

      // Pinned error row of a scrolled select shows the error text, not a border.
      final tallErr = press(
        sized(
          Form([
            Group([
              Field.select(
                key: 's',
                title: 'Select',
                options: [for (var i = 0; i < 20; i++) 'Option $i'],
                validate: (_) => 'Sold out.',
              ),
            ]),
          ], styles: const FormStyles(error: Style(border: Border.rounded))),
          40,
          5,
        ),
        ['enter'],
      );
      expect(lines(tallErr).join('\n'), contains('✗ Sold out.'));
    });
  });

  test('enter in a file field waits in an empty directory, and submits',
      () async {
    final dir = Directory.systemTemp.createTempSync('form_file');
    addTearDown(() => dir.deleteSync(recursive: true));
    TuiTester start() {
      final t = TuiTester(Form([
        Group([Field.file(key: 'file', title: 'File', initialDir: dir.path)]),
      ]));
      addTearDown(t.dispose);
      return t;
    }

    var t = start();
    await t.waitFor((s) => s.contains('(empty)'));
    await t.press('enter');
    expect(t.isRunning, isTrue);
    await t.press('tab');
    expect(((await t.done()).outcome as FormValues).toMap(), {'file': null});

    File(p.join(dir.path, 'a.txt')).createSync();
    t = start();
    await t.waitFor((s) => s.contains('a.txt'));
    await t.press('enter');
    final values = (await t.done()).outcome as FormValues;
    expect(values.get<String>('file'), endsWith('a.txt'));
  });

  test('a file field opens a directory and returns the chosen file', () async {
    final dir = Directory.systemTemp.createTempSync('form_file');
    addTearDown(() => dir.deleteSync(recursive: true));
    File(p.join(dir.path, 'sub', 'notes.txt')).createSync(recursive: true);
    final t = TuiTester(Form([
      Group([
        Field.file(
          key: 'file',
          title: 'File',
          initialDir: dir.path,
          validate: (path) => path == null ? 'Choose a file.' : null,
        ),
        Field.confirm(key: 'next', title: 'Next'),
      ]),
    ]));
    addTearDown(t.dispose);
    await t.waitFor((s) => s.contains('[dir]  sub'));
    expect(t.screen, contains('enter open'));
    await t.press('tab');
    expect(t.screen, contains('✗ Choose a file.'), reason: 'tab only leaves');
    await t.press('enter');
    expect(t.screen, contains('✗ Choose a file.'), reason: 'opens, no choice');
    await t.waitFor((s) => s.contains('notes.txt'));
    expect(t.screen, contains('enter choose'));
    await t.press('enter');
    expect(t.screen, contains('› Next'));
    expect(t.screen, contains('(•) notes.txt'));
    await t.press('shift+tab');
    await t.press('tab');
    await t.press('enter');
    final values = (await t.done()).outcome as FormValues;
    expect(values.get<String>('file'), endsWith(p.join('sub', 'notes.txt')));
  });

  test('a file field that hides itself submits, leaves, and checks page rules',
      () async {
    final dir = Directory.systemTemp.createTempSync('form_file_hide');
    addTearDown(() => dir.deleteSync(recursive: true));
    File(p.join(dir.path, 'a.txt')).createSync();

    // Last field on a single-page form: hiding itself still submits.
    final single = TuiTester(Form([
      Group([
        Field.input(key: 'prev', title: 'Prev', initial: 'ok'),
        Field.file(
          key: 'file',
          title: 'File',
          initialDir: dir.path,
          hidden: (v) => v.get<String>('file') != null,
        ),
      ]),
    ]));
    addTearDown(single.dispose);
    await single.waitFor((s) => s.contains('a.txt'));
    await single.press('tab');
    await single.press('enter');
    expect((single.model! as Form).submitted, isTrue);
    expect(
        ((await single.done()).outcome as FormValues).toMap(), {'prev': 'ok'});

    // Last field on page 0: hiding itself still runs page 0 rules.
    final paged = TuiTester(Form([
      Group([
        Field.input(key: 'a', title: 'A', initial: 'bad'),
        Field.file(
          key: 'file',
          title: 'File',
          initialDir: dir.path,
          hidden: (v) => v.get<String>('file') != null,
        ),
      ]),
      Group([Field.confirm(key: 'b', title: 'B')]),
    ], validate: (v) => {'a': v.get<String>('a') == 'bad' ? 'Fix A.' : null}));
    addTearDown(paged.dispose);
    await paged.waitFor((s) => s.contains('a.txt'));
    await paged.press('tab');
    await paged.press('enter');
    expect((paged.model! as Form).groupIndex, 0);
    expect(paged.screen, contains('✗ Fix A.'));

    // Hiding its own middle page advances forward to page 2, not back to 0.
    final three = TuiTester(Form([
      Group([Field.input(key: 'a', title: 'A')]),
      Group([
        Field.file(key: 'file', title: 'File', initialDir: dir.path),
      ], hidden: (v) => v.get<String>('file') != null),
      Group([Field.confirm(key: 'c', title: 'C')]),
    ]));
    addTearDown(three.dispose);
    await three.press('enter');
    await three.waitFor((s) => s.contains('a.txt'));
    await three.press('enter');
    expect((three.model! as Form).groupIndex, 2);
    expect(three.screen, contains('› C'));

    // Hiding itself while an earlier field's check is running waits on page 0.
    final check = Completer<String?>();
    final waiting = TuiTester(Form([
      Group([
        Field.input(
          key: 'a',
          title: 'A',
          initial: 'x',
          validateAsync: AsyncCheck((_) => check.future,
              debounce: const Duration(hours: 1)),
        ),
        Field.file(
          key: 'file',
          title: 'File',
          initialDir: dir.path,
          hidden: (v) => v.get<String>('file') != null,
        ),
      ]),
      Group([Field.confirm(key: 'b', title: 'B')]),
    ]));
    addTearDown(waiting.dispose);
    await waiting.waitFor((s) => s.contains('a.txt'));
    await waiting.press('tab');
    await waiting.press('enter');
    expect((waiting.model! as Form).groupIndex, 0);
    expect(waiting.screen, contains('checking… · esc cancel'));
    check.complete(null);
    await waiting.waitFor((s) => s.contains('› B'));
    expect((waiting.model! as Form).groupIndex, 1);
  });

  test('file field in the middle of a page with validate, right, and tiny size',
      () async {
    final dir = Directory.systemTemp.createTempSync('form_file_mid');
    addTearDown(() => dir.deleteSync(recursive: true));
    File(p.join(dir.path, 'a.bad')).createSync();
    File(p.join(dir.path, 'b.txt')).createSync();

    final t = TuiTester(Form([
      Group([
        Field.text(key: 'note', title: 'Note'),
        Field.file(
          key: 'file',
          title: 'File',
          initialDir: dir.path,
          validate: (path) =>
              path != null && path.endsWith('.bad') ? 'Wrong file.' : null,
        ),
        Field.confirm(key: 'ok', title: 'OK?'),
      ]),
    ]));
    addTearDown(t.dispose);
    expect(t.screen, contains('enter new line'));
    await t.waitFor((s) => s.contains('a.bad'));
    await t.press('tab');
    await t.press('right');
    expect(t.screen, contains('› File'));
    expect(t.screen, contains('(•) a.bad'));
    await t.press('enter');
    expect(t.screen, contains('✗ Wrong file.'));
    expect(t.screen, contains('› File'));

    // Tiny sizes with loaded entries, a selected file, and an error stay in bounds.
    final withErr = t.model! as Form;
    for (final (w, h) in [(1, 1), (5, 2), (16, 4), (20, 5)]) {
      final view = sized(withErr, w, h).view();
      final rows = view.content.split('\n');
      expect(rows.length, lessThanOrEqualTo(h), reason: '$w x $h');
      expect(rows.map(getWidth), everyElement(lessThanOrEqualTo(w)),
          reason: '$w x $h');
    }

    await t.press('down');
    await t.press('enter');
    expect(t.screen, contains('› OK?'));
    expect(t.screen, contains('(•) b.txt'));
    await t.press('enter');
    final values = (await t.done()).outcome as FormValues;
    expect(values.get<String>('file'), endsWith('b.txt'));
  });

  test('enter on a file with validateAsync starts the check without a debounce',
      () async {
    final dir = Directory.systemTemp.createTempSync('form_file_async');
    addTearDown(() => dir.deleteSync(recursive: true));
    File(p.join(dir.path, 'a.txt')).createSync();

    var form = Form([
      Group([
        Field.file(
          key: 'file',
          title: 'File',
          initialDir: dir.path,
          validateAsync:
              AsyncCheck((_) => null, debounce: const Duration(hours: 1)),
        ),
      ]),
    ]);
    final loaded = await form.init()!();
    form = form.update(loaded!).$1 as Form;
    final (next, cmd) = form.update(keyPressFor('enter'));
    expect((next as Form).submitted, isFalse);
    final msg = await cmd!();
    expect(msg, isNot(isA<BatchMsg>()));
    final done = next.update(msg!).$1 as Form;
    expect(done.submitted, isTrue);
  });

  test('hidden file or text fields on a note-only form still submit on enter',
      () {
    for (final hidden in [
      Field.file(key: 'f'),
      Field.text(key: 't'),
    ]) {
      final form = Form([
        Group([hidden], hidden: (_) => true),
        Group([Field.note(title: 'Done')]),
      ]);
      expect(lines(form).last, contains('enter submit'));
      expect(press(form, ['enter']).submitted, isTrue);
    }
  });
}
