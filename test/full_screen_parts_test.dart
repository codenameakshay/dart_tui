// The parts of a full-screen app together: styled text in a viewport with a
// scrollbar, modals and toasts over split panes with clickable zones, and a
// themed form in a modal over a markdown page with a picture.
// Each part has its own tests. These find faults that only show when one
// part's output goes through another.
import 'dart:math';

import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/src/ansi_state.dart';
import 'package:dart_tui/testing.dart';
import 'package:test/test.dart';

import 'png_bytes.dart';

/// A character and what a terminal has switched on for it.
typedef _Cell = (String text, String style);

/// The rows of [text] as a terminal shows them.
List<List<_Cell>> _draw(String text) {
  final rows = [<_Cell>[]];
  final on = <int, String>{}; // By the first code that sets it.
  var link = '';
  for (final AnsiToken(:value, :isControl) in tokenizeAnsi(text)) {
    if (value == '\n') {
      rows.add([]);
    } else if (!isControl) {
      final style = [for (final code in on.keys.toList()..sort()) on[code]];
      rows.last.add((value, '${style.join(' ')}|$link'));
    } else if (_sgr.firstMatch(value) case final match?) {
      final codes = match[1]!.isEmpty ? ['0'] : match[1]!.split(';');
      for (var i = 0; i < codes.length; i++) {
        final code = int.parse(codes[i]);
        switch (code) {
          case 0:
            on.clear();
          case 22:
            on
              ..remove(1)
              ..remove(2);
          case >= 23 && <= 29:
            on.remove(code - 20);
          case 39 || 49:
            on.remove(code - 1);
          case 38 || 48:
            final end = i + (codes[i + 1] == '2' ? 5 : 3);
            on[code] = codes.sublist(i, end).join(';');
            i = end - 1;
          case >= 30 && <= 37 || >= 90 && <= 97:
            on[38] = '$code';
          case >= 40 && <= 47 || >= 100 && <= 107:
            on[48] = '$code';
          default:
            on[code] = '$code';
        }
      }
    } else if (_link.firstMatch(value) case final match?) {
      link = match[1]!;
    }
  }
  return rows;
}

final _sgr = RegExp(r'^\x1b\[([0-9;]*)m$');
final _link = RegExp(r'^\x1b\]8;[^;]*;(.*?)(?:\x07|\x1b\\)$');

/// Whether [row] leaves a style or link on for what is next to it.
bool _leaks(String row) {
  final state = AnsiStateTracker();
  for (final token in tokenizeAnsi(row)) {
    if (token.isControl) state.accept(token.value);
  }
  return state.closeSequence.isNotEmpty;
}

const _words = [
  'one', 'a', 'Layout', '日本語', '👍🏽', 'xxxxxxxxxxxxxx', //
  'é', '✓', 'of', 'the-end', '  ', '⚠️',
];

/// Random lines, and the same lines with styles, links and zones.
({String plain, String styled}) _randomText(int seed) {
  final random = Random(seed);
  final plain = StringBuffer(), styled = StringBuffer();
  for (var i = 0; i < 40; i++) {
    final word = _words[random.nextInt(_words.length)];
    final end = i % 9 == 8 ? '\n' : ' ';
    plain.write('$word$end');
    styled
      ..write(switch (random.nextInt(7)) {
        0 => '\x1b[31m$word\x1b[39m',
        1 => '\x1b[1;44m$word\x1b[0m',
        2 => '\x1b[4m$word\x1b[24m',
        3 => '\x1b]8;;https://example.com\x1b\\$word\x1b]8;;\x1b\\',
        4 => '\x1b[38;2;9;99;200m$word', // Stays on until something ends it.
        5 => markZone('$i', word),
        _ => word,
      })
      ..write(end);
  }
  return (plain: '$plain', styled: '$styled');
}

/// The characters of [cells] that show, with their styles.
List<_Cell> _visible(Iterable<_Cell> cells) => [
      for (final cell in cells)
        if (cell.$1.trim().isNotEmpty) cell
    ];

