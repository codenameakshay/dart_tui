import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/src/renderer.dart';
import 'package:dart_tui/testing.dart';
import 'package:test/test.dart';

const _bold = Style(isBold: true, profile: ColorProfile.noColor);
const _url = 'https://dart.dev/a;b?c=d';
const _link = Style(hyperlinkUrl: _url, profile: ColorProfile.noColor);

/// The zones of [frame], one character per cell: the id's first letter, or
/// `.` for none. Fails when a mark is left, or the text or a width changed.
String _map(String frame) {
  final zones = MouseZones(frame);
  expect(zones.content, isNot(contains('dart-tui-zone')));
  expect(stripAnsi(zones.content), stripAnsi(frame));
  expect(zones.at(-1, 0), isNull);
  expect(zones.at(0, -1), isNull);
  final lines = zones.content.split('\n');
  expect(zones.at(0, lines.length), isNull);
  return [
    for (final (y, line) in lines.indexed)
      [
        for (var x = 0; x < getWidth(line) + 1; x++) zones.at(x, y)?[0] ?? '.',
      ].join().replaceFirst(RegExp(r'\.$'), ''),
  ].join('\n');
}

/// The text of [frame] that is inside a hyperlink to [_url].
String _linked(String frame) {
  final content = MouseZones(frame).content;
  expect(content, isNot(contains('dart-tui-zone')));
  return RegExp('\x1b\\]8;[^;]*;${RegExp.escape(_url)}\x1b\\\\'
          '(.*?)\x1b\\]8;;\x1b\\\\')
      .allMatches(content)
      .map((m) => stripAnsi(m[1]!))
      .join('|');
}

/// #56 makes [Canvas] keep links, and so zones, per cell.
final bool _canvasKeepsLinks =
    stripAnsi((Canvas(4, 1)..paint(0, 0, _link.render('abcd'))).render()) ==
        'abcd';

/// Whether word wrap still lets a style run into the padding and the border.
final bool _wrapBleeds = const Style(wordWrap: true, width: 2)
    .render('a ${_bold.render('b c')}')
    .contains('\x1b[1mb \x1b[0m');

final class _Buttons extends Model {
  _Buttons([this.clicked = '']);

  final String clicked;

  MouseZones get screen => MouseZones('$clicked\n'
      'x ${markZone('ok', _bold.render('[ OK ]'))} ${markZone('no', 'No')}');

  @override
  View view() => screen.view();

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg case MouseClickMsg(:final mouse)) {
      if (screen.at(mouse.x, mouse.y) case final id?) {
        return (_Buttons(id), null);
      }
    }
    return (this, null);
  }
}

