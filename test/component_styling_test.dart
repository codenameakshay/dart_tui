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

  group('tab content with a style that does nothing stays byte for byte:', () {
    const content = 'a\tb\nlonger line\n\n  \x1b[31mred\x1b[0m end ';

    void unchanged(String name, TabsStyles styles, [ColorProfile? profile]) =>
        test(name, () {
          if (profile != null) Style.defaultProfile = profile;
          final view = TabsModel(tabs: const [('One', content)], styles: styles)
              .view()
              .content;
          expect(view.substring(view.indexOf('\n\n') + 2), content);
        });

    unchanged('default styles', TabsStyles.defaults);
    unchanged('no styles', const TabsStyles());
    // ignore: prefer_const_constructors
    unchanged('a style made at run time', TabsStyles(content: Style()));
    unchanged(
        'only a colour, with NO_COLOR',
        const TabsStyles(content: Style(foregroundRgb: RgbColor(1, 2, 3))),
        ColorProfile.noColor);

    test('but a limit and a transform still apply', () {
      for (final (style, expected) in [
        (const Style(maxWidth: 2), 'ab\ncd'),
        (const Style(maxHeight: 1), 'abc '),
        (const Style(inline: true), 'abc cdef'),
        (Style(transform: (text) => '<$text>'), '<abc \ncdef>'),
      ]) {
        final view = TabsModel(
          tabs: const [('One', 'abc\ncdef')],
          styles: TabsStyles(content: style),
        ).view().content;
        expect(view.substring(view.indexOf('\n\n') + 2), expected);
      }
    });
  });

  test('default text is readable on a white background', () {
    // Styles that these components did not apply, or only in part, before.
    for (final style in [
      TabsStyles.defaults.content,
      TreeStyles.defaults.label
    ]) {
      expect(style.render('x'), 'x', reason: "the terminal's own colour");
    }
  });

  group('a styled part does not end the style around it:', () {
    const red = Style(foregroundRgb: RgbColor(255, 0, 0));
    const outer = Style(foregroundRgb: RgbColor(0, 0, 255), isBold: true);
    const open = '\x1b[1m\x1b[38;2;0;0;255m';

    test('tab content', () {
      final view = TabsModel(
        tabs: [('One', 'a ${red.render('b')} c\nd')],
        styles: const TabsStyles(content: outer),
      ).view().content;
      expect(stripAnsi(view), contains('a b c\nd'));
      expect(view, contains('b\x1b[0m$open c'));
      expect(view, contains('${open}d'));
    });

    test('tree label, also when it is selected', () {
      const selected = Style(
        foregroundRgb: RgbColor(0, 255, 0),
        backgroundRgb: RgbColor(10, 20, 30),
        isBold: true,
      );
      const selectedOpen = '\x1b[1m\x1b[38;2;0;255;0m\x1b[48;2;10;20;30m';
      for (final cursor in [0, 1]) {
        final view = TreeModel(
          cursor: cursor,
          root: TreeNode(label: 'a ${red.render('b')} c', children: const [
            TreeNode(label: 'leaf'),
          ]),
          styles: const TreeStyles(
              label: outer, selectedLabel: selected, expandedIcon: red),
        ).view().content;
        final expectedOpen = cursor == 0 ? selectedOpen : open;
        expect(stripAnsi(view), startsWith('▾ a b c'));
        expect(view, contains('b\x1b[0m$expectedOpen c'));
        if (cursor == 1) expect(view, contains('▾\x1b[0m$open a'));
      }
    });

    test('help border', () {
      final view = HelpModel(
        entries: const [],
        showBorder: true,
        styles: const HelpStyles(title: red, separator: outer),
      ).view().content;
      expect(view, contains('Help\x1b[0m$open ─'));
    });

    test('a link and a transform are applied once', () {
      var calls = 0;
      final view = TabsModel(
        tabs: [('One', '${red.render('a')} b')],
        styles: TabsStyles(
          content: outer.withHyperlink('https://example.com').withTransform(
            (text) {
              calls++;
              return '<$text>';
            },
          ),
        ),
      ).view().content;
      expect(calls, 1);
      expect(stripAnsi(view), endsWith('\n<a b>'));
      expect(
        RegExp(r'\x1b\]8;;https://example\.com\x1b\\').allMatches(view),
        hasLength(1),
      );
      expect(RegExp(r'\x1b\]8;;\x1b\\').allMatches(view), hasLength(1));
      expect(view, contains('a\x1b[0m$open b'));
    });

    test('a reset in front of a colour keeps the rest of the outer style', () {
      const styled = Style(
        foregroundRgb: RgbColor(0, 0, 255),
        backgroundRgb: RgbColor(40, 40, 40),
        isBold: true,
      );
      final view = TabsModel(
        tabs: [
          (
            'One',
            'a \x1b[0;31mb\x1b[0m c \x1b[31md\x1b[m e '
                '\x1b[0;0;31mf\x1b[0;0m g \x1b[0;;31mh\x1b[;;m i'
          ),
        ],
        styles: const TabsStyles(content: styled),
      ).view().content;
      final cells = _parseCells(view.split('\n').last);
      for (final ch in ['b', 'f', 'h']) {
        final cell = cells.firstWhere((c) => c.char == ch);
        expect(cell.fg, '31', reason: ch);
        expect(cell.bg, '48;2;40;40;40', reason: ch);
        expect(cell.bold, isTrue, reason: ch);
      }
      for (final ch in ['c', 'e', 'g', 'i']) {
        final cell = cells.firstWhere((c) => c.char == ch);
        expect(cell.fg, '38;2;0;0;255', reason: ch);
        expect(cell.bg, '48;2;40;40;40', reason: ch);
        expect(cell.bold, isTrue, reason: ch);
      }
    });

    test('empty outer style leaves nested resets untouched', () {
      const input = 'a \x1b[0;31mb\x1b[m c';
      final plainView = TabsModel(
        tabs: const [('One', input)],
        styles: const TabsStyles(content: Style()),
      ).view().content;
      expect(plainView, endsWith('\n$input'));

      Style.defaultProfile = ColorProfile.noColor;
      const colorOnly = Style(foregroundRgb: RgbColor(0, 0, 255));
      const noColorInput = 'a \x1b[0;1mb\x1b[m c';
      final noColorView = TabsModel(
        tabs: const [('One', noColorInput)],
        styles: const TabsStyles(content: colorOnly),
      ).view().content;
      expect(noColorView, endsWith('\n$noColorInput'));
    });

    test('padding keeps the outer style with nested parts at start and end',
        () {
      const padded = Style(
        foregroundRgb: RgbColor(0, 0, 255),
        backgroundRgb: RgbColor(40, 40, 40),
        padding: EdgeInsets.all(1),
      );
      final paddedLines = TabsModel(
        tabs: [('One', '${red.render('a')} ${red.render('b')}')],
        styles: const TabsStyles(content: padded),
      ).view().content.split('\n');
      final middle = _parseCells(paddedLines[paddedLines.length - 2]);
      expect(middle.map((c) => c.char).join(), ' a b ');
      for (final idx in [0, 2, 4]) {
        expect(middle[idx].fg, '38;2;0;0;255');
        expect(middle[idx].bg, '48;2;40;40;40');
      }
    });

    test('word wrap with wide characters keeps the outer style', () {
      const wrapped = Style(
        foregroundRgb: RgbColor(0, 0, 255),
        backgroundRgb: RgbColor(40, 40, 40),
        width: 6,
        wordWrap: true,
      );
      final wrapLines = TabsModel(
        tabs: [('One', '${red.render('日本a')} bc')],
        styles: const TabsStyles(content: wrapped),
      ).view().content.split('\n');
      final line1 = _parseCells(wrapLines[wrapLines.length - 2]);
      final line2 = _parseCells(wrapLines.last);
      expect(line1.last.char, ' ');
      expect(line1.last.bg, '48;2;40;40;40');
      expect(line2.first.char, 'b');
      expect(line2.first.fg, '38;2;0;0;255');
      expect(line2.last.bg, '48;2;40;40;40');
    });

    test('style profile overrides defaultProfile', () {
      const darkBlue = Style(
        foregroundRgb: RgbColor(0, 0, 128),
        isBold: true,
        profile: ColorProfile.ansi,
      );
      final ansiView = TabsModel(
        tabs: [('One', 'a ${red.render('b')} c')],
        styles: const TabsStyles(content: darkBlue),
      ).view().content;
      expect(ansiView, contains('b\x1b[0m\x1b[1m\x1b[34m c'));
      expect(ansiView, isNot(contains('38;2;0;0;128')));
    });

    test('underlineSpaces: false keeps spaces un-underlined after a reset', () {
      const noSpaceUnderline = Style(
        foregroundRgb: RgbColor(0, 0, 255),
        isUnderline: true,
        underlineSpaces: false,
      );
      final ulView = TabsModel(
        tabs: [('One', 'a ${red.render('b')}c d')],
        styles: const TabsStyles(content: noSpaceUnderline),
      ).view().content;
      final ulCells = _parseCells(ulView.split('\n').last);
      expect(ulCells.firstWhere((c) => c.char == 'a').underline, isTrue);
      expect(ulCells[1].char, ' ');
      expect(ulCells[1].underline, isFalse);
      expect(ulCells.firstWhere((c) => c.char == 'c').underline, isTrue);
      expect(ulCells.firstWhere((c) => c.char == 'c').fg, '38;2;0;0;255');
      expect(ulCells[4].char, ' ');
      expect(ulCells[4].underline, isFalse);
    });

    test('a coloured border and margin look the same as around plain text', () {
      const framed = Style(
        foregroundRgb: RgbColor(0, 0, 255),
        backgroundRgb: RgbColor(40, 40, 40),
        border: Border.rounded,
        borderForeground: RgbColor(0, 255, 0),
        margin: EdgeInsets.all(1),
        marginBackground: RgbColor(200, 200, 0),
      );
      final framedLines = TabsModel(
        tabs: [('One', 'a ${red.render('b')} c')],
        styles: const TabsStyles(content: framed),
      ).view().content.split('\n');
      final row = _parseCells(framedLines[framedLines.length - 3]);
      // The frame is the one that Style draws around plain text.
      final plain = _parseCells(framed.render('a b c').split('\n')[2]);
      expect(row, hasLength(plain.length));
      for (var x = 0; x < row.length; x++) {
        if (row[x].char != 'b') expect(row[x], plain[x], reason: 'cell $x');
      }
      expect(row.first.bg, '48;2;200;200;0');
      expect(row[1].fg, '38;2;0;255;0');
      expect(row.firstWhere((c) => c.char == 'b').fg, '38;2;255;0;0');
    });

    test('NO_COLOR keeps the text attributes', () {
      Style.defaultProfile = ColorProfile.noColor;
      final view = TabsModel(
        tabs: [('One', 'a ${red.bold().render('b')} c')],
        styles: const TabsStyles(content: outer),
      ).view().content;
      expect(view, contains('b\x1b[0m\x1b[1m c'));
      expect(view, isNot(contains('38;')));
    });
  });

  group('withStyles changes only the styles:', () {
    const marked = Style(isUnderline: true);
    KeyMsg key(String name) => keyPressFor(name);
    T after<T extends Model>(T model, List<String> keys) {
      var next = model as Model;
      for (final name in keys) {
        (next, _) = next.update(key(name));
      }
      return next as T;
    }

    /// [fields] reads everything but the styles.
    void check<M extends Model>(
        M before, M restyled, Object Function(M) fields) {
      expect(fields(restyled), fields(before));
      expect(restyled.view().content, isNot(before.view().content));
      expect(
          stripAnsi(restyled.view().content), stripAnsi(before.view().content));
    }

    test('ListModel', () {
      final list = after(
        ListModel(
          items: const [
            ListItem(title: 'apple', description: 'red'),
            ListItem(title: 'grape'),
            ListItem(title: 'plum'),
          ],
          title: 'Fruit',
          height: 2,
          showStatusBar: false,
          showDescription: false,
          viewOffsetY: 3,
        ),
        ['/', 'p', 'down'],
      );
      expect(list.filterMode, isTrue);
      expect(list.cursor, 1);
      const styles = FullListStyles(selectedTitle: marked);
      final restyled = list.withStyles(styles);
      check(
          list,
          restyled,
          (m) => (
                m.items,
                m.cursor,
                m.title,
                m.height,
                m.filter,
                m.filterMode,
                m.showStatusBar,
                m.showDescription,
                m.viewOffsetY,
              ));
      expect(restyled.styles, same(styles));
      final updated = after(restyled, ['l']);
      expect(updated.filter, 'pl');
      expect(updated.styles, same(styles));
    });

    test('SelectListModel', () {
      final list = after(
          SelectListModel(items: const ['a', 'b'], title: 'T', wrap: true),
          ['down']);
      const styles = ListStyles(selectedItem: marked);
      final restyled = list.withStyles(styles);
      check(list, restyled, (m) => (m.items, m.cursor, m.title, m.wrap));
      final updated = after(restyled, ['down']);
      expect(updated.cursor, 0);
      expect(updated.styles, same(styles));
    });

    test('MultiSelectModel', () {
      final list = after(
          MultiSelectModel(
            items: const [
              MultiSelectItem(label: 'a'),
              MultiSelectItem(label: 'b')
            ],
            title: 'T',
            height: 1,
            showStatusBar: false,
            wrap: true,
          ),
          ['down', 'space']);
      const styles = MultiSelectStyles(selectedItem: marked);
      final restyled = list.withStyles(styles);
      check(
          list,
          restyled,
          (m) =>
              (m.items, m.cursor, m.title, m.height, m.showStatusBar, m.wrap));
      expect(restyled.selectedValues, list.selectedValues);
      expect(restyled.selectedValues, hasLength(1));
      final updated = after(restyled, ['up', 'space']);
      expect(updated.selectedValues, hasLength(2));
      expect(updated.styles, same(styles));
    });

    test('TabsModel', () {
      final tabs =
          after(TabsModel(tabs: const [('One', '1'), ('Two', '2')]), ['right']);
      const styles = TabsStyles(content: marked);
      final restyled = tabs.withStyles(styles);
      check(tabs, restyled, (m) => (m.tabs, m.activeTab));
      expect(restyled.activeTab, 1);
      final updated = after(restyled, ['left']);
      expect(updated.activeTab, 0);
      expect(updated.styles, same(styles));
    });

    test('TreeModel', () {
      final tree = after(
          TreeModel(
            height: 2,
            viewOffsetY: 4,
            root: const TreeNode(label: 'root', children: [
              TreeNode(label: 'open', children: [TreeNode(label: 'leaf')]),
              TreeNode(label: 'last'),
            ]),
          ),
          ['down', 'left', 'down']);
      expect(tree.scrollOffset, 1);
      expect(tree.nodeCount, 3);
      const styles = TreeStyles(selectedLabel: marked);
      final restyled = tree.withStyles(styles);
      check(
          tree,
          restyled,
          (m) => (
                m.root,
                m.cursor,
                m.scrollOffset,
                m.height,
                m.viewOffsetY,
                m.nodeCount
              ));
      final updated = after(restyled, ['up', 'right']);
      expect(updated.nodeCount, 4);
      expect(updated.styles, same(styles));
    });

    test('CursorModel', () {
      final cursor = CursorModel(
          mode: CursorMode.bar, blink: false, focused: false, visible: true);
      const styles = CursorStyles(blurred: marked);
      final restyled = cursor.withStyles(styles);
      check(cursor, restyled, (m) => (m.mode, m.blink, m.visible, m.focused));
      expect(
          CursorModel(visible: false).withStyles(const CursorStyles()).visible,
          isFalse);
      final blinking = CursorModel().withStyles(styles);
      final (ticked, _) = blinking.update(TickMsg(DateTime(2026)));
      expect((ticked as CursorModel).visible, isFalse);
      expect(ticked.styles, same(styles));
    });

    test('SpinnerModel, with its tick chain running', () async {
      final spinner = SpinnerModel(
          id: 'a',
          prefix: '<',
          suffix: '>',
          spinner: const Spinner(['1', '2', '3'], Duration(milliseconds: 1)));
      final (first, cmd) = spinner.update(await spinner.tick()() as Msg);
      final running = first as SpinnerModel;
      final restyled = running.withStyles(const SpinnerStyles(frame: marked));
      check(running, restyled,
          (m) => (m.spinner, m.index, m.prefix, m.suffix, m.id));

      // The tick that was already on its way still moves the spinner, once.
      final pending = await cmd!() as Msg;
      final (second, next) = restyled.update(pending);
      expect((second as SpinnerModel).index, 2);
      expect(second.styles.frame, same(marked));
      expect(next, isNotNull);
      expect(second.update(pending).$2, isNull);
    });

    Mouse mouse(int x, int y, [MouseButton button = MouseButton.left]) =>
        Mouse(x: x, y: y, button: button);

    test('SplitPaneModel, in the middle of a drag', () {
      var split = SplitPaneModel(
        id: 'mine',
        ratio: 0.5,
        minFirst: 3,
        minSecond: 4,
        step: 5,
        rect: const CellRect(0, 0, 20, 3),
      );
      split = split.update(MouseClickMsg(mouse(10, 1))).$1;
      split = split.update(MouseMotionMsg(mouse(12, 1))).$1;
      expect(split.isDragging, isTrue);
      final restyled =
          split.withStyles(const SplitPaneStyles(activeDivider: marked));
      check(
          split,
          restyled,
          (m) => (
                m.id,
                m.ratio,
                m.stacked,
                m.minFirst,
                m.minSecond,
                m.step,
                m.shrink,
                m.grow,
                m.ascii,
                m.rect,
                m.isDragging
              ));

      // The drag goes on, and ends.
      final moved = restyled.update(MouseMotionMsg(mouse(6, 1))).$1;
      expect(moved.ratio, split.update(MouseMotionMsg(mouse(6, 1))).$1.ratio);
      expect(moved.ratio, isNot(split.ratio));
      expect(moved.styles, same(restyled.styles));
      expect(moved.update(MouseReleaseMsg(mouse(6, 1))).$1.isDragging, isFalse);
    });

    test('ScrollbarModel, in the middle of a drag', () {
      var bar = ScrollbarModel(
        total: 100,
        visible: 20,
        offset: 40,
        ascii: true,
        rect: const CellRect(5, 0, 1, 10),
      );
      // Hold the lower cell of the thumb, so the grip matters.
      bar = bar.update(MouseClickMsg(mouse(5, 5))).$1;
      expect(bar.isDragging, isTrue);
      final restyled =
          bar.withStyles(const ScrollbarStyles(activeThumb: marked));
      check(
          bar,
          restyled,
          (m) => (
                m.total,
                m.visible,
                m.offset,
                m.horizontal,
                m.ascii,
                m.rect,
                m.isDragging
              ));

      final drag = MouseMotionMsg(mouse(5, 8));
      final moved = restyled.update(drag).$1;
      expect(moved.offset, bar.update(drag).$1.offset);
      expect(moved.offset, isNot(bar.offset));
      expect(moved.styles, same(restyled.styles));
      expect(moved.update(MouseReleaseMsg(mouse(5, 8))).$1.isDragging, isFalse);
    });

    test('ToastModel, with toasts on show', () async {
      final (sized, _) = ToastModel(
        maxVisible: 2,
        duration: const Duration(milliseconds: 1),
        maxWidth: 12,
        align: Align.left,
        alignVertical: AlignVertical.bottom,
      ).update(WindowSizeMsg(40, 12));
      final (one, expireOne) = sized.show('first');
      final (two, expireTwo) = one.show('second', level: ToastLevel.error);
      const newStyles = ToastStyles(
        info: Style(border: Border.rounded, isUnderline: true),
        error: Style(border: Border.rounded, isUnderline: true),
      );
      final restyled = two.withStyles(newStyles);
      expect(restyled.styles, same(newStyles));
      expect(restyled.view().content, isNot(two.view().content));
      expect(restyled.view().content, contains('\x1b[4m'));
      expect(restyled.toasts, two.toasts);
      expect(restyled.rects, isNotEmpty);
      expect(
        (
          restyled.maxVisible,
          restyled.duration,
          restyled.maxWidth,
          restyled.align,
          restyled.alignVertical,
          restyled.fillScreen
        ),
        (
          two.maxVisible,
          two.duration,
          two.maxWidth,
          two.align,
          two.alignVertical,
          two.fillScreen
        ),
      );
      expect(
        ToastModel(fillScreen: false).withStyles(newStyles).fillScreen,
        isFalse,
      );

      // Other padding or no border updates the layout right away.
      final borderless = two.withStyles(const ToastStyles(
        info: Style(),
        error: Style(),
      ));
      expect(borderless.rects.first.height, 1);
      expect(stripAnsi(borderless.view().content), isNot(contains('╭')));
      final cramped = two.withStyles(const ToastStyles(
        info: Style(border: Border.rounded, padding: EdgeInsets.all(3)),
        error: Style(border: Border.rounded, padding: EdgeInsets.all(3)),
      ));
      expect(cramped.rects.first.height, 1);
      expect(stripAnsi(cramped.view().content), contains('Info: first'));

      // The timers from before the change still remove their own toast.
      final (left, _) = restyled.update(await expireOne!() as Msg);
      expect([for (final t in left.toasts) t.text], ['second']);
      expect(left.styles, same(newStyles));
      final (none, _) = left.update(await expireTwo!() as Msg);
      expect(none.toasts, isEmpty);
    });

    test('one-line toast uses borderForegroundComplete, adaptive and profile',
        () {
      final savedDark = Style.hasDarkBackground;
      Style.hasDarkBackground = true;
      addTearDown(() => Style.hasDarkBackground = savedDark);

      const complete = CompleteColor(
        trueColor: RgbColor(10, 20, 30),
        ansi256: 99,
        ansi: 5,
      );
      final (sized, _) = ToastModel(
        styles: const ToastStyles(
          info: Style(
            border: Border.rounded,
            borderForegroundComplete: complete,
          ),
          error: Style(
            border: Border.rounded,
            adaptiveBorderForeground: AdaptiveColor(
              light: RgbColor(1, 2, 3),
              dark: RgbColor(4, 5, 6),
            ),
            profile: ColorProfile.trueColor,
          ),
        ),
      ).update(WindowSizeMsg(30, 2));
      final (both, _) =
          sized.show('one').$1.show('two', level: ToastLevel.error);

      expect(both.view().content, contains('38;2;10;20;30'));
      Style.defaultProfile = ColorProfile.ansi256;
      expect(both.view().content, contains('38;5;99'));
      // Error toast keeps its own trueColor profile even under ansi256.
      expect(both.view().content, contains('38;2;4;5;6'));
      Style.hasDarkBackground = false;
      expect(both.view().content, contains('38;2;1;2;3'));
      Style.defaultProfile = ColorProfile.ansi;
      expect(both.view().content, contains('\x1b[35m'));
    });

    group('ModalModel', () {
      const box = Style(
          border: Border.rounded,
          borderForeground: RgbColor(1, 2, 3),
          padding: EdgeInsets.symmetric(horizontal: 1));
      const styles = ModalStyles(box: box);
      final screen = newView(List.filled(12, '.' * 50).join('\n'));
      final dialog = DialogModel(
          text: 'Go?', buttons: const [('Yes', 'yes'), ('No', 'no')]);

      test('opened after a change: the right place, and the mouse', () {
        final (sized, _) = ModalModel(dim: false, passKeys: const {'f1'})
            .update(WindowSizeMsg(50, 12));
        final restyled = sized.withStyles(styles);
        expect((restyled.dim, restyled.fillScreen, restyled.passKeys),
            (sized.dim, sized.fillScreen, sized.passKeys));
        final (open, _) = restyled.open(dialog);
        expect(open.rect, sized.open(dialog).$1.rect);
        expect(open.rect, isNotNull);
        expect(open.over(screen).content, contains('38;2;1;2;3'));

        // A click on "No", without a new WindowSizeMsg.
        final content = open.contentRect!;
        final line = stripAnsi(dialog.view().content).split('\n').last;
        final (closed, cmd) = open.update(MouseClickMsg(
            mouse(content.x + line.indexOf('No'), content.bottom - 1)));
        expect(closed.isOpen, isFalse);
        expect(cmd, isNotNull);
      });

      test('changed while open: the content and its state stay', () {
        final (sized, _) = ModalModel().update(WindowSizeMsg(50, 12));
        final (opened, _) = sized.open(dialog, id: 'ask', title: 'Title');
        final (moved, _) = opened.update(key('right'));
        final restyled = moved.withStyles(styles);
        expect(restyled.isOpen, isTrue);
        expect(restyled.id, 'ask');
        expect(restyled.child, same(moved.child));
        expect((restyled.child! as DialogModel).focused, 1);
        expect(restyled.rect, moved.rect);
        expect(stripAnsi(restyled.over(screen).content),
            stripAnsi(moved.over(screen).content));
        expect(restyled.over(screen).content, contains('38;2;1;2;3'));
      });

      test('changed by the key that closes it: its release stays captured', () {
        final (sized, _) = ModalModel().update(WindowSizeMsg(50, 12));
        final (closed, _) = sized.open(dialog).$1.update(key('enter'));
        final release = KeyReleaseMsg(key('enter').keyEvent);
        expect(closed.captures(release), isTrue);
        final restyled = closed.withStyles(styles);
        expect(restyled.captures(release), isTrue);
        // Clearing the closing key keeps the new styles.
        expect(restyled.update(release).$1.styles, same(styles));
      });

      test('changed while open: another padding or no border resizes content',
          () {
        final (sized, _) = ModalModel().update(WindowSizeMsg(24, 8));
        final tallDialog = DialogModel(
          title: 'Title',
          text: 'one two three four five six seven eight',
          buttons: const [('Yes', 'yes'), ('No', 'no')],
        );
        final (opened, _) = sized.open(tallDialog);
        final smallScreen = newView(List.filled(8, '.' * 24).join('\n'));

        // More padding leaves only 2 rows inside: the dialog must reflow so
        // its buttons stay visible and clickable.
        final padded = opened.withStyles(const ModalStyles(
          box: Style(border: Border.rounded, padding: EdgeInsets.all(2)),
        ));
        final paddedView = stripAnsi(padded.over(smallScreen).content);
        expect(paddedView, contains('[ Yes ]'));
        expect(paddedView, contains('No'));
        final rows = paddedView.split('\n');
        final noY = rows.indexWhere((r) => r.contains('No'));
        final noX = rows[noY].indexOf('No');
        expect(
            padded.update(MouseClickMsg(mouse(noX, noY))).$1.isOpen, isFalse);

        // Removing the border and padding gives the dialog all 24x8 cells.
        final unbordered = padded.withStyles(const ModalStyles(box: Style()));
        expect(unbordered.rect, unbordered.contentRect);
        final fullView = stripAnsi(unbordered.over(smallScreen).content);
        expect(fullView, contains('one two three four'));
        expect(fullView, contains('[ Yes ]'));
        expect(fullView, isNot(contains('╭')));
        final fullRows = fullView.split('\n');
        final fullNoY = fullRows.indexWhere((r) => r.contains('No'));
        final fullNoX = fullRows[fullNoY].indexOf('No');
        expect(
          unbordered.update(MouseClickMsg(mouse(fullNoX, fullNoY))).$1.isOpen,
          isFalse,
        );
      });
    });

    test('a palette command changes the theme while it closes the modal',
        () async {
      final t = TuiTester(_PaletteApp(),
          width: 60, height: 16, profile: ColorProfile.trueColor);
      addTearDown(t.dispose);
      await t.press('ctrl+k');
      await t.type('light');
      expect((t.model! as _PaletteApp).modal.isOpen, isTrue);
      final before = (t.model! as _PaletteApp).modal.rect;
      await t.press('enter');
      await t.waitFor((screen) => screen.contains('closed: github-light'));
      var app = t.model! as _PaletteApp;
      expect(app.modal.isOpen, isFalse);
      expect(app.theme, same(Theme.githubLight));

      await t.press('ctrl+k');
      app = t.model! as _PaletteApp;
      expect(app.modal.isOpen, isTrue);
      expect(app.modal.rect!.width, before!.width);
      expect(app.modal.rect!.x, before.x);
      // The border and the prompt have the accent of the new theme.
      expect(t.styledScreen, contains('38;2;5;80;174m╭'));
      expect(t.styledScreen, contains('38;2;5;80;174m>'));
      expect(t.styledScreen, isNot(contains('38;2;203;166;247')));
    });

    test('ProgressModel', () {
      final bar = ProgressModel(
          fraction: 0.5,
          width: 8,
          label: 'Job',
          colors: const [RgbColor(1, 2, 3), RgbColor(4, 5, 6)],
          scaleGradient: true);
      final restyled = bar.withStyles(const ProgressStyles(label: marked));
      check(bar, restyled,
          (m) => (m.fraction, m.width, m.label, m.scaleGradient));
      expect(restyled.colors, bar.colors);
      RgbColor builder(double total, double current) => const RgbColor(0, 0, 0);
      expect(
          ProgressModel(fraction: 1, colorBuilder: builder)
              .withStyles(const ProgressStyles())
              .colorBuilder,
          same(builder));
    });

    test('HelpModel', () {
      final help = HelpModel(
          entries: const [(key: 'q', description: 'quit')],
          title: 'Keys',
          showBorder: true);
      check(help, help.withStyles(const HelpStyles(key: marked)),
          (m) => (m.entries, m.title, m.showBorder));
    });

    test('charts', () {
      const styles = ChartStyles(series: [marked], value: marked);
      String format(double value) => '${value.round()}!';
      check(
          SparklineModel(
              values: const [1, 5, 3],
              width: 9,
              height: 2,
              min: 0,
              max: 9,
              glyphs: ChartGlyphs.ascii),
          SparklineModel(
                  values: const [1, 5, 3],
                  width: 9,
                  height: 2,
                  min: 0,
                  max: 9,
                  glyphs: ChartGlyphs.ascii)
              .withStyles(styles),
          (m) => (m.values, m.width, m.height, m.min, m.max, m.glyphs));
      expect(
          SparklineModel(values: const [1], style: marked)
              .withStyles(styles)
              .style,
          same(marked));

      final bars = BarChartModel(
          bars: const [ChartBar('a', 2), ChartBar('b', 4)],
          width: 20,
          height: 6,
          direction: BarChartDirection.vertical,
          min: 0,
          max: 5,
          showValues: false,
          formatValue: format,
          emptyText: 'none',
          glyphs: ChartGlyphs.ascii);
      check(
          bars,
          bars.withStyles(styles),
          (m) => (
                m.bars,
                m.width,
                m.height,
                m.direction,
                m.min,
                m.max,
                m.showValues,
                m.formatValue,
                m.emptyText,
                m.glyphs
              ));

      final lines = LineChartModel(
          series: const [
            ChartSeries('a', [1, 2, 3])
          ],
          width: 30,
          height: 7,
          min: 0,
          max: 5,
          xLabels: const ['x', 'y'],
          formatValue: format,
          showLegend: false,
          emptyText: 'none',
          glyphs: ChartGlyphs.ascii);
      check(
          lines,
          lines.withStyles(styles),
          (m) => (
                m.series,
                m.width,
                m.height,
                m.min,
                m.max,
                m.xLabels,
                m.formatValue,
                m.showLegend,
                m.emptyText,
                m.glyphs
              ));
    });
  });

  group('table alignment and edge cases:', () {
    test('wide characters truncated to odd or width-1 columns stay aligned',
        () {
      for (final width in [5, 1]) {
        final lines = TableModel(
          columns: [
            TableColumn(title: '日本語', width: width),
            const TableColumn(title: 'V', width: 2),
          ],
          rows: const [
            ['日本語', '1'],
            ['abcde', '2'],
            ['日', '3'],
          ],
        ).view().content.split('\n').map(stripAnsi).toList();
        final expectedWidth = 2 + width + 3 + 2;
        final expectedSepCol = 2 + width + 1;
        for (final (i, line) in lines.indexed) {
          expect(getWidth(line), expectedWidth, reason: 'width=$width row=$i');
          final marker = i == 1 ? '┼' : '│';
          final before = line.split(marker).first;
          expect(getWidth(before), expectedSepCol,
              reason: 'width=$width row=$i');
        }
      }
    });

    test('empty rows, short rows, no columns and tiny sizes render cleanly',
        () {
      const sep = Style(foregroundRgb: RgbColor(10, 20, 30));
      const styles = TableStyles(separator: sep);

      final emptyRows = TableModel(
        columns: const [
          TableColumn(title: 'A', width: 3),
          TableColumn(title: 'B', width: 2),
        ],
        rows: const [],
        styles: styles,
      ).view().content;
      expect(emptyRows, contains('\x1b[38;2;10;20;30m │ \x1b[0m'));

      final shortRow = TableModel(
        columns: const [
          TableColumn(title: 'A', width: 3),
          TableColumn(title: 'B', width: 2),
        ],
        rows: const [[]],
        styles: styles,
      ).view().content.split('\n').map(stripAnsi).toList();
      expect(getWidth(shortRow[0]), getWidth(shortRow[2]));
      expect(shortRow[0].indexOf('│'), shortRow[2].indexOf('│'));

      final noCols = TableModel(
        columns: const [],
        rows: const [
          ['x']
        ],
        styles: styles,
      ).view().content;
      expect(stripAnsi(noCols), isNot(contains('│')));

      final zeroWidth = TableModel(
        columns: const [
          TableColumn(title: 'A', width: 0),
          TableColumn(title: 'B', width: 0),
        ],
        rows: const [
          ['x', 'y']
        ],
        styles: styles,
      ).view().content.split('\n').map(stripAnsi).toList();
      expect(zeroWidth[0].indexOf('│'), zeroWidth[1].indexOf('┼'));
      expect(zeroWidth[0].indexOf('│'), zeroWidth[2].indexOf('│'));

      final zeroHeight = TableModel(
        columns: const [TableColumn(title: 'A', width: 2)],
        rows: const [
          ['x']
        ],
        height: 0,
        styles: styles,
      ).view().content;
      expect(stripAnsi(zeroHeight), isNot(contains('x')));
    });
  });
}