/// A page of markdown under a picture, and a form in a modal over it. Every
/// colour comes from [theme]; `ctrl+t` takes the next one.
final class _TripApp extends Model {
  _TripApp({
    required this.picture,
    this.theme = Theme.githubLight,
    this.width = 0,
    this.height = 0,
    ModalModel? modal,
    this.answer,
  }) : modal = modal ?? ModalModel(dim: false, styles: theme.modalStyles);

  final ImageModel picture;
  final Theme theme;
  final int width, height;
  final ModalModel modal;
  final FormValues? answer;

  static const _page = '''
# यात्रा

| शहर | कीमत |
|-----|-----:|
| हिन्दी | १२ |
| กำ | 7 |
| Oslo | 40 |

A **bold** word, `code` and [a link](https://example.com).
''';

  Form get form => Form(
        [
          Group.rows([
            [
              Field.date(key: 'from', title: 'प्रस्थान'),
              Field.date(key: 'to', title: 'Return', optional: true),
            ],
          ])
        ],
        styles: theme.formStyles,
        validate: (v) {
          final from = v.get<CalendarDate>('from')!;
          final to = v.get<CalendarDate>('to');
          return {
            'to': to != null && to.compareTo(from) < 0 ? 'Too early.' : null,
          };
        },
      );

  _TripApp _with({
    Theme? theme,
    int? width,
    int? height,
    ModalModel? modal,
    FormValues? answer,
  }) =>
      _TripApp(
        picture: picture,
        theme: theme ?? this.theme,
        width: width ?? this.width,
        height: height ?? this.height,
        modal: modal ?? this.modal,
        answer: answer ?? this.answer,
      );

  /// The page without the modal.
  String get page => CellLayout.column([
        CellLayout(
            size: const LayoutSize.fixed(4),
            (w, h) => theme
                .pane(focused: true)
                .withWidth(max(0, w - 2))
                .withHeight(max(0, h - 2))
                .render(picture.view().content)),
        CellLayout((w, h) => ViewportModel(
              content: renderMarkdown(_page, width: w, hyperlinks: true),
              width: max(1, w),
              height: max(1, h),
            ).view().content),
      ]).render(width, height);

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg case KeyPressMsg(key: 'ctrl+t')) {
      final themes = Theme.builtIn;
      final next = themes[(themes.indexOf(theme) + 1) % themes.length];
      return (
        _with(theme: next, modal: modal.withStyles(next.modalStyles)),
        null
      );
    }
    final (next, cmd) = modal.update(msg);
    if (modal.captures(msg)) return (_with(modal: next), cmd);
    switch (msg) {
      case WindowSizeMsg():
        return (
          _with(modal: next, width: msg.width, height: msg.height),
          cmd,
        );
      case KeyPressMsg(key: 'n'):
        final (opened, openCmd) = next.open(form, id: 'trip', title: 'यात्रा');
        return (_with(modal: opened), batch([cmd, openCmd]));
      case ModalClosedMsg(id: 'trip', value: final FormValues values):
        return (_with(modal: next, answer: values), cmd);
    }
    return (_with(modal: next), cmd);
  }

  @override
  View view() => theme.paint(modal.over(newView(page)));
}

