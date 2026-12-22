// Tests for CommandPaletteModel.
import 'dart:async';

import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/testing.dart';
import 'package:test/test.dart';

import '../example/command_palette.dart' show GitAction, GitModel;

typedef Palette = CommandPaletteModel<int>;
typedef Command = PaletteCommand<int>;

Palette press(Palette palette, List<String> keys) =>
    keys.fold(palette, (palette, key) => palette.update(keyPressFor(key)).$1);

Palette type(Palette palette, String text) =>
    press(palette, [for (final c in text.split('')) c == ' ' ? 'space' : c]);

Palette sized(Palette palette, int width, int height) =>
    palette.update(WindowSizeMsg(width, height)).$1;

Palette of(List<String> titles) =>
    Palette(commands: [for (final title in titles) Command(title)]);

List<String> titles(Palette palette) =>
    [for (final command in palette.results) command.title];

List<String> screen(Palette palette) =>
    plainScreen(palette.view().content).split('\n');

/// The rows of the list, below the query and the rule.
List<String> list(Palette palette) => screen(palette).skip(2).toList();

void expectSize(Palette palette, int width, int height) {
  final rows = palette.view().content.split('\n');
  expect(rows.length, lessThanOrEqualTo(height));
  expect({for (final row in rows) getWidth(row)}, {width});
}

/// Runs [cmd] and the commands it batches; returns the messages.
Future<List<Msg>> run(Cmd? cmd) async {
  final msg = await cmd?.call();
  if (msg is BatchMsg) return [for (final c in msg.cmds) ...await run(c)];
  if (msg is SequenceMsg) return [for (final c in msg.cmds) ...await run(c)];
  return [if (msg != null) msg];
}

final class Note extends Msg {
  Note(this.text);
  final String text;
}

/// An app with one command in its palette. Logs what reaches it.
final class PaletteApp extends Model {
  PaletteApp(this.cmd);
  final Cmd cmd;
  final List<String> log = [];
  ModalModel modal = ModalModel();

  @override
  (Model, Cmd?) update(Msg msg) {
    final captured = modal.captures(msg);
    final (next, modalCmd) = modal.update(msg);
    modal = next;
    if (captured) return (this, modalCmd);
    switch (msg) {
      case KeyPressMsg(key: 'ctrl+k'):
        final (opened, openCmd) = modal
            .open(Palette(commands: [Command('Run', cmd: cmd)]), id: 'palette');
        modal = opened;
        return (this, batch([modalCmd, openCmd]));
      case KeyPressMsg(:final key):
        log.add('key $key');
      case ModalClosedMsg(:final value):
        log.add('closed ${value is Command ? value.title : value}');
      case Note(:final text):
        log.add(text);
        if (text == 'ask') {
          final (opened, openCmd) = modal.open(DialogModel.confirm('Sure?'));
          modal = opened;
          return (this, batch([modalCmd, openCmd]));
        }
        if (text.startsWith('tick ') && text != 'tick 0') {
          final left = int.parse(text.substring(5)) - 1;
          return (
            this,
            batch([modalCmd, tick(Duration.zero, (_) => Note('tick $left'))]),
          );
        }
    }
    return (this, modalCmd);
  }

  @override
  View view() => modal.over(newView('app'));
}

const editor = [
  Command('New File', group: 'File'),
  Command('New Window', group: 'File'),
  Command('Open File...', group: 'File'),
  Command('Open Folder...', group: 'File'),
  Command('Save', group: 'File'),
  Command('Save As...', group: 'File'),
  Command('Save All', group: 'File'),
  Command('Close Editor', group: 'View'),
  Command('Close All Editors', group: 'View'),
  Command('Close Window', group: 'View'),
  Command('Undo'),
  Command('Copy'),
  Command('Find'),
  Command('Find in Files'),
  Command('Replace in Files'),
  Command('Toggle Line Comment'),
  Command('Toggle Block Comment'),
  Command('Go to File...'),
  Command('Go to Line/Column...'),
  Command('Go to Symbol in Editor...'),
  Command('Go to Definition'),
  Command('Format Document'),
  Command('Rename Symbol'),
  Command('New Terminal'),
  Command('Split Terminal'),
  Command('Toggle Terminal'),
  Command('Toggle Word Wrap'),
  Command('Toggle Full Screen'),
  Command('Zoom In'),
  Command('Zoom Out'),
  Command('Reset Zoom'),
  Command('Color Theme', keywords: ['dark mode', 'light']),
  Command('File Icon Theme'),
  Command('Open Settings', keywords: ['preferences']),
  Command('Git: Commit'),
  Command('Git: Commit All'),
  Command('Git: Push'),
  Command('Git: Stash'),
  Command('Git: Undo Last Commit'),
  Command('Developer: Reload Window'),
  Command('Export Image to...'),
  Command('Quit', keywords: ['exit']),
];

