import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/testing.dart';
import 'package:test/test.dart';

const _plain = StatusBarStyles();
const List<HelpEntry> _hints = [
  (key: 'q', description: 'quit'),
  (key: '?', description: 'help'),
];

String _bar(
  int width, {
  String left = '',
  String center = '',
  String right = '',
  List<HelpEntry> hints = const [],
  StatusBarStyles styles = _plain,
}) =>
    StatusBarModel(
      left: left,
      center: center,
      right: right,
      hints: hints,
      styles: styles,
    ).render(width);

final class _Keys implements KeyMap {
  @override
  List<KeyBinding> get bindings => const [
        KeyBinding(keys: ['q'], help: (key: 'q', description: 'quit')),
        KeyBinding(
            keys: ['x'], help: (key: 'x', description: 'cut'), enabled: false),
      ];
}

void main() {
  test('left, centre and right are where they belong', () {
    expect(_bar(20, left: 'file', center: 'mid', right: '1:2'),
        'file    mid      1:2');
    expect(_bar(20, center: 'mid'), '        mid         ');
    expect(_bar(9, right: 'end'), '      end');
    expect(_bar(5), '     ');
  });

  test('the centre moves aside before anything is cut', () {
    expect(_bar(20, left: 'a long left', center: 'mid', right: 'r'),
        'a long left mid    r');
    expect(_bar(20, left: 'l', center: 'mid', right: 'a long right'),
        'l   mid a long right');
    expect(_bar(9, left: 'ab', center: 'mid', right: 'cd'), 'ab mid cd');
  });

  test('gives way in order: hints, centre, right, left', () {
    String at(int width) => _bar(width,
        left: 'left', center: 'centre', right: 'right', hints: _hints);
    expect(at(40), 'left        centre q quit · ? help right');
    expect(at(33), 'left centre q quit · ? help right');
    expect(at(32), 'left         centre q quit right');
    expect(at(24), 'left centre q quit right');
    expect(at(23), 'left    centre    right');
    expect(at(17), 'left centre right');
    expect(at(16), 'left cent… right');
    expect(at(13), 'left c… right');
    expect(at(12), 'left   right');
    expect(at(10), 'left right');
    expect(at(9), 'left rig…');
    expect(at(7), 'left r…');
    expect(at(6), 'left  ');
    expect(at(3), 'le…');
    expect(at(1), ' ');
    expect(at(0), '');
    expect(at(-3), '');
  });

  test('is exactly as wide as asked, whatever is in it', () {
    const parts = [
      '',
      'a',
      'a longer part',
      '日本語テキスト',
      '👩‍👩‍👧 family 👍🏽',
      'e\u0301'
    ];
    for (final left in parts) {
      for (final center in parts) {
        for (final right in parts) {
          for (var width = 1; width < 50; width++) {
            final bar = _bar(width,
                left: left,
                center: center,
                right: right,
                hints: _hints,
                styles: StatusBarStyles.defaults);
            expect(getWidth(bar), width,
                reason: '$width: "$left" "$center" "$right"');
          }
        }
      }
    }
  });

  test('stays on one line', () {
    expect(_bar(12, left: 'a\nb\tc\r\nd'), 'a b c d     ');
  });

  test('takes its hints from a key map, without the disabled keys', () {
    final hints = HelpModel.fromKeyMap(_Keys()).entries;
    expect(_bar(10, hints: hints), '    q quit');
  });

  test('the bar colour goes on after a part with its own style', () {
    const bar = StatusBarStyles(
        bar: Style(background256: 4, profile: ColorProfile.ansi256));
    final button =
        const Style(isBold: true, profile: ColorProfile.ansi256).render('ok');
    final out = _bar(8, left: '$button go', styles: bar);
    expect(
      out,
      '\x1b[48;5;4m\x1b[1mok\x1b[0m\x1b[48;5;4m go\x1b[0m'
      '\x1b[48;5;4m   \x1b[0m',
    );
  });

  test('NO_COLOR leaves no colour, and the text is the same', () {
    final saved = Style.defaultProfile;
    addTearDown(() => Style.defaultProfile = saved);
    Style.defaultProfile = ColorProfile.noColor;
    final out = _bar(40,
        left: 'left',
        center: 'centre',
        right: 'right',
        hints: _hints,
        styles: StatusBarStyles.defaults);
    expect(out, isNot(matches(RegExp(r'\x1b\[(?:[34]8|[349]\d|10\d)'))));
    expect(plainScreen(out), 'left        centre q quit · ? help right');
  });

  test('dark and light styles follow the background', () {
    expect(StatusBarStyles.forBackground(0x000000), StatusBarStyles.dark);
    expect(StatusBarStyles.forBackground(0xffffff), StatusBarStyles.light);
  });

  test('works as a model in a program', () async {
    final t = TuiTester(StatusBarModel(left: 'a', right: 'b', width: 10));
    addTearDown(t.dispose);
    await t.resize(3, 1);
    expect(t.screen, 'a        b');
  });

  test('lower-priority parts stay hidden once a higher-priority part overflows',
      () {
    expect(_bar(6, left: 'aaaa', center: 'c', right: 'bbbb'), 'aaaa  ');
    expect(_bar(1, left: 'hello', right: 'x'), ' ');
    expect(_bar(1, left: 'hello', center: 'x'), ' ');

    const styledHints = StatusBarStyles(
      hints: HelpStyles(
        description: Style(foreground256: 1, profile: ColorProfile.ansi256),
      ),
    );
    expect(
      _bar(
        1,
        left: 'hello',
        hints: const [(key: '', description: '')],
        styles: styledHints,
      ),
      ' ',
    );
    expect(
      _bar(
        6,
        left: 'aaaa',
        right: 'bbbb',
        hints: const [(key: '', description: '')],
        styles: styledHints,
      ),
      'aaaa  ',
    );
    expect(
      _bar(
        6,
        left: 'aaaa',
        center: 'bbbb',
        hints: const [(key: '', description: '')],
        styles: styledHints,
      ),
      'aaaa  ',
    );

    // Empty parts (and zero-width escape-only parts) do not count as overflowing.
    expect(_bar(5, left: '', right: 'ok'), '   ok');
    expect(_bar(5, left: 'hello', center: '\x1b[31m\x1b[0m'), 'hello');
    expect(
      _bar(
        10,
        left: 'a',
        center: 'b',
        hints: const [(key: 'q', description: 'quit')],
      ),
      'a b q quit',
    );
    // Wide-char truncation at cells == 2 is preserved.
    expect(_bar(2, left: '日本語'), '… ');
  });

  test(
      'sanitizes breaks, tabs, controls, broken escapes and standalone marks '
      'in parts and hints', () {
    expect(
      _bar(
        20,
        hints: const [(key: 'q\n1', description: 'go\tnow\r\nok')],
      ),
      '       q 1 go now ok',
    );

    const nasty = [
      '\x1b',
      'a\x1b',
      'a\x1bO',
      'a\x1b[',
      'a\x1b[31',
      'a\x1b]8;;x',
      'a\x1bPfoo',
      'a\vb\fc\bd\x9be',
      '\uFE0Fa',
      '\u20E3a',
      '\u{1F3FD}a',
      '\u0301a',
      'a\x1b[31m\uFE0Fb',
      'a\x1b[31m\u20E3b',
      'a\x1b[31m\u{1F3FD}b',
      '👨\u200d',
      'a\u200d',
    ];
    final forbiddenControls = RegExp(r'[\x00-\x1f\x7f-\x9f]');

    for (final sample in nasty) {
      for (final width in [1, 2, 4, 8, 20]) {
        for (final styles in [_plain, StatusBarStyles.defaults]) {
          final fromParts = _bar(
            width,
            left: sample,
            center: sample,
            right: sample,
            styles: styles,
          );
          expect(getWidth(fromParts), width,
              reason: 'parts width=$width sample=${sample.codeUnits}');
          expect(stripAnsi(fromParts), isNot(matches(forbiddenControls)),
              reason: 'parts controls width=$width sample=${sample.codeUnits}');

          final fromHints = _bar(
            width,
            left: 'x',
            hints: [(key: sample, description: sample)],
            styles: styles,
          );
          expect(getWidth(fromHints), width,
              reason: 'hints width=$width sample=${sample.codeUnits}');
          expect(stripAnsi(fromHints), isNot(matches(forbiddenControls)),
              reason: 'hints controls width=$width sample=${sample.codeUnits}');
        }
      }
    }

    final marked = _bar(
      18,
      left: markZone('save', 'Save'),
      right: markZone('info', '1:2'),
      hints: [(key: markZone('quit', 'q'), description: 'quit')],
      styles: StatusBarStyles.defaults,
    );
    expect(getWidth(marked), 18);
    final zones = MouseZones(marked);
    expect(zones.at(0, 0), 'save');
    expect(zones.at(3, 0), 'save');
    expect(zones.at(4, 0), isNull);
    expect(zones.at(8, 0), 'quit');
    expect(zones.at(9, 0), isNull);
    expect(zones.at(15, 0), 'info');
    expect(zones.at(17, 0), 'info');

    final truncatedMarked = _bar(
      4,
      left: markZone('save', 'SaveNow'),
      styles: StatusBarStyles.defaults,
    );
    expect(getWidth(truncatedMarked), 4);
    final truncatedZones = MouseZones(truncatedMarked);
    expect(truncatedZones.at(0, 0), 'save');
    expect(truncatedZones.at(2, 0), 'save');
    expect(truncatedZones.at(3, 0), isNull);
  });

  test('the bar goes on after every kind of reset in a part', () {
    const styles = StatusBarStyles(
      bar: Style(background256: 4, profile: ColorProfile.ansi256),
      left: Style(isBold: true),
    );
    const open = '\x1b[48;5;4m';
    for (final (codes, own) in [
      ('\x1b[m', ''),
      ('\x1b[0m', ''),
      ('\x1b[0;31m', '\x1b[31m'),
      ('\x1b[31m\x1b[00;32m', '\x1b[32m'),
      ('\x1b[38;5;0m', '\x1b[38;5;0m'),
    ]) {
      expect(
        _bar(3, left: 'a${codes}b', styles: styles),
        '$open\x1b[1ma\x1b[0m$open\x1b[1m${own}b\x1b[0m$open \x1b[0m',
        reason: codes.substring(1),
      );
    }
  });

  test('only colours and attributes of a style apply, the part over the bar',
      () {
    final styles = StatusBarStyles(
      bar: Style(
        foregroundRgb: const RgbColor(200, 200, 200),
        backgroundRgb: const RgbColor(10, 20, 30),
        padding: const EdgeInsets.all(2),
        border: Border.rounded,
        width: 40,
        height: 3,
        transform: (s) => '[$s]',
        hyperlinkUrl: 'https://example.com',
        profile: ColorProfile.trueColor,
      ),
      left: const Style(foreground256: 196, profile: ColorProfile.trueColor),
    );
    expect(
      _bar(4, left: 'ab', styles: styles),
      '\x1b[38;2;200;200;200m\x1b[48;2;10;20;30m\x1b[38;5;196mab\x1b[0m'
      '\x1b[38;2;200;200;200m\x1b[48;2;10;20;30m  \x1b[0m',
    );
  });

  test('a link and a zone in a part keep working', () {
    const link = Style(hyperlinkUrl: 'https://dart.dev');
    final bar = MouseZones(_bar(7,
        left: link.render('a ${markZone('z', 'b')} long'),
        styles: StatusBarStyles.defaults));
    expect(bar.at(2, 0), 'z');
    expect(bar.at(3, 0), isNull);
    final parts = bar.content.split('\x1b]8;;\x1b\\');
    expect(stripAnsi(parts.first), 'a b lo');
    expect(stripAnsi(parts.last), '…');
  });
}
