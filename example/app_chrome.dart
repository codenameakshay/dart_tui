// A two-pane reader: a list to click, a divider to drag, wrapped text with a
// scrollbar, and a status bar with buttons.
// Mouse: click a chapter or a button, drag the divider or the scrollbar,
// use the wheel on the text. Keys: the status bar has them, and tab goes to
// the next chapter.
// Run: dart run example/app_chrome.dart

import 'package:dart_tui/dart_tui.dart';

Future<void> main() async {
  await Program(
    options: [withAltScreen(), withMouseCellMotion()],
  ).run(ReaderDemo());
}

final class ReaderDemo extends Model implements KeyMap {
  ReaderDemo({
    this.width = 0,
    this.height = 0,
    this.chapter = 0,
    SplitPaneModel? split,
    ViewportModel? text,
    ScrollbarModel? scrollbar,
  })  : split =
            split ?? SplitPaneModel(ratio: 0.3, minFirst: 14, minSecond: 20),
        text = text ??
            ViewportModel(
              content: _chapters[chapter].$2,
              wordWrap: true,
              lineStyleBuilder: (line) => line == 0 ? _accent : const Style(),
            ),
        scrollbar = scrollbar ?? ScrollbarModel();

  final int width, height, chapter;
  final SplitPaneModel split;
  final ViewportModel text;
  final ScrollbarModel scrollbar;

  @override
  List<KeyBinding> get bindings => const [
        KeyBinding(keys: ['q'], help: (key: 'q', description: 'quit')),
        KeyBinding(
            keys: ['up', 'down'], help: (key: '↑/↓', description: 'scroll')),
        KeyBinding(
          keys: ['shift+left', 'shift+right'],
          help: (key: 'shift+←/→', description: 'resize'),
        ),
      ];

  // The whole screen. `view` draws it, and `update` asks it where things are.
  CellLayout get layout => CellLayout.column([
        split.layout(
          CellLayout(_chapterList),
          CellLayout.row(id: 'pane', gap: 1, [
            CellLayout(id: 'text', (w, h) => text.view().content),
            CellLayout(
              id: 'scrollbar',
              size: const LayoutSize.fixed(1),
              (w, h) => scrollbar.follow(text).render(h),
            ),
          ]),
        ),
        CellLayout(size: const LayoutSize.fixed(1), _statusBar),
      ]);

  late final MouseZones screen = MouseZones(layout.render(width, height));

  String _chapterList(int w, int h) => [
        _dim.render(' Chapters'),
        for (final (i, (title, _)) in _chapters.indexed)
          markZone(
            'chapter:$i',
            (i == chapter ? _selected : const Style())
                .withWidth(w)
                .render('${i == chapter ? '›' : ' '} $title'),
          ),
      ].join('\n');

  String _statusBar(int w, int h) => StatusBarModel(
        left: '${markZone('previous', '[ < ]')} ${markZone('next', '[ > ]')}',
        center: _chapters[chapter].$1,
        right: '${(text.scrollPercent * 100).round()}%',
        hints: HelpModel.fromKeyMap(this).entries,
      ).render(w);

  @override
  View view() => screen.view();

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case WindowSizeMsg():
        return (_with(width: msg.width, height: msg.height), null);
      case KeyPressMsg(key: 'q' || 'ctrl+c'):
        return (this, () => quit());
      case KeyPressMsg(key: 'tab'):
        return (_open(chapter + 1), null);
      case KeyPressMsg(key: 'shift+tab'):
        return (_open(chapter - 1), null);
      case MouseClickMsg(:final mouse) when mouse.button == MouseButton.left:
        switch (screen.at(mouse.x, mouse.y)) {
          case 'previous':
            return (_open(chapter - 1), null);
          case 'next':
            return (_open(chapter + 1), null);
          case final zone? when zone.startsWith('chapter:'):
            return (_open(int.parse(zone.split(':').last)), null);
        }
    }

    // The scrollbar, the divider and the text each take what is theirs.
    final rects = layout.rects(width, height);
    final (nextSplit, _) = split.copyWith(rect: rects[split.id]).update(msg);
    final (nextBar, _) =
        scrollbar.follow(text).copyWith(rect: rects['scrollbar']).update(msg);
    final scrolled = text.scrollTo(nextBar.offset);
    final (nextText, cmd) = switch (msg) {
      MouseWheelMsg(:final mouse)
          when !rects['pane']!.contains(mouse.x, mouse.y) =>
        (scrolled, null),
      _ => scrolled.update(msg),
    };
    return (
      _with(
        split: nextSplit,
        scrollbar: nextBar,
        text: nextText as ViewportModel,
      ),
      cmd,
    );
  }

  ReaderDemo _open(int index) => ReaderDemo(
        width: width,
        height: height,
        chapter: index % _chapters.length,
        split: split,
      )._with();

  /// A copy whose text fits its pane again.
  ReaderDemo _with({
    int? width,
    int? height,
    SplitPaneModel? split,
    ScrollbarModel? scrollbar,
    ViewportModel? text,
  }) {
    final next = ReaderDemo(
      width: width ?? this.width,
      height: height ?? this.height,
      chapter: chapter,
      split: split ?? this.split,
      scrollbar: scrollbar ?? this.scrollbar,
      text: text ?? this.text,
    );
    final pane = next.layout.rects(next.width, next.height)['text']!;
    return ReaderDemo(
      width: next.width,
      height: next.height,
      chapter: chapter,
      split: next.split,
      scrollbar: next.scrollbar,
      text: next.text.resize(pane.width, pane.height),
    );
  }
}

const _dim = Style(foregroundRgb: RgbColor(127, 132, 156));
const _accent = Style(foregroundRgb: RgbColor(203, 166, 247), isBold: true);
const _selected = Style(
  foregroundRgb: RgbColor(30, 30, 46),
  backgroundRgb: RgbColor(203, 166, 247),
);

final _chapters = [
  for (final (title, words) in const [
    ('Getting started', 'A model holds the state. Update takes a message. '),
    ('Layout', 'Rows and columns share the space there is. '),
    ('Mouse', 'A press, a drag and a release are three messages. '),
    ('日本語 text', 'Wide characters 文字 and emoji 👍 take two cells. '),
    ('Colours', 'Without colour the screen has to read just as well. '),
  ])
    (
      title,
      [title, for (var i = 1; i <= 12; i++) '\n$i. ${words * 4}'].join('\n')
    ),
];
