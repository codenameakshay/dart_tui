// Rows and columns that share the window: fixed, percent and fill sizes.
// Arrow keys squeeze the layout, so you can watch it reflow. Tab or a click
// moves the focus. Resizing the terminal works too.
// Run: dart run example/layout.dart

import 'dart:math';

import 'package:dart_tui/dart_tui.dart';

Future<void> main() async {
  await Program(
    options: [withAltScreen(), withMouseCellMotion()],
  ).run(LayoutDemo());
}

const _panes = ['sidebar', 'main', 'log', 'aside'];

final class LayoutDemo extends Model {
  LayoutDemo({
    this.width = 0,
    this.height = 0,
    this.narrower = 0,
    this.shorter = 0,
    this.focus = 'main',
  });

  final int width, height, narrower, shorter;
  final String focus;

  /// The whole screen. `view` draws it, and `update` asks it where a click was.
  CellLayout get screen => CellLayout.column([
        CellLayout(_header, size: const LayoutSize.fixed(1)),
        CellLayout.row([
          CellLayout.column(size: LayoutSize.fixed(max(1, width - narrower)), [
            CellLayout.row(
              size: LayoutSize.fixed(max(1, height - 2 - shorter)),
              gap: 1,
              [
                _pane('sidebar', 'percent(25, min: 14)',
                    const LayoutSize.percent(25, min: 14)),
                CellLayout.column(size: const LayoutSize.fill(min: 12), [
                  _pane('main', 'fill(weight: 2)',
                      const LayoutSize.fill(weight: 2)),
                  _pane('log', 'fill(min: 3)', const LayoutSize.fill(min: 3)),
                ]),
                _pane('aside', 'fixed(16)', const LayoutSize.fixed(16)),
              ],
            ),
          ]),
        ]),
        CellLayout(_help, size: const LayoutSize.fixed(1)),
      ]);

  CellLayout _pane(String name, String rule, LayoutSize size) => CellLayout(
        id: name,
        size: size,
        (w, h) => Style(
          border: name == focus ? Border.thick : Border.rounded,
          borderForeground: name == focus
              ? const RgbColor(203, 166, 247)
              : const RgbColor(88, 91, 112),
          borderTitle: ' $name ',
          width: w - 2,
          height: max(0, h - 2),
        ).render('$w x $h\n${_wrapped.withWidth(w - 2).render(rule)}'),
      );

  String _header(int w, int h) => '${_accent.render(' Layout')}  focus: $focus';

  String _help(int w, int h) =>
      _dim.render(' ←/→ width · ↑/↓ height · tab or click focus · q quit');

  LayoutDemo _with({
    int? width,
    int? height,
    int? narrower,
    int? shorter,
    String? focus,
  }) {
    final w = width ?? this.width, h = height ?? this.height;
    return LayoutDemo(
      width: w,
      height: h,
      narrower: (narrower ?? this.narrower).clamp(0, max(0, w - 1)),
      shorter: (shorter ?? this.shorter).clamp(0, max(0, h - 3)),
      focus: focus ?? this.focus,
    );
  }

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case WindowSizeMsg():
        return (_with(width: msg.width, height: msg.height), null);
      case MouseClickMsg(:final mouse):
        for (final MapEntry(key: id, value: rect)
            in screen.rects(width, height).entries) {
          if (rect.contains(mouse.x, mouse.y)) {
            return (_with(focus: id as String), null);
          }
        }
      case KeyMsg():
        switch (msg.key) {
          case 'left':
            return (_with(narrower: narrower + 2), null);
          case 'right':
            return (_with(narrower: narrower - 2), null);
          case 'up':
            return (_with(shorter: shorter + 1), null);
          case 'down':
            return (_with(shorter: shorter - 1), null);
          case 'tab':
            final next = (_panes.indexOf(focus) + 1) % _panes.length;
            return (_with(focus: _panes[next]), null);
          case 'q' || 'ctrl+c':
            return (this, () => quit());
        }
    }
    return (this, null);
  }

  @override
  View view() => newView(screen.render(width, height));
}

const _accent = Style(foregroundRgb: RgbColor(203, 166, 247), isBold: true);
const _dim = Style(foregroundRgb: RgbColor(127, 132, 156));
const _wrapped = Style(foregroundRgb: RgbColor(127, 132, 156), wordWrap: true);