typedef _Cell = ({
  String char,
  String? fg,
  String? bg,
  bool bold,
  bool underline,
  String? link,
});

/// Parses a single terminal line into characters with their active SGR and
/// OSC 8 hyperlink state.
List<_Cell> _parseCells(String line) {
  final cells = <_Cell>[];
  String? fg, bg, link;
  var bold = false, underline = false;
  final pattern = RegExp(
    r'\x1b\[([\d;:]*)m|\x1b\]8;[^;\x07\x1b]*;([^\x07\x1b]*)(?:\x1b\\|\x07)|([^\n])',
    unicode: true,
  );
  for (final match in pattern.allMatches(line)) {
    final sgr = match[1];
    if (sgr != null) {
      final parts = sgr.isEmpty ? const ['0'] : sgr.split(';');
      for (var i = 0; i < parts.length; i++) {
        final code = parts[i].isEmpty ? 0 : int.tryParse(parts[i]);
        if (code == null) continue;
        if ((code == 38 || code == 48) && i + 1 < parts.length) {
          final mode = int.tryParse(parts[i + 1]);
          final len = mode == 2 ? 5 : (mode == 5 ? 3 : 2);
          final value =
              parts.sublist(i, (i + len).clamp(i, parts.length)).join(';');
          if (code == 38) {
            fg = value;
          } else {
            bg = value;
          }
          i += len - 1;
          continue;
        }
        if (code == 0) {
          fg = null;
          bg = null;
          bold = false;
          underline = false;
        } else if (code == 1) {
          bold = true;
        } else if (code == 4) {
          underline = true;
        } else if (code == 24) {
          underline = false;
        } else if (code == 39) {
          fg = null;
        } else if (code == 49) {
          bg = null;
        } else if ((code >= 30 && code <= 37) || (code >= 90 && code <= 97)) {
          fg = '$code';
        } else if ((code >= 40 && code <= 47) || (code >= 100 && code <= 107)) {
          bg = '$code';
        }
      }
      continue;
    }
    final uri = match[2];
    if (uri != null) {
      link = uri.isEmpty ? null : uri;
      continue;
    }
    cells.add((
      char: match[3]!,
      fg: fg,
      bg: bg,
      bold: bold,
      underline: underline,
      link: link,
    ));
  }
  return cells;
}

