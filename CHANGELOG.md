# Changelog

## 3.7.1 - 2026-12-28

Only text changes. The code of the library is the same as in 3.7.0.

- The README gives the install command of
  [pubgrade](https://pub.dev/packages/pubgrade), which is on pub.dev now.
- The docs of `CliRunner.runAndExit` say what happens when the reader of a pipe
  goes away, as in `my_app | head`, and how to finish the work anyway.
- `MAINTENANCE.md` says how to report a security problem in private, and how soon
  a report or an issue gets a reply.

## 3.7.0 - 2026-12-23

Fixes for the first hour with dart_tui, and documentation for all of it. Every
public class, function and field has API docs. The README starts with a first
app, prompts and `spin` end when they should, and lists, trees and text fields handle
more keys and sizes. A few of the fixes can surprise an app that works today:
read **Changed** before you upgrade.

### Features

- `TreeModel.copyWith`, for example to change the height after a resize.
- `dart_tui create --starter` is another name for `--template`.

### Changed

No existing call breaks, but these change what happens:

**Programs and prompts**

- **An async prompt is cancelled when its input ends.** It returns null, and one of a
  `Logger` exits with 130, as after Esc. It waited forever; the sync prompts ended
  already. `filter()` and `DialogModel.run()` return null too, and `pager()` ends. A
  `Form` still waits. Plain mode is as before: a `Logger` takes the default answer, and
  a `Form` returns null.
- **Input from `/dev/null`, or `NUL` on Windows, turns plain mode on in a terminal too,**
  as a pipe does. So `Logger.isPlain` is true, a `Logger` takes the default answer, and
  a `Form` returns null. The sync prompts of a `Logger` exited with 130, and async
  prompts and forms waited. Nothing is typed into the shell afterwards.
- **An answered prompt leaves one line on the screen,** the title and the answer.
  `promptSelect`, `promptMultiSelect` and `promptConfirm` left the whole menu or
  question there, and `promptInput` its cursor. The sync prompts and `Logger` left one
  line already. A cancelled prompt still leaves all of it. If you compare the output
  with golden files, update them.
- **A prompt label that ends with a space,** as in `promptInput('Name: ')`, is followed
  by one space, not two. This can change golden files too.
- The cursor of `promptSelect` goes from the first option to the last, and back. In
  `promptMultiSelect` it stops at the ends, as before.
- **Ctrl+C stops a process that shows a `spin` spinner.** It did nothing. The
  terminal is restored first, and an app that handles SIGINT itself gets the
  signal. On Windows the process stops also when the app handles it.
- **A program with `withInput(stdin)` writes plain text to a pipe,** as one without it
  does. It wrote escape codes. If you want them, add `withPlainMode(false)`.
- **`spin` waits for its task when the run ends early,** for example because of
  `withContext`. It threw a `TypeError`.
- **`execProcess` gives `onExit` a code when the program cannot start:** 127 when
  it is not found, and 126 when it cannot be run, as a shell does, on Windows too.
  `Program.run` ended with a `ProcessException`. If you caught that, look at the code
  now.
- **A log file that cannot be opened no longer ends the app.** `FileLog` and
  `withLogFile` say it once on stderr, and the app goes on without the log.

**Components**

- **The selected row of a table, a tree or a file picker is always on screen,** also
  when the height gets smaller. When it grows, the rows above show again. So
  `scrollOffset` alone no longer scrolls away from the selected row. To scroll a table
  without one, set its `cursor` to -1. A tree and a file picker have no such setting.
- **`TableModel.copyWith(rows: ...)` keeps the cursor on a row** when there are fewer
  rows. It was past the end then, and no row was selected.
- **A stopped timer or stopwatch does not count the time until it starts again.**
  `lastTick` is null after `stop()`. A time below zero shows as zero.
- **`TextInputModel` does not suggest text that is longer than `charLimit`.**
  `matchedSuggestions` leaves it out, and Tab no longer goes over the limit.
- **A `Field.select` without `initial` starts on its first option.** It started on an
  empty one when there was one. To keep that, pass `initial: ''`.
- **The footer of the file picker** no longer names Esc, which it does not take. If
  you compare screens with golden files, update them.
- **A side button of a mouse is a button of its own,** such as `MouseButton.backward`.
  It arrived as another button, such as a left click.
- **Enter and the arrows of the keypad have the names of the normal keys** in
  terminals with the Kitty keyboard protocol. So do Page Up, Page Down, Home, End,
  Insert and Delete there. If your app compares the old names, such as
  `keypadEnter` or `keypadUp`, use the normal name, or compare `code`: `KeyCode`
  still tells them apart.
- With the Kitty keyboard protocol, Ctrl+Space has the name `ctrl+space`. It ended
  with a blank.

**Command-line tools**

- **`--color`, `FORCE_COLOR` and `CLICOLOR_FORCE` colour the messages, tasks and help
  of a `Logger` in a pipe too.** They had no effect there. Without them, a pipe
  gets no colours, as before.
- `--color` keeps the 256 colours or true colour that `FORCE_COLOR` or
  `CLICOLOR_FORCE` ask for. It gave 16 colours.
- **`dart_tui create`:** a new project depends on the version of dart_tui that made it,
  the next steps of the `app` starter name `dart_tui dev`, and a project cannot
  have the name of a package that it or dart_tui depends on, such as `test`, or one of
  underscores only.
- `Logger.success` and the answers of prompts have colours that can be read on a light
  terminal.
- The help of `--quiet` says that it hides logged errors too. The behaviour is the
  same as before. If you compare the help with golden files, update them.
- `dart_tui dev` shows the compile error first in its banner, and then the log file.

### Fixed

**Keys and text**

- With the Kitty keyboard protocol, components, prompts and forms no longer act a
  second time when a key is released. Letters with Shift, Caps Lock or Num Lock,
  and the digits and signs of the keypad, type their text. `G`, `Y` and `N` work where
  a list or a question takes them.
- The filter of a list can have a space, and `filter()` goes on after Backspace in an
  empty filter.
- `TextInputModel`: a cursor past the end no longer throws a `RangeError`, and in a
  password field the cursor is where the text is.

**On screen**

- A full-screen app that starts in a window narrower than its first frame leaves
  nothing of that frame behind.
- `withCellRenderer`: a style that is open at a line break goes on in the next line,
  as without it.
- Clicks above or below the rows of a table or tree select nothing.
- `ViewportModel`: scrolling starts from what is shown, also when the offset was past
  the end, and a search on empty content is kept for content that comes later.
- A bar chart of one cell shows values on both sides of zero.
- The `app` starter and `dart_tui devtools` can be read on a light terminal, and
  devtools shows `q quit` in 60 columns.
- With 256 colours, the success colour of `Theme.catppuccinLatte`, and of `Theme.auto`
  on a light terminal, is green.

**Forms and files**

- A form whose pages are all hidden shows no title.
- `allowedExtensions` of the file picker and `extensions` of `Field.file` can be in
  capitals, such as `.PNG`. No file matched them.

**Output**

- `dart_tui create` reports a command that fails with text that is not UTF-8. It ended
  with 0. It also makes better package names from folders such as `my app é`.
- `--no-color` and `--color` also apply to the message about a wrong option.
- A `Logger` does not ask the terminal for its colours when a flag has decided.
- `Logger(stdin: stdin)` works with sync prompts.
- Blanks around the value of `ACCESSIBLE` do not turn plain mode on.

**Tests**

- Under `TuiTester`, what an app asks the terminal, for example with
  `requestBackgroundColor()`, no longer ends up in the output of your tests.
- The error about a missing stdin says what to do in a test.

### Documentation

- API docs for every public class, function and field, many with an example. CI
  checks that none is missing and that the examples have no errors.
- A shorter README that starts with `dart_tui create`, for zsh, bash and PowerShell.
  The reference is on the [website](https://dart-tui.vercel.app), with new guides for
  single tasks, such as asking for a date, showing markdown or adding a command
  palette.
- [Made with dart_tui](https://dart-tui.vercel.app/made-with) lists projects, and has
  a form to add yours.
- Code samples on the website and in the READMEs that did not compile are corrected.

## 3.6.0 - 2026-12-23

Everything for a full-screen app: rows and columns, modals, a command palette,
split panes, charts, markdown, pictures, and themes for dark and light terminals.
Forms ask for dates and check answers with a server. `dart_tui devtools` shows
what a running app does. On Windows, keys, prompts and resizing now work in a real
console.

No existing call breaks, but text widths and colours change: read **Changed**
before you upgrade. Versions 3.4.0 and 3.5.0 were never on pub.dev. All of it is
here.

### Features

**Tools**

- **`dart_tui devtools`: the inspector.** Run it in a second terminal next to
  `dart_tui dev`. It shows each message with its update time, each command with
  its duration, its result and the message that caused it, each frame with its
  times and bytes, and the type of the model. It has a filter, a pause and a
  detail view, and it follows the app through reloads and restarts. Typed
  characters, pasted text and other free text show as `[hidden]`; `--raw` shows
  them. With `--plain`, or in a pipe, it prints one line per event.
  `dart_tui devtools <uri>` watches an app that runs with
  `--enable-vm-service`. The app needs this version of dart_tui. Sync prompts
  do not show. `Program` registers two more service extensions,
  `ext.dart_tui.inspect` and `ext.dart_tui.model`, under the same conditions as
  the first two: only when the VM service runs, and never in AOT builds.
- **The service file.** `dart_tui dev` writes the address of the app's VM
  service to `.dart_tool/dart_tui/service.json` and deletes the file on exit.
  Whoever has the address can run code in the app, so only you can open the
  file, on macOS, Linux and Windows. On a drive without file permissions, such
  as FAT, it is not written: give `dart_tui devtools` the address yourself. On an
  external drive on macOS, other accounts on the same Mac may be able to open it.

**Full-screen apps**

- **Rows and columns.** `CellLayout.row` and `CellLayout.column` split the screen
  between children with fixed, percent and weighted fill sizes, `min`, `max`
  and gaps. They can be nested. Each child is built with its exact width and
  height, and the result is exactly the size you ask for when width and height
  are above 0. Long lines are clipped without cutting an escape sequence or a
  wide character, and a style never runs into the next pane. `CellLayout.rects`
  returns where each part is, for mouse clicks. `splitCells` is the arithmetic
  alone. See `example/layout.dart`.
- **`ModalModel`** shows any model in a box over the app and keeps the keyboard
  and mouse to it. Ticks, resizes and command results still reach the app. Esc
  closes it. A model with an outcome, such as a dialog or a `Form`, closes it
  with its value, which arrives as `ModalClosedMsg({id, value})`. That message
  comes before any message of a command that the content returns with its
  outcome. If the app quits on it, such a command is cut off: to finish a save,
  quit after the message of the save. See `example/overlays.dart`.
- **`DialogModel`** is a question with buttons, for a modal or on its own with
  `run()`, which also works in plain mode. `DialogModel.confirm` is the yes/no
  form.
- **`ToastModel`** stacks info, success, warning and error messages that go away
  on their own.
- **`CommandPaletteModel`** is a searchable list of commands for a modal, with
  ranked fuzzy search, groups, suggested commands on top, key hints and disabled
  commands. `PaletteCommand.forBinding` takes a `KeyBinding` from the app's
  `KeyMap` for its key hint. See `example/command_palette.dart`.
- **`SplitPaneModel`** puts two panes in a `CellLayout` with a divider that moves
  with the keys or the mouse. Splits can be nested. See
  `example/app_chrome.dart`, which also uses the next three.
- **`ScrollbarModel`** is a scrollbar for a viewport or any list, vertical or
  horizontal, that you can drag.
- **`StatusBarModel`** is one row with a left, centre and right part and key
  hints, as wide as asked (empty at 0 or less).
- **`markZone` and `MouseZones`** make parts of a frame clickable, by id: a button
  in a line of text, or a row in a scrolled list.

**Themes**

- **Themes for light, dark and high-contrast terminals.**
  `Theme.catppuccinLatte`, `githubLight`, `highContrastDark` and
  `highContrastLight` join the three dark themes. `Theme.auto` follows the
  terminal's background and restyles a running app when the terminal reports it.
  In true colour, the new themes have a contrast of at least 4.5:1 for text, or
  7:1 in the high-contrast ones. `Theme.builtIn` lists all eight. See
  `example/themes.dart`.
- **One theme for the styled components.** A theme makes the styles of
  components: `theme.listStyles`, `tableStyles`, `inputStyles`, `chartStyles`,
  `formStyles`, `modalStyles`, `commandPaletteStyles` and so on.
  `theme.paint(view)` sets the terminal's own colours while a full-screen app
  runs, and `theme.pane()` is a bordered box.
- **`withStyles`** changes the styles of a component while it runs and keeps the
  rest: cursor, filter, scroll position, open nodes, a spinner's ticks, toasts
  with their timers, a drag, and an open modal. An open modal keeps its
  content's styles until you open it again. A form keeps its page, focus,
  answers and errors. `TextInputModel`, `TextAreaModel` and `TableModel` have
  `copyWith(styles: ...)`. Dialogs, palettes and status bars get their styles
  when you make them.
- `Style.borderForegroundComplete` and `Style.adaptiveBorderForeground`: border
  colours per colour profile, and for light or dark backgrounds.

**Content**

- **Markdown.** `renderMarkdown()` turns markdown into styled text that is never
  wider than you ask for: headings, lists, task lists, tables, quotes, code,
  links, and images as their alt text. Put it in a `ViewportModel` to scroll it,
  or print it with `format()`, which writes plain text to a pipe. Tables shrink
  and wrap, and become lists in narrow terminals. Links are clickable where the
  terminal is known to support it, and show their address elsewhere.
  `detectHyperlinks()` checks that, and `FORCE_HYPERLINK` overrides it. Escape
  codes in the text are removed, so text from outside cannot drive the terminal.
  See `MarkdownStyles` and `example/markdown.dart`.
- **Syntax highlighting.** `highlightCode()` colours Dart, JSON, YAML, shell and
  diffs, and so does fenced code in `renderMarkdown()`. Set the colours with
  `SyntaxStyles`. See `example/highlight.dart`.
- **Images.** `ImageModel` shows a PNG in a program, and `printImage()` prints one
  from a script. Ghostty and kitty get the real picture. `printImage()` also
  sends it to iTerm2 and WezTerm. Other terminals with 256 colours get half
  blocks, and the rest, pipes included, get the alt text. Real pictures were
  tested in Ghostty only: the support for kitty, iTerm2 and WezTerm follows their
  documentation. `detectImageProtocol()` says what is used, and `DART_TUI_IMAGES`
  overrides it. See `example/image.dart`.
- **Charts: `SparklineModel`, `BarChartModel` and `LineChartModel`.** Display
  components for lists of numbers, `width` x `height` cells (empty at 0 or
  less). The line chart draws several series with braille dots, a value axis, x
  labels and a legend. With two or more series, each line has its own marker,
  so you can tell them apart without colour. Bars are horizontal or vertical,
  start at zero and can be negative. In sparklines and line charts, peaks stay
  visible when there are more values than columns, and NaN leaves a gap.
  `ChartGlyphs.ascii` uses ASCII characters for the chart, and `plainText()`
  gives the values for logs and screen readers. The colours come
  from `ChartStyles` and suit light and dark backgrounds. See
  `example/dashboard.dart`.
- **`ViewportModel`:** `wordWrap` breaks long lines at ASCII spaces when
  `softWrap` is on, and cuts only words that are longer than the row. It is off
  by default. `resize` changes the size and keeps the content, the options, the
  highlights and the text at the top. Also new: `totalColumns`,
  `visibleColumns` and `scrollToColumn`.

**Forms**

- **Dates and times.** `Field.date` and `Field.time` take typed or pasted
  text and the arrow keys. The values are `CalendarDate` and `ClockTime`, with
  `min` and `max`. `DateLocale` sets the order and the names of a date.
- **Checks that take time.** `validateAsync` takes an `AsyncCheck`, for
  example one that asks a server, with a debounce and a timeout. The user can go
  on to the next field; the form waits for the answer before it submits.
- **Rules between fields.** `Form(validate:)` gets all values and returns
  errors by field key, such as a return date before the departure.
- **Columns.** `Group.rows` puts fields side by side, and below each other
  when a terminal is narrow. See `example/booking.dart`.
- `Field.confirm` and `Field.file` take `validate`. `Form.isChecking` says whether
  a check runs.

**Command-line tools**

- **`Logger.isPlain`** tells whether a logger's prompts ask plain line questions
  instead of drawing a TUI, so an app can choose between asking line by line
  and opening a full screen.

### Changed

**Text widths**

- **✓ ✗ ★ ⚠ ❤ ℹ © and similar symbols are measured as one cell, not two.**
  Terminals draw them in one cell, so text and borders after them were off by
  one. If you added spaces to make up for that, remove them. The same symbol
  followed by U+FE0F (⚠️) is still two cells, and so are emoji such as ✅ and
  ⚡. `getWidth`, `truncate`, borders, tables, text fields, the viewport and the
  renderers use the new widths, which follow Unicode 16.
- **Text in scripts with spacing marks or joined consonants is wider,** such as
  Hindi, Bengali, Tamil and Thai. `कि` and `กำ` are two cells and were one, as most
  terminals draw them, so columns and borders after such text line up. If you
  added spaces to make up for the old width, remove them. tmux 3.8 built with
  utf8proc draws most of these marks without a cell, so there they are now off.

**Colours**

- **In terminals with 16 colours, colours look different.** Each one now becomes
  the nearest of all 16. Before, bright colours became dark ones, and mid-greys
  became black, which hid borders on a black background. Pure red is now bright
  red (91) and was red (31). The match is by RGB distance, so some strong
  colours become grey. To choose the exact colour, set `CompleteColor(ansi: ...)`.
  The dark themes do that: their accent and status colours keep their hue, where
  most were white and some were black. Muted text in the default styles and
  Catppuccin is now grey instead of white.
- **A new colour replaces the old one at 16 colours too.** When you replace the
  colour of a style that also has a `CompleteColor` with only `ansi`, that `ansi`
  value is dropped. Before, terminals with 16 colours kept showing it. To keep it,
  set `foregroundComplete` or `backgroundComplete` again.
- **In terminals with 256 colours, colours are no longer matched to the first 16,**
  because terminal colour schemes change those. Pure red is now 196 and was 9.
  An index that you set yourself is kept.
- **The classic Windows console gets true colour** from Windows 10 build 14931,
  and 256 colours from build 10586. It had 16, because it does not set `TERM`.
- **Muted text is easier to read.** The default styles and the Catppuccin, Nord
  and Dracula themes no longer draw coloured text faint as well, which many
  terminals show at half brightness. Descriptions, placeholders, inactive tabs,
  counts and form help lines look brighter, and Nord's muted colour is now
  `#7B88A1`. Without colour, placeholders, suggestions, blurred cursors,
  answered prompt summaries and the descriptions of lists and forms are still
  faint. For faint text again, add `.dim()` to a style, for example
  `HelpStyles(description: HelpStyles.defaults.description.dim())` with the other
  fields from `HelpStyles.defaults`. For Nord, make a `Theme` with the other
  fields from `Theme.nord` and
  `muted: Style(foregroundRgb: RgbColor(76, 86, 106), isDim: true)`.
- **Tree labels all have the terminal's own text colour.** Labels without children
  were a light grey that is hard to read on white. Set `TreeStyles.label` for the
  old colour.
- **The line below the tabs, the lines between table columns, and the end of a
  help panel's top border are grey,** the colour of `TabsStyles.divider`,
  `TableStyles.separator` and `HelpStyles.separator`. They had the terminal's
  text colour. Set those styles to change the whole divider or border.

**Styles**

- **Styled text in a box with a coloured border keeps its style.** With
  `borderForeground`, `borderBackground` or `marginBackground`, the text inside
  was drawn plain, although you had set colours, bold or a background. If you
  got used to the plain text, remove those settings from the style.
- **Styled text ends before the padding and the border.** With `wordWrap`, a
  background or underline inside the text no longer fills the rest of a wrapped
  row. Text with its own colours closes them before the right border.
- **`Style.inherit`: a colour that the child sets wins,** in whatever form each of
  the two is set. A parent's `foregroundComplete` or `adaptiveForeground` won over
  the child's `foregroundRgb`, and an RGB colour over a 256-colour index. The same
  goes for backgrounds. If you want the parent's colour, do not set one in the
  child. A child whose `CompleteColor` has no value for the terminal gets no
  colour there, and no longer the parent's: give it that value.
- **Null clears a setting.** `Style.withWidth`, `withHeight`, `withMaxWidth`,
  `withMaxHeight`, `withProfile` and `withTransform` remove the value when you
  pass null. They ignored it before.
- **`gradientBackground` uses every text attribute of its foreground style.**
  It dropped italic and the others, and dropped bold when a colour was set.
- `Canvas.render` writes each style once per run of cells, not once per cell. The
  picture is the same, but the bytes differ.
- **`stripAnsi` drops a broken ESC in the middle of a string,** so it cannot
  join the text after it into a new sequence.

**Programs and components**

- **On the alternate screen, a view taller than the terminal is cut.** It shows
  its first rows. Inline programs still show the last rows.
- **Keys typed after the one that quits go to the next reader,** such as the
  next prompt, when the program reads the process stdin. A quit is handled
  before keys that still wait. `Program.wait` completes when the run has really
  ended.
- **`raw()` writes to the terminal.** It did nothing. An `update` that handled
  `RawMsg` to write it does not get that message any more: remove that case.
- **`ViewportModel` highlights count only the text.** On styled lines, ranges
  no longer count the characters of escape sequences. When highlights overlap,
  the selected one shows.
- **Forms** draw the `description` of every field, not only of input fields and
  notes. They fit the terminal: long text wraps, and a tall page scrolls to the
  active field. The view has the text cursor of the active field: if you draw a
  form below other content, move `View.cursor` too.
- **Forms: Enter in a file field** opens a directory, or chooses a file and goes
  on. It went on without a choice. Tab does that now.
- On Windows, `dart_tui dev` exits with `-1073741510` (0xC000013A) when Ctrl+C
  ended the app. It was 1073741638.

### Fixed

**Input and prompts**

- A key typed between a program and the next prompt, program or child process is
  no longer lost on macOS and Linux. A sync prompt could wait for it forever.
  Answers typed ahead arrive in order, once each.
- Two lines pasted into an async plain prompt and then a sync plain prompt
  answer both.
- Escape is no longer lost when a reply of the terminal or another sequence
  comes right after it, and such a reply no longer shows up as typed text. Two
  quick presses of Escape both arrive. One limit is left: a reply that is split
  right after its own ESC byte, for longer than the 10 ms timeout, is still read
  as keys.
- The late part of a terminal reply is no longer typed into the next prompt.
- Alt with an arrow, navigation or function key works in terminals that send it
  as Escape plus the key.
- After the end of input, a plain prompt or a `Logger` no longer fails with a
  closed-stdin error.
- Ctrl+C, Ctrl+Z, SIGTERM, SIGHUP or an uncaught error in a hidden prompt in
  plain mode no longer leaves the terminal without echo, on macOS and Linux.
  SIGKILL, SIGQUIT, a crash of the Dart VM and an app that calls `exit()` during
  the prompt still can. Nothing changed on Windows, where `cmd.exe` turns the
  echo on again itself after Ctrl+C.
- `Program` stops reading before it leaves raw mode.

**Windows**

- Sync prompts after an async prompt or a `Program`, and `execProcess`
  children, get all of their input. This removes the limit listed under 3.0.0,
  where the first input meant for a child could reach the parent.
- Emoji and other characters outside the Basic Multilingual Plane arrive whole,
  typed or pasted.
- Resizing the console sends `WindowSizeMsg`.
- Escape sequences are turned on again after a child process turned them off.
- `dart_tui dev` restores the console after a restart or an app's `exit()`.

**`dart_tui dev`**

- It keeps reloading after `lib/` or `bin/` is replaced, for example by a tool
  that swaps the directory. On macOS it often stopped until you started it again.
- It leaves the alternate screen when an app there calls `exit()` or is killed,
  so you get your shell back.
- It no longer loses a redraw or the "restarted" banner when the app is slow to
  answer.

**Components**

- Forms: confirm, file and multi-select fields show errors set with `withError`,
  and text fields show the cursor. Errors stay after a resize, and a file field
  no longer stays on "Loading..." after opening a directory.
- With `FormStyles.light`, typed text had the colours for a dark background
  (1.45:1 on white). It uses the light palette now. Your own `FormStyles` can set
  the new `input` and `textArea`.
- `ViewportModel` no longer counts escape sequences as text, or cuts one, when
  a styled line wraps, scrolls sideways or has highlights. Colours and links go
  on after a wrap and end at the edge of the row.
- `TextAreaModel`: on wrapped lines with wide characters, Up always moves up one
  row and Down no longer skips one.
- Tabs use `TabsStyles.content`, which had no effect.
- The label of a tree node with children keeps its style after the `▾` or `▸`.
  A table cell that is cut in front of a wide character no longer moves the
  columns after it.
- `Canvas` keeps hyperlinks, wide characters, combining marks and underline
  styles intact where layers overlap or after a colour code, and each row is
  exactly as wide as the canvas. A style that is open at a line break goes on in
  the next row. Tabs are kept, with stops every 8 columns.
- A first frame taller than the terminal no longer makes the next frame erase
  the last row.

**`Style.render`**

- The colour and hyperlink of styled text stay on every line inside a border,
  next to a margin background, and after a line that is cut to the width. The
  text no longer colours the border or the margin.
- The right border keeps the style of the box when the text inside ends with a
  reset, or is cut or wrapped inside a style. With a background, this was a gap in
  the box.
- A border title with a style of its own no longer ends the colour of the border
  after it. A wide title that is cut, such as `日本語`, no longer moves the
  corner one cell to the left.
- Word wrap no longer drops a character when the text after a break is still too
  wide, and no longer adds an empty row for styled spaces at the end of a line.
- With `underlineSpaces: false` or `strikethroughSpaces: false`, spaces keep their
  background, inner colours go on after a space, and a hyperlink stays one link.
- Negative sizes, padding and margins count as 0. A negative `height` or
  `maxHeight` threw a `RangeError`. A border around a style with `height: 0` keeps
  its width.
- `Style.render` and `truncateLeft` no longer write huge output for long text
  that sets colours and never fully resets them.

**Measuring text**

- An escape sequence that is cut off or broken no longer swallows the next
  character, newline or escape, and no longer splits an emoji. Sequences such as
  `ESC ( B` are no longer taken for text, and private ones such as `ESC[>4;2m` no
  longer read as colours.
- `stripAnsi`, `getWidth` and everything that reads escape sequences no longer
  slow down sharply on text with many OSC or DCS strings that never end.
- `truncateLeft` never returns more cells than you ask for:
  `truncateLeft('你好世界', 3)` returned four.
- Tangut, Kana Supplement and other wide scripts are measured as two cells. The
  zero-width space (U+200B) and U+FEFF take no cell. Apple Terminal draws U+200B
  in one.

### Known limits

- The default colours of the new modals, dialogs, toasts, palette, scrollbar and
  split pane are made for dark terminals. On a light one, take their styles from
  a theme, such as `Theme.auto`.
- Markdown does not take a theme's colours yet. It follows a light or dark
  background on its own.
- `Theme.auto` learns the background after the first frame. In a terminal that
  does not answer, `COLORFGBG` decides, and without it the background counts as
  dark.
- Nord, Dracula and Catppuccin Mocha keep their known colours, except for muted
  text in Nord. Some have a low contrast: muted text is 3.5:1 in Nord and 3.0:1
  in Dracula.
- A PNG that is damaged inside its pixel data can leave an empty area in Ghostty
  and kitty.

### Documentation

- [Choosing a Dart terminal package](docs/choosing-a-dart-terminal-package.md)
  compares dart_tui with nocterm, mason_logger, interact, prompts, dart_console
  and cli_completion, with a source for each claim. It says when another
  package is the better choice.
- [MAINTENANCE.md](MAINTENANCE.md) says how versions, the Dart SDK floor,
  platforms, CI and releases work.
- [pubgrade](https://github.com/codenameakshay/dart_tui/tree/main/apps/pubgrade)
  is a complete app built with dart_tui. It upgrades the dependencies of a Dart or
  Flutter project and shows the changelog of each upgrade first, with breaking
  changes marked. It lives in the repository and is not part of this package.
- CI runs programs, prompts, `dart_tui create`, `dart_tui dev` and
  `dart_tui devtools` in a real Windows console (ConPTY), from source and
  compiled, on stable Dart and Dart 3.5.4.

## 3.3.0 - 2026-11-26

First app in a minute: `dart_tui create` writes a script, CLI or full-screen starter
with tests, and `dart_tui dev` hot-reloads it while it runs. The library API is unchanged.

### Features

- **`dart_tui dev`: hot reload.** `dart_tui dev [file] [-- app args]` runs an
  app (by default `bin/<package>.dart`) with the VM service on, watches
  `lib/`, `bin/` and the file, and reloads the code 100 ms after a save. The
  model survives: `view()` changes show at once and `update()` changes on the
  next message; `init()` does not run again. A compile error shows a one-line
  banner and keeps the app running; the full error goes to
  `.dart_tool/dart_tui/dev.log`. When the VM refuses a change (an enum that
  becomes a class, a const class that loses a field), the app restarts and
  shows `restarted: <reason>`; a reload with no reply for 30 s restarts it
  too. Ctrl+C and SIGTERM reach the app first, so it
  restores the terminal; `dart_tui dev` exits with the app's exit code. If
  the app ends without restoring the terminal (it calls `exit()`, say),
  `dart_tui dev` puts the terminal settings back and shows the cursor. It
  talks JSON-RPC to the VM service over a dart:io WebSocket, so it adds no
  dependency. `Program` registers two service extensions,
  `ext.dart_tui.reassemble` and `ext.dart_tui.devStatus`, once per isolate and
  only when the VM service runs; normal runs and AOT builds register nothing.
- **`dart_tui create`.** `dart pub global activate dart_tui` installs a
  `dart_tui` command (a `CliRunner` app, so it has styled help, `--plain`,
  `--no-color` and shell completions). `dart_tui create` asks for the project
  name, the starter and whether to run `git init`, writes the files, runs
  `dart pub get` and prints the next steps. The starters are `script` (one
  file with prompts), `cli` (a `CliRunner` with two commands, a progress line
  and completions) and `app` (a full-screen list with a help bar). Each has a
  `pubspec.yaml` on `dart_tui ^3.1.0` and SDK `>=3.5.0`, `package:lints`, a
  `.gitignore`, a README and tests that use `package:dart_tui/testing.dart`.
  For CI and agents: `dart_tui create <dir> --template script|cli|app
  [--name x] [--no-git] [--no-pub-get] [--force]` asks nothing. Without a
  terminal, a missing directory or `--template` exits 64 and names it. The
  name must be a valid package name, not a reserved word and not `dart_tui`.
  A directory that is not empty is refused (exit 73) unless `--force`, which
  adds or overwrites the starter's files, lists them, and never deletes. A
  failed `dart pub get` or `git init` leaves the files, prints the command to
  run again and exits 1. The library API is unchanged.

## 3.2.0 - 2026-11-19

### Changes

- **Answered sync prompts draw compact frames.** On an interactive terminal,
  `promptSelectSync`, `promptMultiSelectSync`, `promptConfirmSync` and
  `promptInputSync` collapse to one line with the answer. Esc cancels without
  replacing the full prompt with an answer summary. Plain mode still uses
  line-based questions. The summary can be truncated to the terminal width.
- **Single-choice navigation wraps in compact prompts.** Arrow navigation
  wraps only in interactive `promptSelectSync`, `Logger.chooseOne` and
  `Logger.chooseOneSync`. Bare `promptSelect` and the multi-select prompts
  still stop at the ends.

## 3.1.1 - 2026-11-18

### Fixes

- **Sync prompts work outside the main isolate.** `promptSelectSync`,
  `promptMultiSelectSync`, `promptConfirmSync`, `promptInputSync` and the
  `Logger` sync methods threw a `StateError` in any isolate other than
  `main`, which includes every test under `package:test`. They start no stdin
  reader, so the main-isolate rule for `Program` does not apply to them (#45).
  The `StateError` guard sees only readers in the same isolate: do not let
  another isolate read stdin or change the terminal mode during a prompt.

## 3.1.0 - 2026-11-18

dart_tui now does CLIs: `CliRunner` with shell completions, a `Logger` with
task lists and sync prompts, and spinner presets. Programs also run inline,
detect colours, fall back to plain mode, and test with `testing.dart`.

### Features

- **Sync prompts.** `promptSelectSync`, `promptMultiSelectSync`,
  `promptConfirmSync` and `promptInputSync` take the same parameters as the
  async prompts, use the same models and views, and return the value itself
  instead of a `Future`. Code that already calls prompts synchronously, such as
  helpers that wrap the `prompts` package (melos), interact's `Confirm` and
  `Select` (fvm) or mason_logger's `Logger`, can switch by changing only those
  helpers, with no `async` up the call chain. On a terminal they use raw mode,
  read `stdin.readByteSync`, decode keys as before, repaint inline and restore
  the terminal in a `finally` block. Esc returns `null`. Ctrl+C restores the
  terminal and exits the process with code 130, unlike the async prompts, which
  return `null`. A lone Esc is told apart with a 50 ms wait. In plain mode they
  ask the same numbered line questions with `stdin.readLineSync`, and the end
  of input returns `null`. Limits: no Cmds run, no spinner, no redraw on
  resize, only the process stdin (`withInput(stream)` throws `ArgumentError`,
  `withInput(null)` returns `null` at once), `StateError` while a `Program` or
  an async prompt reads stdin and under `TuiTester`, and a signal from outside
  during a prompt ends the process without restoring the terminal. `Logger` in
  `package:dart_tui/cli.dart` gains `promptSync`, `promptAnySync`,
  `confirmSync`, `chooseOneSync` and `chooseAnySync`, with the parameters and
  return types of mason_logger's methods, so moving from mason_logger is a
  rename with no `await`. A `Logger` with a custom `stdin:` stream throws
  `StateError` from them. Use them to migrate existing synchronous code; write
  new code with the async prompts. On Windows the raw path is implemented but
  checked only by unit tests on windows-latest, not in an interactive console;
  the pseudo-terminal tests run on macOS and Linux only.
- **CLI task lists.** The new `Logger.tasks(List<Task>, {concurrency,
  exitOnError})` in `package:dart_tui/cli.dart` shows a live task list, like
  `pnpm install` or `docker pull`. A `Task` has a title and a `run` function
  that gets a `TaskContext`: set `title`, call `log(line)` for output under the
  task, `skip([reason])` to end the task as skipped, or `tasks(list,
  {concurrency})` for nested steps at any depth. A task whose `enabled`
  returns false is skipped. Tasks show in declaration order. A task that succeeds collapses
  to one line, and a failed task stays open with its output. With
  `exitOnError: true`, the default, a failure starts no new tasks, waits for
  the running ones, draws the last frame and throws `TasksFailed` with every
  failure (`Parent > Child` for nested ones). `CliRunner.runAndExit` turns it
  into exit code 70 with one line. In plain mode (pipes, CI, `ACCESSIBLE=1`,
  `--plain`) it writes no escape codes and one line for each finished task.
  `--quiet` shows only failures and the summary, on stderr. `--verbose` prints
  every logged line above the list. The live list is at most the terminal
  height minus 1 and each line is cut to the width minus 1. It does not read
  stdin and does not install signal handlers. Calling `logger.tasks` while
  another list runs throws a `StateError`. See `example/cli_tasks.dart` and
  the "Task lists" section of the guide "Build a CLI with commands".
- **Shell completions.** `CliRunner` adds a `completion` command and a hidden
  `__complete` command when the runner has a command of its own.
  `notes completion [bash|zsh|fish]` prints the script. `completion install` and
  `completion uninstall` add and remove it, and use `$SHELL` when you name no
  shell. The script runs `notes __complete <words>` on each Tab, with the
  protocol of Cobra: one `value<TAB>description` line per candidate, then
  `:<directive>`. It completes commands and aliases, flags (with `--no-` forms),
  `allowed` values with `allowedHelp` after `--opt=` and `--opt `, and
  `help <command>`; other options get file completion. The new
  `CliCommand.completeValue(option, partial)` adds values only the app knows,
  with an optional description after a tab. Install writes the bash script to
  `bash-completion/completions/` under `XDG_DATA_HOME`, the fish script to
  `fish/completions/` under `XDG_CONFIG_HOME`, and the zsh script to
  `notes/zsh/` under `XDG_DATA_HOME`. Only the zsh install edits a file of
  yours: it adds one marked block to `.zshrc` after it asks (`--yes` skips the
  question), and never edits it in plain mode. Install twice changes nothing,
  and uninstall removes what install added. `CliRunner(completions: false)` turns
  it off. A command of yours named `completion` or `__complete` wins. PowerShell
  is not supported yet. See the new section in the guide "Build a CLI with
  commands".
- **CLI command runner.** The new `CliRunner<T>` and `CliCommand<T>` in
  `package:dart_tui/cli.dart` extend args' `CommandRunner` and `Command`, so
  you rename the two classes and the app runs as before. `UsageException` is
  re-exported. Every command has the runner's `logger`. Help follows the
  layout of Cobra and gh: commands grouped by `category`, flags with defaults
  and allowed values, the new `CliCommand.examples`, and the footer, wrapped to
  the terminal width (`usageLineLength` overrides it). It has no colour in
  pipes, with `NO_COLOR`, `--no-color` or in plain mode, and the same layout.
  The runner adds `-v, --verbose`, `-q, --quiet`, `--[no-]color` and `--plain`,
  and `--version` when you pass `version:`. It skips a flag when the runner's
  parser or any command's parser already has an option with that name. It drops
  a taken abbreviation. `runAndExit` exits with the `int` the command returns,
  or 0. A `UsageException` exits with 64: one error line, "did you mean"
  names, and the usage of the command, on stderr. Any other error exits with
  70 and one line; the stack trace shows with `--verbose`. Only `CliCommand`
  gets the styled help; a plain `Command` prints args' help. `--plain` and
  `--color` apply to the runner's `Logger`, not to `promptSelect` and the other
  helpers called directly. Text from `ArgParser.addSeparator` is not shown.
  The package now depends on `args: ^2.5.0`, the lowest version with
  `ArgResults.flag` and `ArgResults.option` that supports the 3.5 SDK. See the
  new guide "Build a CLI with commands". `example/cli_app/notes.dart` shows a
  full app. Help lists the new `completion` command.
- **CLI logger.** The new `package:dart_tui/cli.dart` has `Logger`, `Level`,
  `Progress` and `ProgressOptions`, shaped like mason_logger 0.3.6, so a Dart
  CLI can switch with an import change. Prompts return a `Future`: write
  `await logger.prompt(...)`. `info`, `detail`, `success`, `warn`, `err`,
  `alert`, `delayed` and `flush` write to the same streams as in mason_logger.
  `progress` draws a spinner line at once, truncates the message to the width,
  and never hides the cursor, reads stdin or installs signal handlers. Without
  a terminal it writes one start line and one end line.
  `ProgressOptions.animation` is a `Spinner`. On a terminal, Esc or Ctrl+C
  exits with code 130. In plain mode, when input ends, every prompt returns its
  default, and `NoTerminalAttachedError` is never thrown. There is no
  `LogTheme`. The constructor takes `stdout`, `stderr`, `stdin`, `environment`
  and `exit` for tests. The library is not exported from `dart_tui.dart`. See
  the new guide "Migrating from mason_logger, interact or prompts".
  `example/cli_logger.dart` shows a create-project flow.
- **Multi-select prompt and prompt options.** The new `promptMultiSelect`
  asks for any number of choices: Space toggles, `a` toggles all, Enter
  confirms, and the result is in list order. In plain mode it reads
  comma-separated numbers. `promptSelect` takes `initial`, `promptConfirm`
  takes `defaultValue`, and `promptInput` takes `hidden` (shows `•` while you
  type) and `defaultValue`. All of them are optional, so existing calls do not
  change.
- **Test harness.** The new `package:dart_tui/testing.dart` tests apps the way
  teatest and Textual snapshot tests do. `TuiTester(model)` runs the real
  `Program` headless at a fixed size (80x24 by default, also sent as the first
  `WindowSizeMsg`), with an empty environment, plain mode off and a pinned
  colour profile (`noColor` by default). It saves `Style.defaultProfile` and
  `Style.hasDarkBackground` and restores them when the run ends, also when the
  model throws. `press('shift+tab')` builds its `KeyPressMsg` with the real
  input decoder; `type` sends one key per Unicode scalar; `paste` sends a
  bracketed paste; `resize` and `send` send messages. Each call completes once
  the program has handled it. `screen` (plain text), `styledScreen` and `model`
  follow every update. `waitFor` throws with the last screen on timeout;
  `quit` and `done` return the final model, screen and outcome.
  `TuiTester.run(body)` drives programs constructed inside the body, such as
  `promptSelect` or `Form.run`. `expectScreen(screen, path)` compares with a
  golden file and names the first differing line; `DART_TUI_UPDATE_GOLDENS=1`
  writes the files. `CaptureSink` is a public in-memory `IOSink`. The library
  imports no test framework and nothing is added to `dart_tui.dart`. There is
  no fake clock: timers run in real time.
- **Spinner presets.** The new `Spinner(frames, interval)` type has the 12
  presets from Bubble Tea's `bubbles/spinner`: `line`, `dot`, `miniDot`,
  `jump`, `pulse`, `points`, `globe`, `moon`, `monkey`, `meter`, `hamburger`
  and `ellipsis`, with the same frames and speeds. All frames of a preset have
  one display width, so text after the spinner does not move. `SpinnerModel`
  takes a preset as `spinner` (the `frames` argument still works) and a new
  `id`. A spinner with an `id` runs its own tick chain: return `tick()` from
  `init` and the `Cmd` from each `update`, and it advances at its own speed with
  no `withTickInterval`. `TickMsg` has a new optional `tag`, so a tick from an
  older chain is dropped and calling `tick()` twice does not double the speed.
  `spin()` takes an optional `spinner`; the default is unchanged.
  `example/spinners.dart` now shows all 12 presets at once, each at its own
  speed.
- **Plain mode.** The new `withPlainMode([bool on = true])` makes
  `promptSelect`, `promptConfirm`, `promptInput`, `filter`, `spin`, `pager` and
  `Form.run` ask plain line questions and write no escape codes. It is for
  pipes, CI, screen readers and AI agents. Plain mode is on when you force it,
  or when `DART_TUI_ACCESSIBLE` or `ACCESSIBLE` is set to a true value, or when
  the helper uses the real stdin and stdout and either is not a terminal or
  `TERM=dumb`. `withPlainMode(false)` wins over all of these. A helper with
  `withInput` or `withOutput` keeps the terminal UI unless you force plain
  mode, so existing tests do not change. End of input cancels: the helper
  returns `null`, like `Esc`, and `Form.run` returns `null`. When input is not a
  terminal, each answer is echoed to the output. A custom `Program` in plain
  mode, or with a real stdout that is not a terminal, writes no cursor, erase
  or query codes, prints `println` lines at once, and writes its final frame
  once as plain text. The feature is additive.
- **Colour profile detection.** The new `detectColorProfile()` reads
  `FORCE_COLOR`, `NO_COLOR`, `CLICOLOR_FORCE`, `TERM`, `COLORTERM`,
  `TERM_PROGRAM` and `WT_SESSION`, after
  [charmbracelet/colorprofile](https://github.com/charmbracelet/colorprofile).
  A `Program` that writes to the real stdout now uses it when you do not pass
  `withColorProfile`, and sends the result in `ColorProfileMsg`.
- **Styles follow the profile.** The new `Style.defaultProfile` applies to every
  `Style` without its own `profile`. Before, no style read the profile the
  `Program` reported. Outside a `Program` it is `trueColor`, or `noColor` when
  `NO_COLOR` is set. Scripts can opt in with
  `Style.defaultProfile = detectColorProfile();`. `withColorProfile` now pins
  it for the run. Border, margin and underline colours, `gradientText` and
  `gradientBackground` follow the profile too. Before, they always sent true
  colour, also when `NO_COLOR` was set.
- **Light and dark follow the terminal.** `AdaptiveColor` uses the style's own
  background, then the new `Style.hasDarkBackground`. That value starts from
  `COLORFGBG` and is otherwise dark. A `Program` updates it from the
  terminal's OSC 11 reply (`BackgroundColorMsg`) before the model sees the
  message, so the next frame uses the correct variant.
- A `Program` restores both defaults when its run ends, also when `update`
  throws. A `Program` with a custom output sink (`withOutput`) keeps
  `trueColor`, so test output does not change. `make test` and
  `tool/coverage.sh` unset `NO_COLOR`, because the suite pins true-colour
  output.
- `example/color_profile.dart` shows the detected profile and background. The
  new website guide "Colour and terminals" describes the rules.

### Fixes

- **Spinners no longer step on other models' ticks.** A `SpinnerModel` without
  an `id` advanced on every `TickMsg`, including a timer's `tickWithId`, so a
  timer moved every spinner on screen. It now ignores a `TickMsg` that has an
  id. The global tick from `withTickInterval` still moves it. No example or
  test relied on the old behaviour.
- **`promptConfirm` defaults to no.** Its label said `[y/N]`, but Enter
  returned `true`. Enter now returns `false`, as the label says, and plain
  mode asks `(y/N)`. Type `y` to confirm.
- `AdaptiveColor` foregrounds now use a `CompleteColor` background
  (`backgroundComplete`) to pick light or dark. Before, they ignored it.
- **Inline programs no longer paint over shell history (#18).** Outside the
  alternate screen, both renderers now draw the view where the cursor is and
  move only relative to the view's top row. They send no absolute row moves
  and no cursor-position query. Redraws rewrite only changed lines and erase
  rows the view no longer uses. A view taller than the terminal shows its last
  rows, and lines are cut to the terminal width, so redraws do not flood
  scrollback. `println`/`printf` output goes above the view and into
  scrollback. On exit the last frame stays, with the shell prompt on the next
  line. Programs run in sequence (prompts, forms) start below each other.
  Suspend, exec and resize erase only the view, not the screen. Alt-screen
  output is unchanged.
- `scrollUp` / `scrollDown` (`ScrollMsg`) now apply only in the alternate
  screen. Outside it they do nothing, because scrolling the whole terminal
  moved shell history and the view's anchor.
- `ClearScrollAreaMsg` clears once instead of twice. Outside the alternate
  screen it, `ClearScreenMsg` and a resize erase only the view.
- `example/prompts_chain.dart` now runs inline. The new
  `example/tapes/inline.tape` records it below shell history.

Known limit: when the terminal is made narrower, terminals that reflow wrapped
lines can leave stale rows above the redrawn view.

## 3.0.0 - 2026-10-17

This major release makes raw mode behave like Bubble Tea on macOS and Linux,
decodes input one Unicode scalar at a time, validates timers and forms in every
build mode, and removes two leftover APIs. It also fixes the hang that kept
every program reading default stdin alive after it quit (#15). The full macOS
validation is in
[`docs/quality/2026-10-17-macos-3.0.0-validation.md`](docs/quality/2026-10-17-macos-3.0.0-validation.md).

### Breaking changes

- **`View.setContent` removed.** Assign the field instead:
  `view.content = 'Hello';`.
- **`Form.fieldIndexForTest` removed.** Test observable state instead, such as
  `form.values` or `form.view().content`.
- **Ctrl+C, Ctrl+Z and other control keys are key messages on macOS and
  Linux.** Raw mode now also clears ISIG, IEXTEN and IXON. Ctrl+C no longer
  raises SIGINT, so `Program` no longer turns it into `InterruptMsg` and quits
  for you. Ctrl+Z no longer stops the process, which used to leave the
  terminal broken. Handle the keys in `update`. `kill -INT` still delivers
  `InterruptMsg`. Ctrl+\, Ctrl+S, Ctrl+Q, Ctrl+V and Ctrl+Y also arrive as keys.
  ```dart
  if (msg is KeyMsg) {
    switch (msg.key) {
      case 'ctrl+c':
        return (this, () => quit());
      case 'ctrl+z':
        return (this, suspend); // optional job control
    }
  }
  ```
- **One key event per Unicode scalar.** Adjacent printable bytes are no longer
  merged into one `KeyPressMsg`. An unbracketed paste of `hello` is five
  events. A grapheme cluster such as 👨‍👩‍👧 or e + U+0301 arrives as several
  events. Malformed UTF-8 produces `unknown` keys instead of stalling input.
  Append `msg.keyEvent.text` for each event, and handle `PasteMsg` for pasted
  text.
- **Timer helpers validate durations when called.** `every` throws
  `ArgumentError` for a zero or negative interval. `tick` and `tickWithId`
  throw for a negative delay. Before, `every(Duration.zero, ...)` failed later
  with a division by zero.
- **Forms validate their input at construction in every build mode.** `Form`
  throws `ArgumentError` for no groups, an empty group, or duplicate field keys
  across groups. `Field.selectOf` and `Field.multiSelectOf` throw when given
  both or neither of `options` / `optionsFor`. Multi-select fields throw on
  duplicate option values. Before, only debug asserts checked some of these.
- **Default stdin belongs to the main isolate.** A `Program` without
  `withInput` must run in the main isolate; elsewhere `run()` throws
  `StateError`. Readers in several isolates used to race for input and could
  close stdin for the whole process.
  ```dart
  await Isolate.run(() => Program(options: [withInput(null)]).run(model));
  ```
- **SIGTERM quits gracefully.** It enqueues `QuitMsg`, so the terminal is
  restored and `run()` returns. A `withFilter` that vetoes `QuitMsg` also
  vetoes SIGTERM. Before, the process died with the terminal left in the
  alternate screen.
- **`meta` is no longer a dependency.** If you imported `package:meta`
  through dart_tui, add it to your own `pubspec.yaml`.

### Behavior changes

- **Programs exit when `run()` returns.** A helper isolate reads default
  stdin, so stdin no longer keeps the process alive after the last program.
  Sequential programs (prompts, gum helpers) still share input, stdin stays
  open afterwards, and `withInput(stdin)` uses the same shared reader.
- **Commands end with the program.** Timers that a command starts (`tick`,
  `every`, `Future.delayed`, ...) are cancelled when the program ends.
- **`execProcess` owns the terminal input.** While an inherited child runs, no
  program reads stdin. A child started right after startup no longer receives
  the terminal's replies to the startup queries; the exec waits up to 500 ms
  for them, once.
- **`sequence` no longer blocks input.** Its commands still run in order, but
  other messages are processed while a step is pending. A sequence stops after
  a step throws or returns `QuitMsg`/`InterruptMsg`.
- **Text widgets accept bracketed paste.** Focused `TextInputModel`,
  `TextAreaModel` and `promptInput` insert `PasteMsg` content with control
  characters removed. A `Form` routes the paste to the active field. Forward
  `PasteMsg` to your widgets as well as `KeyMsg`.
- **Multi-select and dynamic selects keep selections by value.** Values that
  disappear from `optionsFor` are dropped, and reordered options keep the
  selection. An untouched `optionsFor` select submits its first option, like a
  static select, instead of `null`.
- **Form focus skips hidden fields, hidden groups and notes,** including at the
  start of the form, and hidden groups never receive input.
- **More keys are named.** ESC + key arrives as `alt+<key>` (`alt+a`,
  `alt+enter`, `ctrl+alt+a`) instead of `unknown`. NUL is `ctrl+space`;
  0x1C–0x1F are `ctrl+\`, `ctrl+]`, `ctrl+^` and `ctrl+_`; SS3 arrows are
  `up`/`down`/`left`/`right`; SGR wheel-left/right decode as
  `wheelLeft`/`wheelRight`.
- **The final frame is rendered on quit,** and leaving the alternate screen no
  longer prints a blank line.
- **Mouse wheel events scroll `ListModel`, `TableModel` and `TreeModel`.**
- **`ListModel` filter mode:** Up/Down and Ctrl+P/Ctrl+N move through the
  matches while typing, so gum `filter()` returns the highlighted match.
- **`FilePickerModel`** shows load errors (`error`) instead of an empty list,
  ignores keys while a directory loads, clamps `cursor`, `scrollOffset` and
  `height`, and adds `copyWith(clearSelected: true)`.

### Fixes

- Inline (non-alt-screen) programs leave the shell prompt directly below the
  view on exit. Before, it landed on the last changed row, inside the view.
- Typing a combining mark or a multi-scalar emoji no longer crashes
  `TextInputModel` or misplaces text in `TextAreaModel`.
- Backspace in list filters and `promptInput` deletes a whole grapheme, and
  `promptInput` accepts Space.
- List mouse clicks select the right item when only some items have
  descriptions; navigation is safe with an empty list or no filter matches.
- `Field.input(placeholder:)` renders; `optionsFor` selects show their options
  before the first edit.
- Table headers align with their rows, and the selected tree branch keeps its
  highlight.
- Canvas layers with equal z-index keep their paint order.
- Input stream errors quit cleanly and restore the terminal, and a throttled
  frame is never written after the terminal is released or the program is
  killed.
- Timer errors show the rejected duration.
- Fixed several examples: `shopping_list`, `showcase`, `http`,
  `package_manager`, `cursor_model`, `gmail`, `canvas`, `isbn_form`,
  `list_mutation` and `file_picker`.

### Performance

- `TextInputModel` re-segments only the end of the value when text is
  appended: 25,000 single-character inserts take 0.95 s, down from 1.7 s in
  2.1.0.

### Tooling and docs

- A new `sdk-floor` CI job runs analysis and tests on Dart 3.5.4, and the dev
  dependency ranges now resolve there.
- PTY smoke tests require each example to exit on its own after quit, and cover
  paste and Space.
- `tool/compile_examples.sh` reports failed compiles.
- Re-recorded all 60 VHS example GIFs.

### Known limitations

- Inline (non-alt-screen) rendering still starts at row 1 and can overwrite
  earlier shell output (#18).
- On Windows, the first input meant for an `execProcess` child can reach the
  program instead.

## 2.1.0 - 2026-09-10

Performance and terminal-lifecycle follow-up to 2.0.0. No breaking API changes.

### Performance

- Faster input decoding, layout, and rendering on large pastes, viewports, and
  text widgets.
- Cache `TextAreaModel` logical lines across cursor-only copies.
- Fast-path `textWidth` for ASCII-only strings.
- `make bench-hotpath` compares naive Dart with dart_tui;
  `make bench-startup-pty` measures first-visible startup.

### Fixes

- Bracketed paste no longer mangles multi-byte UTF-8.
- Restore cooked TTY mode before stdin cancel on exit.
- Skip `\x1b[?1049l` on shutdown when alt screen was never entered.

### Docs

- Performance guide and README hot-path table.
- Re-recorded all 60 VHS example GIFs.

## 2.0.0 - 2026-08-08

This major release hardens the terminal runtime, ports the selected Bubble Tea
capabilities through P9, and removes the temporary compatibility APIs so the
package has one clear model, styling, and program-configuration path.

### Breaking changes

- **Models:** removed the `TeaModel` alias. Extend or implement `Model`
  directly.
- **Keys:** removed the `LegacyKeyMsg` alias. Use `KeyPressMsg` for press
  events or the shared `KeyMsg` base type.
- **Styles:** removed the raw ANSI `TuiStyle` helpers. Use immutable `Style`
  values such as `const Style(isBold: true).render(text)`.
- **Program configuration:** removed `ProgramOptions` and the parallel
  `programOptions` / `programSettings` parameters. `Program`, forms, prompts,
  and gum helpers now accept one `List<ProgramOption>` named `options`. Use
  `withAltScreen()`, `withTickInterval(...)`, `withHideCursor(...)`, and
  `withLogFile(File(...))` for the former struct fields.

### Bubble Tea parity

- Added declarative terminal colors, native progress reporting, keyboard
  options, and view-level mouse callbacks.
- Added Kitty progressive-keyboard negotiation and modern key press, repeat,
  and release events.
- Added Unicode Core negotiation plus shared grapheme-aware terminal width
  handling across input, styling, and rendering.
- Expanded the viewport with gutters, per-line styles, search highlights,
  filling, and horizontal navigation.
- Added dynamically sized, visually wrapped textarea behavior.
- Added multi-stop, scaled, and callback-driven progress colors.
- Added rich underline styles, OSC 8 hyperlinks, and ANSI-state-safe layout
  operations.
- Added explicit dark/light component style factories and immutable
  suggestion, cursor, and viewport introspection APIs.

### Runtime correctness and security

- Made cell diffs width-aware for CJK, emoji, and other double-width
  graphemes, while reducing cell parsing from quadratic to linear work.
- Made declarative cursor position, shape, blink, and color reach the terminal.
- Correctly consume OSC, DCS, APC, PM, and SOS control strings without leaking
  payload bytes into rendered cells.
- Made `Program.kill()` wake idle programs and restore terminal state.
- Corrected Unicode capability-report semantics and sanitized window-title OSC
  payloads.
- Preserved cumulative SGR and OSC 8 hyperlink state in `CellRenderer`, made
  multi-grapheme input edits atomic, and restored viewport line styles around
  highlighted spans.

### Release quality and tooling

- Added real-PTY tests for kill, external cancellation, resize,
  suspend/resume, and terminal restoration.
- Centralized alternate-screen, cursor, focus, paste, and mouse transitions in
  one terminal-mode state machine shared by both renderers.
- Aligned local and CI analysis on one clean repository-wide boundary.
- Made plain Dart the default across Make targets, examples, VHS tapes, and
  website source mirrors; FVM remains an optional override.
- Refreshed `meta`, `lints`, and `test` constraints to their current resolvable
  releases.
- Moved README previews to the hosted documentation assets and excluded local
  GIF binaries from the pub archive.

### Documentation and examples

- Upgraded the documentation site to patched Next.js 16.3.0 with dedicated
  audit, typecheck, and production-build CI.
- Refreshed the component gallery, guides, API snippets, and all 60
  tape-backed example previews for the 2.0 API.

## 1.4.0

### Forms (huh-style)

A composable, immutable, key-based forms subsystem — the equivalent of Charm's [huh](https://github.com/charmbracelet/huh).

- **`Form`** (`forms/form.dart`) — an immutable `TeaModel` you can embed (exposes `submitted`/`cancelled`/`values`), or run one-shot with `await form.run()` (returns `FormValues?`, `null` if cancelled). Groups of fields render one page at a time as a wizard, with a `Group N/M` indicator.
- **Field types** via the `Field` factory: `input`, `password`, `text` (multiline), `file`, `select` / `selectOf<T>`, `multiSelect` / `multiSelectOf<T>`, `confirm`, `note`. Text-ish fields reuse `TextInputModel`/`TextAreaModel`/`FilePickerModel`.
- **Key-based values** — `FormValues.get<T>(key)`; hidden fields are excluded from the result.
- **Validation** — per-field `validate` with inline errors; blocks advancing and submit.
- **Dynamic / conditional fields** — any field or group takes `hidden: (FormValues) => bool`; titles and select options can be computed from other fields' values (`titleFor`, `optionsFor`), recomputed on every change with selection clamping.
- **Navigation** — `Tab`/`Enter` advance (Enter inserts a newline in multiline `text`; `Tab`/`Ctrl+D` advance there), `Shift+Tab` back, `Esc`/`Ctrl+C` cancel.
- **`FormStyles`** — Catppuccin Mocha defaults.
- New `form.dart` example + VHS tape.

### Fixes

- **`TextInputModel` / `TextAreaModel`**: typing a space inserted the literal string `"space"` (and F-keys inserted `"f1"`, etc.) because the default branch inserted the keystroke name rather than the character. Now only unmodified printable runes are inserted, using the actual rune text — so text fields (and form inputs) accept spaces correctly.

### Docs

- New [documentation website](https://dart-tui.vercel.app) — a searchable gallery of every component, block and guide with live GIF previews and copyable source. Lives in `website/` (excluded from the published package via `.pubignore`).

## 1.3.0

### New components & helpers

- **`Spring`** (`bubbles/spring.dart`) — harmonica-style damped-harmonic-oscillator for smooth eased motion of any scalar (progress, scroll, cursor). Pure math, no terminal I/O: `Spring(fps:, frequency:, damping:).update(pos, vel, target)` plus `fpsToDelta()`.
- **`FileLog`** (`log.dart`) — append timestamped diagnostics to a file. Because a running `Program` owns stdout, `print()` corrupts the UI; write here and `tail -f` instead. `FileLog.none()` discards.
- **gum-style one-shot helpers** (`gum.dart`) — `filter()` (interactive fuzzy picker), `spin()` (run a spinner while awaiting a `Future`, returns its result), and `pager()` (scrollable viewer). Each takes a `programOptions` list for headless testing.
- **`ListModel` runtime mutation API** — `withItems`, `appendItem`, `insertItem`, `removeItemAt`, `setItemAt`, `select`, and `selectedIndex`; all clamp the cursor.
- **Readline / emacs editing keys** for `TextInputModel` and `TextAreaModel` — `ctrl+a`/`ctrl+e` (home/end), `ctrl+b`/`ctrl+f` (char left/right), `alt+←`/`alt+→` (word motion), and `ctrl+w` / `alt+backspace` (delete previous word).

### Examples

Five new runnable examples (each with a VHS tape): `spring`, `gum` (filter/spin/pager), `list_mutation`, `readline`, and `file_log`.

### Performance

Hot-path allocation and CPU reductions on the per-frame render and per-keystroke paths (all behaviour-preserving, covered by regression tests):

- `stripAnsi` fast-path (skip the regex when there is no escape) plus a single-grapheme width helper — the width/wrap/truncate/pad path no longer runs a regex per grapheme.
- `ViewportModel` reuses its wrapped lines across scrolling instead of re-wrapping every frame.
- `AnsiRenderer` and `CellRenderer` skip the grid rebuild / diff walk on identical frames; the redundant per-frame list copy is gone.
- `ListModel.filteredItems` is memoised; `TreeModel` reuses its flattened node list on cursor-only changes.
- The render throttle uses a precomputed frame budget and a monotonic `Stopwatch`.

### Fixes

- **Prompts no longer hang on cancel.** `promptSelect` / `promptConfirm` / `promptInput` set `finished` on Esc/Ctrl+C but never quit, and raw mode delivers Ctrl+C as a byte (not SIGINT) — so cancelling hung forever. They now quit cleanly and return `null`. The three prompt helpers also gained a `programOptions` parameter for headless/scripted use.

### Quality

- Test suite grown from 423 to 560+ cases; measured `lib/` line coverage raised from ~67% to **92%**.
- New `make coverage [FLOOR=90]` target and a CI coverage gate (Linux/macOS) that fails below the floor, honouring `// coverage:ignore-*` markers for genuinely-untestable code (Win32 FFI, raw-mode TTY, OS signals).

## 1.2.0

### New components

- **`CursorModel`** (`bubbles/cursor.dart`): in-line blinking cursor widget with three display modes — `CursorMode.block` (`█`), `CursorMode.underline` (`_`), and `CursorMode.bar` (`|`). Toggles visibility on every `TickMsg` when `blink: true`. Useful for building custom text editors, prompts, or any UI that needs a visible insertion point independent of the real terminal cursor. Supports `focus()`/`blur()` to pause blinking, and `withMode()`/`withBlink()` builders.

- **`MultiSelectModel`** (`bubbles/multi_select.dart`): scrollable checkbox list supporting multiple concurrent selections. Navigate with `↑↓ / jk`, toggle with `Space` or `x`, select/deselect all with `a`, confirm with `Enter`. Features:
  - `wrap: bool` — cursor wraps at list boundaries
  - `height` — viewport limiting
  - `showStatusBar` — `"N/Total selected"` footer
  - `selectedValues` getter — returns custom `value` or falls back to `label`
  - `MultiSelectStyles` for full per-element theming (Catppuccin Mocha defaults)

### New `ProgramOption` functions

Seven new fluent option functions complement the existing `ProgramOptions` struct:

```dart
withAltScreen()                                    // enter alt-screen buffer at startup
withHideCursor([bool hide = true])                 // hide/show terminal cursor at startup
withTickInterval(Duration interval)                // emit TickMsg at a fixed interval
withMouseCellMotion()                              // enable button-event mouse tracking
withMouseAllMotion()                               // enable all-motion mouse tracking
withReportFocus()                                  // emit FocusMsg / BlurMsg on window focus
withWindowSize(int width, int height)              // inject fixed dimensions (useful in tests)
```

These compose with `ProgramOptions` and take precedence over it; `defaultMouseMode` and `defaultReportFocus` act as floor values so per-`View` overrides still work.

### Style additions

- **`Border.normal`** — ASCII-art border (`+`, `-`, `|`) for environments without Unicode box-drawing support.
- **Per-side border flags** — `Border` now has `showTop`, `showRight`, `showBottom`, `showLeft` (all default `true`). Use `Style.withBorderSides({top, right, bottom, left})` or the pre-built helpers `Border.topOnly`, `Border.bottomOnly`, `Border.sidesOnly` to draw partial borders.
- **`Border.copyWith()`** — produce modified `Border` instances without recreating all fields.
- **`tabWidth: int`** field on `Style` (default `4`) — `\t` characters are expanded to spaces before rendering. Use `Style.withTabWidth(n)` fluent builder.
- **`marginBackground: RgbColor?`** field on `Style` — fills the margin area with a solid ANSI background colour. Use `Style.withMarginBackground(color)` fluent builder.
- **`getWidth(String)`** (public) — visible terminal column width after stripping ANSI and counting double-wide characters.
- **`getHeight(String)`** (public) — number of newline-delimited lines.
- **`truncate(String, int)`** (public) — drop trailing visible columns to fit `maxWidth`; ANSI-safe.
- **`truncateLeft(String, int)`** (public) — drop leading visible columns; ANSI codes in the kept portion are preserved.

### Component navigation & mouse improvements

- **`ListModel`** — added `pgup` / `ctrl+b`, `pgdown` / `ctrl+f`, `home` / `g`, `end` / `G` key bindings; `viewOffsetY` field for click-to-select mouse handling; mouse wheel scrolling.
- **`SelectListModel`** — added `wrap: bool` (cursor wraps at list boundaries).
- **`TableModel`** — added `viewOffsetY` and mouse handling (wheel up/down, left-click to select with header offset).
- **`TreeModel`** — added `viewOffsetY` and mouse handling (wheel scroll, left-click to move cursor); fixed `' '` space key mapping to `'space'` keystroke.

### New examples

| Example | What it shows |
|---------|---------------|
| `cursor_model.dart` | `CursorModel` — all three blink modes side-by-side, toggle blink with `b` |
| `multi_select.dart` | `MultiSelectModel` — toggle, select-all, confirm, display result |

### Tests

10 new test files, 160+ new test cases:

| File | Coverage |
|------|----------|
| `spinner_test.dart` | SpinnerModel state transitions |
| `select_list_test.dart` | SelectListModel navigation, wrap, view |
| `progress_test.dart` | ProgressModel rendering and clamping |
| `help_test.dart` | HelpModel expand/collapse, KeyMap |
| `paginator_test.dart` | PaginatorModel navigation, bounds, view |
| `cursor_model_test.dart` | CursorModel blink, focus, modes, view |
| `multi_select_test.dart` | MultiSelectModel toggle, select-all, wrap, view |
| `program_options_test.dart` | Integration: each ProgramOption emits correct ANSI sequences |
| `input_decoder_test.dart` | TerminalInputDecoder — 48 edge-case / fuzz-style tests |
| `style_properties_test.dart` | Property-based invariants for getWidth, getHeight, truncate, Style.render, joinH/V, stripAnsi |

### Other

- All 54 VHS GIFs regenerated from current kernel snapshots.

---

## 1.1.0

### New features

- **`ListModel`** (`bubbles/list.dart`): full-featured scrollable list with fuzzy/subsequence filtering, keyboard navigation (`↑↓ / jk`), filter mode (`/` to enter, `Esc` / `Backspace` to exit), viewport scrolling, optional descriptions, status bar (`x/y items`), and `FullListStyles` for per-element theming.
- **`TabsModel`** (`bubbles/tabs.dart`): tabbed-interface component with `(label, content)` pairs, `←/→ / h/l / Tab / Shift+Tab` navigation, and `TabsStyles` for active/inactive/divider/content theming.
- **SGR attributes** — three new text decorations on `Style`:
  - `isReverse` (SGR 7) — swap foreground and background
  - `isBlink` (SGR 5) — blinking text
  - `isOverline` (SGR 53) — overline decoration
- **`Style.inherit(parent)`** — fills every `null` field from a parent `Style`, enabling clean style composition without property repetition. All boolean SGR fields (`isBold`, `isDim`, `isItalic`, `isUnderline`, `isStrikethrough`, `isReverse`, `isBlink`, `isOverline`) changed from `bool` → `bool?` to support three-valued inheritance semantics.
- **`underlineSpaces`** / **`strikethroughSpaces`** — control whether underline / strikethrough decorations extend over padding spaces (default `true`, matching Lipgloss).
- **`borderForeground`** / **`borderBackground`** — independent `RgbColor` tinting for border characters, separate from text content color.
- **`borderTitle`** / **`borderTitleAlignment`** — embed a title string in the top border edge with `Align.left` / `.center` / `.right` positioning.
- **`wordWrap`** — `Style(wordWrap: true)` wraps at word boundaries before padding/border/constraint are applied; respects the `width` constraint.
- **`transform`** — `Style(transform: fn)` applies an arbitrary `String Function(String)` to the rendered content (useful for upper-casing, truncation, etc.).
- **`CompleteColor`** — per-profile color specification: `CompleteColor(trueColor: …, ansi256: …, ansi: …)`; used via `foregroundComplete` / `backgroundComplete` on `Style` for correct downgrade at each profile level.
- **`Border.hidden`** — a visible-but-blank border (spaces) that preserves box geometry without drawing any characters.
- **`EdgeInsets.symmetric({vertical, horizontal})`** and **`EdgeInsets.only({top, right, bottom, left})`** — additional named constructors matching Flutter conventions.
- **Layout helpers** now accept enums instead of raw `double` fractions:
  - `joinHorizontal(AlignVertical, List<String>)` — was `double`
  - `joinVertical(Align, List<String>)` — was `double`
  - `place(width, height, Align, AlignVertical, content)` — was two `double` args
  - `placeHorizontal(width, Align, content)` — new helper
  - `placeVertical(height, AlignVertical, content)` — new helper
- **Terminal control Cmd helpers** (`cmd.dart`):
  - `enterAltScreen()` / `exitAltScreen()` — emit `EnterAltScreenMsg` / `ExitAltScreenMsg`
  - `hideCursor()` / `showCursor()` — emit `HideCursorMsg` / `ShowCursorMsg`
  - `setWindowTitle(title)` — `Cmd` that emits `SetWindowTitleMsg`
  - `clearScrollArea()` — emits `ClearScrollAreaMsg`
  - `scrollUp([n = 1])` / `scrollDown([n = 1])` — `Cmd` that emits `ScrollMsg`
- **Renderer interface** extended: `setAltScreen(bool)`, `setCursorVisibility(bool)`, `scroll(int, {bool up})` added to `TeaRenderer` and implemented by `AnsiRenderer`, `CellRenderer`, and `NilRenderer`.
- **`stripAnsi(String)`** — public utility that strips all ANSI escape sequences from a string; previously internal-only.

### New examples

| Example | What it shows |
|---------|---------------|
| `word_wrap.dart` | `Style.wordWrap` at multiple widths with box, rounded, and thick borders + border title |
| `border_style.dart` | All 6 `Border` variants, `borderForeground` / `borderBackground`, and all three `borderTitle` alignments |
| `sgr_attrs.dart` | All 8 SGR text attributes; `Style.inherit()` composition |
| `list_filter.dart` | `ListModel` with fuzzy filtering, descriptions, status bar, and selection |

`tabs.dart` updated to use the exported `TabsModel` bubble instead of an inline reimplementation.

### Tests

9 new test files, 90+ new test cases:
`style_sgr_test.dart`, `style_border_test.dart`, `style_wordwrap_test.dart`, `canvas_test.dart`, `gradient_test.dart`, `adaptive_color_test.dart`, `cmd_terminal_test.dart`, `list_model_test.dart`, `tabs_model_test.dart`.

### Breaking changes

- `joinHorizontal`, `joinVertical`, and `place` now accept enum arguments (`AlignVertical`, `Align`) instead of raw `double` fractions. Migrate: `0.0 → AlignVertical.top`, `0.5 → AlignVertical.middle`, `1.0 → AlignVertical.bottom`; `0.0 → Align.left`, `0.5 → Align.center`, `1.0 → Align.right`.
- All boolean SGR fields on `Style` (`isBold`, `isDim`, `isItalic`, `isUnderline`, `isStrikethrough`) changed from `bool` (default `false`) to `bool?` (default `null`). Existing code that reads these fields may need a null-aware comparison (`style.isBold == true` or `style.isBold ?? false`).

---

## 1.0.0+1

### Bug fixes

- **Terminal hang on exit**: awaiting the stdin subscription cancel in the shutdown path so the Dart event loop is fully released before the process exits. Previously the `unawaited` cancel could leave stdin holding the event loop open, requiring a manual Ctrl-C to regain the shell prompt.
- **Terminal not restored on quit**: flushing ANSI reset sequences (show cursor, exit alt-screen) before the process exits so the shell prompt appears on a clean line.

### Other changes

- **Enter / LF key fix**: `0x0a` (LF / `\n`) now correctly maps to `KeyCode.enter`, fixing silent key drops on Linux/WSL terminals that send LF instead of CR for Enter.
- **Batch render loop**: all pending messages are drained before each render; a single render fires per batch, eliminating up to 16 ms of FPS-throttle lag per key press.
- **Deferred capability queries**: `CSI ?2026$y` and `OSC 11` are sent after the first rendered frame so startup is not delayed.
- **Makefile**: `make format` (dart format check), `make test`, `make analyze`, `make run/run-fast/kernels/bench/gifs/new-example`.
- **Analyzer clean**: resolved all `strict_raw_type`, `unused_local_variable`, `prefer_const_constructors`, `library_private_types_in_public_api`, and `avoid_relative_lib_imports` warnings.

## 1.0.0

### New features

- **CellRenderer**: cell-level diff renderer using grapheme clusters (`characters` package) — only changed cells emit ANSI sequences, eliminating flicker.
- **Synchronized updates**: CSI `?2026h/l` wrapping for flicker-free frames on terminals that support it.
- **ExecMsg / execProcess()**: run external processes (e.g. `$EDITOR`) with full terminal hand-off and optional exit-code callback.
- **TextAreaModel**: multi-line editor with `charLimit`, ctrl+k/ctrl+u line-kill, cursor navigation.
- **ViewportModel**: scrollable content pane with soft-wrap, `atBottom`/`scrollPercent`, keyboard navigation.
- **TableModel** + **TableColumn**: tabular data viewer with header, separator, scrolling cursor, and optional row styles.
- **TimerModel**: countdown timer, `start()`/`stop()`/`reset()` builders, `TickMsg` routing by `id`.
- **StopwatchModel**: elapsed-time stopwatch with millisecond display.
- **KeyMap** + **KeyBinding** + **HelpModel**: declarative keybinding registry; help UI with compact/full toggle.
- **FilePickerModel**: async directory browser with extension filtering.
- **Style system**: Lipgloss-inspired `Style` with `width`/`height` constraints, `Align`/`AlignVertical`, `inline` mode, `AdaptiveColor`, `Border` variants; `joinHorizontal()`, `joinVertical()`, `place()` layout helpers.
- **EchoMode** (normal / password / none) and `suggestions` (tab-completion) on `TextInputModel`.
- **ValidationFailedMsg** + validate callback on `TextInputModel`.
- **`tickWithId(Duration, Object)`**: tick Cmd with routing ID for composable timers.
- **`batch()` / `sequence()`**: concurrent vs. ordered command scheduling.
- **Mouse support**: `MouseMode.cellMotion` / `allMotion`; `MouseClickMsg`, `MouseMotionMsg`, `MouseWheelMsg`.
- **Cursor control**: `View.cursor` with `CursorShape` (block / underline / bar) and blink flag.
- **Focus reporting**: `View.reportFocus`, `FocusMsg`, `BlurMsg`.
- **Window title**: `View.windowTitle` OSC sequence.
- **41 examples**: complete port of the Bubbletea example gallery.

### Performance improvements

- **Enter / LF key fix**: `0x0a` (LF / `\n`) was silently decoded as `ctrl+j` and dropped by all components. It is now correctly mapped to `KeyCode.enter`, matching Linux/WSL terminal behaviour.
- **Batch render loop**: messages are now drained without re-rendering between each one; a single render fires per batch. Eliminates up to 16 ms of FPS-throttle lag per key press.
- **Unawaited commands**: `runCmd` is now fire-and-forget so command results arrive as the next queued message without blocking key event processing.
- **Deferred capability queries**: `CSI ?2026$y` (synchronized-updates query) and `OSC 11` (background-color query) are sent after the first rendered frame, so the initial visible output is not delayed.
- **Kernel snapshot build**: `tool/build.sh --kernel` compiles examples to `.dill` kernel snapshots (~550 ms startup vs ~1 050 ms JIT source on WSL2).
- **Makefile**: added targets for `test`, `analyze`, `run`, `run-fast`, `kernels`, `bench`, `gifs`, `new-example`, and more.
- **48 GIFs re-recorded** from kernel snapshots for faster, cleaner recordings.

### Bug fixes

- **Terminal not restored on quit**: added `_output.writeln()` + `await _output.flush()` in the `finally` block so ANSI reset sequences (show cursor, exit alt-screen) are flushed to the terminal before the shell regains control.
- **Terminal hang on exit**: awaiting the stdin subscription cancel in the shutdown path so the Dart event loop is fully released before the process exits. Previously the `unawaited` cancel could leave stdin holding the event loop open, requiring a manual Ctrl-C to regain the shell prompt.

### Breaking changes from 0.1.0

- Legacy Go-style uppercase API aliases removed (`Batch`, `Sequence`, `Quit`, `Println`, `WithInput`, etc.) — use canonical lowercase equivalents.
- `request*` commands now emit real terminal protocol queries; decoder responses feed back as typed `Msg` values.
- `ListModel` renamed to `SelectListModel`.

## 0.1.0

- Initial release: `Program` runtime (Elm-style `Model`, `Msg`, `Cmd`, `Batch`).
- Terminal integration via `dart_console` (raw keys, window size, resize).
- Components: `ListModel`, `TextInputModel`, `SpinnerModel`, `ProgressModel`.
- Optional `prompts` helpers: `select`, `confirm`, `input`.
- Example: shopping list (Bubble Tea tutorial port).
