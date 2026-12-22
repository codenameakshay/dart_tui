// Tests for ModalModel, DialogModel and ToastModel.
import 'dart:async';
import 'dart:convert';

import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/src/ansi_state.dart';
import 'package:dart_tui/testing.dart';
import 'package:test/test.dart';

import '../example/overlays.dart' show FilesModel;

KeyPressMsg key(String name) => keyPressFor(name);

/// Records what it gets, and renders [text].
final class Probe extends Model {
  Probe({
    this.text = 'probe',
    this.cursor,
    this.onMouse,
    this.mouseMode = MouseMode.none,
    this.started,
  });
  final String text;
  final Cursor? cursor;
  final Cmd? Function(MouseMsg)? onMouse;
  final MouseMode mouseMode;
  final Cmd? started;
  final List<Msg> got = [];

  @override
  Cmd? init() => started;

  @override
  (Model, Cmd?) update(Msg msg) {
    got.add(msg);
    return (this, null);
  }

  @override
  View view() => View(
      content: text, cursor: cursor, onMouse: onMouse, mouseMode: mouseMode);
}

/// Gives an outcome and [cmd] on the first key or click.
final class Closer extends Model implements OutcomeModel<bool> {
  Closer(this.cmd, {this.outcome});
  final Cmd? cmd;
  @override
  final bool? outcome;

  @override
  (Model, Cmd?) update(Msg msg) => msg is KeyPressMsg || msg is MouseClickMsg
      ? (Closer(cmd, outcome: true), cmd)
      : (this, null);

  @override
  View view() => newView('close');
}

/// Runs [cmd] and the commands it batches; returns the messages.
Future<List<Msg>> run(Cmd? cmd) async {
  final msg = await cmd?.call();
  if (msg is BatchMsg) return [for (final c in msg.cmds) ...await run(c)];
  if (msg is SequenceMsg) return [for (final c in msg.cmds) ...await run(c)];
  return [if (msg != null) msg];
}

ModalModel sized(int w, int h, {bool fillScreen = true, bool dim = false}) =>
    ModalModel(fillScreen: fillScreen, dim: dim).update(WindowSizeMsg(w, h)).$1;

void expectSize(String content, int width, int height) {
  final rows = content.split('\n');
  expect(rows, hasLength(height));
  expect({for (final row in rows) getWidth(row)}, {width});
}

/// One entry per cell: its character, style and link. The second cell of a
/// wide character has an empty character.
List<List<(String, String, String)>> cells(String content) => [
      for (final line in content.split('\n'))
        () {
          final state = AnsiStateTracker();
          final row = <(String, String, String)>[];
          for (final t in tokenizeAnsi(line)) {
            if (t.isControl) {
              state.accept(t.value);
              continue;
            }
            for (var i = 0; i < t.width; i++) {
              row.add((
                i == 0 ? t.value : '',
                state.sgrOpenSequence,
                state.hyperlinkOpenSequence
              ));
            }
          }
          return row;
        }(),
    ];

/// An app as the docs describe it, with one modal and toasts.
final class App extends Model {
  ModalModel modal = ModalModel();
  ToastModel toasts = ToastModel(duration: const Duration(milliseconds: 60));
  final List<Msg> got = [];
  Object? answer;
  Cursor? cursor;

  @override
  (Model, Cmd?) update(Msg msg) {
    final captured = modal.captures(msg);
    final (next, modalCmd) = modal.update(msg);
    final (nextToasts, _) = toasts.update(msg);
    modal = next;
    toasts = nextToasts;
    if (captured) return (this, modalCmd);
    got.add(msg);
    switch (msg) {
      case KeyPressMsg(key: 'd'):
        final (opened, cmd) = modal.open(
            DialogModel.confirm('Delete 3 files?', title: 'Delete'),
            id: 'delete');
        modal = opened;
        return (this, cmd);
      case KeyPressMsg(key: 't'):
        final (shown, cmd) = toasts.show('Saved', level: ToastLevel.success);
        toasts = shown;
        return (this, cmd);
      case KeyPressMsg(key: 'ctrl+c'):
        return (this, quit);
      case ModalClosedMsg(id: 'delete', :final value):
        answer = value ?? 'cancelled';
    }
    return (this, modalCmd);
  }

  @override
  View view() => toasts.over(modal.over(View(
      content: [for (var i = 1; i <= 8; i++) 'file $i.txt'].join('\n'),
      cursor: cursor)));
}