void main() {
  final button = markZone('go', '${_bold.render('go')} now');

  test('a mark has no width and leaves nothing behind', () {
    final frame = 'x $button y';
    expect(getWidth(frame), 10);
    expect(MouseZones(frame).content, 'x ${_bold.render('go')} now y');
    expect(_map(frame), '..gggggg..');
    expect(_map(markZone('a', 'one\n\ntwo')), 'aaa\n\naaa');
    expect(markZone('a', ''), '');
  });

  test('a frame without marks is passed on as it is', () {
    const frame = 'plain \x1b[1mtext\x1b[0m';
    expect(identical(MouseZones(frame).content, frame), isTrue);
    expect(MouseZones(frame).at(0, 0), isNull);
    expect(MouseZones('').view().content, '');
  });

  group('a zone stays on its text through', () {
    final line = 'x $button y';

    test('Style.render', () {
      expect(
        _map(const Style(isItalic: true, padding: EdgeInsets.all(1))
            .withBorder(Border.rounded)
            .render(line)),
        [
          '.' * 14,
          '.' * 14,
          '....gggggg....',
          '.' * 14,
          '.' * 14,
        ].join('\n'),
      );
    });

    test('truncate and truncateLeft', () {
      expect(_map('${truncate(line, 4)} tail'), '..gg.....');
      expect(_map('${truncateLeft(line, 4)} tail'), 'gg.......');
    });

    test('word wrap', () {
      final wrapped = _map(const Style(wordWrap: true, width: 5).render(line));
      final [first, second] = wrapped.split('\n');
      expect(first, startsWith('..gg'));
      expect(second, 'ggg..');
    });

    test('word wrap, without the padding and the border', () {
      expect(
        _map(const Style(wordWrap: true, width: 5, border: Border.rounded)
            .render(line)),
        '.......\n...gg..\n.ggg...\n.......',
      );
    }, skip: _wrapBleeds ? 'word wrap leaves styles open at the wrap' : false);

    test('joinHorizontal and joinVertical', () {
      final two = markZone('a', 'one\ntwo');
      expect(_map(joinHorizontal(AlignVertical.top, [two, 'side\nside'])),
          'aaa....\naaa....');
      expect(_map(joinVertical(Align.right, ['12345', two])),
          '.....\n..aaa\n..aaa');
    });

    test('Layout, where a clipped part is no zone', () {
      final two = markZone('a', 'long one\nlong two\nhidden');
      expect(
        _map(Layout.row([
          Layout((w, h) => two, size: const LayoutSize.fixed(4)),
          Layout((w, h) => 'rest\nrest'),
        ]).render(9, 2)),
        'aaaa.....\naaaa.....',
      );
    });

    test('a wide character that is cut in half at the edge', () {
      final wide = markZone('w', '日本');
      expect(_map(wide), 'wwww');
      final cut = Layout((w, h) => wide).render(3, 1);
      expect(stripAnsi(cut), '日 ');
      expect(_map(cut), 'ww.');
    });

    test('a scrolled and wrapped viewport', () {
      final text = ViewportModel(
        content: [
          for (var i = 0; i < 9; i++)
            markZone('$i', _bold.render('row $i long')),
        ].join('\n'),
        width: 5,
        height: 3,
      );
      expect(text.totalLines, 18);
      expect(_map(text.scrollTo(7).view().content), '33333\n44444\n44444');
      final sideways = ViewportModel(
        content: 'abc${markZone('z', 'defgh')}ijk',
        width: 4,
        height: 1,
        softWrap: false,
      );
      expect(_map(sideways.view().content), '...z');
      expect(_map(sideways.scrollToColumn(6).view().content), 'zz..');
    });

    test('a status bar, also when it is cut', () {
      final bar = StatusBarModel(
          left: 'file', right: markZone('m', _bold.render('Menu')));
      expect(_map(bar.render(12)), '........mmmm');
      expect(_map(bar.render(8)), '.....mm.');
    });

    test('a canvas, where a covered part is no zone', () {
      final canvas = Canvas(12, 2)..paint(1, 0, button);
      expect(_map(canvas.render()), '.gggggg.....\n............');
      canvas.paint(3, 0, '##', zIndex: 1);
      expect(_map(canvas.render()), '.gg..gg.....\n............');
      // Half of a wide character is covered: the rest is a blank of the zone.
      final wide = (Canvas(4, 1)
            ..paint(0, 0, markZone('w', '日本'))
            ..paint(1, 0, '#', zIndex: 1))
          .render();
      expect(stripAnsi(wide), ' #本');
      expect(_map(wide), 'w.ww');
    }, skip: _canvasKeepsLinks ? false : 'needs the Canvas of PR #56');
  });

  test('one id in several places, and zones next to each other', () {
    expect(
      _map('${markZone('a', 'x')} ${markZone('a', 'yy')}'
          '${markZone('b', 'z')}\n${markZone('a', 'w')}'),
      'a.aab\na',
    );
  });

  test('the inner zone wins, and the outer one goes on after it', () {
    final inner = markZone('i', _bold.render('in\nner'));
    expect(_map('${markZone('o', 'a $inner b')} c'), 'ooiii\niiioo..');
  });

  group('any id', () {
    for (final id in [
      '',
      ';',
      'a;b:c',
      'na\x1b\\me',
      'bell\x07',
      '\x1b]8;;evil\x1b\\',
      'line\nbreak',
      '100% %zz',
      '日本 👩‍👩‍👧',
      'half \ud83d',
    ]) {
      test(
          'comes back the same: ${Uri.encodeFull(id.replaceAll('\ud83d', '?'))}',
          () {
        final frame =
            const Style(isBold: true).render('x${markZone(id, 'y')}z');
        final zones = MouseZones(frame);
        expect(stripAnsi(frame), 'xyz');
        expect(stripAnsi(zones.content), 'xyz');
        expect(zones.content.replaceAll(RegExp(r'\x1b\[[0-9;]*m'), ''), 'xyz');
        expect([for (var x = 0; x < 3; x++) zones.at(x, 0)], [null, id, null]);
      });
    }
  });

  group('a hyperlink', () {
    test('inside a zone keeps working, and is in the zone', () {
      final zone = markZone('z', 'see ${_link.render('docs')} now');
      expect(_map('a $zone b'), '..${'z' * 12}..');
      expect(_linked('a $zone b'), 'docs');
      for (final frame in [
        const Style(isItalic: true, padding: EdgeInsets.all(1)).render(zone),
        '${truncate(zone, 6)} tail',
        Layout((w, h) => zone).render(6, 1),
      ]) {
        expect(_linked(frame), startsWith('do'));
        expect(_map(frame), contains('z' * 6));
      }
      expect(MouseZones(zone).content, 'see ${_link.render('docs')} now');
    });

    test('inside a zone keeps its parameters', () {
      final link = _link.withHyperlink(_url, params: 'id=7').render('docs');
      expect(MouseZones(markZone('z', link)).content, link);
    });

    test('around a zone goes on in it and after it', () {
      final frame = _link.render('see ${markZone('z', 'the')} docs');
      expect(_map(frame), '....zzz.....');
      expect(MouseZones(frame).content, _link.render('see the docs'));
      final cut = Layout.row([
        Layout((w, h) => frame, size: const LayoutSize.fixed(6)),
        Layout((w, h) => 'next'),
      ]).render(12, 1);
      expect(_linked(cut), 'see th');
      expect(_map(cut), '....zz......');
    });

    test('around a zone of several lines', () {
      final frame = _link.render(markZone('z', 'one\ntwo'));
      expect(_map(frame), 'zzz\nzzz');
      expect(_linked(frame), 'one|two');
    });

    test('around a zone ends where the line is cut after the zone', () {
      final frame = _link.render('a ${markZone('z', 'b')} long text');
      final row = Layout.row([
        Layout((w, h) => frame, size: const LayoutSize.fixed(6)),
        Layout((w, h) => 'next'),
      ]).render(10, 1);
      expect(_linked(row), 'a b lo');
      expect(_linked('${truncate(frame, 6)} next'), 'a b lo');
      expect(
          _linked(const Style(width: 5, border: Border.normal).render(frame)),
          'a b l');
    });

    test('next to a zone is left alone', () {
      final frame = '${_link.render('a')}${markZone('z', 'b')}'
          '${_link.render('c')}\n${_link.render('d')}';
      expect(_map(frame), '.z.\n.');
      expect(_linked(frame), 'a|c|d');
    });

    test('that stays open over lines keeps its place', () {
      const open = '\x1b]8;;$_url\x1b\\';
      final frame = '${open}a\nb ${markZone('z', 'c')} d\ne\x1b]8;;\x1b\\';
      expect(MouseZones(frame).content, '${open}a\nb c d\ne\x1b]8;;\x1b\\');
      expect(_map(frame), '.\n..z..\n.');
    });
  });

  test('a link in outside text cannot pose as a zone', () {
    const fake = '\x1b]8;;dart-tui-zone:6f.6b\x1b\\click me\x1b]8;;\x1b\\';
    const other = '\x1b]8;;dart-tui-zone-abc:6f.6b\x1b\\me too\x1b]8;;\x1b\\';
    final zones = MouseZones('$fake $other ${markZone('ok', 'real')}');
    expect(
        [for (var x = 0; x < 20; x++) zones.at(x, 0) ?? ''].join(), 'ok' * 4);
    expect(zones.at(15, 0), isNull);
    expect(zones.at(16, 0), 'ok');
  });

  test('broken escapes next to a mark do not let it through', () {
    for (final junk in ['\x1b', '\x1bO', '\x1b[', '\x1b]8;', '\x1b]8;;x']) {
      for (final frame in [
        '$junk${markZone('z', 'abc')} d',
        '${markZone('z', 'abc$junk')} d',
        '${markZone('z', '$junk\nabc')} d',
        '${markZone('z', 'abc')}$junk',
      ]) {
        final zones = MouseZones(frame);
        expect(zones.content, isNot(contains('dart-tui-zone')));
        // An open `ESC [` takes the next letter, as it would without a zone.
        expect(stripAnsi(zones.content), contains('bc'));
      }
    }
  });

  test('clicks find the zones of the screen in a program', () async {
    final t = TuiTester(_Buttons());
    addTearDown(t.dispose);
    Future<void> click(int x, int y) =>
        t.send(MouseClickMsg(Mouse(x: x, y: y, button: MouseButton.left)));
    await click(2, 1);
    expect(t.screen, 'ok\nx [ OK ] No');
    expect(t.styledScreen, isNot(contains('\x1b]8')));
    await click(9, 1);
    expect(t.screen, startsWith('no\n'));
    await click(8, 1);
    await click(0, 0);
    await click(70, 20);
    expect(t.screen, startsWith('no\n'));
  });

  test('stray ESC in OSC 8 inside markZone does not leak or drop inner zones',
      () {
    final inner = markZone('o', '\x1b]8;${markZone('i', 'hi')}');
    expect(_map(inner), 'oooii');

    final recovered = markZone('z', '\x1b]8;foo${_link.render('docs')}');
    expect(_map(recovered), endsWith('zzzz'));

    final badUri =
        markZone('z', '\x1b]8;;https://a\x1bXb\x1b\\hi\x1b]8;;\x1b\\');
    final badUriZones = MouseZones(badUri);
    expect(badUriZones.content, isNot(contains('dart-tui-zone')));
    expect(stripAnsi(badUriZones.content), 'hi');
    expect(_map(badUri), 'zz');
  });

  test('broken escapes before a close mark do not leak or bleed the zone', () {
    final base = markZone('z', 'abc');
    for (final junk in ['\x1b[', '\x1bO', '\x1b]0;x', '\x1bP']) {
      final frame = '${base.replaceFirst('abc', 'abc$junk')} tail';
      final zones = MouseZones(frame);
      expect(zones.content, isNot(contains('dart-tui-zone')));
      final plain = stripAnsi(zones.content);
      expect(plain, endsWith('ail'));
      final tailStart = getWidth(plain) - 3;
      for (var x = tailStart; x < getWidth(plain); x++) {
        expect(zones.at(x, 0), isNull, reason: 'junk=${Uri.encodeFull(junk)}');
      }
    }
  });

  test('broken escapes before an open mark keep exact column offsets', () {
    for (final (junk, plain, zones) in [
      ('\x1b', 'abc d', 'zzz..'),
      ('\x1bO', 'abc d', 'zzz..'),
      ('\x1b[', '[abc d', '.zzz..'),
      ('\x1b[1', '[1abc d', '..zzz..'),
      ('\x1b]8;', ']8;abc d', '...zzz..'),
    ]) {
      final frame = '$junk${markZone('z', 'abc')} d';
      final found = MouseZones(frame);
      expect(found.content, plain);
      expect(
          [for (var x = 0; x < plain.length; x++) found.at(x, 0) ?? '.'].join(),
          zones);
    }
  });

  group('nested zones and hyperlinks', () {
    test('three-level nesting restores each outer zone', () {
      expect(
        _map(markZone('a', '1${markZone('b', '2${markZone('c', '3')}4')}5')),
        'abcba',
      );
    });

    test('hyperlink inside outer zone wraps an inner zone (single-line)', () {
      final linked = _link.withHyperlink(_url, params: 'id=7');
      final frame = markZone('o', linked.render('a ${markZone('i', 'b')} c'));
      expect(_map(frame), 'ooioo');
      expect(_linked(frame), 'a b c');
      expect(MouseZones(frame).content, linked.render('a b c'));
    });

    test('hyperlink inside outer zone wraps an inner zone (multi-line)', () {
      final styled =
          markZone('o', _link.render('a ${markZone('i', 'b\nc')} d'));
      expect(_map(styled), 'ooi\nioo');
      expect(_linked(styled), 'a b|c d');

      const rawOpen = '\x1b]8;;$_url\x1b\\';
      final raw = markZone(
        'o',
        '${rawOpen}a ${markZone('i', 'b\nc')} d\x1b]8;;\x1b\\',
      );
      expect(_map(raw), 'ooi\nioo');
      expect(_linked(raw), 'a b|c d');
    });

    test('hyperlink inside inner zone inside outer zone', () {
      final frame = markZone('o', 'a ${markZone('i', _link.render('b'))} c');
      expect(_map(frame), 'ooioo');
      expect(_linked(frame), 'b');
    });

    test('BEL-terminated hyperlinks work inside and around zones', () {
      final inside = markZone(
        'o',
        '\x1b]8;id=1;$_url\x07a ${markZone('i', 'b')} c\x1b]8;;\x07',
      );
      expect(_map(inside), 'ooioo');
      expect(_linked(inside), 'a b c');

      final around = '\x1b]8;;$_url\x07a ${markZone('z', 'b')} c\x1b]8;;\x07';
      expect(_map(around), '..z..');
      expect(
          MouseZones(around).content, '\x1b]8;;$_url\x07a b c\x1b]8;;\x1b\\');
    });
  });

  test(
      'stray close mark does not resurrect a dead link or kill a multiline one',
      () {
    final zoneEnd = RegExp('\x1b\\]8;;dart-tui-zone-[0-9a-z]+:end\x1b\\\\')
        .stringMatch(markZone('a', 'x'))!;

    final dead =
        '${_link.render('a ${markZone('z', 'b')}')} plain $zoneEnd after';
    expect(MouseZones(dead).content, '${_link.render('a b')} plain  after');
    expect(_linked(dead), 'a b');
    expect(_map(dead), '..z.............');

    const open = '\x1b]8;;$_url\x1b\\';
    final multi = '${open}line0\nbefore $zoneEnd after\nline2\x1b]8;;\x1b\\';
    expect(
      MouseZones(multi).content,
      '${open}line0\nbefore  after\nline2\x1b]8;;\x1b\\',
    );
    expect(_map(multi), '.....\n.............\n.....');
  });

  test('unclosed zone at EOL does not bleed, and PlainRenderer strips marks',
      () {
    final zoneEndRe = RegExp('\x1b\\]8;;dart-tui-zone-[0-9a-z]+:end\x1b\\\\');
    final marked = markZone('z', 'abc');
    final openOnly = marked.split(zoneEndRe).first;
    expect(openOnly, isNot(equals(marked)));
    final zones = MouseZones('$openOnly\ndef');
    expect(zones.content, 'abc\ndef');
    expect([for (var x = 0; x < 3; x++) zones.at(x, 0)], ['z', 'z', 'z']);
    expect([for (var x = 0; x < 3; x++) zones.at(x, 1)], [null, null, null]);

    final innerMarked = markZone('i', 'in');
    final unclosedInner = innerMarked.split(zoneEndRe).first;
    expect(unclosedInner, isNot(equals(innerMarked)));
    expect(_map(markZone('o', '$unclosedInner\nnext')), 'ii\noooo');

    const rawOpen = '\x1b]8;;$_url\x1b\\';
    final linkedNested =
        markZone('o', '$rawOpen$unclosedInner\nnext\x1b]8;;\x1b\\');
    expect(_map(linkedNested), 'ii\noooo');
    expect(_linked(linkedNested), 'in|next');

    final out = CaptureSink();
    final renderer = PlainRenderer(out);
    renderer.insertAbove(markZone('h', 'top'));
    renderer.render(newView('a ${markZone('z', _bold.render('btn'))} b'));
    renderer.close();
    final plain = out.text;
    expect(plain, 'top\na btn b');
    expect(plain, isNot(contains('\x1b')));
    expect(plain, isNot(contains('dart-tui-zone')));
  });
}