void main() {
  final savedProfile = Style.defaultProfile;
  setUp(() => Style.defaultProfile = ColorProfile.trueColor);
  tearDown(() => Style.defaultProfile = savedProfile);

  group('search', () {
    // What an editor user types, and the first results they should get.
    const expected = {
      // A prefix, and the shorter title first.
      'save': ['Save', 'Save All', 'Save As...'],
      'zo': ['Zoom In', 'Zoom Out', 'Reset Zoom'],
      'undo': ['Undo', 'Git: Undo Last Commit'],
      // A run before the first letters of words.
      'co': ['Copy', 'Color Theme', 'Git: Commit'],
      // The first letters of words.
      'nf': ['New File'],
      'of': ['Open File...', 'Open Folder...', 'Go to File...'],
      'gtl': ['Go to Line/Column...'],
      'gcm': ['Git: Commit', 'Git: Commit All'],
      'fif': ['Find in Files'],
      'fd': ['Format Document', 'Find'],
      'tt': ['Toggle Terminal'],
      'rw': ['Developer: Reload Window'],
      // The start of a word.
      'term': ['New Terminal', 'Split Terminal', 'Toggle Terminal'],
      'commit': ['Git: Commit', 'Git: Commit All', 'Git: Undo Last Commit'],
      // More words, in any order.
      'git com': ['Git: Commit', 'Git: Commit All'],
      'com git': ['Git: Commit', 'Git: Commit All'],
      'window new': ['New Window'],
      'close ed': ['Close Editor', 'Close All Editors'],
      // Keywords: exact ones beat scattered letters (EXport Image To).
      'exit': ['Quit', 'Export Image to...'],
      'dark': ['Color Theme'],
      'mode': ['Color Theme'],
      'pref': ['Open Settings'],
      // The group finds its commands, after titles with the word.
      'file': ['File Icon Theme', 'New File', 'Open File...'],
      'view close': ['Close Editor', 'Close Window', 'Close All Editors'],
    };
    for (final MapEntry(key: query, value: first) in expected.entries) {
      test('"$query" gives ${first.join(', ')}', () {
        final found = titles(type(Palette(commands: editor), query));
        expect(found.take(first.length), first);
      });
    }

    test('every word must match', () {
      final palette = Palette(commands: editor);
      expect(titles(type(palette, 'git zzz')), isEmpty);
      expect(titles(type(palette, '   ')), hasLength(editor.length));
      // The end of a keyword is not enough.
      expect(titles(type(palette, 'references')), isEmpty);
    });

    test('ties keep the order of the app', () {
      final many = [for (var i = 10; i < 90; i++) 'Tab $i'];
      expect(titles(type(of(many), 'tab')), many);
      expect(titles(type(of(many.reversed.toList()), 'tab')), many.reversed);
    });

    test('accents, wide text and emoji', () {
      final palette = of(['Café öffnen', '日本語を選ぶ', '🚀 Deploy']);
      expect(titles(type(palette, 'cafe off')), ['Café öffnen']);
      expect(titles(type(palette, '本選')), ['日本語を選ぶ']);
      expect(titles(palette.update(PasteMsg('🚀')).$1), ['🚀 Deploy']);
    });

    test('ANSI codes in groups and keywords do not affect search', () {
      final palette = Palette(commands: const [
        Command('Commit', group: '\x1b[31mgit\x1b[0m'),
        Command('Quit', keywords: ['\x1b[32mexit\x1b[0m']),
      ]);
      expect(titles(type(palette, 'git')), ['Commit']);
      expect(titles(type(palette, 'exit')), ['Quit']);
      expect(titles(type(palette, '31m')), isEmpty);
      expect(titles(type(palette, '32m')), isEmpty);
    });

    test('a changed query selects the best result again', () {
      var palette = press(Palette(commands: editor), ['down', 'down']);
      palette = type(palette, 'close');
      expect(palette.selected!.title, 'Close Editor');
      palette = press(palette, ['down']);
      expect(palette.selected!.title, 'Close Window');
      // Moving the cursor does not change the query, nor the selection.
      palette = press(palette, ['home', 'right']);
      expect(palette.selected!.title, 'Close Window');
      palette = press(palette, ['end', 'space', 'a']);
      expect(palette.selected!.title, 'Close All Editors');
    });
  });

  group('list', () {
    test('groups keep the order of the app', () {
      final palette = Palette(commands: const [
        Command('b1', group: 'B'),
        Command('a1', group: 'A'),
        Command('none'),
        Command('b2', group: 'B'),
      ]);
      expect(list(palette), ['B', '› b1', '  b2', 'A', '  a1', '', '  none']);
      expect(titles(palette), ['b1', 'b2', 'a1', 'none']);
    });

    test('suggested commands come first and once', () {
      final palette = Palette(
        commands: const [
          Command('one', group: 'G', value: 1),
          Command('two', group: 'G', value: 2, enabled: false),
          Command('three', group: 'G', value: 3),
        ],
        // From an earlier palette: an old state, one that is gone, a repeat.
        suggested: const [
          Command('three', group: 'G'),
          Command('two', group: 'G'),
          Command('gone', group: 'G'),
          Command('three', group: 'G'),
        ],
        suggestedTitle: 'Recent',
      );
      expect(list(palette), ['Recent', '› three', '  two', 'G', '  one']);
      expect(palette.selected!.value, 3);
      expect(press(palette, ['down']).selected!.value, 1);
      // A query ranks them like the others.
      expect(titles(type(palette, 'o')), ['one', 'two']);
    });

    test('no result: a clear line, and enter does nothing', () {
      for (final palette in [
        type(Palette(commands: editor), 'zzz'),
        Palette(commands: const []),
      ]) {
        expect(list(palette).first, '  No matching commands');
        expect(palette.selected, isNull);
        final (next, cmd) = palette.update(keyPressFor('enter'));
        expect((next.outcome, cmd), (null, null));
        for (final key in ['up', 'down', 'pgup', 'pgdown', 'ctrl+end']) {
          expect(press(palette, [key]).selected, isNull);
        }
        palette
          ..update(
              MouseClickMsg(const Mouse(x: 3, y: 2, button: MouseButton.left)))
          ..update(MouseWheelMsg(
              const Mouse(x: 3, y: 2, button: MouseButton.wheelDown)));
      }
    });

    test('the height stays the same while results come and go', () {
      final palette = sized(Palette(commands: editor), 80, 24);
      final height = screen(palette).length;
      expect(height, 12);
      for (final query in ['s', 'save', 'zzz']) {
        expect(screen(type(palette, query)), hasLength(height));
      }
      // And it is no larger than a short list needs.
      expect(screen(of(['one', 'two'])), hasLength(4));
    });

    test('scrolls, keeps the selection on show, and shows the headings', () {
      for (final (w, h) in [(60, 20), (16, 4), (30, 7), (10, 2)]) {
        var palette = sized(Palette(commands: editor), w, h);
        for (final key in [
          for (var i = 0; i < editor.length; i++) 'down',
          'pgup', 'pgup', 'ctrl+n', 'ctrl+p', 'pgdown', 'ctrl+home', //
          'ctrl+end', 'ctrl+home',
        ]) {
          palette = press(palette, [key]);
          expect(
              screen(palette).where((row) => row.startsWith('›')), hasLength(1),
              reason: '$key at $w x $h');
          expectSize(palette, w, h);
        }
        expect(palette.selected!.title, 'New File');
        if (h > 2) expect(screen(palette), contains('File'));
      }
    });

    test('a smaller terminal keeps the selection on show', () {
      var palette = sized(Palette(commands: editor), 80, 24);
      palette = press(palette, [for (var i = 0; i < 8; i++) 'down']);
      final selected = palette.selected;
      palette = sized(palette, 18, 4);
      expect(palette.selected, same(selected));
      expect(screen(palette).where((row) => row.startsWith('›')), hasLength(1));
      // A size of nothing is ignored.
      expect(palette.update(WindowSizeMsg(0, 0)).$1, same(palette));
    });

    test('the selection skips disabled commands, which can be seen', () {
      final palette = sized(
        Palette(commands: [
          for (var i = 0; i < 9; i++) Command('c$i', enabled: i == 2 || i == 6),
        ]),
        20,
        4,
      );
      expect(palette.selected!.title, 'c2');
      expect(screen(palette).skip(1), ['  c0', '  c1', '› c2']);
      final last = press(palette, ['down']);
      expect(last.selected!.title, 'c6');
      expect(screen(last).skip(1), ['› c6', '  c7', '  c8']);
      expect(press(last, ['down']).selected!.title, 'c6');
      expect(press(last, ['up']).selected!.title, 'c2');
      expect(press(palette, ['pgdown']).selected!.title, 'c6');

      var none = sized(
          Palette(commands: [
            for (var i = 0; i < 9; i++) Command('c$i', enabled: false),
          ]),
          20,
          4);
      none = press(none, ['down', 'enter']);
      expect(none.outcome, isNull);
      expect(screen(none).skip(1), ['  c1', '  c2', '  c3']);
      expect(screen(press(none, ['ctrl+end'])).last, '  c8');
    });

    test('initial view scrolls to the first enabled row before resize', () {
      final manyDisabled = Palette(
        commands: [
          for (var i = 0; i < 12; i++) Command('d$i', enabled: false),
          const Command('enabled'),
        ],
        maxRows: 5,
      );
      expect(manyDisabled.selected!.title, 'enabled');
      expect(
          list(manyDisabled), ['  d8', '  d9', '  d10', '  d11', '› enabled']);

      final oneRow = Palette(
        commands: const [Command('Commit', group: 'Git')],
        maxRows: 1,
      );
      expect(list(oneRow), ['› Commit']);
    });
  });

  group('rows', () {
    test('a long title is cut and the key hint stays', () {
      final palette = sized(
        Palette(commands: const [
          Command('A very long title that does not fit', keyHint: 'ctrl+s'),
          Command('日本語日本語日本語', keyHint: 'f1'),
          Command('Hint', keyHint: 'ctrl+alt+shift+f12'),
        ]),
        20,
        6,
      );
      expect(list(palette), [
        '› A very lon… ctrl+s',
        '  日本語日本語日… f1',
        '  Hint',
      ]);
      expectSize(palette, 20, 6);
    });

    test('never larger than its space, whatever is in it', () {
      const nasty = [
        Command('\x1b[31mred\x1b[0m\nnext\tline',
            keyHint: '⌘⇧P', group: 'G\n', description: 'two\nlines'),
        Command('👩‍👩‍👧 family e\u0301', keyHint: '日本', group: '日本語'),
        Command('', group: 'empty'),
      ];
      for (final w in [1, 2, 3, 5, 8, 13, 21, 80]) {
        for (final h in [1, 2, 3, 6, 10, 30]) {
          for (final query in ['', 'e', 'red', 'q' * 30]) {
            final palette = type(
                sized(
                    Palette(
                        commands: nasty, width: 40, suggested: [nasty.last]),
                    w,
                    h),
                query);
            expectSize(palette, w.clamp(1, 40), h);
            final cursor = palette.view().cursor!;
            expect(cursor.x, inInclusiveRange(0, w.clamp(1, 40) - 1),
                reason: '$w x $h');
          }
        }
      }
      expect(stripAnsi(Palette(commands: nasty).view().content),
          contains('red next line'));
    });

    test('noResults strips ANSI escapes and control characters', () {
      final palette = sized(
        Palette(
          commands: const [],
          noResults: '\x1b[31mNo\x1b[2J\tmatches\nhere\r\x00\x9b31m!',
          width: 24,
        ),
        12,
        6,
      );
      final content = palette.view().content;
      expectSize(palette, 12, 6);
      expect(content, isNot(contains('\x1b[2J')));
      expect(content, isNot(contains('\x1b[31m')));
      expect(stripAnsi(content),
          isNot(matches(RegExp(r'[\x00-\x09\x0b-\x1f\x7f-\x9f]'))));
    });

    test('matches are underlined, also without colour', () {
      Style.defaultProfile = ColorProfile.noColor;
      final palette = type(of(['Git: Commit', 'Compare']), 'com');
      final rows = palette.view().content.split('\n');
      // The underlined text of a row.
      String underlined(String row) {
        final out = StringBuffer();
        var on = false;
        for (final m
            in RegExp(r'\x1b\[([0-9;]*)m|([^\x1b]+)').allMatches(row)) {
          if (m[2] case final text?) {
            if (on) out.write(text);
          } else {
            on = m[1]!.split(';').contains('4');
          }
        }
        return out.toString();
      }

      expect(rows[2], startsWith('\x1b[1m› '));
      expect(underlined(rows[2]), 'Com');
      expect(underlined(rows[3]), 'Com');
      expect(palette.view().content, isNot(contains('38;')));
      expect(palette.view().content, isNot(contains('48;')));
      // A keyword match marks nothing in the title.
      final keyword = type(Palette(commands: editor), 'exit');
      expect(underlined(keyword.view().content.split('\n')[2]), isEmpty);
    });

    test('a long query keeps its cursor in view', () {
      var palette = sized(of(['x']), 12, 4);
      palette = type(palette, 'abcdefghijklmnop');
      expect(screen(palette).first, '> hijklmnop');
      expect(palette.view().cursor!.x, 11);
      palette = press(palette, ['home']);
      expect(screen(palette).first, '> abcdefghij');
      expect(palette.view().cursor!.x, 2);

      // Wide characters on even widths (including default 60) must still leave
      // a column inside 0..width-1 so ModalModel keeps the cursor visible.
      for (final (w, query) in [
        (4, '日'),
        (10, '日本語日本語'),
        (12, '👩‍👩‍👧' * 8),
        (60, '日' * 29),
      ]) {
        var wide =
            sized(Palette(commands: const [Command('x')], width: w), w, 6);
        wide = wide.update(PasteMsg(query)).$1;
        for (final step in ['end', 'left', 'home', 'right']) {
          if (step != 'end') wide = press(wide, [step]);
          expectSize(wide, w, 6);
          final cursor = wide.view().cursor!;
          expect(cursor.x, inInclusiveRange(0, w - 1), reason: '$w $step');
          final modal =
              ModalModel().update(WindowSizeMsg(w + 10, 12)).$1.open(wide).$1;
          expect(modal.over(newView(' ' * (w + 10))).cursor, isNotNull,
              reason: 'modal cursor at $w $step');
        }
      }
      // Mid-query cursor on a wide character keeps that character on screen.
      var mid = sized(of(['x']), 10, 4).update(PasteMsg('日本語日本語')).$1;
      mid = press(mid, ['left']);
      expect(screen(mid).first, '> 語日本語');
      expect(mid.view().cursor!.x, 8);
    });

    test('describes the selected command when there is room', () {
      final palette = Palette(commands: const [
        Command('one', description: 'The first'),
        Command('two'),
      ]);
      expect(screen(sized(palette, 40, 12)).last, '  The first');
      // It goes first, then the rule, then rows of the list.
      expect(screen(sized(palette, 40, 6)), [
        '> Type a command',
        '${'─' * 36} 2/2',
        '› one', '  two', '', '  The first', //
      ]);
      expect(screen(sized(palette, 40, 5)), hasLength(4));
      expect(screen(sized(palette, 40, 3)),
          ['> Type a command', '› one', '  two']);
      expect(screen(sized(palette, 40, 2)), ['> Type a command', '› one']);
      expect(screen(press(sized(palette, 40, 12), ['down'])).last, '');
    });
  });

  test('forBinding takes the key from the KeyMap', () {
    const binding = KeyBinding(
      keys: ['ctrl+s'],
      help: (key: '^S', description: 'save'),
      enabled: false,
    );
    final plain = Command.forBinding(binding, value: 1);
    expect((plain.title, plain.keyHint, plain.enabled), ('save', '^S', false));
    final named = Command.forBinding(binding, title: 'Save', enabled: true);
    expect((named.title, named.enabled), ('Save', true));
  });

  test('styles have a dark and a light set', () {
    expect(CommandPaletteStyles.defaults,
        same(CommandPaletteStyles.forDarkBackground(true)));
    expect(CommandPaletteStyles.forBackground(0xffffff),
        same(CommandPaletteStyles.light));
  });

  group('in a modal', () {
    final palette = Palette(commands: [
      const Command('Value', value: 7, keywords: ['number']),
      Command('Command', cmd: () => PrintLineMsg('ran')),
      const Command('Off', enabled: false, value: 9),
    ]);
    ModalModel open(Palette palette, [int w = 80, int h = 24]) => ModalModel()
        .update(WindowSizeMsg(w, h))
        .$1
        .open(palette, id: 'palette')
        .$1;

    test('enter closes it and sends the command', () async {
      final (closed, cmd) = open(palette).update(keyPressFor('enter'));
      expect(closed.isOpen, isFalse);
      final msg = (await run(cmd)).single as ModalClosedMsg;
      expect(msg.id, 'palette');
      expect(msg.value,
          isA<PaletteCommand<int>>().having((c) => c.value, 'value', 7));
    });

    test('a Cmd runs, and the app also hears which command it was', () async {
      final (modal, _) = open(palette).update(keyPressFor('down'));
      final (closed, cmd) = modal.update(keyPressFor('enter'));
      expect(closed.isOpen, isFalse);
      final [closedMsg, ran] = await run(cmd);
      expect((ran as PrintLineMsg).messageBody, 'ran');
      expect(
          (closedMsg as ModalClosedMsg).value,
          isA<PaletteCommand<int>>()
              .having((c) => c.title, 'title', 'Command'));
    });

    test('esc closes it without a value', () async {
      final (closed, cmd) = open(palette).update(keyPressFor('esc'));
      expect(closed.isOpen, isFalse);
      expect(((await run(cmd)).single as ModalClosedMsg).value, isNull);
    });

    test('a click chooses the command under it, and the wheel moves', () {
      final modal = open(palette);
      final content = modal.contentRect!;
      (ModalModel, Cmd?) click(int row) => modal.update(MouseClickMsg(Mouse(
          x: content.x + 5, y: content.y + row, button: MouseButton.left)));
      expect(click(2).$1.isOpen, isFalse);
      expect(click(3).$1.isOpen, isFalse);
      // The query, the rule and a disabled command.
      for (final row in [0, 1, 4]) {
        expect(click(row).$1.isOpen, isTrue, reason: 'row $row');
      }
      final (wheeled, _) = modal.update(MouseWheelMsg(Mouse(
          x: content.x, y: content.y + 3, button: MouseButton.wheelDown)));
      expect((wheeled.child! as Palette).selected!.title, 'Command');
    });

    test('a click hits the right row of a scrolled list', () {
      var modal = open(
          Palette(commands: [for (var i = 0; i < 50; i++) Command('c$i')]));
      modal = modal.update(keyPressFor('ctrl+end')).$1;
      final content = modal.contentRect!;
      final scrolled = modal.child! as Palette;
      expect(list(scrolled).first, '  c40');
      final (chosen, _) = scrolled.update(
          MouseClickMsg(const Mouse(x: 0, y: 2, button: MouseButton.left)));
      expect(chosen.outcome!.title, 'c40');
      expect(content.height, 12);
    });

    test('after a choice it ignores input', () {
      final chosen = palette.update(keyPressFor('enter')).$1;
      expect(chosen.update(keyPressFor('down')).$1, same(chosen));
      expect(sized(chosen, 30, 6).outcome, same(chosen.outcome));
    });

    test('ctrl+k does nothing in it, and passKeys can make it close', () {
      final typed = type(palette, 'co');
      final (same_, _) =
          typed.update(keyPressFor(CommandPaletteModel.openKey.keys.single));
      expect(same_.query, 'co');
      final modal =
          ModalModel(passKeys: const {'ctrl+c', 'ctrl+k'}).open(palette).$1;
      expect(modal.captures(keyPressFor('ctrl+k')), isFalse);
      expect(modal.captures(keyPressFor('k')), isTrue);
    });
  });

  group('a Cmd in a running program', () {
    Future<(TuiTester, PaletteApp)> choose(Cmd cmd) async {
      final app = PaletteApp(cmd);
      final t = TuiTester(app);
      addTearDown(t.dispose);
      await t.press('ctrl+k');
      await t.press('enter');
      return (t, app);
    }

    test('the app hears that the palette closed before it quits', () async {
      final app = PaletteApp(quit);
      final t = TuiTester(app);
      addTearDown(t.dispose);
      await t.press('ctrl+k');
      // The program can end before press returns.
      unawaited(t.press('enter').then((_) {}, onError: (Object _) {}));
      await t.done();
      expect(app.log, ['closed Run']);
    });

    test('its message can open a dialog in the same modal', () async {
      final (t, app) = await choose(() => Note('ask'));
      await t.waitFor((screen) => screen.contains('Sure?'));
      expect(app.log, ['closed Run', 'ask']);
      await t.press('enter');
      await t.waitFor((_) => app.log.length == 3);
      expect(app.log.last, 'closed false');
      expect(app.modal.isOpen, isFalse);
    });

    test('a slow one does not hold up other messages', () async {
      final slow = Completer<Msg?>();
      final (t, app) = await choose(() => slow.future);
      await t.waitFor((_) => app.log.isNotEmpty);
      await t.press('x');
      expect(app.log, ['closed Run', 'key x']);
      slow.complete(Note('slow'));
      await t.waitFor((_) => app.log.length == 3);
      expect(app.log.last, 'slow');
    });

    test('a batch runs at once and a tick chain goes on', () async {
      final never = Completer<Msg?>();
      final (t, app) = await choose(batch([
        () => never.future,
        () => Note('one'),
        tick(Duration.zero, (_) => Note('tick 3')),
      ])!);
      await t.waitFor((_) => app.log.contains('tick 0'));
      expect(app.log.first, 'closed Run');
      expect(app.log.where((line) => line != 'one'),
          ['closed Run', 'tick 3', 'tick 2', 'tick 1', 'tick 0']);
      expect(app.log, contains('one'));
      never.complete(null);
    });
  });

  group('the example', () {
    test('opens, searches, changes the view and remembers it', () async {
      final t = TuiTester(GitModel(), width: 90);
      addTearDown(t.dispose);
      await t.press('ctrl+k');
      expectScreen(t.screen, 'test/goldens/command_palette.txt');
      await t.type('hist');
      expectScreen(t.screen, 'test/goldens/command_palette_search.txt');
      await t.press('enter');
      await t.waitFor((screen) => screen.contains('╭ history'));
      expect((t.model! as GitModel).tab, GitAction.history);
      await t.press('ctrl+k');
      expect(t.screen, contains('Recent'));
      await t.press('esc');
      expect((t.model! as GitModel).modal.isOpen, isFalse);
    });

    test('opens a dialog from the palette, and quits from it', () async {
      final t = TuiTester(GitModel());
      addTearDown(t.dispose);
      await t.press('ctrl+k');
      await t.type('revert');
      await t.press('enter');
      await t.waitFor((screen) => screen.contains('Discard all changes?'));
      await t.press('left');
      await t.press('enter');
      await t.waitFor((screen) => screen.contains('Discarded 5 changes'));
      await t.press('down');
      expect((t.model! as GitModel).cursor, 0);
      await t.press('ctrl+k');
      await t.type('exit');
      await t.press('enter');
      await t.done();
    });

    test('works in a 20x6 terminal', () async {
      final t = TuiTester(GitModel(), width: 20, height: 6);
      addTearDown(t.dispose);
      await t.press('ctrl+k');
      for (var i = 0; i < 12; i++) {
        await t.press('down');
        expect(t.screen, contains('│ ›'));
        expect(t.styledScreen.split('\n').map(getWidth), everyElement(20));
      }
      expectScreen(t.screen, 'test/goldens/command_palette_small.txt');
      await t.resize(1, 1);
      await t.resize(80, 24);
      await t.press('enter');
      await t.done();
    });
  });
}