/// Opens a palette of themes, and changes the theme in the same update that
/// closes the modal.
final class _PaletteApp extends Model {
  _PaletteApp({
    this.theme = Theme.catppuccin,
    ModalModel? modal,
    this.status = '',
  }) : modal = modal ?? ModalModel(styles: theme.modalStyles);

  final Theme theme;
  final ModalModel modal;
  final String status;

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is ModalClosedMsg) {
      final chosen = msg.value! as PaletteCommand<Theme>;
      return (
        _PaletteApp(
            theme: theme,
            modal: modal,
            status: 'closed: ${chosen.value!.name}'),
        null
      );
    }
    if (msg is KeyMsg && msg.key == 'ctrl+k' && !modal.isOpen) {
      final (opened, cmd) = modal.open(CommandPaletteModel<Theme>(
        styles: theme.commandPaletteStyles,
        commands: [
          for (final theme in Theme.builtIn)
            PaletteCommand(theme.name, value: theme),
        ],
      ));
      return (_PaletteApp(theme: theme, modal: opened, status: status), cmd);
    }
    final child = modal.child;
    final (next, cmd) = modal.update(msg);
    if (modal.isOpen && !next.isOpen && child is CommandPaletteModel<Theme>) {
      final (done, _) = child.update(msg);
      final to = done.outcome!.value!;
      return (
        _PaletteApp(
            theme: to, modal: next.withStyles(to.modalStyles), status: status),
        cmd
      );
    }
    return (_PaletteApp(theme: theme, modal: next, status: status), cmd);
  }

  @override
  View view() => modal.over(newView(status));
}