void main() {
  final savedProfile = Style.defaultProfile;
  setUp(() => Style.defaultProfile = ColorProfile.trueColor);
  tearDown(() => Style.defaultProfile = savedProfile);

  group('ModalModel size', () {
    test('closed, it returns the view behind unchanged', () {
      final behind = newView('abc');
      expect(ModalModel().over(behind), same(behind));
    });

    test('is exactly the terminal, whatever the view behind', () {
      for (final (w, h) in [(80, 24), (30, 6), (9, 3), (3, 2), (1, 1)]) {
        for (final behind in ['', 'one', 'x' * 200, 'a\n' * 60, '你' * 50]) {
          final (modal, _) = sized(w, h).open(
              DialogModel.confirm('Really delete 你好 👩‍💻?', title: 'Sure?'),
              title: 'A long 你好 title');
          expectSize(modal.over(newView(behind)).content, w, h);
          expect(modal.rect!.width, inInclusiveRange(1, w));
          expect(modal.rect!.height, inInclusiveRange(1, h));
        }
      }
    });

    test('without a terminal size it is exactly the view behind', () {
      final (modal, _) = ModalModel().open(Probe(text: 'x' * 99));
      expectSize(modal.over(newView('ab\nabcdef\n')).content, 6, 3);
      expect(modal.over(newView('')).content, '');
      expect(modal.rect, isNull);
    });

    test('a zero size counts as unknown', () {
      final (modal, _) = sized(0, 0).open(Probe());
      expectSize(modal.over(newView('abcdefgh\nb')).content, 8, 2);
    });

    test('fillScreen: false keeps the height, or grows to fit the box', () {
      final (modal, _) = sized(20, 24, fillScreen: false).open(Probe());
      expectSize(modal.over(newView('a\n' * 9)).content, 20, 10);
      expectSize(modal.over(newView('a')).content, 20, 3);
      expect(modal.rect, isNull);
      // Taller than the terminal: the last rows show, as without a modal.
      final tall = [for (var i = 0; i < 40; i++) 'row $i'].join('\n');
      final rows = stripAnsi(modal.over(newView(tall)).content).split('\n');
      expect(rows, hasLength(24));
      expect(rows.last, startsWith('row 39'));
    });

    test('the border goes when there is no room for it', () {
      final (modal, _) = sized(7, 5).open(Probe(text: 'abcdefghij'));
      expect(modal.rect, modal.contentRect);
      expect(modal.view().content, 'abcdefg');
    });
  });

  group('ModalModel over the view behind', () {
    test('rect and contentRect match what is drawn', () {
      for (final (align, vertical) in [
        (Align.left, AlignVertical.top),
        (Align.center, AlignVertical.middle),
        (Align.right, AlignVertical.bottom),
      ]) {
        final (modal, _) = sized(40, 12).open(Probe(text: 'hello\nthere'),
            title: 'T', align: align, alignVertical: vertical);
        final rows = stripAnsi(modal.over(newView('')).content).split('\n');
        final (rect, inner) = (modal.rect!, modal.contentRect!);
        expect(rows[rect.y][rect.x], '╭');
        expect(rows[rect.y + rect.height - 1][rect.x + rect.width - 1], '╯');
        expect(rows[inner.y].substring(inner.x, inner.x + 5), 'hello');
        expect((inner.width, inner.height), (5, 2));
      }
    });

    test('every cell outside the box keeps its character, style and link', () {
      final line = [
        const Style(foregroundRgb: RgbColor(1, 2, 3), isBold: true)
            .render('bold 你好'),
        const Style().withHyperlink('https://dart.dev').render('a 界 link'),
        const Style(backgroundRgb: RgbColor(9, 9, 9))
            .render('👩‍💻 e\u0301 宽宽'),
        'plain',
      ].join(' ');
      final behind = [for (var i = 0; i < 9; i++) '${'.' * i}$line'].join('\n');
      for (var w = 20; w < 34; w++) {
        final before = cells((Canvas(44, 9)..paint(0, 0, behind)).render());
        final (modal, _) = sized(44, 9).open(Probe(text: 'x' * (w - 4)));
        final after = cells(modal.over(newView(behind)).content);
        final r = modal.rect!;
        expect(r.width, w);
        for (var y = 0; y < 9; y++) {
          for (var x = 0; x < 44; x++) {
            if (y >= r.y &&
                y < r.y + r.height &&
                x >= r.x &&
                x < r.x + r.width) {
              continue;
            }
            final (a, b) = (before[y][x], after[y][x]);
            final split = a.$1 != b.$1;
            // Only a wide character cut by the box edge turns into a blank.
            if (split) {
              expect(b.$1, ' ');
              expect(x == r.x - 1 || x == r.x + r.width, isTrue);
            }
            expect((b.$2, b.$3), (a.$2, a.$3), reason: 'cell $x,$y');
          }
        }
      }
    });

    test('dim replaces the styling behind, also without colour', () {
      const red = '\x1b[31mred\x1b[0m';
      for (final profile in ColorProfile.values) {
        Style.defaultProfile = profile;
        final (modal, _) = sized(20, 7, dim: true).open(Probe());
        final first = modal.over(newView(red)).content.split('\n').first;
        expect(first, startsWith('\x1b[2mred'));
        expect(first, isNot(contains('\x1b[31m')));
        final (bright, _) = sized(20, 7).open(Probe());
        expect(bright.over(newView(red)).content, startsWith(red));
      }
    });

    test('terminal settings stay, the cursor comes from the content', () {
      final behind = View(
        content: 'x',
        cursor: const Cursor(x: 0, y: 0),
        onMouse: (_) => quit,
        windowTitle: 'title',
        altScreen: true,
        reportFocus: true,
        mouseMode: MouseMode.cellMotion,
      );
      final (plainChild, _) = sized(40, 9).open(Probe());
      final view = plainChild.over(behind);
      expect(view.windowTitle, 'title');
      expect((view.altScreen, view.reportFocus), (true, true));
      expect(view.mouseMode, MouseMode.cellMotion);
      expect(view.cursor, isNull);
      expect(view.onMouse, isNull);

      final (typing, _) = sized(40, 9).open(Probe(
          cursor: const Cursor(x: 2, y: 0), mouseMode: MouseMode.allMotion));
      final inner = typing.contentRect!;
      final over = typing.over(behind);
      expect((over.cursor!.x, over.cursor!.y), (inner.x + 2, inner.y));
      expect(over.mouseMode, MouseMode.allMotion);
    });

    test('a cursor outside the cut content is hidden', () {
      final (modal, _) = sized(12, 5)
          .open(Probe(text: 'x' * 50, cursor: const Cursor(x: 40, y: 0)));
      expect(modal.over(newView('')).cursor, isNull);
    });
  });

  group('ModalModel messages', () {
    test('captures input only while open', () {
      final closed = sized(40, 9);
      final (open, _) = closed.open(Probe());
      const mouse = Mouse(x: 0, y: 0, button: MouseButton.left);
      final input = <Msg>[
        key('q'),
        KeyReleaseMsg(key('q').keyEvent),
        PasteStartMsg(),
        PasteMsg('x'),
        PasteEndMsg(),
        MouseClickMsg(mouse),
        MouseWheelMsg(mouse),
        MouseMotionMsg(mouse),
        MouseReleaseMsg(mouse),
      ];
      for (final msg in input) {
        expect(open.captures(msg), isTrue, reason: '$msg');
        expect(closed.captures(msg), isFalse, reason: '$msg');
      }
      for (final msg in <Msg>[
        TickMsg(DateTime(2026)),
        WindowSizeMsg(3, 3),
        FocusMsg(),
        ModalClosedMsg(),
      ]) {
        expect(open.captures(msg), isFalse, reason: '$msg');
      }
    });

    test('passKeys go to the app and not to the content', () {
      final probe = Probe();
      final (open, _) = sized(40, 9).open(probe);
      probe.got.clear();
      expect(open.captures(key('ctrl+c')), isFalse);
      open.update(key('ctrl+c'));
      expect(probe.got, isEmpty);
      final (strict, _) = ModalModel(passKeys: const {}).open(probe);
      expect(strict.captures(key('ctrl+c')), isTrue);
      strict.update(key('ctrl+c'));
      expect(probe.got, hasLength(1));
    });

    test('Esc closes with a message, unless closeOnEsc is false', () async {
      final (open, _) = sized(40, 9).open(Probe(), id: 7);
      expect((open.isOpen, open.id), (true, 7));
      expect(open.child, isA<Probe>());
      final (closed, cmd) = open.update(key('esc'));
      expect((closed.isOpen, closed.id, closed.child), (false, null, null));
      final msg = (await run(cmd)).single as ModalClosedMsg;
      expect((msg.id, msg.value), (7, null));

      final probe = Probe();
      final (kept, _) = sized(40, 9).open(probe, closeOnEsc: false);
      final (still, _) = kept.update(key('esc'));
      expect(still.isOpen, isTrue);
      expect(probe.got.last, isA<KeyPressMsg>());
    });

    test('the close message comes before the command of the content', () async {
      for (final by in ['enter', 'click']) {
        final (open, _) = sized(40, 9).open(Closer(() => FocusMsg()), id: 1);
        final (closed, cmd) = open.update(by == 'enter'
            ? key('enter')
            : MouseClickMsg(Mouse(
                x: open.contentRect!.x,
                y: open.contentRect!.y,
                button: MouseButton.left)));
        expect(closed.isOpen, isFalse);
        expect(await run(cmd), [isA<ModalClosedMsg>(), isA<FocusMsg>()]);
      }
    });

    test('the release of the closing press does not reach the app', () {
      final (open, _) = sized(40, 9).open(DialogModel.confirm('?'));
      final enter = key('enter');
      final (closed, _) = open.update(enter);
      expect(closed.isOpen, isFalse);
      expect(closed.captures(KeyReleaseMsg(enter.keyEvent)), isTrue);
      expect(closed.captures(KeyReleaseMsg(key('a').keyEvent)), isFalse);
      expect(closed.captures(enter), isFalse);
      final (done, _) = closed.update(KeyReleaseMsg(enter.keyEvent));
      expect(done.captures(KeyReleaseMsg(enter.keyEvent)), isFalse);
    });

    test('runs the content init, and tells it its largest size', () async {
      final probe = Probe(started: () => FocusMsg());
      final (open, cmd) = sized(40, 9).open(probe);
      expect(await run(cmd), [isA<FocusMsg>()]);
      WindowSizeMsg last() => probe.got.whereType<WindowSizeMsg>().last;
      expect((last().width, last().height), (36, 7));
      open.update(WindowSizeMsg(20, 5));
      expect((last().width, last().height), (16, 3));
    });

    test('content replaced by another open is reported, not lost', () async {
      final (first, _) = sized(40, 9).open(Probe(), id: 'a');
      final (second, cmd) = first.open(Probe(), id: 'b');
      expect(second.id, 'b');
      final msg = (await run(cmd)).single as ModalClosedMsg;
      expect((msg.id, msg.value), ('a', null));
    });

    test('a Form closes it with its values', () async {
      final form = Form([
        Group([Field.input(key: 'name', title: 'Name')])
      ]);
      var (modal, _) = sized(60, 12).open(form, id: 'form');
      for (final k in ['a', 'b']) {
        modal = modal.update(key(k)).$1;
      }
      final (closed, cmd) = modal.update(key('enter'));
      expect(closed.isOpen, isFalse);
      final msg = (await run(cmd)).whereType<ModalClosedMsg>().single;
      expect((msg.value! as FormValues).toMap(), {'name': 'ab'});
    });

    test('mouse events arrive in the coordinates of the content', () {
      final probe = Probe(text: 'hello', onMouse: (m) => () => MouseMsgSeen(m));
      final (open, _) = sized(40, 9).open(probe);
      final r = open.contentRect!;
      Mouse at(int x, int y) => Mouse(x: x, y: y, button: MouseButton.left);
      probe.got.clear();
      open.update(MouseClickMsg(at(r.x + 3, r.y)));
      expect((probe.got.single as MouseClickMsg).mouse.x, 3);
      open
        ..update(MouseClickMsg(at(0, 0)))
        ..update(MouseWheelMsg(at(r.x + r.width, r.y)));
      expect(probe.got, hasLength(1));
      open
        ..update(MouseReleaseMsg(at(r.x - 2, r.y)))
        ..update(MouseMotionMsg(at(0, 0)));
      expect((probe.got[1] as MouseReleaseMsg).mouse.x, -2);

      final onMouse = open.over(newView('')).onMouse!;
      expect(onMouse(MouseClickMsg(at(0, 0))), isNull);
      final seen = onMouse(MouseClickMsg(at(r.x + 1, r.y)))!() as MouseMsgSeen;
      expect(seen.msg.mouse.x, 1);
    });

    test('open width constrains child WindowSizeMsg and DialogModel layout',
        () {
      final probe = Probe();
      final (open, _) = sized(80, 24).open(probe, width: 20);
      WindowSizeMsg last() => probe.got.whereType<WindowSizeMsg>().last;
      expect((last().width, last().height), (20, 22));

      final (smaller, _) = open.update(WindowSizeMsg(14, 10));
      expect((last().width, last().height), (10, 8));

      smaller.update(WindowSizeMsg(80, 24));
      expect((last().width, last().height), (20, 22));

      final (dialogOpen, _) = sized(80, 24).open(
        DialogModel(
          title: 'Confirm',
          text: 'A longer message that must wrap cleanly',
          buttons: const [('Accept', 1), ('Cancel', 2)],
        ),
        width: 20,
      );
      expect(dialogOpen.contentRect!.width, 20);
      final screen = stripAnsi(dialogOpen.over(newView('')).content);
      expect(screen, contains('[ Accept ]'));
      expect(screen, contains('Cancel'));
    });

    test('over suppresses closing MouseReleaseMsg and drops onMouse unsized',
        () {
      final behindEvents = <MouseMsg>[];
      final behind = View(
        content: 'behind',
        onMouse: (msg) {
          behindEvents.add(msg);
          return null;
        },
      );

      final (unsized, _) = ModalModel().open(Probe(onMouse: (_) => quit));
      expect(unsized.over(behind).onMouse, isNull);

      final (open, _) = sized(80, 24).open(DialogModel.confirm('?'));
      final rows = stripAnsi(open.over(newView('')).content).split('\n');
      final y = rows.indexWhere((r) => r.contains('No'));
      final x = rows[y].indexOf('No');
      const button = MouseButton.left;
      final click = MouseClickMsg(Mouse(x: x, y: y, button: button));
      final release = MouseReleaseMsg(Mouse(x: x, y: y, button: button));
      final motion =
          MouseMotionMsg(Mouse(x: x, y: y, button: MouseButton.none));

      final (closed, _) = open.update(click);
      expect(closed.isOpen, isFalse);

      final guarded = closed.over(behind);
      expect(guarded, isNot(same(behind)));
      expect(guarded.onMouse!(release), isNull);
      expect(behindEvents, isEmpty);
      guarded.onMouse!(motion);
      expect(behindEvents, hasLength(1));

      final (done, _) = closed.update(release);
      expect(done.over(behind), same(behind));
    });

    test('unrelated release or cross-device input keeps release capture', () {
      final enter = key('enter');
      final (openByKey, _) = sized(40, 9).open(DialogModel.confirm('?'));
      final (closedByKey, _) = openByKey.update(enter);
      expect(closedByKey.captures(KeyReleaseMsg(enter.keyEvent)), isTrue);

      final (afterOtherKey, _) =
          closedByKey.update(KeyReleaseMsg(key('a').keyEvent));
      expect(afterOtherKey.captures(KeyReleaseMsg(enter.keyEvent)), isTrue);

      const mouse = Mouse(x: 0, y: 0, button: MouseButton.left);
      final (afterMouse, _) = afterOtherKey.update(MouseReleaseMsg(mouse));
      expect(afterMouse.captures(KeyReleaseMsg(enter.keyEvent)), isTrue);

      final (keyDone, _) = afterMouse.update(KeyReleaseMsg(enter.keyEvent));
      expect(keyDone.captures(KeyReleaseMsg(enter.keyEvent)), isFalse);

      final (openByClick, _) = sized(80, 24).open(DialogModel.confirm('?'));
      final rows = stripAnsi(openByClick.over(newView('')).content).split('\n');
      final y = rows.indexWhere((r) => r.contains('No'));
      final x = rows[y].indexOf('No');
      final (closedByClick, _) = openByClick
          .update(MouseClickMsg(Mouse(x: x, y: y, button: MouseButton.left)));
      expect(closedByClick.captures(MouseReleaseMsg(mouse)), isTrue);

      final (afterKey, _) = closedByClick.update(key('a'));
      expect(afterKey.captures(MouseReleaseMsg(mouse)), isTrue);
      final (afterKeyRel, _) =
          afterKey.update(KeyReleaseMsg(key('a').keyEvent));
      expect(afterKeyRel.captures(MouseReleaseMsg(mouse)), isTrue);

      final (mouseDone, _) = afterKeyRel.update(MouseReleaseMsg(mouse));
      expect(mouseDone.captures(MouseReleaseMsg(mouse)), isFalse);
    });

    test('title, tab, and box height normalization', () {
      final (unboxed, _) =
          sized(7, 5).open(Probe(text: 'hi'), title: 'Very long title');
      expect(unboxed.rect!.width, 2);

      final borderlessModal = ModalModel(
        styles: ModalStyles(
          box: Style(border: Border.rounded.copyWith(showTop: false)),
        ),
      ).update(WindowSizeMsg(40, 12)).$1;
      final (noTop, _) =
          borderlessModal.open(Probe(text: 'hi'), title: 'Very long title');
      expect(noTop.contentRect!.width, 2);

      final (badTitle, _) =
          sized(40, 12).open(Probe(text: 'hi'), title: 'a\nb\tc');
      expect(badTitle.rect!.height, 3);
      expectSize(badTitle.over(newView('')).content, 40, 12);
      final rows = stripAnsi(badTitle.over(newView('')).content).split('\n');
      final r = badTitle.rect!;
      expect(rows[r.y][r.x], '╭');
      expect(rows[r.y + r.height - 1][r.x + r.width - 1], '╯');

      final (tabbed, _) = sized(40, 12).open(Probe(text: 'a\tb'));
      expect(tabbed.contentRect!.width, 9);
      expect(
          stripAnsi(tabbed.over(newView('')).content), contains('a       b'));

      final fixedHeight = ModalModel(
        styles: const ModalStyles(
          box: Style(border: Border.rounded, height: 20, maxHeight: 20),
        ),
      ).update(WindowSizeMsg(30, 8)).$1;
      final (tallBox, _) = fixedHeight.open(Probe(text: 'hi'));
      expect(getHeight(tallBox.view().content), lessThanOrEqualTo(8));
      expectSize(tallBox.over(newView('')).content, 30, 8);
    });

    test('passKeys set is copied and unmodifiable', () {
      final keys = {'ctrl+c'};
      final modal = ModalModel(passKeys: keys);
      keys.add('a');
      expect(modal.passKeys, {'ctrl+c'});
      expect(() => modal.passKeys.add('b'), throwsUnsupportedError);
    });
  });

  group('DialogModel', () {
    DialogModel<String> three({int focused = 0}) => DialogModel(
          title: 'Unsaved changes',
          text: 'Save notes.md before closing?',
          buttons: const [
            ('Save', 'save'),
            ('Discard', 'discard'),
            ('Cancel', 'cancel'),
          ],
          focused: focused,
        );

    DialogModel<String> press(DialogModel<String> d, List<String> keys) =>
        keys.fold(d, (d, k) => d.update(key(k)).$1);

    test('arrows stop at the ends, tab goes round', () {
      int after(List<String> keys) => press(three(), keys).focused;
      expect(after(['left']), 0);
      expect(after(['right', 'down']), 2);
      expect(after(['right', 'right', 'right']), 2);
      expect(after(['right', 'up']), 0);
      expect(after(['tab', 'tab', 'tab']), 0);
      expect(after(['shift+tab']), 2);
    });

    test('enter gives the value of the focused button', () {
      expect(three().outcome, isNull);
      expect(press(three(), ['tab', 'enter']).outcome, 'discard');
      expect(press(three(), ['x', 'esc']).outcome, isNull);
      final enter = KeyReleaseMsg(key('enter').keyEvent);
      expect(three().update(enter).$1.outcome, isNull);
    });

    test('confirm starts on no', () {
      bool? answer(DialogModel<bool> d) => d.update(key('enter')).$1.outcome;
      expect(answer(DialogModel.confirm('?')), isFalse);
      expect(answer(DialogModel.confirm('?', defaultValue: true)), isTrue);
    });

    test('needs a button, and keeps focus in range', () {
      expect(() => DialogModel<int>(buttons: const []), throwsArgumentError);
      expect(three(focused: 9).focused, 2);
      expect(three(focused: -1).focused, 0);
    });

    test('the focused button shows without colour', () {
      Style.defaultProfile = ColorProfile.noColor;
      final last = stripAnsi(three().view().content).split('\n').last;
      expect(last.trim(), '[ Save ]   Discard     Cancel');
    });

    test('gives up blanks, text, title, then buttons', () {
      List<String> rows(int w, int h) => stripAnsi(press(three(), ['tab'])
              .update(WindowSizeMsg(w, h))
              .$1
              .view()
              .content)
          .split('\n')
          .map((l) => l.trim())
          .toList();
      expect(rows(40, 5), hasLength(5));
      expect(rows(40, 3), [
        'Unsaved changes',
        'Save notes.md before closing?',
        contains('[ Discard ]'),
      ]);
      expect(rows(16, 6), [
        'Unsaved changes',
        'Save notes.md',
        'before closing?',
        'Save',
        '[ Discard ]',
        'Cancel',
      ]);
      expect(rows(16, 5)[1], 'Save notes.md…');
      expect(rows(16, 1), ['[ Discard ]']);
      expect(rows(6, 1), ['[ Dis…']);
    });

    test('never exceeds the size it was given', () {
      for (var w = 1; w < 40; w++) {
        for (var h = 1; h < 9; h++) {
          final d = DialogModel(
            title: '标题标题',
            text: '你好 👩‍💻 some words\nand more',
            buttons: const [('是', 1), ('Something longer', 2)],
          ).update(WindowSizeMsg(w, h)).$1;
          final lines = d.view().content.split('\n');
          expect(lines.length, lessThanOrEqualTo(h));
          for (final line in lines) {
            expect(getWidth(line), lessThanOrEqualTo(w));
          }
        }
      }
    });

    test('a click picks the button under it, in a modal', () async {
      final (open, _) = sized(80, 24).open(three(), id: 'x');
      final rows = stripAnsi(open.over(newView('')).content).split('\n');
      final y = rows.indexWhere((r) => r.contains('Discard'));
      final x = rows[y].indexOf('Discard');
      Msg click(int x, int y) =>
          MouseClickMsg(Mouse(x: x, y: y, button: MouseButton.left));
      expect(open.update(click(x, y - 1)).$1.isOpen, isTrue);
      final (closed, cmd) = open.update(click(x, y));
      expect(closed.isOpen, isFalse);
      expect(((await run(cmd)).single as ModalClosedMsg).value, 'discard');
      const up = Mouse(x: 0, y: 0, button: MouseButton.left);
      expect(closed.captures(MouseReleaseMsg(up)), isTrue);
    });

    test('run asks in a terminal', () async {
      final t = TuiTester.run(three().run);
      addTearDown(t.dispose);
      await t.press('right');
      expect(t.screen, contains('[ Discard ]'));
      await t.press('enter');
      expect((await t.done()).value, 'discard');

      final cancelled = TuiTester.run(three().run);
      addTearDown(cancelled.dispose);
      await cancelled.press('esc');
      expect((await cancelled.done()).value, isNull);
    });

    test('run asks a numbered question in plain mode', () async {
      Future<(Object?, String)> ask(String input) async {
        final out = CaptureSink();
        final value = await three(focused: 2).run(options: [
          withPlainMode(),
          withInput(Stream.value(utf8.encode(input))),
          withOutput(out),
        ]);
        return (value, out.text);
      }

      final (value, text) = await ask('2\n');
      expect(value, 'discard');
      expect(
          text,
          startsWith('Unsaved changes\nSave notes.md before closing?\n'
              '1. Save\n2. Discard\n3. Cancel\nEnter a number [3]: '));
      expect(text, isNot(contains('\x1b')));
      expect((await ask('\n')).$1, 'cancel');
      expect((await ask('')).$1, isNull);
    });

    test('buttons list is copied and unmodifiable', () {
      final buttons = [('Yes', 1), ('No', 2)];
      final dialog = DialogModel(buttons: buttons);
      buttons.add(('Maybe', 3));
      expect(dialog.buttons, hasLength(2));
      expect(() => dialog.buttons.add(('X', 4)), throwsUnsupportedError);
    });

    test('ignores keys and clicks after picked, but accepts WindowSizeMsg', () {
      final picked = three().update(key('enter')).$1;
      expect(picked.outcome, 'save');
      expect(picked.update(key('right')).$1, same(picked));
      expect(picked.update(key('tab')).$1, same(picked));
      expect(picked.update(key('enter')).$1, same(picked));

      final rows = stripAnsi(picked.view().content).split('\n');
      final y = rows.indexWhere((r) => r.contains('Discard'));
      final x = rows[y].indexOf('Discard');
      final afterClick = picked
          .update(MouseClickMsg(Mouse(x: x, y: y, button: MouseButton.left)));
      expect(afterClick.$1, same(picked));
      expect(afterClick.$1.outcome, 'save');

      final (resized, _) = picked.update(WindowSizeMsg(16, 4));
      expect(resized.outcome, 'save');
      expect(resized.view().content.split('\n').length, lessThanOrEqualTo(4));
    });

    test('tabs and custom DialogStyles stay in bounds and keep click targets',
        () {
      const custom = DialogStyles(
        title: Style(
            padding: EdgeInsets.all(2), border: Border.rounded, height: 10),
        text: Style(
          padding: EdgeInsets.all(2),
          border: Border.rounded,
          margin: EdgeInsets.all(1),
        ),
        button: Style(padding: EdgeInsets.all(2), border: Border.rounded),
        focusedButton:
            Style(padding: EdgeInsets.all(2), border: Border.rounded),
      );
      final dialog = DialogModel(
        title: 'T\t1',
        text: 'body\ttext',
        buttons: const [('A\t1', 1), ('B\t2', 2)],
        styles: custom,
      ).update(WindowSizeMsg(24, 6)).$1;

      final rendered = dialog.view().content;
      expect(rendered, isNot(contains('\t')));
      final lines = rendered.split('\n');
      expect(lines.length, lessThanOrEqualTo(6));
      for (final line in lines) {
        expect(getWidth(line), lessThanOrEqualTo(24));
      }

      final plainRows = stripAnsi(rendered).split('\n');
      final y = plainRows.indexWhere((r) => r.contains('B 2'));
      final x = plainRows[y].indexOf('B 2');
      final (picked, _) = dialog
          .update(MouseClickMsg(Mouse(x: x, y: y, button: MouseButton.left)));
      expect(picked.outcome, 2);
    });

    test('wrapped ANSI background text has no padded trailing colored spaces',
        () {
      final bg = const Style(backgroundRgb: RgbColor(200, 0, 0))
          .render('hello world foo');
      final dialog = DialogModel(
        text: bg,
        buttons: const [('Ok', 1)],
        maxWidth: 10,
      );
      final lines = dialog.view().content.split('\n');
      final textLines = lines.sublist(0, lines.length - 2);
      for (final line in textLines) {
        expect(line, isNot(matches(RegExp(r' +\x1b\[0m'))));
        expect(stripAnsi(line), equals(stripAnsi(line).trimRight()));
      }
    });
  });

  group('ToastModel', () {
    ToastModel sizedToasts(int w, int h, {bool fillScreen = true}) =>
        ToastModel(fillScreen: fillScreen).update(WindowSizeMsg(w, h)).$1;

    test('an old timer cannot remove a newer toast', () async {
      final base = ToastModel(duration: Duration.zero);
      final (one, first) = base.show('same');
      final (two, second) = one.show('same');
      final gone = (await run(first)).single;
      final (left, _) = two.update(gone);
      expect(left.toasts, [same(two.toasts.last)]);
      expect(left.update(gone).$1, same(left));
      expect(left.update((await run(second)).single).$1.toasts, isEmpty);
      // Nor one in another ToastModel.
      final (other, _) = ToastModel().show('same');
      expect(other.update(gone).$1.toasts, hasLength(1));
    });

    test('keeps the newest maxVisible toasts', () {
      var toasts = ToastModel(maxVisible: 2);
      for (final text in ['a', 'b', 'c']) {
        toasts = toasts.show(text).$1;
      }
      expect([for (final t in toasts.toasts) t.text], ['b', 'c']);
      expect(toasts.clear().toasts, isEmpty);
      expect(() => toasts.show('x', duration: const Duration(seconds: -1)),
          throwsArgumentError);
    });

    test('names every level, also without colour', () {
      Style.defaultProfile = ColorProfile.noColor;
      for (final level in ToastLevel.values) {
        final (toasts, _) = sizedToasts(40, 9).show('x', level: level);
        final out = stripAnsi(toasts.over(newView('')).content);
        expect(out, contains('╭ ${level.label} '));
      }
    });

    test('is exactly the terminal, and one line each when short', () {
      for (final (w, h) in [(60, 20), (60, 4), (12, 9), (5, 2), (1, 1)]) {
        var toasts = sizedToasts(w, h);
        for (final text in ['one', 'two 你好 👩‍💻', 'three\nlines']) {
          toasts = toasts.show(text, level: ToastLevel.error).$1;
        }
        expectSize(toasts.over(newView('behind\n' * 30)).content, w, h);
        for (final r in toasts.rects) {
          expect(r.x + r.width, lessThanOrEqualTo(w));
          expect(r.y + r.height, lessThanOrEqualTo(h));
        }
      }
      final (small, _) = sizedToasts(60, 2).show('Saved');
      expect(
          stripAnsi(small.over(newView('')).content), contains('Info: Saved'));
    });

    test('goes where it is told, and covers only its own box', () {
      final toasts =
          ToastModel(align: Align.left, alignVertical: AlignVertical.bottom)
              .update(WindowSizeMsg(30, 8))
              .$1
              .show('a')
              .$1
              .show('longer text')
              .$1;
      final [a, b] = toasts.rects;
      expect((a.x, b.x, b.y + b.height, a.y + a.height), (0, 0, 8, b.y));
      final rows = stripAnsi(toasts.over(newView('${'.' * 30}\n' * 8)).content)
          .split('\n');
      expect(rows[a.y].substring(a.width), '.' * (30 - a.width));
    });

    test('fillScreen: false grows only when it must', () {
      final (toasts, _) = sizedToasts(30, 24, fillScreen: false).show('x');
      expectSize(toasts.over(newView('a\nb\nc\nd\ne')).content, 30, 5);
      expectSize(toasts.over(newView('a')).content, 30, 3);
      expect(toasts.rects, isEmpty);
    });

    test('leaves the cursor and the mouse handler alone', () {
      const cursor = Cursor(x: 1, y: 1);
      Cmd? onMouse(MouseMsg _) => null;
      final behind = View(content: 'x', cursor: cursor, onMouse: onMouse);
      expect(ToastModel().over(behind), same(behind));
      final (toasts, _) = sizedToasts(30, 5).show('x');
      final view = toasts.over(behind);
      expect(view.cursor, same(cursor));
      expect(view.onMouse, onMouse);
    });

    test('negative duration throws in constructor', () {
      expect(() => ToastModel(duration: const Duration(seconds: -1)),
          throwsArgumentError);
    });

    test('one-line fallback with tabs stays within width and rects', () {
      final (toasts, _) = sizedToasts(20, 2).show('a\tb\tc\td\te');
      expectSize(toasts.over(newView('')).content, 20, 2);
      for (final r in toasts.rects) {
        expect(r.x, greaterThanOrEqualTo(0));
        expect(r.x + r.width, lessThanOrEqualTo(20));
      }
    });

    test('borderless toast does not pad width for unshown title', () {
      final (toasts, _) = ToastModel(styles: const ToastStyles(info: Style()))
          .update(WindowSizeMsg(30, 5))
          .$1
          .show('x');
      expect(toasts.rects.single.width, 1);
    });

    test('fillScreen: false shifts cursor y on top clip and hides off-screen',
        () {
      final (toasts, _) = sizedToasts(20, 4, fillScreen: false).show('hi');
      final behind = [for (var i = 0; i < 10; i++) 'row $i'].join('\n');

      final visible =
          toasts.over(View(content: behind, cursor: const Cursor(x: 2, y: 8)));
      expect((visible.cursor!.x, visible.cursor!.y), (2, 2));

      final topClipped =
          toasts.over(View(content: behind, cursor: const Cursor(x: 2, y: 1)));
      expect(topClipped.cursor, isNull);

      final rightClipped =
          toasts.over(View(content: behind, cursor: const Cursor(x: 25, y: 8)));
      expect(rightClipped.cursor, isNull);
    });
  });

  group('in a program', () {
    test('the dialog has the keys, the app has the rest', () async {
      final app = App();
      final t = TuiTester(app, width: 50, height: 12);
      addTearDown(t.dispose);
      await t.press('d');
      expectScreen(t.screen, 'test/goldens/overlay_dialog.txt');
      app.got.clear();
      await t.press('t');
      await t.press('left');
      expect(app.got, isEmpty);
      await t.send(TickMsg(DateTime(2026)));
      await t.resize(24, 8);
      expect(app.got, [isA<TickMsg>(), isA<WindowSizeMsg>()]);
      expectScreen(t.screen, 'test/goldens/overlay_dialog_small.txt');
      await t.press('enter');
      await t.waitFor((_) => app.answer != null);
      expect(app.answer, true);
      expect(t.screen, isNot(contains('Delete')));
      expect(app.got.whereType<KeyMsg>(), isEmpty);

      await t.press('d');
      await t.press('esc');
      await t.waitFor((_) => app.answer == 'cancelled');
      await t.press('d');
      await t.press('ctrl+c');
      await t.done();
    });

    test('a toast shows over an open dialog, and goes away', () async {
      final app = App();
      final t = TuiTester(app, width: 50, height: 12);
      addTearDown(t.dispose);
      await t.press('t');
      await t.press('d');
      expectScreen(t.screen, 'test/goldens/overlay_toast.txt');
      await t.waitFor((s) => !s.contains('Success'));
      expect(t.screen, contains('Delete 3 files?'));
      await t.quit();
    });

    test('a resize to nothing and back does not throw', () async {
      final t = TuiTester(App(), width: 50, height: 12);
      addTearDown(t.dispose);
      await t.press('d');
      for (final (w, h) in [(0, 0), (1, 1), (2, 1), (200, 60)]) {
        await t.resize(w, h);
      }
      expect(t.screen, contains('Delete 3 files?'));
      await t.quit();
    });

    test('plain mode leaves an open dialog in the last frame', () async {
      final out = CaptureSink();
      final app = App();
      final keys = StreamController<List<int>>();
      final program = Program(options: [
        withPlainMode(),
        withInput(keys.stream),
        withOutput(out),
        withoutSignalHandler(),
      ]);
      final done = program.run(app);
      keys.add(utf8.encode('d'));
      while (!app.modal.isOpen) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      program.quit();
      await done;
      await keys.close();
      expect(out.text, contains('Delete 3 files?'));
      expect(out.text, contains('[ No ]'));
      expect(out.text, isNot(contains('\x1b')));
    });

    test(
        'FilesModel deletes named target even if cursor moves before close msg',
        () async {
      var model = FilesModel(files: const ['a.txt', 'b.txt', 'c.txt']);
      model = model.update(key('d')).$1 as FilesModel;
      model = model.update(key('left')).$1 as FilesModel;
      final (confirmed, cmd) = model.update(key('enter'));
      model = confirmed as FilesModel;
      final closedMsg = (await run(cmd)).whereType<ModalClosedMsg>().single;

      model = model.update(key('down')).$1 as FilesModel;
      expect(model.cursor, 1);

      model = model.update(closedMsg).$1 as FilesModel;
      expect(model.files, ['b.txt', 'c.txt']);
      expect(model.cursor, 0);

      model = model.update(closedMsg).$1 as FilesModel;
      expect(model.files, ['b.txt', 'c.txt']);
    });
  });
}

final class MouseMsgSeen extends Msg {
  MouseMsgSeen(this.msg);
  final MouseMsg msg;
}
