// One Theme for a whole app, and a switcher for all the built-in ones.
// "auto" follows the terminal background: run it on a light and on a dark
// terminal. The other themes bring their own background.
// Up/down picks a theme. Tab moves the focus, and q quits.
// Run: dart run example/themes.dart

import 'dart:math';

import 'package:dart_tui/dart_tui.dart';

Future<void> main() async {
  await Program(options: [withAltScreen()]).run(ThemesDemo());
}

const _panes = ['themes', 'services', 'search'];

final class ThemesDemo extends Model {
  ThemesDemo({
    this.theme = Theme.auto,
    this.focus = 0,
    this.width = 0,
    this.height = 0,
    TableModel? table,
    TextInputModel? input,
  })  : table = table ??
            TableModel(
              columns: const [
                TableColumn(title: 'Service', width: 10),
                TableColumn(title: 'Status', width: 8),
                TableColumn(title: 'Load', width: 5),
              ],
              rows: const [
                ['api', 'ok', '42%'],
                ['worker', 'slow', '87%'],
                ['search', 'down', '0%'],
                ['mail 📬', 'ok', '12%'],
              ],
              styles: theme.tableStyles,
            ),
        input = input ??
            TextInputModel(
              placeholder: 'type to search',
              focused: false,
              styles: theme.inputStyles,
            );

  final Theme theme;
  final int focus, width, height;
  final TableModel table;
  final TextInputModel input;

  ThemesDemo _with({
    int? focus,
    int? width,
    int? height,
    TableModel? table,
    TextInputModel? input,
  }) =>
      ThemesDemo(
        theme: theme,
        focus: focus ?? this.focus,
        width: width ?? this.width,
        height: height ?? this.height,
        table: table ?? this.table,
        input: input ?? this.input,
      );

  /// Components keep the styles they were made with, so give them the new ones.
  ThemesDemo _withTheme(Theme next) => ThemesDemo(
        theme: next,
        focus: focus,
        width: width,
        height: height,
        table: table.copyWith(styles: next.tableStyles),
        input: input.copyWith(styles: next.inputStyles),
      );

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case WindowSizeMsg():
        return (_with(width: msg.width, height: msg.height), null);
      case FocusMsg() when identical(theme, Theme.auto):
        // The terminal may have changed between light and dark meanwhile.
        return (this, requestBackgroundColor);
      case KeyMsg(key: 'ctrl+c'):
        return (this, () => quit());
      case KeyMsg(key: 'q') when _panes[focus] != 'search':
        return (this, () => quit());
      case KeyMsg(key: 'tab'):
        final next = (focus + 1) % _panes.length;
        return (
          _with(
            focus: next,
            input: input.copyWith(focused: _panes[next] == 'search'),
          ),
          null
        );
    }
    switch (_panes[focus]) {
      case 'themes':
        if (msg is! KeyMsg) return (this, null);
        final step = switch (msg.key) { 'up' => -1, 'down' => 1, _ => 0 };
        if (step == 0) return (this, null);
        const all = Theme.builtIn;
        return (
          _withTheme(all[(all.indexOf(theme) + step) % all.length]),
          null
        );
      case 'services':
        final (next, cmd) = table.update(msg);
        return (_with(table: next as TableModel), cmd);
      default:
        final (next, cmd) = input.update(msg);
        return (_with(input: next as TextInputModel), cmd);
    }
  }

  /// A titled pane that gives its content the cells inside the border.
  CellLayout _pane(
          String title, LayoutSize size, View Function(int w, int h) body,
          {int? pane}) =>
      CellLayout(
        size: size,
        (w, h) => theme
            .pane(focused: pane == focus)
            // The border colour of some themes is too weak for text.
            .withBorderTitle(
                pane == focus ? ' $title ' : theme.muted.render(' $title '))
            .withWidth(max(0, w - 2))
            .withHeight(max(0, h - 2))
            .render(body(max(0, w - 2), max(0, h - 2)).content),
      );

  CellLayout get _screen => CellLayout.column([
        CellLayout.row(gap: 1, [
          _pane(
            'Theme',
            const LayoutSize.fixed(24),
            pane: 0,
            (w, h) => SelectListModel(
              items: [for (final theme in Theme.builtIn) theme.name],
              cursor: Theme.builtIn.indexOf(theme),
              styles: theme.selectListStyles,
            ).view(),
          ),
          CellLayout.column(size: const LayoutSize.fill(min: 20), [
            _pane(
                'Services',
                const LayoutSize.fill(min: 8),
                pane: 1,
                (w, h) => table.view()),
            _pane(
                'Search',
                const LayoutSize.fixed(3),
                pane: 2,
                (w, h) => input.view()),
            _pane('Messages', const LayoutSize.fixed(6), _messages),
          ]),
          _pane('Requests', const LayoutSize.fill(min: 20), _chart),
        ]),
        CellLayout(
          size: const LayoutSize.fixed(1),
          (w, h) => theme.muted
              .render(' ↑/↓ theme or row · tab focus · q quit (ctrl+c always)'),
        ),
      ]);

  View _messages(int w, int h) => newView([
        theme.success.render('ok     api 2.4.1 is live'),
        theme.warning.render('warn   worker is slow'),
        theme.error.render('error  search is down'),
        ProgressModel(
          fraction: 0.65,
          width: max(0, w - 12),
          label: 'Sync',
          styles: theme.progressStyles,
        ).view().content,
      ].join('\n'));

  View _chart(int w, int h) => LineChartModel(
        series: const [
          ChartSeries('api', [12, 18, 15, 24, 30, 28, 36, 41]),
          ChartSeries('worker', [30, 28, 33, 26, 22, 24, 18, 15]),
          ChartSeries('mail', [4, 6, 5, 9, 8, 12, 10, 14]),
        ],
        width: w,
        height: h,
        styles: theme.chartStyles,
      ).view();

  @override
  View view() => theme.paint(
        View(content: _screen.render(width, height), reportFocus: true),
      );
}
