# dart_tui

[![pub.dev](https://img.shields.io/pub/v/dart_tui.svg)](https://pub.dev/packages/dart_tui)
[![Dart SDK](https://img.shields.io/badge/dart-%3E%3D3.5-blue)](https://dart.dev)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

Elm-style terminal UI framework for Dart, inspired by [Bubble Tea](https://github.com/charmbracelet/bubbletea).

Build command-line tools and full-screen terminal apps in pure Dart: a **Model–Update–View** architecture, 28 components, prompts and forms, and styling in the manner of [Lipgloss](https://github.com/charmbracelet/lipgloss).

**📖 [Documentation & component gallery](https://dart-tui.vercel.app)** — browse every component, block and guide with live previews.

```bash
dart pub global activate dart_tui && dart_tui create
```

The wizard makes a script, a CLI with commands, or a full-screen app, each
with tests that pass. In CI or from an agent, give everything as flags:
`dart_tui create my_app --template app`. See
[Get started in one minute](https://dart-tui.vercel.app/guides/get-started).
Then run `dart_tui dev` instead of `dart run`: it reloads your code when you
save and keeps the app's state. See
[Hot reload](https://dart-tui.vercel.app/guides/hot-reload). Run
`dart_tui devtools` in a second terminal to watch the app's messages, commands
and frames. See
[Inspect a running app](https://dart-tui.vercel.app/guides/devtools).

Not sure dart_tui is the right package? See
[Choosing a Dart terminal package](https://dart-tui.vercel.app/guides/choosing-a-dart-terminal-package).
For versions, platforms and releases, see [MAINTENANCE.md](MAINTENANCE.md).

![showcase](https://dart-tui.vercel.app/gifs/showcase.gif)

---

## Features

- **Model–Update–View** — same architecture as Elm and Bubble Tea; pure, testable state
- **Async commands** (`Cmd`) for timers, HTTP, subprocesses, and any async work
- **28 ready-made components** — spinners, progress bars, text inputs, tables, trees, multi-select, list with fuzzy filter, tabbed views, charts, in-line cursor, and more — plus huh-style forms
- **Overlays** — modals that hold any model, dialogs with buttons, stacked toasts, and a command palette, drawn over your app
- **App chrome** — split panes, a scrollbar, a status bar and clickable zones
- **Themes** — one theme styles the components; light, dark, high-contrast, or following the terminal
- **Markdown and code** — `renderMarkdown()` for READMEs and changelogs, `highlightCode()` for Dart, JSON, YAML, shell and diffs
- **Images** — PNGs as real pictures in Ghostty (tested) and kitty, as half blocks in other 256-colour terminals, and as alt text elsewhere
- **Rows and columns** — `CellLayout` splits the screen into fixed, percent and fill sizes, and tells you which part was clicked
- **Hot reload and an inspector** — `dart_tui dev` keeps the app's state when you save; `dart_tui devtools` shows its messages, commands and frames
- **One-shot helpers** — `promptSelect` / `promptConfirm` / `promptInput`, plus gum-style `filter`, `spin`, `pager` and `format`
- **Spring animation** — harmonica-style damped-spring easing for smooth progress, scroll, and cursor motion
- **Readline editing keys** — emacs bindings in text input & area (`ctrl+a/e/b/f/w`, `alt`-word motion, `ctrl+w`)
- **File logging** — `FileLog` writes diagnostics to a file without corrupting the rendered UI
- **Lipgloss-inspired styling** — true-color RGB, borders with titles, padding, word-wrap, gradients, SGR attributes
- **Style utilities** — `getWidth()`, `getHeight()`, `truncate()`, `truncateLeft()`, per-side border flags, `tabWidth`, `marginBackground`
- **Style inheritance** — `Style.inherit(parent)` fills what the child leaves unset; a colour the child sets, in any form, wins; `CompleteColor` for per-profile color downgrade
- **Canvas compositing** — paint styled blocks at arbitrary (x, y) positions with z-index layering
- **Diffing renderers** — line-level diff by default; opt-in cell-level diff (`withCellRenderer()`) writes only changed cells
- **Synchronized updates** (`CSI ?2026`) for terminals that support them
- **Auto background detection** — OSC 11 query fires at startup; your model receives `BackgroundColorMsg`
- **Fluent `ProgramOption` functions** — `withAltScreen()`, `withHideCursor()`, `withTickInterval()`, `withMouseCellMotion()`, `withMouseAllMotion()`, `withReportFocus()`, `withWindowSize()`, `withLogFile()`
- **Fast startup** — kernel snapshots cut first-frame time from ~550 ms (JIT) to ~160 ms; AOT compiles to native

---

## Installation

```yaml
# pubspec.yaml
dependencies:
  dart_tui: ^3.6.0
```

```bash
dart pub get
```

> **Migrating from 2.x?** Version 3.0 delivers Ctrl+C and Ctrl+Z to `update`
> as keys instead of quitting or suspending for you, sends one key event per
> Unicode scalar, validates timers and forms at construction, and removes
> `View.setContent` (assign `view.content`). See the
> [3.0.0 changelog](CHANGELOG.md#300---2026-10-17) for the complete migration
> notes.
>
> **Migrating from 1.x?** Version 2.0 removes the `TeaModel`, `LegacyKeyMsg`,
> `TuiStyle`, and `ProgramOptions` compatibility APIs. Use `Model`,
> `KeyPressMsg`/`KeyMsg`, immutable `Style`, and a single
> `Program(options: <ProgramOption>[...])` configuration path. See the
> [2.0.0 changelog](CHANGELOG.md#200---2026-08-08) for the complete migration
> notes.

---

## Quick start

```dart
import 'package:dart_tui/dart_tui.dart';

void main() async {
  await Program(
    options: [withAltScreen()],
  ).run(CounterModel());
}

final class CounterModel extends Model {
  CounterModel({this.count = 0});
  final int count;

  @override
  (Model, Cmd?) update(Msg msg) => switch (msg) {
        KeyPressMsg(key: 'up') => (CounterModel(count: count + 1), null),
        KeyPressMsg(key: 'down') => (CounterModel(count: count - 1), null),
        KeyPressMsg(key: 'q' || 'ctrl+c') => (this, () => quit()),
        _ => (this, null),
      };

  @override
  View view() => newView('Count: $count\n\n↑/↓ change it, q quits.');
}
```

`update` gets every key as a message and returns the next model. The second value is a command, such as `() => quit()`, a timer or a request: see [Commands](#commands).

---

## Core concepts

### Model–Update–View

```
┌──────────────┐   Msg    ┌──────────────┐
│    Model     │ ──────▶  │    update    │
│  (your state)│          │  (pure fn)   │
└──────────────┘          └──────┬───────┘
        ▲                        │ (Model, Cmd?)
        │                        ▼
        │                 ┌──────────────┐
        └──── render ───  │     view     │
                          │  (pure fn)   │
                          └──────────────┘
```

| Concept | Description |
|---------|-------------|
| `Model` | Immutable state. Implement `init()`, `update(Msg)`, `view()`. |
| `Msg` | Tagged event: key press, window resize, tick, custom data. |
| `Cmd` | `FutureOr<Msg?> Function()` — async side-effect that delivers one message back. |
| `View` | Declared output string plus optional cursor position, mouse mode, window title. |
| `Program` | Owns the event loop, terminal raw mode, renderer, and signal handling. |

### Returning a value (prompt-style)

```dart
abstract class OutcomeModel<T> implements Model {
  T? get outcome; // non-null → program exits and returns this value
}

final String? result = await Program().runForResult<String>(MyPromptModel());
```

### Commands

```dart
// Built-in helpers
Msg quit()
Msg interrupt()
Cmd tick(Duration d, Msg Function(DateTime) fn)       // one-shot delay
Cmd every(Duration d, Msg Function(DateTime) fn)      // repeating, wall-clock aligned
Cmd? batch(List<Cmd?> cmds)                           // concurrent
Cmd? sequence(List<Cmd?> cmds)                        // sequential
Cmd execProcess(String exe, List<String> args, {...}) // external process
Cmd requestBackgroundColor()                          // fire OSC 11 query manually

// Terminal control
Msg enterAltScreen()       // switch to alt screen buffer
Msg exitAltScreen()        // return to primary screen
Msg hideCursor()           // hide terminal cursor
Msg showCursor()           // show terminal cursor
Cmd setWindowTitle(title)  // set window/tab title via OSC
Msg clearScrollArea()      // clear the screen (inline: only the view)
Cmd scrollUp([int n = 1])  // scroll up n lines (alt screen only)
Cmd scrollDown([int n = 1])// scroll down n lines (alt screen only)
```

### Program options

```dart
Program(
  options: [
    withFps(60),              // default 60, max 120
    withCellRenderer(),       // cell-level diff (less flicker on older terminals)
    withAltScreen(),          // enter alternate screen buffer
    withHideCursor(),         // hide terminal cursor (pass false to keep visible)
    withTickInterval(const Duration(milliseconds: 100)), // global tick rate
    withMouseCellMotion(),    // enable button-event mouse tracking
    withMouseAllMotion(),     // enable all-motion mouse tracking
    withReportFocus(),        // enable focus/blur reporting (FocusMsg / BlurMsg)
    withWindowSize(120, 40),  // inject a fixed window size (useful in tests)
    withLogFile(File('debug.log')), // append renderer output to a file
    withFilter((model, msg) { // intercept / transform messages
      if (msg is QuitMsg) return null; // suppress
      return msg;
    }),
  ],
).run(MyModel());
```

For an interactive program that explicitly owns terminal input, pass
`withInput(stdin)`. `Program` restores cooked terminal mode before cancelling
that subscription during shutdown.

### Inline mode

Without `withAltScreen()`, a program draws inline: its view starts on the
cursor's row, below your shell history, and redraws in place. `println`
output goes above the view and into scrollback. On exit the last frame stays
on screen, and the shell prompt comes back on the line below it. So
programs run one after another, like `promptSelect` then `promptInput`, stack
under each other.

A view taller than the terminal shows its last rows, and lines wider than the
terminal are cut off. Known limit: when you make the terminal narrower,
terminals that reflow wrapped lines can leave stale rows above the redrawn
view.

![Inline prompts below shell history](example/tapes/output/inline.gif)

---

## Styling

Inspired by [Lipgloss](https://github.com/charmbracelet/lipgloss). All styling is composable and immutable.

```dart
// True-color foreground, bold, 40-char centered block
final title = const Style(
  foregroundRgb: RgbColor(203, 166, 247), // Catppuccin Mauve
  isBold: true,
  width: 40,
  align: Align.center,
).render('Hello, dart_tui!');

// Borders + padding + title
final box = const Style(
  border: Border.rounded,
  borderForeground: RgbColor(137, 180, 250),
  borderTitle: ' My Box ',
  borderTitleAlignment: Align.center,
  padding: EdgeInsets.symmetric(vertical: 0, horizontal: 1),
  width: 40,
).render(content);

// Word-wrap at 40 columns
final wrapped = const Style(
  foregroundRgb: RgbColor(205, 214, 244),
  wordWrap: true,
  width: 42,
  border: Border.box,
).render(longText);

// Layout helpers
final ui  = joinHorizontal(AlignVertical.top, [leftPane, rightPane]);
final mid = place(termWidth, termHeight, Align.center, AlignVertical.middle, content);
```

### SGR text attributes

```dart
const Style(isBold: true)          // bold
const Style(isDim: true)           // dim / faint
const Style(isItalic: true)        // italic
const Style(isUnderline: true)     // underline
const Style(isStrikethrough: true) // strikethrough
const Style(isReverse: true)       // swap fg/bg
const Style(isBlink: true)         // blinking text
const Style(isOverline: true)      // overline decoration
```

![sgr_attrs](https://dart-tui.vercel.app/gifs/sgr_attrs.gif)

### Style inheritance

```dart
const base = Style(
  foregroundRgb: RgbColor(203, 166, 247),
  isBold: true,
  isItalic: true,
);
const child = Style(
  foregroundRgb: RgbColor(166, 227, 161), // overrides fg
);
// child.inherit(base) → green + bold + italic
final resolved = child.inherit(base);
```

### Border styles

All 7 border variants plus per-character foreground/background coloring, an embedded title, and per-side visibility flags:

```dart
Border.box      // ┌─┐ └─┘ │
Border.rounded  // ╭─╮ ╰─╯ │
Border.thick    // ┏━┓ ┗━┛ ┃
Border.double   // ╔═╗ ╚═╝ ║
Border.normal   // +--+ | (ASCII-only)
Border.hidden   // space-padded (preserves geometry)
Border.none     // no border

// Draw only specific sides
style.withBorderSides(showLeft: false, showRight: false)  // top + bottom only
Border.rounded.topOnly    // pre-built single-side helpers
Border.rounded.sidesOnly
```

![border_style](https://dart-tui.vercel.app/gifs/border_style.gif)

### Style utilities

```dart
// Measure and truncate strings respecting ANSI codes and double-wide chars
getWidth('hello')          // → 5  (visible terminal columns)
getWidth('\x1b[31mhi\x1b[0m') // → 2  (ANSI stripped before counting)
getHeight('line1\nline2')  // → 2
getWidth('✓')              // → 1  (emoji such as ✅ are 2)

truncate('hello world', 5)     // → 'hello'   (drop right)
truncateLeft('hello world', 5) // → 'world'   (drop left)

// Tab expansion and margin background
const Style(tabWidth: 4)             // expand \t to 4 spaces (default 4)
const Style(marginBackground: RgbColor(30, 30, 46)) // tint the margin area
```

### Word wrap

```dart
const Style(
  wordWrap: true,
  width: 40,
  border: Border.rounded,
  borderTitle: ' Notes ',
).render(longText);
```

![word_wrap](https://dart-tui.vercel.app/gifs/word_wrap.gif)

### Gradient text

```dart
// Per-character true-color gradient across any number of colors
final rainbow = gradientText('dart_tui', [
  const RgbColor(203, 166, 247), // mauve
  const RgbColor(116, 199, 236), // sky
  const RgbColor(166, 227, 161), // green
]);

// Gradient background fill
final banner = gradientBackground('  Welcome!  ', [
  const RgbColor(30, 30, 46),
  const RgbColor(49, 50, 68),
], foreground: const Style(foregroundRgb: RgbColor(205, 214, 244)));
```

![gradient](https://dart-tui.vercel.app/gifs/gradient.gif)

### Light / dark background detection

`Program` sends `\x1b]11;?\x07` (OSC 11) at startup — the response arrives automatically as `BackgroundColorMsg` in your model's `update()`. Use `isDarkRgb()` to branch styles:

```dart
case BackgroundColorMsg(:final rgb):
  final dark = isDarkRgb(rgb);
  return (MyModel(darkTheme: dark), null);
```

### Themes

Pick a theme once and style your components from it. `Theme.auto` follows a light or dark terminal.

```dart
const theme = Theme.auto; // or Theme.githubLight, Theme.nord, ...
final list = ListModel(items: items, styles: theme.listStyles);
final form = Form(groups, styles: theme.formStyles);

@override
View view() => theme.paint(
    newView(theme.pane(focused: true).render(list.view().content)));
```

To switch themes while the app runs, give each component its new styles: `list.withStyles(next.listStyles)`. It keeps the cursor and the rest of the component's state. `paint` is for full-screen apps. See the [guide](https://dart-tui.vercel.app/guides/themes) for all themes and limits.

![themes](https://dart-tui.vercel.app/gifs/themes.gif)

---

## Canvas compositing

Paint styled text blocks at arbitrary `(x, y)` positions with z-index layering:

```dart
final canvas = Canvas(72, 22);
canvas.paint(2, 2, leftPanel.render(content), zIndex: 1);
canvas.paint(38, 2, rightPanel.render(content), zIndex: 1);
canvas.paint(18, 14, bannerStyle.render(animatedBanner), zIndex: 2);
// Higher zIndex draws on top of lower zIndex at overlapping cells.
return newView(canvas.render());
```

![canvas](https://dart-tui.vercel.app/gifs/canvas.gif)

---

## Layout

Rows and columns that split the screen. A size is `fixed`, `percent` or `fill` (weighted), with an optional `min` and `max`, and rows and columns take a `gap`.

```dart
CellLayout get screen => CellLayout.column([
      CellLayout(header, size: const LayoutSize.fixed(1)),
      CellLayout.row(gap: 1, [
        CellLayout(list, id: 'list', size: const LayoutSize.percent(30, min: 20)),
        CellLayout(detail, id: 'detail'), // fill, the default
      ]),
    ]);

@override
View view() => newView(screen.render(width, height));
```

`header`, `list` and `detail` are functions that take a width and a height and return a string. Keep `width` and `height` from the last `WindowSizeMsg`. For a mouse click, `screen.rects(width, height)['list']` is the rectangle of that pane. See the [guide](https://dart-tui.vercel.app/guides/text-and-layout) for the rounding rules and for what happens when space is short.

![layout](https://dart-tui.vercel.app/gifs/layout.gif)

---

## Component library

All components are in `package:dart_tui/dart_tui.dart`.

### Spinner

Animated indeterminate activity indicator, driven by `TickMsg`.

```dart
SpinnerModel(prefix: 'Loading ') // Braille dots by default; pass `frames:` for others
```

![spinner](https://dart-tui.vercel.app/gifs/spinner.gif)

### Progress bar

Determinate progress (0.0–1.0) with `█`/`░` fill and configurable width/label.

```dart
ProgressModel(fraction: 0.65, width: 40, label: 'Downloading')
```

![progress_bar](https://dart-tui.vercel.app/gifs/progress_bar.gif)

### Text input

Single-line input with cursor, charLimit, EchoMode (password), validate, tab-completion suggestions.

```dart
TextInputModel(placeholder: 'Type something…', charLimit: 80)
```

![textinput](https://dart-tui.vercel.app/gifs/textinput.gif)

### Text area

Multi-line editor with scroll, line-kill (`Ctrl+K`), and word movement.

![textarea](https://dart-tui.vercel.app/gifs/textarea.gif)

### Select list

Vertical list with keyboard cursor (`↑↓ / jk`). Embeds into parent models for menu flows.

```dart
SelectListModel(items: ['Option A', 'Option B', 'Option C'], title: 'Pick one')
```

![list_default](https://dart-tui.vercel.app/gifs/list_default.gif)

### List with fuzzy filter

Full-featured list component with incremental fuzzy/subsequence filtering, descriptions, status bar, and per-element styling.

```dart
ListModel(
  items: [
    ListItem(title: 'Apple', description: 'A crisp red fruit'),
    ListItem(title: 'Banana', description: 'A yellow tropical fruit'),
  ],
  title: 'Fruit Picker',
  height: 8,
  showDescription: true,
  showStatusBar: true,
)
// Press / to enter filter mode, type to narrow, Esc to clear.
```

![list_filter](https://dart-tui.vercel.app/gifs/list_filter.gif)

### Tabs

Tabbed interface with customisable `TabsStyles` for active/inactive labels, divider, and content area.

```dart
TabsModel(tabs: [
  ('Home',     'Welcome content here'),
  ('Profile',  'Name: Alice\nEmail: alice@example.com'),
  ('Settings', 'Theme: Dark\nFont: 14px'),
])
// Navigate: ← / → / h / l / Tab / Shift+Tab
```

![tabs](https://dart-tui.vercel.app/gifs/tabs.gif)

### Table

Scrollable data table with configurable headers, column widths, per-row/per-cell styling.

```dart
TableModel(
  columns: [
    TableColumn(title: 'City', width: 20),
    TableColumn(title: 'Pop', width: 12),
  ],
  rows: data,
  styles: TableStyles(
    header: const Style(isBold: true, isUnderline: true),
    styleFunc: (row, col) => col == 1 ? rightAlign : null,
  ),
)
```

![table](https://dart-tui.vercel.app/gifs/table.gif)

### Charts

`SparklineModel`, `BarChartModel` and `LineChartModel` draw lists of numbers. Each one is `width` x `height` cells (empty when either is 0 or less).

```dart
LineChartModel(
  series: [
    ChartSeries('web', [12, 18, 9, 22]),
    ChartSeries('api', [5, 7, 6, 11]),
  ],
  width: 60,
  height: 12,
  xLabels: ['09:00', '12:00'],
)
SparklineModel(values: [3, 5, 9, 4, 7], width: 20)
BarChartModel(bars: [ChartBar('api', 42), ChartBar('web', 17)], width: 30, height: 2)
```

Each has `plainText()` for logs and screen readers. Pass `glyphs: ChartGlyphs.ascii` for a terminal without block or braille characters.

![dashboard](https://dart-tui.vercel.app/gifs/dashboard.gif)

### Modals, dialogs and toasts

`ModalModel` shows any model in a box over your app. While it is open, keys, pastes and mouse events go to its content. `Esc` closes it, and `ctrl+c` still reaches the app, as do ticks, resizes and command results. The answer comes back as a message.

```dart
@override
(Model, Cmd?) update(Msg msg) {
  final (next, cmd) = modal.update(msg);
  if (modal.captures(msg)) return (copyWith(modal: next), cmd);
  switch (msg) {
    case KeyPressMsg(key: 'd'):
      final (opened, openCmd) =
          next.open(DialogModel.confirm('Delete it?'), id: 'delete');
      return (copyWith(modal: opened), batch([cmd, openCmd]));
    case ModalClosedMsg(id: 'delete', value: true):
      return (copyWith(modal: next, items: const []), cmd);
  }
  return (copyWith(modal: next), cmd);
}

@override
View view() => modal.over(newView(body));
```

`toasts.show('Saved', level: ToastLevel.success)` adds a message that goes away on its own: run the command it returns, forward every message to `toasts.update(msg)`, and draw `toasts.over(...)` last. `DialogModel.run()` asks outside a full-screen app, also in plain mode. See the [guide](https://dart-tui.vercel.app/blocks/overlays).

![overlays](https://dart-tui.vercel.app/gifs/overlays.gif)

### Command palette

`CommandPaletteModel` finds any command of your app with a few letters, in a modal over it. The app opens it, with `ctrl+k` (`CommandPaletteModel.openKey`) or a key of its own.

```dart
case KeyPressMsg() when CommandPaletteModel.openKey.matches(msg):
  final (opened, openCmd) = next.open(
    CommandPaletteModel<Action>(commands: [
      PaletteCommand.forBinding(keys.save, value: Action.save),
      const PaletteCommand('Quit', keywords: ['exit'], cmd: quit),
    ]),
    id: 'palette',
  );
  return (copyWith(modal: opened), batch([cmd, openCmd]));
case ModalClosedMsg(id: 'palette', value: PaletteCommand<Action>(value: final action?)):
  return copyWith(modal: next).perform(action);
```

![command_palette](https://dart-tui.vercel.app/gifs/command_palette.gif)

### Split panes, scrollbar, status bar

Four parts for the frame of a full-screen app. They build on [`CellLayout`](#layout).

```dart
CellLayout get layout => CellLayout.column([
      split.layout(
        CellLayout(files),
        CellLayout.row([
          CellLayout(id: 'text', (w, h) => text.view().content),
          CellLayout(
            id: 'bar',
            size: const LayoutSize.fixed(1),
            (w, h) => scrollbar.follow(text).render(h),
          ),
        ]),
      ),
      CellLayout(
        size: const LayoutSize.fixed(1),
        (w, h) => StatusBarModel(
          left: markZone('menu', '[ Menu ]'),
          right: '12:4',
          hints: HelpModel.fromKeyMap(keys).entries,
        ).render(w),
      ),
    ]);

MouseZones get screen => MouseZones(layout.render(width, height));

@override
View view() => screen.view(); // the frame without the marks
// In update: screen.at(mouse.x, mouse.y) == 'menu'
```

`SplitPaneModel` moves its divider with Shift+arrows or the mouse, `ScrollbarModel` can be dragged, and `StatusBarModel` decides what gives way when space is short. Mouse clicks and drags need `withMouseCellMotion()` (or `withMouseAllMotion()`) and `withAltScreen()`. See `example/app_chrome.dart` for the whole app and the [guide](https://dart-tui.vercel.app/blocks/app-chrome).

![app_chrome](https://dart-tui.vercel.app/gifs/app_chrome.gif)

### Tree

Hierarchical expandable list with Unicode box-drawing connectors. Navigate with `↑↓ / jk`, toggle with `Enter / Space`, expand/collapse with `→l / ←h`.

```dart
TreeModel(
  root: TreeNode(label: 'Languages', isExpanded: true, children: [
    TreeNode(label: 'Dart', children: [TreeNode(label: 'Flutter')]),
    TreeNode(label: 'Go', children: [TreeNode(label: 'Bubble Tea')]),
  ]),
  height: 20,
)
```

![tree](https://dart-tui.vercel.app/gifs/tree.gif)

### Multi-select

Scrollable checkbox list supporting multiple concurrent selections. Navigate with `↑↓ / jk`, toggle with `Space` or `x`, select all / none with `a`, confirm with `Enter`.

```dart
MultiSelectModel(
  title: 'Pick your languages',
  items: [
    MultiSelectItem(label: 'Dart',   value: 'dart'),
    MultiSelectItem(label: 'Go',     value: 'go'),
    MultiSelectItem(label: 'Rust',   value: 'rust'),
  ],
  height: 10,
  showStatusBar: true, // shows "N/Total selected"
  wrap: true,          // cursor wraps at list boundaries
)

// After the user presses Enter:
final values = multi.selectedValues; // ['dart', 'rust']
```

![multi_select](https://dart-tui.vercel.app/gifs/multi_select.gif)

### Cursor

In-line blinking cursor widget — useful for building text editors, prompts, or any UI that needs a visible insertion point that isn't tied to the real terminal cursor.

```dart
CursorModel(
  mode: CursorMode.block,    // block █, underline _, or bar |
  blink: true,               // toggles on every TickMsg
)

// Forward TickMsg to make it blink:
final (next, _) = cursor.update(tickMsg);
// Embed in view:
'hello${cursor.view().content}world'  // → 'hello█world'
```

![cursor_model](https://dart-tui.vercel.app/gifs/cursor_model.gif)

### Viewport

Scrollable content pane with soft-wrap; useful for long text, logs, or file content.

```dart
ViewportModel(content: longText, height: 20, softWrap: true)
```

`resize(width, height)` keeps the content and the text at the top. `wordWrap: true` breaks long lines at spaces instead of at any character.

![pager](https://dart-tui.vercel.app/gifs/pager.gif)

### Markdown and code

`renderMarkdown()` turns markdown into styled text for a given width: tables, task lists, clickable links, highlighted code. `format()` prints it, as plain text in a pipe. `highlightCode()` colours a file or a snippet.

```dart
final page = ViewportModel(
  content: renderMarkdown(source, width: 72),
  width: 72,
  height: 20,
);

format(File('CHANGELOG.md').readAsStringSync());
print(highlightCode(File('pubspec.yaml').readAsStringSync(), language: 'yaml'));
```

Render it again when the width changes. See the [guide](https://dart-tui.vercel.app/blocks/markdown).

![markdown](https://dart-tui.vercel.app/gifs/markdown.gif)

### Images

`ImageModel` shows a PNG in a program, and `printImage()` prints one from a script. Ghostty and kitty show the real picture (`printImage()` also sends it to iTerm2 and WezTerm), other terminals with 256 colours show half blocks, and the rest the alt text. Real pictures were tested in Ghostty only.

```dart
// In a program: run its init, pass it every message, put its view in yours.
final cover = ImageModel(
  bytes: File('cover.png').readAsBytesSync(),
  width: 30,
  alt: 'Album cover',
);

// In a script. A pipe gets `[image: Album cover]`.
printImage(File('cover.png').readAsBytesSync(), alt: 'Album cover');
```

See the [guide](https://dart-tui.vercel.app/blocks/images) for what each terminal gets. This is the version with half blocks:

![image](https://dart-tui.vercel.app/gifs/image.gif)

### Timer & Stopwatch

```dart
TimerModel(duration: Duration(minutes: 5))   // countdown; .finished, .remaining
StopwatchModel()                              // elapsed time; .start()/.stop()/.reset()
```

![timer](https://dart-tui.vercel.app/gifs/timer.gif)

### Paginator

Compact page indicator (dots or numeric) for multi-page flows.

```dart
PaginatorModel(page: 0, totalPages: 5) // "Page 1/5"; pass `labelBuilder:` for dots
```

![paginator](https://dart-tui.vercel.app/gifs/paginator.gif)

### Help

Compact / full keybinding reference panel built from a `KeyMap`.

```dart
final class AppKeys implements KeyMap {
  @override
  List<KeyBinding> get bindings => const [
        KeyBinding(keys: ['up', 'k'], help: (key: '↑/k', description: 'move up')),
        KeyBinding(keys: ['down', 'j'], help: (key: '↓/j', description: 'move down')),
        KeyBinding(keys: ['enter'], help: (key: 'enter', description: 'select')),
        KeyBinding(keys: ['q'], help: (key: 'q', description: 'quit')),
      ];
}

HelpModel.fromKeyMap(AppKeys())
```

![help](https://dart-tui.vercel.app/gifs/help.gif)

### File picker

Async directory browser with configurable extension filter and keyboard navigation.

```dart
FilePickerModel(
  currentDir: Directory.current.path,
  allowedExtensions: ['.dart', '.yaml'],
)
```

![file_picker](https://dart-tui.vercel.app/gifs/file_picker.gif)

### Spring animation

Harmonica-style damped-harmonic-oscillator for smooth, eased motion of any scalar — a progress value, a scroll offset, a cursor position. Pure math, no terminal I/O; drive it one frame per `TickMsg`.

```dart
final spring = Spring(fps: 60, frequency: 6, damping: 1);
var (pos, vel) = (0.0, 0.0);

// each TickMsg, ease toward the target:
(pos, vel) = spring.update(pos, vel, target);
```

`damping < 1` overshoots and oscillates, `1` is critical, `> 1` is over-damped (no overshoot). `fpsToDelta(fps)` returns the per-frame delta.

### One-shot helpers

Quick, self-contained flows built on `Program` — no model to write. Each returns a `Future` and accepts an `options` list so it can be scripted/tested headlessly.

```dart
// prompts
final choice  = await promptSelect(['apple', 'banana'], title: 'Pick one');
final ok      = await promptConfirm('Continue?');
final name    = await promptInput('Name');
final many    = await promptMultiSelect(['a', 'b', 'c'], initial: {0}); // checkboxes

// gum-style
final picked  = await filter(['red', 'green', 'blue']);   // interactive fuzzy filter
final result  = await spin(fetchData(), label: 'Loading…'); // spinner while awaiting a Future
await pager(longText);                                       // scrollable viewer (q/Esc to exit)
```

Async one-shot prompts and `filter` return `null` when cancelled with `Esc` or `Ctrl+C`.

Use `promptSelectSync`, `promptMultiSelectSync`, `promptConfirmSync` and `promptInputSync` in code that is already synchronous, such as wrappers for `prompts` or `interact`. They take the same parameters as the async prompts and return values directly, not a `Future`.

On an interactive terminal, an answered sync prompt collapses to one line. Esc cancels without replacing the full prompt with an answer summary. Plain mode keeps its line-based questions. The summary can be truncated to the terminal width.

Arrow navigation wraps only at the ends of interactive `promptSelectSync`, `Logger.chooseOne` and `Logger.chooseOneSync` prompts. `promptSelect`, `promptMultiSelect` and `promptMultiSelectSync` stop at the ends. Sync prompts return `null` for Esc. On a terminal, Ctrl+C in a sync prompt restores the terminal and exits with code 130.

Sync prompts read only the process stdin and run no Cmds. Use the async prompts in new code. On Windows, CI runs the prompts in a real console (ConPTY).

### CLI logger (mason_logger-shaped)

`package:dart_tui/cli.dart` has a `Logger`, `Level`, `Progress` and `ProgressOptions` shaped like mason_logger's, so a Dart CLI can switch with an import change. Prompts return a `Future`, so add `await`. On a terminal they are a small TUI. In pipes, CI and with `ACCESSIBLE=1` they ask plain numbered line questions. It is not exported from `dart_tui.dart`.

```dart
import 'package:dart_tui/cli.dart';

final logger = Logger();
final name = await logger.prompt('Project name?', defaultValue: 'my_app');
final template = await logger.chooseOne('Template?',
    choices: ['cli', 'server', 'package'], defaultValue: 'cli');
final features = await logger.chooseAny('Features?',
    choices: ['tests', 'lints', 'ci'], defaultValues: ['tests']);
if (await logger.confirm('Create $name?', defaultValue: true)) {
  final progress = logger.progress('Writing $template files');
  // ... do the work ...
  progress.complete();
  logger.success('Created $name with ${features.join(', ')}.');
}
```

On a terminal, Esc or Ctrl+C exits with code 130. When input ends in plain mode, every prompt returns its default. To stay synchronous like mason_logger, use the twins `promptSync`, `promptAnySync`, `confirmSync`, `chooseOneSync` and `chooseAnySync`: the migration is a rename with no `await`. See the [migration guide](https://dart-tui.vercel.app/guides/migrating-from-mason-logger) for every difference from mason_logger, and for how interact and prompts calls map to dart_tui.

`logger.isPlain` is true when its prompts ask line by line: without a terminal (pipes, CI), with `ACCESSIBLE=1`, `TERM=dumb` or `--plain`. Use it to choose between line questions and a full screen.

![cli_logger](https://dart-tui.vercel.app/gifs/cli_logger.gif)

### CLI commands (args-shaped)

`CliRunner` and `CliCommand` in `package:dart_tui/cli.dart` replace args' `CommandRunner` and `Command`: rename the two classes and the app runs as before. You also get a `logger` on every command, help in the layout of Cobra and gh (grouped by `category`, with `examples`, wrapped to the terminal width), the flags `-v`, `-q`, `--[no-]color`, `--plain` and `--version`, and `runAndExit`. A usage error exits with 64 and shows "did you mean" names. Any other error exits with 70. Import `package:args` only when you name its types, such as `ArgResults`.

```dart
import 'package:dart_tui/cli.dart';

Future<void> main(List<String> args) {
  final runner = CliRunner<int>('tool', 'Builds and ships projects.',
      version: '1.0.0')
    ..addCommand(BuildCommand());
  return runner.runAndExit(args);
}

class BuildCommand extends CliCommand<int> {
  @override
  String get name => 'build';
  @override
  String get description => 'Compile the project.';
  @override
  String get category => 'Project';
  @override
  List<String> get examples => ['tool build'];

  @override
  Future<int> run() async {
    final progress = logger.progress('Compiling');
    // ... do the work ...
    progress.complete('Built');
    return 0; // the exit code
  }
}
```

See the [guide](https://dart-tui.vercel.app/guides/cli-commands) for the global flags, exit codes and testing, and `example/cli_app/notes.dart` for a full app. Tab completion works in bash, zsh and fish: run `notes completion install`, or see the guide.

![cli_app](https://dart-tui.vercel.app/gifs/cli_app.gif)

`logger.tasks` shows a live task list, like `pnpm install`. Tasks can run at the same time and have nested steps. A task that ends well collapses to one line, and a failed task stays open with its output. In pipes and CI it writes one plain line for each task. See `example/cli_tasks.dart` and the [guide](https://dart-tui.vercel.app/guides/cli-commands).

![cli_tasks](https://dart-tui.vercel.app/gifs/cli_tasks.gif)

### Plain mode (CI, pipes, screen readers, agents)

In plain mode, every one-shot helper and `Form.run` ask plain line questions (`1. a`, `Enter a number: `) and write no escape codes. It is on when you pass `withPlainMode()`, when `DART_TUI_ACCESSIBLE` or `ACCESSIBLE` is set to a true value, or when the helper uses the real stdin and stdout and either is not a terminal (or `TERM=dumb`). `withPlainMode(false)` turns it off. A helper with `withInput` or `withOutput` keeps the terminal UI unless you force plain mode.

```bash
printf '2\ny\nAda\n' | dart run example/prompts_chain.dart
```

End of input cancels: the helper returns `null`, like `Esc`. A custom `Program` in plain mode draws nothing while it runs and writes its final frame once, as plain text. In tests, use `withPlainMode()` with `withInput` and `withOutput`.

### Testing your app

`package:dart_tui/testing.dart` runs your model in a real `Program`, headless, at a fixed size (80x24 by default) with a pinned colour profile. It does not import a test framework, so it works with `package:test` or any runner.

```dart
// test/counter_test.dart, for the counter from the quick start in lib/counter.dart
import 'package:dart_tui/testing.dart';
import 'package:my_app/counter.dart';
import 'package:test/test.dart';

void main() {
  test('counter goes up', () async {
    final t = TuiTester(CounterModel());
    addTearDown(t.dispose);
    await t.press('up'); // the same KeyPressMsg as from a keyboard
    await t.waitFor((screen) => screen.contains('Count: 1'));
    expectScreen(t.screen, 'test/goldens/counter.txt');
    final result = await t.quit(); // the final model and screen
    expect((result.model! as CounterModel).count, 1);
  });
}
```

The first run fails, because there is no golden file yet: `DART_TUI_UPDATE_GOLDENS=1 dart test` writes it.

`TuiTester.run(() => promptSelect([...]))` drives helpers and `Form.run` the same way. Construct programs inside the body, rather than passing a program created earlier. `(await t.done()).value` holds their return value. A golden mismatch throws with the first differing line; run `DART_TUI_UPDATE_GOLDENS=1 dart test` to accept new screens. There is no fake clock: test timers with a short `withTickInterval` and `waitFor`. `CaptureSink` is an in-memory `IOSink` for `withOutput`.

### Readline editing keys

`TextInputModel` and `TextAreaModel` understand the common emacs/readline bindings:

| Key | Action |
|-----|--------|
| `ctrl+a` / `ctrl+e` | jump to start / end of line |
| `ctrl+b` / `ctrl+f` | move one character left / right |
| `alt+←` / `alt+→` | move one word left / right |
| `ctrl+w` / `alt+backspace` | delete the previous word |

### File logging

A running `Program` owns stdout, so `print()` corrupts the UI. Write diagnostics to a file instead and `tail -f` it in another terminal:

```dart
final log = FileLog('debug.log');
log('got message: $msg');
// on shutdown:
await log.close();
```

`FileLog.none()` returns a logger that silently discards everything.

### Forms

A composable, huh-style form: typed fields grouped into (optionally conditional) wizard pages, per-field validation with inline errors, and dynamic fields whose visibility/options depend on other fields' values. Key-based and immutable — a `Form` is a `Model` you can embed, or run one-shot with `form.run()`.

```dart
final form = Form([
  Group([
    Field.input(key: 'name', title: 'Service name',
        validate: (v) => v.contains(' ') ? 'no spaces allowed' : null),
    Field.select(key: 'runtime', title: 'Runtime',
        options: ['Dart', 'Go', 'Node'], initial: 'Dart'),
    Field.confirm(key: 'deploy', title: 'Deploy now?', initial: true),
  ], title: 'Basics'),
  Group([
    Field.multiSelect(key: 'regions', title: 'Regions',
        options: ['iad', 'fra', 'sfo']),
    Field.note(title: 'Review', description: 'Press enter to submit.'),
  ], title: 'Deploy', hidden: (v) => v.get<bool>('deploy') != true), // dynamic page
]);

final values = await form.run();               // FormValues? — null if cancelled
final regions = values?.get<List<String>>('regions');
```

Field types: `Field.input`, `.password`, `.text` (multiline), `.file`, `.select` / `.selectOf<T>`, `.multiSelect` / `.multiSelectOf<T>`, `.confirm`, `.note`. Any field or group takes `hidden`, and titles/options can be dynamic (`titleFor`, `optionsFor`).

![form](https://dart-tui.vercel.app/gifs/form.gif)

`Field.date` and `Field.time` ask for a day and a time. `Group.rows` puts fields side by side. `validateAsync` asks a server while the user goes on, and `Form(validate:)` checks fields against each other.

```dart
final trip = Form(
  [
    Group.rows([
      [
        Field.date(key: 'departure', title: 'Departure'),
        Field.date(key: 'return', title: 'Return', optional: true),
      ],
      [
        Field.input(
          key: 'code',
          title: 'Gift code',
          validateAsync: AsyncCheck((code) async =>
              await exists(code) ? null : 'There is no code $code.'),
        ),
      ],
    ]),
  ],
  validate: (v) {
    final departure = v.get<CalendarDate>('departure')!;
    final back = v.get<CalendarDate>('return');
    return {
      'return': back != null && back.compareTo(departure) < 0
          ? 'Must be on or after the departure.'
          : null,
    };
  },
);
```

![booking](https://dart-tui.vercel.app/gifs/booking.gif)

---

## Examples

**[pubgrade](https://github.com/codenameakshay/dart_tui/tree/main/apps/pubgrade)** is the largest example: a complete app for upgrading the dependencies of a Dart or Flutter project. Read what an upgrade changes before you take it, apply it, run your tests, and put every file back with one key when something breaks. It is not on pub.dev, and its name may still change:

```bash
dart pub global activate --source git https://github.com/codenameakshay/dart_tui --git-path apps/pubgrade
pubgrade    # in the folder with your pubspec.yaml
```

There are also 75 single-file examples and two small apps. (`example/` has one more file, `bench_quick_exit.dart`, which only prints one line and exits for startup benchmarks.)

| Example | What it shows |
|---------|---------------|
| `simple.dart` | Tick-driven countdown, minimal model |
| `textinput.dart` | Single-line text input |
| `textinputs.dart` | Multi-field form with Tab focus |
| `textarea.dart` | Multi-line editor |
| `readline.dart` | **Readline editing keys** — `ctrl+a/e/b/f/w`, `alt` word motion |
| `autocomplete.dart` | Tab-completion suggestions |
| `list_simple.dart` | Basic SelectListModel |
| `list_default.dart` | List with selection state |
| `list_filter.dart` | ListModel with fuzzy filtering |
| `list_mutation.dart` | **ListModel mutation API** — add / remove items live |
| `multi_select.dart` | **MultiSelectModel** — checkbox list with toggle-all |
| `table.dart` | City data table |
| `tree.dart` | Expandable language/framework tree |
| `cursor_model.dart` | **CursorModel** — blinking block/underline/bar cursor |
| `layout.dart` | **Layout** — rows and columns that reflow, with click to focus |
| `themes.dart` | **Themes** — one theme for a whole app, with a switcher |
| `markdown.dart` | **Markdown** — a page in a scrollable viewport |
| `highlight.dart` | **Highlighting** — code in five languages |
| `image.dart` | **Images** — a picture in a program, or printed with `--print` |
| `booking.dart` | **Forms** — dates, times, columns, and a check that takes time |
| `overlays.dart` | **Overlays** — a dialog, a form in a modal, and toasts |
| `command_palette.dart` | **Command palette** — a made-up git client with every action in it |
| `app_chrome.dart` | **App chrome** — split panes, scrollbar, status bar, clickable zones |
| `dashboard.dart` | **Charts** — sparklines, a line chart and bar charts, live |
| `spinner.dart` | Animated spinner |
| `spinners.dart` | All built-in spinner styles |
| `progress_bar.dart` | Interactive progress bar |
| `progress_animated.dart` | Auto-incrementing progress |
| `spring.dart` | **Spring** — harmonica-style eased motion |
| `pager.dart` | Scrollable viewport |
| `gum.dart` | **gum helpers** — `filter` / `spin` / `pager` |
| `file_picker.dart` | Directory browser |
| `help.dart` | HelpModel + KeyMap |
| `timer.dart` | Countdown timer |
| `stopwatch.dart` | Elapsed-time stopwatch |
| `paginator.dart` | Page indicator with a custom dot label |
| `gradient.dart` | Per-character gradient text |
| `canvas.dart` | Canvas compositing with z-index |
| `color_profile.dart` | ColorProfile + BackgroundColorMsg |
| `package_manager.dart` | Spinner + progress multi-step |
| `composable_views.dart` | Timer + spinner composition |
| `tabs.dart` | TabsModel tabbed interface |
| `border_style.dart` | All Border variants + titles + colors |
| `word_wrap.dart` | Style.wordWrap at multiple widths |
| `sgr_attrs.dart` | SGR text attributes + Style.inherit() |
| `mouse.dart` | Mouse click / scroll events |
| `exec_cmd.dart` | External editor via execProcess |
| `http.dart` | HTTP fetch with spinner |
| `file_log.dart` | **FileLog** — write diagnostics to a file, not the UI |
| `hot_reload.dart` | A counter to change while `dart_tui dev` runs it |
| `devtools.dart` | A login form to watch with `dart_tui devtools` |
| `sync_prompts.dart` | Prompts in code that is not async |
| `cli_logger.dart` | `Logger` prompts and progress |
| `cli_tasks.dart` | `Logger.tasks`, a live task list |
| `cli_app/notes.dart` | A notes CLI with `CliRunner`, completions and tests |
| `gmail/main.dart` | A two-pane mail reader with `CellLayout`. It needs the `gws` CLI |
| `form.dart` | **Forms** — huh-style fields, validation, wizard, dynamic pages |
| `result.dart` | OutcomeModel returning a value |
| `isbn_form.dart` | Validated TextInputModel |
| `showcase.dart` | Full-featured gallery |
| `all_features.dart` | Component integration demo |
| *(+ 16 more)* | `window_size`, `fullscreen`, `cursor_style`, `pipe`, `send_msg`, `realtime`, `prevent_quit`, `sequence`, `focus_blur`, `vanish`, `print_key`, `views`, `set_window_title`, `altscreen_toggle`, `prompts_chain`, `shopping_list` |

Run any example:

```bash
# JIT (source, slower first run)
dart run example/simple.dart

# Kernel snapshot (~3× faster startup)
make kernel EXAMPLE=simple
dart run tool/bin/simple.dill
```

---

## Development

### Prerequisites

- Dart SDK ≥ 3.11 for development (`dart_tui` consumers remain compatible
  with Dart ≥ 3.5)
- [VHS](https://github.com/charmbracelet/vhs) — only needed to re-record GIFs

Make targets use `dart` by default. FVM users can opt in per command with
`DART='fvm dart' make <target>`.

### Makefile targets

```bash
make test                     # run all unit tests
make analyze                  # dart analyze across the repository
make coverage                 # measure lib/ line coverage, fail below FLOOR (default 90%)
make run EXAMPLE=simple       # run example/simple.dart (JIT)
make kernels                  # compile all examples to .dill snapshots
make run-fast EXAMPLE=simple  # run tool/bin/simple.dill (kernel snapshot)
make bench EXAMPLE=simple     # startup benchmark (3 runs, reports median)
make gifs                     # build kernels then re-record all GIFs
make gif EXAMPLE=simple       # re-record one GIF
make new-example NAME=my_app  # scaffold example/my_app.dart from template
make clean                    # remove tool/bin/ build artifacts
```

### Creating a new example

```bash
make new-example NAME=my_feature
# → creates example/my_feature.dart with a minimal Model scaffold
make run EXAMPLE=my_feature
```

The generated file has everything wired up: `Program`, `Model`, key handling, and a styled view. Add your state and logic from there.

### Fast startup with kernel snapshots

Pre-compile examples to skip JIT at runtime:

```bash
# Build one
bash tool/build.sh --kernel example/simple.dart

# Build all
bash tool/build.sh --kernel

# Benchmark
dart run tool/startup_bench.dart --dill tool/bin/simple.dill
```

Typical results (macOS arm64, Dart 3.13.1, measured with `tool/bench_command.py`):

| Mode | Median first visible |
|------|----------------------|
| JIT source | 553 ms |
| Kernel snapshot | 158 ms |
| AOT executable | 11 ms |

### Hot-path benchmarks

`make bench-hotpath` (or `dart run tool/hotpath_bench.dart`) prints naive Dart
vs dart_tui timings for width, cell diff, textarea, viewport, and decoder so
you can see the before/after of using the library.

Sample output from `make bench-hotpath` (macOS arm64, Dart 3.13.1; your
machine will differ):

| Workload | Naive | dart_tui | Ratio |
|----------|------:|---------:|------:|
| getWidth plain x10000 | 30080 µs | 2511 µs | 12.0x |
| getWidth ANSI x10000 | 33792 µs | 3353 µs | 10.1x |
| textarea update+view x300 | 19733 µs | 3752 µs | 5.3x |
| viewport soft-wrap scroll+view x20 | 338586 µs | 17266 µs | 19.6x |
| decoder plain 100000 bytes | 6445149 µs | 3686 µs | 1748.5x |

```bash
make bench-hotpath
```

See [docs/performance.md](docs/performance.md) for the historical #20 vs
`e00de92` audit.

For first-visible-frame startup, use `make bench-startup-pty`.

### Re-recording GIFs

```bash
make gifs          # builds all kernels, then records every GIF
make gif EXAMPLE=showcase   # record one
```

Requires [VHS](https://github.com/charmbracelet/vhs) and [ffmpeg](https://ffmpeg.org) on your PATH.

---

## Architecture notes

### Event loop

```
stdin bytes
    │
    ▼
TerminalInputDecoder
    │ (KeyPressMsg, WindowSizeMsg, BackgroundColorMsg, …)
    ▼
Queue<Msg>
    │
    ▼  drain all pending messages first
for msg in queue:
    model = model.update(msg)
    fire cmd (unawaited — result enqueues next message)
    │
    ▼  render once per batch (FPS-throttled)
renderer.render(model.view())
```

Key properties:
- All pending messages are drained before each render — rapid key presses never block each other
- Commands are fire-and-forget; their result arrives as the next message
- The FPS cap (default 60) only throttles *screen output*, not message processing

### Renderers

| Renderer | Strategy | When to use |
|----------|----------|-------------|
| `AnsiRenderer` (default) | Line-level diff | Most terminals |
| `CellRenderer` | Cell-level diff (per grapheme cluster) | Terminals without `?2026` sync |

---

## License

MIT. Inspired by [Bubble Tea](https://github.com/charmbracelet/bubbletea) by [Charm](https://charm.sh). See [LICENSE](LICENSE).
