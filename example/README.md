# dart\_tui examples

Small programs, each for one component or feature. Many follow the examples of [Bubble Tea](https://github.com/charmbracelet/bubbletea). To make a project of your own, start with [`dart_tui create`](https://dart-tui.vercel.app/guides/get-started).

To run them, clone the repository:

```bash
git clone https://github.com/codenameakshay/dart_tui
cd dart_tui
dart pub get
dart run example/simple.dart
```

---

## Foundations

### simple

A 5-second tick-driven countdown that auto-quits when it reaches zero. Demonstrates the `tick()` command and minimal model lifecycle.

![simple](https://dart-tui.vercel.app/gifs/simple.gif)

```bash
dart run example/simple.dart
```

---

### window\_size

Displays the current terminal dimensions (columns × rows) using `WindowSizeMsg`. Press `q` to quit.

![window_size](https://dart-tui.vercel.app/gifs/window_size.gif)

```bash
dart run example/window_size.dart
```

---

### fullscreen

Runs a countdown inside the alternate screen buffer, keeping the normal terminal history clean. Auto-quits at zero.

![fullscreen](https://dart-tui.vercel.app/gifs/fullscreen.gif)

```bash
dart run example/fullscreen.dart
```

---

### set\_window\_title

Sets the terminal window/tab title via an ANSI escape sequence. Demonstrates `setWindowTitle`. Press `q` to quit.

![set_window_title](https://dart-tui.vercel.app/gifs/set_window_title.gif)

```bash
dart run example/set_window_title.dart
```

---

### altscreen\_toggle

Toggles between the normal screen and the alternate screen buffer each time you press Space. Press `q` to quit.

![altscreen_toggle](https://dart-tui.vercel.app/gifs/altscreen_toggle.gif)

```bash
dart run example/altscreen_toggle.dart
```

---

### vanish

Demonstrates the "vanish" pattern: the program renders nothing on exit so it leaves no visible output in the scrollback. Press Enter to quit cleanly.

![vanish](https://dart-tui.vercel.app/gifs/vanish.gif)

```bash
dart run example/vanish.dart
```

---

## Text Input

### textinput

A single-line text field with placeholder text and cursor navigation. Press Enter to submit the value, `q` to quit.

![textinput](https://dart-tui.vercel.app/gifs/textinput.gif)

```bash
dart run example/textinput.dart
```

---

### textinputs

Three stacked text fields — name, email, and password — navigated with Tab. Password field masks its characters. Press Ctrl+C to exit.

![textinputs](https://dart-tui.vercel.app/gifs/textinputs.gif)

```bash
dart run example/textinputs.dart
```

---

### textarea

A multi-line scrollable text editor backed by `TextAreaModel`. Supports newlines, wrapping, and standard cursor movement. Press Ctrl+C to quit.

![textarea](https://dart-tui.vercel.app/gifs/textarea.gif)

```bash
dart run example/textarea.dart
```

---

### autocomplete

A text input with inline ghost-text completion. Start typing to trigger a suggestion; press Tab to accept it. Press `q` to quit.

![autocomplete](https://dart-tui.vercel.app/gifs/autocomplete.gif)

```bash
dart run example/autocomplete.dart
```

---

### readline

`TextInputModel` and `TextAreaModel` understand emacs/readline editing keys: `ctrl+a`/`ctrl+e` (start/end), `ctrl+b`/`ctrl+f` (char), `alt+←`/`alt+→` (word), and `ctrl+w` / `alt+⌫` (delete previous word). Press Esc or Ctrl+C to quit.

![readline](https://dart-tui.vercel.app/gifs/readline.gif)

```bash
dart run example/readline.dart
```

---

## Lists & Selection

### list\_simple

A bare-bones scrollable list using `ListModel` without extra chrome. Navigate with arrow keys; press `q` to quit.

![list_simple](https://dart-tui.vercel.app/gifs/list_simple.gif)

```bash
dart run example/list_simple.dart
```

---

### list\_default

A styled list with title, status bar, and help footer. Navigate with arrows and press Enter to select an item. Press `q` to quit.

![list_default](https://dart-tui.vercel.app/gifs/list_default.gif)

```bash
dart run example/list_default.dart
```

---

### list\_mutation

Mutate a `ListModel` at runtime with its immutable helper API: press `a` to append a task, `d` to delete the selected one, `↑↓`/`jk` to move. Press `q` to quit.

![list_mutation](https://dart-tui.vercel.app/gifs/list_mutation.gif)

```bash
dart run example/list_mutation.dart
```

---

### list\_filter

A `ListModel` with fuzzy filtering. Press `/` and type to narrow the list, Esc to clear the filter. Press `q` to quit.

![list_filter](https://dart-tui.vercel.app/gifs/list_filter.gif)

```bash
dart run example/list_filter.dart
```

---

### multi\_select

A checkbox list. Space toggles an item, `a` selects all or none, Enter confirms.

![multi_select](https://dart-tui.vercel.app/gifs/multi_select.gif)

```bash
dart run example/multi_select.dart
```

---

### tree

An expandable tree of languages and frameworks. Move with Up/Down, toggle with Enter. Press `q` to quit.

![tree](https://dart-tui.vercel.app/gifs/tree.gif)

```bash
dart run example/tree.dart
```

---

### result

Selects an item from a list and returns the chosen value to the calling code. Shows how to use `Program.run` return value. Navigate and press Enter to confirm.

![result](https://dart-tui.vercel.app/gifs/result.gif)

```bash
dart run example/result.dart
```

---

### paginator

A dot-indicator paginator that lets you page through a set of items. Use Left/Right arrows to move between pages. Press `q` to quit.

![paginator](https://dart-tui.vercel.app/gifs/paginator.gif)

```bash
dart run example/paginator.dart
```

---

## Table

### table

A scrollable data table with column headers and highlighted rows. Navigate rows with Up/Down arrows. Press `q` to quit.

![table](https://dart-tui.vercel.app/gifs/table.gif)

```bash
dart run example/table.dart
```

---

### dashboard

A live dashboard with sparklines, a line chart and bar charts. It follows the window size. Space pauses, `a` switches to ASCII, `q` quits. In a pipe it prints the numbers as text.

![dashboard](https://dart-tui.vercel.app/gifs/dashboard.gif)

```bash
dart run example/dashboard.dart
```

---

### package\_manager

Simulates installing a list of packages, each with its own animated progress bar. Runs to completion automatically.

![package_manager](https://dart-tui.vercel.app/gifs/package_manager.gif)

```bash
dart run example/package_manager.dart
```

---

## Spinners & Progress

### spinner

A single animated spinner with a "Loading…" prefix. Demonstrates `SpinnerModel` with a 100 ms tick interval. Press `q` to quit.

![spinner](https://dart-tui.vercel.app/gifs/spinner.gif)

```bash
dart run example/spinner.dart
```

---

### spinners

Shows all `Spinner` presets at once. Each spinner has an `id` and runs its own tick chain at its preset's speed, with no `withTickInterval`. Press `q` to quit.

![spinners](https://dart-tui.vercel.app/gifs/spinners.gif)

```bash
dart run example/spinners.dart
```

---

### progress\_bar

A manually-driven progress bar. Use Right/Left arrows to increase or decrease the fill percentage. Press `q` to quit.

![progress_bar](https://dart-tui.vercel.app/gifs/progress_bar.gif)

```bash
dart run example/progress_bar.dart
```

---

### progress\_animated

An auto-incrementing progress bar driven by ticks. Watch it fill from 0 % to 100 % and quit automatically.

![progress_animated](https://dart-tui.vercel.app/gifs/progress_animated.gif)

```bash
dart run example/progress_animated.dart
```

---

### spring

Harmonica-style `Spring` easing: a dot springs toward a target with bouncy, under-damped motion. Press `←`/`→` (or `h`/`l`) to move the target; `q` to quit.

![spring](https://dart-tui.vercel.app/gifs/spring.gif)

```bash
dart run example/spring.dart
```

---

## Composition & Views

### layout

Rows and columns that share the window, with fixed, percent and fill sizes. The arrow keys squeeze the layout so you can watch it reflow. Tab or a click moves the focus. Press `q` to quit.

![layout](https://dart-tui.vercel.app/gifs/layout.gif)

```bash
dart run example/layout.dart
```

---

### overlays

A confirm dialog, a single-field form in a modal, and toasts over a file list. Press `d` to delete, `n` for a new file, `q` to quit.

![overlays](https://dart-tui.vercel.app/gifs/overlays.gif)

```bash
dart run example/overlays.dart
```

---

### command\_palette

A git client with a command palette. `ctrl+k` opens it. Type a few letters, Enter runs the command. The key hints come from the app's `KeyMap`. The repository is made up.

![command_palette](https://dart-tui.vercel.app/gifs/command_palette.gif)

```bash
dart run example/command_palette.dart
```

---

### app\_chrome

A two-pane reader: a list to click, a divider and a scrollbar to drag, wrapped text, and a status bar with buttons. Press `q` to quit.

![app_chrome](https://dart-tui.vercel.app/gifs/app_chrome.gif)

```bash
dart run example/app_chrome.dart
```

---

### gmail

A two-pane mail reader laid out with `CellLayout`. It needs the `gws` CLI, installed and signed in. The mail in the picture is made up.

![gmail](https://dart-tui.vercel.app/gifs/gmail.gif)

```bash
dart run example/gmail/main.dart
```

---

### canvas

Styled blocks painted at any position, with z-index layers. Press `q` to quit.

![canvas](https://dart-tui.vercel.app/gifs/canvas.gif)

```bash
dart run example/canvas.dart
```

---

### composable\_views

Composes a `TimerModel` and a `SpinnerModel` inside a single parent model, demonstrating how to delegate `update` calls to sub-models.

![composable_views](https://dart-tui.vercel.app/gifs/composable_views.gif)

```bash
dart run example/composable_views.dart
```

---

### tabs

A tabbed interface with Left/Right arrow navigation. Each tab shows different content; the active tab is highlighted. Press `q` to quit.

![tabs](https://dart-tui.vercel.app/gifs/tabs.gif)

```bash
dart run example/tabs.dart
```

---

### views

A two-phase view: an initial screen transitions to a second view after pressing Enter, then counts down before quitting. Press `q` at any time.

![views](https://dart-tui.vercel.app/gifs/views.gif)

```bash
dart run example/views.dart
```

---

### pager

A scrollable viewport over a long body of text. Use Up/Down arrows (or j/k) to scroll. Press `q` to quit.

![pager](https://dart-tui.vercel.app/gifs/pager.gif)

```bash
dart run example/pager.dart
```

---

### markdown

A markdown page in a scrollable viewport, laid out again when the window changes. Pass a file to read your own. In a pipe it prints plain text.

![markdown](https://dart-tui.vercel.app/gifs/markdown.gif)

```bash
dart run example/markdown.dart
dart run example/markdown.dart CHANGELOG.md
```

---

### highlight

Syntax highlighting for five languages. Use the left and right arrows to switch. Pass a file to print it in colour.

![highlight](https://dart-tui.vercel.app/gifs/highlight.gif)

```bash
dart run example/highlight.dart
dart run example/highlight.dart pubspec.yaml
```

---

### image

A picture in a program. This recording shows half blocks, for terminals without a picture protocol. Ghostty (tested) and kitty show the real picture. `--print` prints it from a script, and also sends real pictures to iTerm2 and WezTerm.

![image](https://dart-tui.vercel.app/gifs/image.gif)

```bash
dart run example/image.dart
dart run example/image.dart --print
```

---

## Keyboard & Mouse

### cursor\_model

`CursorModel` draws a block, underline or bar cursor inside your text, blinking or not.

![cursor_model](https://dart-tui.vercel.app/gifs/cursor_model.gif)

```bash
dart run example/cursor_model.dart
```

---

### print\_key

Echoes every key press to the screen in real time, including modifier combinations and special keys. Press Escape to quit.

![print_key](https://dart-tui.vercel.app/gifs/print_key.gif)

```bash
dart run example/print_key.dart
```

---

### cursor\_style

Cycles through the available terminal cursor shapes (block, underline, bar) with Right arrow. Toggle blink with Space. Press `q` to quit.

![cursor_style](https://dart-tui.vercel.app/gifs/cursor_style.gif)

```bash
dart run example/cursor_style.dart
```

---

### mouse

Enables mouse tracking and displays click coordinates and button events as you interact. Press `q` to quit.

![mouse](https://dart-tui.vercel.app/gifs/mouse.gif)

```bash
dart run example/mouse.dart
```

---

## Async & Real-time

### realtime

Fires a background `Future` from `init` and displays its result when it completes, showing async message delivery. Press `q` to quit.

![realtime](https://dart-tui.vercel.app/gifs/realtime.gif)

```bash
dart run example/realtime.dart
```

---

### send\_msg

Demonstrates sending messages from outside the model loop using a ticker that fires on an independent `Timer`. Press `q` to quit.

![send_msg](https://dart-tui.vercel.app/gifs/send_msg.gif)

```bash
dart run example/send_msg.dart
```

---

### timer

A 1-minute countdown `TimerModel` demo. Press `s` to start/stop, `r` to reset, and `q` to quit.

![timer](https://dart-tui.vercel.app/gifs/timer.gif)

```bash
dart run example/timer.dart
```

---

### stopwatch

An elapsed-time `StopwatchModel` demo. Press `s` to start/stop, `r` to reset, and `q` to quit.

![stopwatch](https://dart-tui.vercel.app/gifs/stopwatch.gif)

```bash
dart run example/stopwatch.dart
```

---

## Events & System Integration

### focus\_blur

Listens for terminal focus and blur events (sent by supporting terminals via escape sequences) and displays the current focus state.

![focus_blur](https://dart-tui.vercel.app/gifs/focus_blur.gif)

```bash
dart run example/focus_blur.dart
```

---

### prevent\_quit

Intercepts Ctrl+C twice before allowing the program to exit, demonstrating how to override default quit behaviour. Press `q` to force-quit.

![prevent_quit](https://dart-tui.vercel.app/gifs/prevent_quit.gif)

```bash
dart run example/prevent_quit.dart
```

---

### sequence

Issues a batch of commands in strict sequence using `sequence`, showing each step complete before the next begins. Runs to completion automatically.

![sequence](https://dart-tui.vercel.app/gifs/sequence.gif)

```bash
dart run example/sequence.dart
```

---

### exec\_cmd

Suspends the TUI, launches an external command (e.g. an editor), and resumes when the subprocess exits. Press `q` to quit.

![exec_cmd](https://dart-tui.vercel.app/gifs/exec_cmd.gif)

```bash
dart run example/exec_cmd.dart
```

---

### pipe

Reads from stdin when the program is used in a pipeline (e.g. `echo "hello" | dart run example/pipe.dart`), displaying the piped content.

![pipe](https://dart-tui.vercel.app/gifs/pipe.gif)

```bash
echo "hello world" | dart run example/pipe.dart
```

---

### http

Makes an HTTP GET request while showing a spinner, then displays the response body. Demonstrates async commands with `Cmd`. Press `q` to quit.

![http](https://dart-tui.vercel.app/gifs/http.gif)

```bash
dart run example/http.dart
```

---

### file\_log

`FileLog` writes diagnostics to a file while the TUI runs — `print()` would corrupt the screen. Every keypress is logged; `tail -f dart_tui_example.log` in another terminal to watch. Press `q` to quit.

![file_log](https://dart-tui.vercel.app/gifs/file_log.gif)

```bash
dart run example/file_log.dart
```

---

### file\_picker

An interactive file-system browser. Move with the up and down arrows, press Enter or right to open a folder, and press Backspace or left to go up. Press Esc to clear a choice or quit, or Ctrl+C to quit.

![file_picker](https://dart-tui.vercel.app/gifs/file_picker.gif)

```bash
dart run example/file_picker.dart
```

---

### help

Renders a compact key-binding help bar at the bottom of the screen. Press `?` to expand it to a full help view and again to collapse. Press `q` to quit.

![help](https://dart-tui.vercel.app/gifs/help.gif)

```bash
dart run example/help.dart
```

---

### color\_profile

Detects the terminal colour profile (TrueColor, 256-colour, ANSI, or no colour) and renders a colour swatch for each supported level.

![color_profile](https://dart-tui.vercel.app/gifs/color_profile.gif)

```bash
dart run example/color_profile.dart
```

---

### isbn\_form

A validated form that accepts an ISBN-13 number, checks the check digit in real time, and shows a pass/fail indicator. Press Ctrl+C to quit.

![isbn_form](https://dart-tui.vercel.app/gifs/isbn_form.gif)

```bash
dart run example/isbn_form.dart
```

---

## Bonus Examples

### shopping\_list

The classic Bubble Tea "getting started" tutorial ported to Dart. A checkbox list of grocery items; navigate with arrows and toggle with Space. Press Enter to confirm.

![shopping_list](https://dart-tui.vercel.app/gifs/shopping_list.gif)

```bash
dart run example/shopping_list.dart
```

---

### prompts\_chain

Chains `promptSelect` → `promptConfirm` → `promptInput` in sequence, each running its own `Program`. Shows how the prompt helpers compose together.

![prompts_chain](https://dart-tui.vercel.app/gifs/prompts_chain.gif)

```bash
dart run example/prompts_chain.dart
```

---

### gum

gum-style one-shot helpers chained together: `filter()` (fuzzy picker) → `spin()` (spinner while awaiting a `Future`) → `pager()` (scrollable viewer). Type to filter, Enter to pick, `q` to leave the pager.

![gum](https://dart-tui.vercel.app/gifs/gum.gif)

```bash
dart run example/gum.dart
```

---

### form

A composable, huh-style form: typed fields (`input` / `select` / `multiSelect` / `confirm` / `note`) grouped into wizard pages, with per-field validation and a dynamic page that only appears when “Deploy now?” is Yes. `Enter`/`Tab` advance, `Esc` cancels.

![form](https://dart-tui.vercel.app/gifs/form.gif)

```bash
dart run example/form.dart
```

---

### hot\_reload

A counter for hot reload. Press `+` a few times, change `accent` or `boxed` in the file and save: the view redraws and the count stays.

![hot_reload](https://dart-tui.vercel.app/gifs/dev.gif)

```bash
dart_tui dev example/hot_reload.dart
```

---

### devtools

A login form to watch in the inspector. Type a password: the inspector shows that keys arrive, but not which ones.

![devtools](https://dart-tui.vercel.app/gifs/devtools.gif)

```bash
dart_tui dev example/devtools.dart
dart_tui devtools   # in a second terminal
```

---

### sync\_prompts

Prompts that return a value and not a `Future`, for code that is already synchronous.

![sync_prompts](https://dart-tui.vercel.app/gifs/sync_prompts.gif)

```bash
dart run example/sync_prompts.dart
```

---

### cli\_logger

A "create project" flow with the mason\_logger-shaped `Logger`: prompts, a choice, checkboxes and progress lines.

![cli_logger](https://dart-tui.vercel.app/gifs/cli_logger.gif)

```bash
dart run example/cli_logger.dart
```

---

### cli\_tasks

`Logger.tasks`: a live task list with nested steps. Add `--fail` to see a failure, or `| cat` for plain lines.

![cli_tasks](https://dart-tui.vercel.app/gifs/cli_tasks.gif)

```bash
dart run example/cli_tasks.dart
```

---

### cli\_app

`notes`, a small CLI on `CliRunner`: commands, styled help, prompts and shell completions, with tests in `example/test/`.

![cli_app](https://dart-tui.vercel.app/gifs/cli_app.gif)

```bash
dart run example/cli_app/notes.dart --help
```

---

### booking

A table booking in a form: a date, a time, two columns, a gift code that is checked while you go on, and a rule between two fields.

![booking](https://dart-tui.vercel.app/gifs/booking.gif)

```bash
dart run example/booking.dart
```

---

### all\_features

A guided tour of every dart\_tui widget and API in a single file. Pages through spinners, progress bars, text inputs, lists, tables, and more.

![all_features](https://dart-tui.vercel.app/gifs/all_features.gif)

```bash
dart run example/all_features.dart
```

---

### showcase

An interactive demo that lets you navigate between themed sections demonstrating the full dart\_tui component library.

![showcase](https://dart-tui.vercel.app/gifs/showcase.gif)

```bash
dart run example/showcase.dart
```

---

## Styling

### themes

One theme for a whole app, with a switcher for all the built-in ones. `auto` follows the terminal background.

![themes](https://dart-tui.vercel.app/gifs/themes.gif)

```bash
dart run example/themes.dart
```

---

### border\_style

Every `Border`, with titles, colours and single sides.

![border_style](https://dart-tui.vercel.app/gifs/border_style.gif)

```bash
dart run example/border_style.dart
```

---

### gradient

Text and backgrounds with a colour gradient.

![gradient](https://dart-tui.vercel.app/gifs/gradient.gif)

```bash
dart run example/gradient.dart
```

---

### sgr\_attrs

Bold, dim, italic, underline and the other text attributes, and `Style.inherit()`.

![sgr_attrs](https://dart-tui.vercel.app/gifs/sgr_attrs.gif)

```bash
dart run example/sgr_attrs.dart
```

---

### word\_wrap

`Style.wordWrap` at several widths.

![word_wrap](https://dart-tui.vercel.app/gifs/word_wrap.gif)

```bash
dart run example/word_wrap.dart
```

---

## A complete app

[pubgrade](https://github.com/codenameakshay/dart_tui/tree/main/apps/pubgrade) upgrades the dependencies of a Dart or Flutter project, with changelogs, tests and rollback. It is the largest app in the repository.

---

## Working on the examples

These commands run in the root of the repository. `make help` lists all of them.

```bash
make new-example NAME=my_feature   # writes example/my_feature.dart: a model, keys and a view
make run EXAMPLE=my_feature        # runs it
make run-fast EXAMPLE=my_feature   # compiles it first, so that it starts faster
make bench EXAMPLE=my_feature      # measures how fast it starts
```

The recordings need [VHS](https://github.com/charmbracelet/vhs) and [ffmpeg](https://ffmpeg.org):

```bash
make tape NAME=my_feature          # writes example/tapes/my_feature.tape
make gif EXAMPLE=my_feature        # records it
make gifs                          # builds all kernels, then records every GIF
```

A GIF goes to `example/tapes/output/`. Copy a new one to `website/public/gifs/`, where this page and the website read it from. Look at it first: a recording can show your user name or a folder of yours.
