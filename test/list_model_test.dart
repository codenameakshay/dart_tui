// Tests for ListModel with fuzzy filtering.
import 'dart:convert';

import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/src/input_decoder.dart';
import 'package:test/test.dart';

// Helper to create a KeyMsg from a key string.
KeyMsg _key(String key) => KeyPressMsg(TeaKey(code: KeyCode.rune, text: key));

KeyMsg _namedKey(String name) {
  final code = switch (name) {
    'up' => KeyCode.up,
    'down' => KeyCode.down,
    'enter' => KeyCode.enter,
    'backspace' => KeyCode.backspace,
    'esc' => KeyCode.escape,
    'pgup' => KeyCode.pageUp,
    'pgdown' => KeyCode.pageDown,
    _ => KeyCode.unknown,
  };
  return KeyPressMsg(TeaKey(code: code));
}

void main() {
  final items = [
    const ListItem(title: 'Apple', description: 'A red fruit'),
    const ListItem(title: 'Banana', description: 'A yellow fruit'),
    const ListItem(title: 'Cherry'),
    const ListItem(title: 'Date', description: 'A sweet fruit'),
    const ListItem(title: 'Elderberry'),
  ];

  group('ListModel navigation', () {
    test('initial cursor is at 0', () {
      final m = ListModel(items: items);
      expect(m.cursor, equals(0));
    });

    test('down moves cursor', () {
      final m = ListModel(items: items);
      final (next, _) = m.update(_namedKey('down'));
      expect((next as ListModel).cursor, equals(1));
    });

    test('up at 0 stays at 0', () {
      final m = ListModel(items: items);
      final (next, _) = m.update(_namedKey('up'));
      expect((next as ListModel).cursor, equals(0));
    });

    test('j moves cursor down', () {
      final m = ListModel(items: items);
      final (next, _) = m.update(_key('j'));
      expect((next as ListModel).cursor, equals(1));
    });

    test('k moves cursor up', () {
      final m = ListModel(items: items, cursor: 2);
      final (next, _) = m.update(_key('k'));
      expect((next as ListModel).cursor, equals(1));
    });

    test('down at last item stays at last', () {
      final m = ListModel(items: items, cursor: items.length - 1);
      final (next, _) = m.update(_namedKey('down'));
      expect((next as ListModel).cursor, equals(items.length - 1));
    });

    test('selected returns the item at cursor', () {
      final m = ListModel(items: items, cursor: 2);
      expect(m.selected?.title, equals('Cherry'));
    });

    test('selected returns null when list is empty', () {
      final m = ListModel(items: [const ListItem(title: 'only')]);
      // Force empty filtered list via impossible filter
      final (next, _) = m.update(_key('/'));
      final listNext = next as ListModel;
      final (next2, _) = listNext.update(_key('z'));
      final (next3, _) = (next2 as ListModel).update(_key('z'));
      expect((next3 as ListModel).selected, isNull);
    });

    test('navigation on an empty filtered result keeps a valid cursor', () {
      var model = ListModel(items: [const ListItem(title: 'only')]);
      for (final key in ['/', 'z', 'down', 'pgup', 'pgdown']) {
        final (next, _) = model.update(
            key == 'down' || key == 'pgup' || key == 'pgdown'
                ? _namedKey(key)
                : _key(key));
        model = next as ListModel;
        expect(model.cursor, 0);
        if (key != '/') expect(model.selected, isNull);
      }
    });

    test('filter controls still work when there are no source items', () {
      final empty = ListModel(items: const []);
      final (filtering, _) = empty.update(_key('/'));
      expect((filtering as ListModel).filterMode, isTrue);
      final (exited, _) = filtering.update(_namedKey('esc'));
      expect((exited as ListModel).filterMode, isFalse);
    });
  });

  group('ListModel filter mode', () {
    test('/ enters filter mode', () {
      final m = ListModel(items: items);
      final (next, _) = m.update(_key('/'));
      expect((next as ListModel).filterMode, isTrue);
    });

    test('typing in filter mode narrows items', () {
      final m = ListModel(items: items);
      var (next, _) = m.update(_key('/'));
      for (final char in 'App'.split('')) {
        (next, _) = (next as ListModel).update(_key(char));
      }
      final filtered = (next as ListModel).filteredItems;
      expect(filtered.length, equals(1));
      expect(filtered.first.title, equals('Apple'));
    });

    test('backspace removes last filter character', () {
      final m = ListModel(items: items, filter: 'App', filterMode: true);
      final (next, _) = m.update(_namedKey('backspace'));
      expect((next as ListModel).filter, equals('Ap'));
    });

    test('typing and backspacing treats emoji as one filter character', () {
      var model = ListModel(items: [const ListItem(title: '😀')]);
      var (next, _) = model.update(_key('/'));
      (next, _) = (next as ListModel).update(_key('😀'));
      model = next as ListModel;
      expect(model.filter, '😀');
      expect(model.selected?.title, '😀');
      (next, _) = model.update(_namedKey('backspace'));
      expect((next as ListModel).filter, isEmpty);
    });

    test('click row mapping accounts for only items with descriptions', () {
      final model = ListModel(
        items: const [
          ListItem(title: 'one', description: 'detail'),
          ListItem(title: 'two'),
          ListItem(title: 'three', description: 'detail'),
        ],
        height: 10,
        showDescription: true,
      );
      final (next, _) = model.update(MouseClickMsg(const Mouse(
        x: 0,
        y: 3,
        button: MouseButton.left,
      )));
      expect((next as ListModel).selected?.title, 'three');
    });

    test('backspace on empty filter exits filter mode', () {
      final m = ListModel(items: items, filter: '', filterMode: true);
      final (next, _) = m.update(_namedKey('backspace'));
      expect((next as ListModel).filterMode, isFalse);
    });

    test('esc in filter mode clears filter', () {
      final m = ListModel(items: items, filter: 'App', filterMode: true);
      final (next, _) = m.update(_namedKey('esc'));
      final nm = next as ListModel;
      expect(nm.filter, equals(''));
      expect(nm.filterMode, isFalse);
    });

    test('enter in filter mode exits filter mode, keeps filter', () {
      final m = ListModel(items: items, filter: 'App', filterMode: true);
      final (next, _) = m.update(_namedKey('enter'));
      final nm = next as ListModel;
      expect(nm.filterMode, isFalse);
      expect(nm.filter, equals('App'));
    });

    test('esc in normal mode with filter clears filter', () {
      final m = ListModel(items: items, filter: 'App', filterMode: false);
      final (next, _) = m.update(_namedKey('esc'));
      expect((next as ListModel).filter, equals(''));
    });

    group('moves through matches while typing', () {
      KeyMsg ctrl(String c) => KeyPressMsg(
          TeaKey(code: KeyCode.rune, text: c, modifiers: {KeyMod.ctrl}));
      ListModel send(ListModel m, KeyMsg k) => m.update(k).$1 as ListModel;
      // 'a' matches Apple, Banana and Date.
      ListModel typing() =>
          ListModel(items: items, filter: 'a', filterMode: true);

      test('down / ctrl+n select later matches and stay in filter mode', () {
        final matches = typing().filteredItems;
        expect(matches.length, greaterThanOrEqualTo(3));
        for (final down in [_namedKey('down'), ctrl('n')]) {
          var m = typing();
          m = send(m, down);
          expect(m.selected, same(matches[1]));
          m = send(m, down);
          expect(m.selected, same(matches[2]));
          expect(m.filter, 'a');
          expect(m.filterMode, isTrue);
        }
      });

      test('up / ctrl+p move back and stop at the first match', () {
        final matches = typing().filteredItems;
        for (final up in [_namedKey('up'), ctrl('p')]) {
          var m = send(send(typing(), _namedKey('down')), _namedKey('down'));
          m = send(m, up);
          expect(m.selected, same(matches[1]));
          m = send(send(m, up), up);
          expect(m.selected, same(matches[0]));
          expect(m.filter, 'a');
          expect(m.filterMode, isTrue);
        }
      });

      test('down stops at the last match', () {
        final matches = typing().filteredItems;
        var m = typing();
        for (var i = 0; i < matches.length + 2; i++) {
          m = send(m, _namedKey('down'));
        }
        expect(m.selected, same(matches.last));
      });

      test('j and k are still typed into the filter', () {
        final m = send(send(typing(), _key('j')), _key('k'));
        expect(m.filter, 'ajk');
        expect(m.filterMode, isTrue);
      });

      test('typing resets the cursor to the first match', () {
        final m = send(send(typing(), _namedKey('down')), _key('p'));
        expect(m.cursor, 0);
      });
    });

    test('filter resets cursor to 0', () {
      final m = ListModel(items: items, cursor: 3, filterMode: true);
      final (next, _) = m.update(_key('a'));
      expect((next as ListModel).cursor, equals(0));
    });
  });

  group('ListModel fuzzy match', () {
    test('matches prefix', () {
      final m = ListModel(items: items, filter: 'App');
      expect(m.filteredItems.map((i) => i.title), contains('Apple'));
    });

    test('matches subsequence', () {
      final m = ListModel(items: items, filter: 'at');
      // 'Date' contains 'a' then 't' — should match
      expect(m.filteredItems.map((i) => i.title), contains('Date'));
    });

    test('no match returns empty list', () {
      final m = ListModel(items: items, filter: 'zzz');
      expect(m.filteredItems, isEmpty);
    });

    test('empty filter returns all items', () {
      final m = ListModel(items: items);
      expect(m.filteredItems.length, equals(items.length));
    });

    test('filter is case-insensitive', () {
      final m = ListModel(items: items, filter: 'apple');
      expect(m.filteredItems.map((i) => i.title), contains('Apple'));
    });
  });

  group('ListModel view', () {
    test('view contains item titles', () {
      final m = ListModel(items: items);
      final v = m.view();
      expect(v.content, contains('Apple'));
      expect(v.content, contains('Banana'));
    });

    test('view contains filter input when in filter mode', () {
      final m = ListModel(items: items, filter: 'Ban', filterMode: true);
      final v = m.view();
      expect(v.content, contains('Ban'));
    });

    test('view contains status bar by default', () {
      final m = ListModel(items: items, showStatusBar: true);
      expect(m.view().content, contains('items'));
    });

    test('view shows filtered count in status bar', () {
      final m = ListModel(items: items, filter: 'App', showStatusBar: true);
      final v = m.view();
      expect(v.content, contains('1/5 items'));
    });

    test('view shows description when showDescription is true', () {
      final m = ListModel(items: items, showDescription: true);
      expect(m.view().content, contains('A red fruit'));
    });

    test('view hides description when showDescription is false', () {
      final m = ListModel(items: items, showDescription: false);
      expect(m.view().content, isNot(contains('A red fruit')));
    });

    test('view shows title when provided', () {
      final m = ListModel(items: items, title: 'My List');
      expect(m.view().content, contains('My List'));
    });
  });

  test('decoded wheel events scroll the cursor', () {
    final m = ListModel(items: items);
    final down =
        TerminalInputDecoder().feed(utf8.encode('\x1b[<65;5;6M')).single;
    final up = TerminalInputDecoder().feed(utf8.encode('\x1b[<64;5;6M')).single;
    final (a, _) = m.update(down);
    expect((a as ListModel).cursor, 1);
    final (b, _) = a.update(up);
    expect((b as ListModel).cursor, 0);
  });

  test('a filter can have a space; space means nothing outside it', () {
    final list = ListModel(items: const [
      ListItem(title: 'New York'),
      ListItem(title: 'Newark'),
      ListItem(title: 'Newy'),
    ], filterMode: true);
    Model next = list;
    for (final text in ['w', ' ', 'y']) {
      next =
          next.update(KeyPressMsg(TeaKey(code: KeyCode.rune, text: text))).$1;
    }
    expect((next as ListModel).filter, 'w y');
    expect(next.filteredItems.map((item) => item.title), ['New York']);
    final idle = ListModel(items: list.items);
    final space = KeyPressMsg(const TeaKey(code: KeyCode.rune, text: ' '));
    expect(idle.update(space).$1, same(idle));
  });
}