void main() {
  setUp(() {
    final profile = Style.defaultProfile;
    final dark = Style.hasDarkBackground;
    Style.defaultProfile = ColorProfile.trueColor;
    Style.hasDarkBackground = true;
    addTearDown(() {
      Style.defaultProfile = profile;
      Style.hasDarkBackground = dark;
    });
  });

  test('styled text wraps like plain text and keeps its styles', () {
    for (var seed = 0; seed < 60; seed++) {
      final (:plain, :styled) = _randomText(seed);
      final wanted = _visible(_draw(styled).expand((row) => row));
      final wordWrap = seed.isEven;
      var text = ViewportModel(content: styled, wordWrap: wordWrap);
      var same = ViewportModel(content: plain, wordWrap: wordWrap);
      for (final width in [30, 5, 17]) {
        final reason = 'seed $seed, width $width, wordWrap $wordWrap';
        text = text.resize(width, 200);
        same = same.resize(width, 200);
        final rows = text.view().content.split('\n');
        expect(rows.map(stripAnsi).join('\n'), same.view().content,
            reason: reason);
        expect(rows.map(getWidth), everyElement(lessThanOrEqualTo(width)),
            reason: reason);
        expect(rows.where(_leaks), isEmpty, reason: reason);
        // Each row alone, because that is how CellLayout and Canvas place it.
        expect(_visible(rows.expand((row) => _draw(row).single)), wanted,
            reason: reason);

        final scrolled = text.resize(width, 3).scrollTo(2);
        final bar = ScrollbarModel().follow(scrolled);
        expect((bar.total, bar.visible, bar.offset), (same.totalLines, 3, 2),
            reason: reason);
      }
    }
  });

  test('a search marks the same letters in styled and in plain text', () {
    List<String> search(String content) => ViewportModel(
          content: content,
          width: 12,
          height: 200,
          wordWrap: true,
          highlightStyle: const Style(isReverse: true),
        ).withSearch('Layout').view().content.split('\n');
    final seven = RegExp(r'(?:^| )7(?=[ |])(?=[^|]*\|)');
    String markRow(String r) =>
        _draw(r).single.map((c) => seven.hasMatch(c.$2) ? '^' : '.').join();
    _Cell unmark(_Cell c) => (c.$1, c.$2.replaceFirst(seven, '').trimLeft());
    var marked = 0;
    for (var seed = 0; seed < 30; seed++) {
      final (:plain, :styled) = _randomText(seed);
      final rows = search(styled);
      final expected = search(plain).map(markRow).join('\n');
      expect(rows.map(markRow).join('\n'), expected, reason: 'seed $seed');
      expect(rows.where(_leaks), isEmpty, reason: 'seed $seed');
      expect(_visible(rows.expand((r) => _draw(r).single)).map(unmark),
          _visible(_draw(styled).expand((row) => row)),
          reason: 'seed $seed');
      marked += '^'.allMatches(expected).length;
    }
    expect(marked, greaterThan(0));
  });

  for (final profile in [ColorProfile.trueColor, ColorProfile.ansi]) {
    test('a modal and toasts over split panes ($profile)', () {
      Style.defaultProfile = profile;
      final text =
          ViewportModel(content: _randomText(3).styled, wordWrap: true);
      final screen = CellLayout.column([
        SplitPaneModel(ratio: 0.4).layout(
          CellLayout((w, h) => [
                for (var i = 0; i < h; i++)
                  markZone(
                      'row:$i',
                      const Style(foregroundRgb: RgbColor(1, 200, 9))
                          .withWidth(w)
                          .render('item $i 日本')),
              ].join('\n')),
          CellLayout.row([
            CellLayout((w, h) => Style(
                  border: Border.rounded,
                  borderForeground: const RgbColor(90, 90, 200),
                  isBold: true,
                  width: max(0, w - 2),
                  height: max(0, h - 2),
                ).render(
                    text.resize(max(1, w - 2), max(1, h - 2)).view().content)),
            CellLayout(
              size: const LayoutSize.fixed(1),
              (w, h) => ScrollbarModel().follow(text.resize(20, h)).render(h),
            ),
          ]),
        ),
        CellLayout(
          size: const LayoutSize.fixed(1),
          (w, h) =>
              StatusBarModel(left: markZone('menu', '[Menu]'), right: '12:4')
                  .render(w),
        ),
      ]);

      var compared = 0;
      for (final (width, height) in [(80, 24), (25, 8), (1, 1)]) {
        final frame = screen.render(width, height);
        final behind = _draw(frame);
        if (width == 80) {
          final r = behind[1], left = r.indexWhere((c) => c.$1 == '│') + 1;
          final inner = _visible(
              r.sublist(left + 1, r.indexWhere((c) => c.$1 == '│', left + 1)));
          expect(r[left].$1 == '│' && inner.isNotEmpty, isTrue);
          expect(inner.map((c) => c.$2.split('|').first.split(' ')),
              everyElement(contains('1')));
        }
        for (final (child, dim) in [
          (DialogModel.confirm('Delete 日本語 ✓?'), false),
          (DialogModel.confirm('Delete 日本語 ✓?'), true),
          (
            CommandPaletteModel<int>(commands: [
              for (var i = 0; i < 30; i++)
                PaletteCommand('Command $i ✓', group: 'G${i % 3}', value: i),
            ]),
            false
          ),
        ]) {
          final size = WindowSizeMsg(width, height);
          final modal = ModalModel(dim: dim).open(child).$1.update(size).$1;
          final rect = modal.rect!;
          final view = modal.over(newView(frame));
          final toasts = ToastModel().update(size).$1;
          final withToast = toasts.show('Saved ✓ 日本').$1.over(view);
          for (final shown in [view, withToast]) {
            final rows = shown.content.split('\n');
            final reason = '$width x $height, dim $dim, ${child.runtimeType}';
            expect(rows, hasLength(height), reason: reason);
            expect(rows.map(getWidth), everyElement(width), reason: reason);
            expect(rows.where(_leaks), isEmpty, reason: reason);
          }
          if (width >= 25) {
            expect(stripAnsi(view.content),
                contains(child is DialogModel ? 'Delete' : 'Command'));
            expect(stripAnsi(withToast.content), contains('Saved ✓ 日本'));
          }

          // Rows without the modal keep their text and styles (or turn dim).
          final drawn = _draw(view.content);
          for (var y = 0; y < height; y++) {
            if (y >= rect.y && y < rect.bottom) continue;
            expect(drawn[y],
                dim ? [for (final (ch, _) in behind[y]) (ch, '2|')] : behind[y],
                reason: '$width x $height, row $y, dim $dim');
            compared++;
          }

          // A covered zone cannot be clicked. The dimmed view has no zones.
          final zones = MouseZones(view.content), free = MouseZones(frame);
          for (var y = 0; y < height; y++) {
            for (var x = 0; x < width; x++) {
              // Next to the box, half of a wide character can be covered.
              if (!rect.contains(x, y) &&
                  (rect.contains(x - 1, y) || rect.contains(x + 1, y))) {
                continue;
              }
              final wanted = dim || rect.contains(x, y) ? null : free.at(x, y);
              expect(zones.at(x, y), wanted,
                  reason: '$width x $height at $x,$y, dim $dim');
            }
          }
        }
      }
      expect(compared, greaterThan(20));
    });
  }

  for (final protocol in [ImageProtocol.halfBlocks, ImageProtocol.kitty]) {
    test('a themed form in a modal over markdown and a picture ($protocol)',
        () {
      final picture = ImageModel(
        bytes: solidPng(8, 4, [200, 80, 10]),
        width: 4,
        alt: 'Orange',
        protocol: protocol,
      );
      final isKitty = protocol == ImageProtocol.kitty;
      expect(picture.init(), isKitty ? isNotNull : isNull);
      expect(picture.dispose(), isKitty ? isNotNull : isNull);
      Model app = _TripApp(picture: picture);
      _TripApp trip() => app as _TripApp;
      void send(Msg msg) => app = app.update(msg).$1;

      send(WindowSizeMsg(80, 24));
      send(keyPressFor('n'));
      for (final digit in '20270314'.split('')) {
        send(keyPressFor(digit));
      }
      final themes = <String>{};
      final looks = <String, String>{};
      var compared = 0;
      for (var i = 0; i < Theme.builtIn.length; i++) {
        themes.add(trip().theme.name);
        for (final (width, height) in [(80, 24), (31, 12), (9, 5), (1, 1)]) {
          send(WindowSizeMsg(width, height));
          final reason = '${trip().theme.name}, $width x $height';
          final view = app.view();
          final rows = view.content.split('\n');
          expect(rows, hasLength(height), reason: reason);
          expect(rows.map(getWidth), everyElement(width), reason: reason);
          expect(rows.where(_leaks), isEmpty, reason: reason);

          // Rows without the modal are the page, with its colours.
          final rect = trip().modal.rect!;
          final drawn = _draw(view.content), page = _draw(trip().page);
          for (var y = 0; y < height; y++) {
            if (y >= rect.y && y < rect.bottom) continue;
            expect(drawn[y], page[y], reason: '$reason, row $y');
            compared++;
          }
          if (width == 80) {
            looks[trip().theme.name] = view.content;
            // Theme.paint colours every theme but auto, which stays bare.
            final painted = trip().theme != Theme.auto;
            expect(view.backgroundColor, painted ? isNotNull : isNull,
                reason: reason);
            expect(view.foregroundColor, painted ? isNotNull : isNull,
                reason: reason);
            // The picture is drawn, not its alt text or nothing.
            expect(stripAnsi(trip().page), isNot(contains('Orange')),
                reason: reason);
            expect(trip().page, contains(isKitty ? '\u{10eeee}' : '▀'),
                reason: reason);
            final text = stripAnsi(view.content);
            expect(text, contains('2027-03-14'), reason: reason);
            // The table is behind the modal or next to it, and its lines are
            // one below the other, whatever the script.
            final table = stripAnsi(trip().page)
                .split('\n')
                .where((row) => row.contains('│'))
                .where((row) => row.contains(RegExp('हिन्दी|กำ|Oslo')))
                .map((row) => getWidth(row.substring(0, row.indexOf('│'))));
            expect(table, hasLength(3), reason: reason);
            // Terminals draw the Hindi word in five cells, then a space.
            expect(table.toSet(), {6}, reason: reason);
            // The open modal has the border of the new theme.
            final box = trip().theme.modalStyles.box.render('x');
            expect(drawn[rect.y], contains(_draw(box).first[1]),
                reason: reason);
          }
        }
        send(keyPressFor('ctrl+t'));
      }
      expect(themes, hasLength(Theme.builtIn.length));
      // On a dark terminal, auto has the colours of catppuccin.
      expect(looks['auto'], looks['catppuccin']);
      expect(looks.values.toSet(), hasLength(Theme.builtIn.length - 1));
      expect(compared, greaterThan(50));
    });
  }

  test('the same app in a program: a rule, a theme switch, the answer',
      () async {
    final t = TuiTester(
      _TripApp(
        picture: ImageModel(
          bytes: solidPng(8, 4, [200, 80, 10]),
          width: 4,
          protocol: ImageProtocol.halfBlocks,
        ),
      ),
    );
    addTearDown(t.dispose);
    await t.waitFor((screen) => screen.contains('Oslo'));
    await t.press('n');
    await t.type('20270314');
    await t.press('tab');
    await t.type('20270301');
    await t.press('enter');
    await t.waitFor((screen) => screen.contains('Too early.'));
    expect(t.screen, contains('Return'));
    await t.press('ctrl+t');
    await t.resize(1, 1);
    await t.resize(80, 24);
    expect(t.screen, contains('Too early.'));
    for (var day = 1; day < 21; day++) {
      await t.press('up');
    }
    await t.press('enter');
    final app = await _closed(t);
    expect(app.answer!.get<CalendarDate>('from'), CalendarDate(2027, 3, 14));
    expect(app.answer!.get<CalendarDate>('to'), CalendarDate(2027, 3, 21));
    expect(app.theme, isNot(Theme.githubLight));
  });
}

/// Waits until the modal of [t] is closed, quits, and returns the app.
Future<_TripApp> _closed(TuiTester t) async {
  await t.waitFor((screen) => !screen.contains('Return'));
  return (await t.quit()).model! as _TripApp;
}
