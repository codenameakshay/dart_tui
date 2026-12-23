import type { DocEntry } from "./registry";

export const blocks: DocEntry[] = [
  {
    slug: "forms",
    name: "Forms",
    category: "blocks",
    order: 1,
    featured: true,
    tagline: "Fields with types and checks, in columns or on pages.",
    description:
      "A `Form` asks for several values. Its fields have types and checks, a group can be a page of its own, and a field can depend on the answers before it. Run it with `form.run()`, or put it into your own app: it is a `Model`. The style follows [huh](https://github.com/charmbracelet/huh) for Go.",
    gif: "form.gif",
    snippets: [
      {
        label: "Usage",
        lang: "dart",
        code: `final form = Form([
  Group([
    Field.input(
      key: 'name',
      title: 'Service name',
      validate: (v) => v.contains(' ') ? 'no spaces allowed' : null,
    ),
    Field.select(
      key: 'runtime',
      title: 'Runtime',
      options: ['Dart', 'Go', 'Node'],
      initial: 'Dart',
    ),
    Field.confirm(key: 'deploy', title: 'Deploy now?', initial: true),
  ], title: 'Basics'),
  Group([
    Field.multiSelect(key: 'regions', title: 'Regions',
        options: ['iad', 'fra', 'sfo']),
    Field.note(title: 'Review', description: 'Press enter to submit.'),
  ], title: 'Deploy', hidden: (v) => v.get<bool>('deploy') != true),
]);

final values = await form.run();               // FormValues? — null if cancelled
final regions = values?.get<List<String>>('regions');`,
      },
    ],
    api: {
      title: "Field types",
      rows: [
        { name: "Field.input / .password", description: "Single-line text, optionally masked." },
        { name: "Field.text", description: "Multi-line text (text area)." },
        { name: "Field.file", description: "File path via the file picker." },
        { name: "Field.select / .selectOf<T>", description: "Single choice from options." },
        { name: "Field.multiSelect / .multiSelectOf<T>", description: "Multiple choices from options." },
        { name: "Field.date / .time", description: "A day as CalendarDate, a time as ClockTime. Typed, pasted or with the arrow keys." },
        { name: "Field.confirm", description: "Yes/no boolean." },
        { name: "Field.note", description: "Static, non-interactive information block." },
      ],
    },
    blocks: [
      { type: "heading", text: "Dates, checks and columns" },
      { type: "gif", src: "booking.gif" },
      {
        type: "prose",
        md: "Put fields side by side with `Group.rows`. Ask for a day with `Field.date` and a time with `Field.time`: type them, or use the arrow keys. Give a field `validateAsync` to ask your server while the user goes on. The form waits for the answer before it submits. Give the form a `validate` for rules between fields, such as a return date after the departure: it names the field that gets the error. In a script, the same form asks one line at a time.",
      },
      {
        type: "code",
        lang: "dart",
        code: `final trip = Form(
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
              await exists(code) ? null : 'There is no code \$code.'),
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
);`,
      },
      {
        type: "table",
        headers: ["Topic", "How it works"],
        rows: [
          ["Values", "`CalendarDate` and `ClockTime`, not `DateTime`, so a time zone cannot move a day. `CalendarDate.at(time)` gives a local `DateTime`."],
          ["Date format", "`2026-03-14` by default. `DateLocale` sets the order, the separator and the names. Times have 24 hours."],
          ["Slow checks", "`AsyncCheck` waits 400 ms after the last key and gives up after 10 seconds. An error says that Enter tries again. A check cannot be cancelled."],
          ["Columns", "A row goes below each other when its columns would be narrower than `minColumnWidth`, 24 cells."],
          ["File field", "Enter opens a directory, or chooses a file and goes on. Tab leaves without a choice."],
          ["Below other content", "The view has the text cursor of the active field. Move `View.cursor` when you draw the form lower on the screen."],
        ],
      },
      {
        type: "callout",
        variant: "note",
        md: "Any field or `Group` accepts a `hidden` predicate, and titles/options can be computed dynamically with `titleFor` and `optionsFor` — recomputed live as other fields change.",
      },
    ],
    related: ["ask-for-a-date", "prompts", "themes", "text-input", "multi-select"],
  },
  {
    slug: "prompts",
    name: "Prompts",
    category: "blocks",
    order: 2,
    featured: true,
    tagline: "One-shot promptSelect / promptConfirm / promptInput.",
    description:
      "Each async helper runs a one-shot `Program` and returns `null` on `Esc` or `Ctrl+C`. You write no model. Each returns a `Future` and accepts an `options` list, so you can script or test it headlessly.",
    gif: "prompts_chain.gif",
    snippets: [
      {
        label: "Usage",
        lang: "dart",
        code: `final choice = await promptSelect(['apple', 'banana'], title: 'Pick one');
final ok     = await promptConfirm('Continue?');
final name   = await promptInput('Name');

if (name == null) return; // user cancelled
print('Hello, \$name!');`,
      },
    ],
    api: {
      title: "Helpers",
      rows: [
        { name: "promptSelect(items, {title})", type: "Future<String?>", description: "Single-choice picker." },
        { name: "promptMultiSelect(items, ...)", type: "Future<List<String>?>", description: "Interactive checkbox list. Returns the selected items, or null on cancel." },
        { name: "promptConfirm(message)", type: "Future<bool?>", description: "Yes/no confirmation." },
        { name: "promptInput(label)", type: "Future<String?>", description: "Single-line text prompt." },
        { name: "promptSelectSync(choices, {title, initial})", type: "String?", description: "Sync twin of `promptSelect`. Blocks until answered." },
        { name: "promptMultiSelectSync(choices, {title, initial})", type: "List<String>?", description: "Sync twin of `promptMultiSelect`." },
        { name: "promptConfirmSync(question, {defaultValue})", type: "bool?", description: "Sync twin of `promptConfirm`." },
        { name: "promptInputSync(label, {hidden, defaultValue})", type: "String?", description: "Sync twin of `promptInput`." },
      ],
    },
    blocks: [
      { type: "heading", text: "After the answer" },
      {
        type: "prose",
        md: "On a terminal, the question folds to one line with its answer, so prompts that follow each other read like a list. In plain mode the question and the answer stay as they are.",
      },
      {
        type: "prose",
        md: "`promptInput` does not check the text. Ask again in a loop, or use a [form](/blocks/forms) with one `Field.input` and its `validate`: it shows the error below the field.",
      },
      { type: "heading", text: "Sync prompts" },
      {
        type: "prose",
        md: "`promptSelectSync`, `promptMultiSelectSync`, `promptConfirmSync` and `promptInputSync` take the same parameters as the async prompts and return values directly, not a `Future`. Use them in code that already calls `prompts`, `interact` or mason_logger synchronously. Esc cancels without replacing the full prompt with an answer summary. Plain mode keeps its line-based questions. The summary can be truncated to the terminal width. Arrow navigation wraps only at the ends of interactive `promptSelectSync`, `Logger.chooseOne` and `Logger.chooseOneSync` prompts. `promptSelect` and the multi-select prompts stop at the ends. Use async prompts in new code.",
      },
      {
        type: "prose",
        md: "For new code, use the async prompts. They run on the event loop, so timers and other work keep going while they wait. They redraw on resize, handle signals, and can be tested with `withInput` and `TuiTester`.",
      },
      {
        type: "code",
        lang: "dart",
        code: `import 'package:dart_tui/dart_tui.dart';

// A synchronous helper. Its callers do not change.
bool promptBool(String message, {bool defaultsTo = false}) =>
    promptConfirmSync(message, defaultValue: defaultsTo) ?? defaultsTo;

void main() {
  final name = promptInputSync('Project name?', defaultValue: 'my_app');
  if (name == null) return; // Esc
  final template = promptSelectSync(['cli', 'server', 'package'], title: 'Template?');
  if (template == null) return;
  if (!promptBool('Create \$name?', defaultsTo: true)) return;
}`,
      },
      {
        type: "prose",
        md: "On a terminal a sync prompt turns on raw mode (each key reaches the program at once, and the terminal does not show it), reads stdin with `readByteSync`, decodes keys the same way and repaints inline. It restores the terminal in a `finally` block: cooked mode, cursor shown. In plain mode (pipes, CI, `TERM=dumb`, `ACCESSIBLE=1` or `DART_TUI_ACCESSIBLE=1`, `withPlainMode()`) it asks the same numbered line questions and reads with `readLineSync`.",
      },
      {
        type: "table",
        headers: ["Event", "Sync prompts", "Async one-shot prompts"],
        rows: [
          ["Esc", "Returns `null`.", "Returns `null`."],
          ["Ctrl+C", "Restores the terminal, then exits the process with code 130.", "Returns `null`."],
          ["End of input in plain mode", "Returns `null`. `Logger` returns the default.", "Returns `null`. `Logger` returns the default."],
        ],
      },
      {
        type: "prose",
        md: "A lone Esc is told from the start of a key sequence by waiting 50 ms.",
      },
      { type: "heading", text: "What sync prompts cannot do" },
      {
        type: "table",
        headers: ["Limit", "Detail"],
        rows: [
          ["No event loop", "No Cmds run: only quit is understood, and the prompt models need nothing else. Timers and futures elsewhere in the program wait until the prompt returns."],
          ["No resize", "The frame is not redrawn when the terminal is resized."],
          ["Process stdin only", "`withInput(stream)` throws `ArgumentError`. `withInput(null)` returns `null` at once."],
          ["One reader at a time", "They throw `StateError` while a `Program` or an async prompt reads stdin (await it first), and under `TuiTester`."],
          ["Signals from outside", "`kill` or `SIGTERM` during a sync prompt ends the process without restoring the terminal. There is no event loop to handle it. A hidden answer in plain mode is different: on macOS and Linux the echo comes back."],
          ["No stdin isolate", "They never start one."],
        ],
      },
      {
        type: "callout",
        variant: "note",
        md: "`Logger` in `package:dart_tui/cli.dart` has wrappers: `promptSync`, `promptAnySync`, `confirmSync`, `chooseOneSync` and `chooseAnySync`. They match mason_logger's methods, so moving from mason_logger is a rename with no `await`. On a terminal, `Logger` prompts exit with code 130 for Esc or Ctrl+C. A `Logger` built with a custom `stdin:` stream throws `StateError` from the sync methods.",
      },
      {
        type: "callout",
        variant: "note",
        md: "On Windows, CI runs the sync and async prompts in a real console (ConPTY), from source and compiled.",
      },
    ],
    related: ["forms", "gum-helpers", "migrating-from-mason-logger"],
  },
  {
    slug: "gum-helpers",
    name: "Gum helpers",
    category: "blocks",
    order: 3,
    tagline: "gum-style filter / spin / pager one-liners.",
    description:
      "Interactive one-liners inspired by Charm's [gum](https://github.com/charmbracelet/gum): fuzzy-`filter` a list, `spin` a spinner while awaiting a `Future`, or `pager` through long text. Use them for shell-script workflows and interactive CLI pipelines.",
    gif: "gum.gif",
    snippets: [
      {
        label: "Usage",
        lang: "dart",
        code: `// Interactive fuzzy filter over a list:
final picked = await filter(['red', 'green', 'blue']);

// Show a spinner while a Future resolves:
final result = await spin(fetchData(), label: 'Loading…');

// Scrollable viewer (q / Esc to exit):
await pager(longText);`,
      },
    ],
    api: {
      title: "Helpers",
      rows: [
        { name: "filter(items)", type: "Future<String?>", description: "Interactive fuzzy filter. Returns the chosen item, or null on Esc, Ctrl+C or an empty list." },
        { name: "spin(future, {label})", type: "Future<T>", description: "Spinner while the future resolves; returns its value." },
        { name: "pager(text)", type: "Future<void>", description: "Scrollable full-screen viewer." },
        { name: "format(markdown)", type: "void", description: "Prints markdown, as plain text in a pipe." },
      ],
    },
    related: ["prompts", "viewport", "spinner"],
  },
  {
    slug: "canvas",
    name: "Canvas compositing",
    category: "blocks",
    order: 4,
    tagline: "Paint styled blocks at (x, y) with z-index layering.",
    description:
      "Paint styled text blocks at arbitrary `(x, y)` positions with z-index layering. Higher `zIndex` draws on top of lower ones at overlapping cells — perfect for dashboards, HUDs and overlapping panels.",
    gif: "canvas.gif",
    snippets: [
      {
        label: "Usage",
        lang: "dart",
        code: `final canvas = Canvas(72, 22);
canvas.paint(2, 2, leftPanel.render(content), zIndex: 1);
canvas.paint(38, 2, rightPanel.render(content), zIndex: 1);
canvas.paint(18, 14, bannerStyle.render(banner), zIndex: 2);

return newView(canvas.render());`,
      },
    ],
    api: {
      title: "Canvas",
      rows: [
        { name: "Canvas(width, height)", description: "Create a compositing surface of the given size." },
        { name: "paint(x, y, block, {zIndex})", description: "Draw a (possibly multi-line, styled) block at a position." },
        { name: "render()", description: "Flatten all layers into a single styled string." },
      ],
    },
    related: ["styling", "overlays", "showcase"],
  },
  {
    slug: "overlays",
    name: "Overlays",
    category: "blocks",
    order: 4.2,
    featured: true,
    tagline: "Modals, dialogs and toasts over your app.",
    description:
      "Open any model in a modal: it takes the keyboard and mouse, while ticks and resizes still reach the app behind. Dialogs send their answer back as a message, and toasts expire on their own.",
    gif: "overlays.gif",
    snippets: [
      {
        label: "Ask before deleting",
        lang: "dart",
        code: `final (next, cmd) = modal.update(msg);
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

// In view():
return modal.over(newView(body));`,
      },
      {
        label: "Show a toast",
        lang: "dart",
        code: `final (shown, cmd) =
    toasts.show('Saved', level: ToastLevel.success);
return (copyWith(toasts: shown), cmd);

// Forward every message to it, and draw it last:
return toasts.over(modal.over(newView(body)));`,
      },
    ],
    api: {
      title: "Overlays",
      rows: [
        { name: "ModalModel.open(child, {id, title, closeOnEsc})", type: "(ModalModel, Cmd?)", description: "Show any model in a box. Run the command." },
        { name: "ModalModel.captures(msg)", type: "bool", description: "True when the app must not act on the message." },
        { name: "ModalModel.over(view)", type: "View", description: "Draw the modal over the app's view." },
        { name: "ModalClosedMsg({id, value})", type: "Msg", description: "The modal closed. Without an answer, the value is null." },
        { name: "DialogModel.confirm(text)", type: "DialogModel<bool>", description: "A yes/no dialog." },
        { name: "DialogModel.run()", type: "Future<T?>", description: "Ask outside a full-screen app. In plain mode it is a numbered question." },
        { name: "ToastModel.show(text, {level})", type: "(ToastModel, Cmd?)", description: "Add a message that expires on its own. Run the command." },
      ],
    },
    blocks: [
      { type: "heading", text: "Good to know" },
      {
        type: "table",
        headers: ["Topic", "How it works"],
        rows: [
          ["Esc", "Closes the modal. `open(..., closeOnEsc: false)` turns that off."],
          ["Ctrl+C", "Still goes to the app, so the app can always be stopped. `passKeys: const {}` changes that."],
          ["The view behind", "Is faint by default. `dim: false` turns that off."],
          ["Size", "The result is as large as the terminal. Before the first `WindowSizeMsg`, it is as large as the view behind. When space is short, a dialog gives up blank rows, the end of its text, its title and the other buttons. The focused button always shows. The modal's border goes last, when it would leave less than 4 columns or 1 row."],
          ["Inline programs", "`fillScreen: false` keeps the height of the program, unless the box needs more rows. Mouse events are dropped then."],
          ["Plain mode", "A custom `Program` writes only its last frame, so an open modal shows only there. Use `DialogModel.run()`."],
          ["Light terminals", "The default colours are made for dark terminals. For other terminals, pass the styles of a [theme](/guides/themes): `theme.modalStyles`, `theme.dialogStyles` and `theme.toastStyles`."],
        ],
      },
      {
        type: "callout",
        variant: "note",
        md: "When the content returns a command with its answer, `ModalClosedMsg` comes first and the messages of the command after it. If your app quits on `ModalClosedMsg`, a command that still runs is cut off. To finish a save, quit after the message of the save.",
      },
    ],
    related: ["ask-before-you-delete", "command-palette", "canvas"],
  },
  {
    slug: "command-palette",
    name: "Command palette",
    category: "blocks",
    order: 4.4,
    tagline: "Find any command of your app with a few letters.",
    description:
      "Give your app one place to find every action. Open a `CommandPaletteModel` in your `ModalModel` when `CommandPaletteModel.openKey` (`ctrl+k`) matches, or use a key of your own. The search ignores case and accents and puts the best match first. The matched letters are underlined, so they show without colour too.",
    gif: "command_palette.gif",
    snippets: [
      {
        label: "Usage",
        lang: "dart",
        code: `case KeyPressMsg() when CommandPaletteModel.openKey.matches(msg):
  final (opened, openCmd) = next.open(
    CommandPaletteModel<Action>(commands: [
      PaletteCommand.forBinding(keys.save, value: Action.save),
      const PaletteCommand('Quit', keywords: ['exit'], cmd: quit),
    ]),
    id: 'palette',
  );
  return (copyWith(modal: opened), batch([cmd, openCmd]));
case ModalClosedMsg(
    id: 'palette',
    value: PaletteCommand<Action>(value: final action?),
  ):
  return copyWith(modal: next).perform(action);`,
      },
    ],
    keybindings: [
      { keys: "↑ / ↓, ctrl+p / ctrl+n", action: "Move the selection" },
      { keys: "pgup / pgdown", action: "Move by a page" },
      { keys: "ctrl+home / ctrl+end", action: "First / last command" },
      { keys: "enter, or a click", action: "Choose the command" },
      { keys: "esc", action: "Close without a choice (via ModalModel)" },
    ],
    blocks: [
      {
        type: "prose",
        md: "New to palettes? Start with [Add a command palette](/guides/add-a-command-palette). The chosen `PaletteCommand` comes back as `ModalClosedMsg.value`. One with a `cmd` also runs it. Build commands with `PaletteCommand.forBinding` to show the shortcuts from your `KeyMap`. Without a query, commands are listed in groups, with the ones you pass as `suggested` on top.",
      },
      {
        type: "callout",
        variant: "note",
        md: "The app sees keys before its fields do. An app that checks `ctrl+k` first takes it away from a `TextAreaModel`, where it deletes to the end of the line. To keep that, check it only while no field has the focus, or open the palette with another key. The palette is for full-screen apps; in scripts, use `promptSelect`. For light terminals, pass `theme.commandPaletteStyles` or `CommandPaletteStyles.light`.",
      },
    ],
    related: ["overlays", "help", "list"],
  },
  {
    slug: "app-chrome",
    name: "App chrome",
    category: "blocks",
    order: 4.6,
    tagline: "Split panes, a scrollbar, a status bar and clickable zones.",
    description:
      "Build the frame of a full-screen app from four parts. `SplitPaneModel.layout` puts two panes into a `CellLayout` with a divider to drag. `ScrollbarModel.follow` keeps a scrollbar in step with a viewport. `StatusBarModel` renders one full-width row and decides what gives way in a small window. `markZone` makes any text clickable, and `MouseZones` tells you which one was clicked.",
    gif: "app_chrome.gif",
    snippets: [
      {
        label: "Layout",
        lang: "dart",
        code: `CellLayout get layout => CellLayout.column([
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
View view() => screen.view();`,
      },
      {
        label: "Mouse and keys",
        lang: "dart",
        code: `// In update. Mouse clicks and drags need withMouseCellMotion() (or withMouseAllMotion()) and withAltScreen().
if (msg case MouseClickMsg(:final mouse)
    when screen.at(mouse.x, mouse.y) == 'menu') {
  return openMenu();
}
final rects = layout.rects(width, height);
final (nextSplit, _) = split.copyWith(rect: rects[split.id]).update(msg);
final (bar, _) =
    scrollbar.follow(text).copyWith(rect: rects['bar']).update(msg);
return (
  copyWith(split: nextSplit, scrollbar: bar, text: text.scrollTo(bar.offset)),
  null,
);`,
      },
    ],
    blocks: [
      {
        type: "table",
        headers: ["Part", "Good to know"],
        rows: [
          ["`SplitPaneModel`", "Shift+←/→ (Shift+↑/↓ when `stacked`) or the mouse move the divider. `minFirst` and `minSecond` keep a pane usable, and `stacked` puts one above the other. Splits can be nested: give each its own `id` (same-axis splits share default keys unless routed or rebound)."],
          ["`ScrollbarModel`", "Needs only `total`, `visible` and `offset`, so it works for any list. `horizontal` is for sideways scrolling."],
          ["`StatusBarModel`", "When space is short, key hints go first, the last one first. Then the centre, the right and the left part are cut."],
          ["`markZone`, `MouseZones`", "Draw the frame with `MouseZones.view()`, which takes the marks out. A mark that stays in shows no text, but the terminal takes it for a link."],
          ["Light terminals", "The default colours of the split pane and the scrollbar are made for dark terminals. For other terminals, pass the styles of a [theme](/guides/themes): `theme.splitPaneStyles`, `theme.scrollbarStyles` and `theme.statusBarStyles`."],
        ],
      },
      {
        type: "prose",
        md: "For clicks on whole panes, `CellLayout.rects` is enough. Zones are for a part inside a pane: a button in a line of styled text, or a row in a scrolled list. A part that is clipped, scrolled away or covered cannot be clicked.",
      },
    ],
    related: ["split-the-screen", "text-and-layout", "viewport"],
  },
  {
    slug: "markdown",
    name: "Markdown",
    category: "blocks",
    order: 4.7,
    featured: true,
    tagline: "READMEs, changelogs and highlighted code in the terminal.",
    description:
      "`renderMarkdown()` turns markdown into styled text for a given width. Put it in a `ViewportModel` to scroll it, or print it with `format()`, which writes plain text to a pipe. `highlightCode()` colours a file or a snippet.",
    gif: "markdown.gif",
    snippets: [
      {
        label: "In a program",
        lang: "dart",
        code: `final page = ViewportModel(
  content: renderMarkdown(source, width: 72),
  width: 72,
  height: 20,
);`,
      },
      {
        label: "In a script",
        lang: "dart",
        code: `// Plain text when stdout is a pipe.
format(File('CHANGELOG.md').readAsStringSync());

print(highlightCode(
  File('pubspec.yaml').readAsStringSync(),
  language: 'yaml',
));`,
      },
    ],
    api: {
      title: "Functions",
      rows: [
        { name: "renderMarkdown(markdown, {width, styles, hyperlinks, plain})", type: "String", description: "No line is wider than width (default 80)." },
        { name: "format(markdown, {width, styles, hyperlinks, plain, output})", type: "void", description: "Prints markdown, by default at most 120 cells wide (80 in a pipe)." },
        { name: "highlightCode(code, {required language, styles})", type: "String", description: "Dart, JSON, YAML, shell and diffs. Other languages get no colours." },
        { name: "detectHyperlinks()", type: "bool", description: "Whether the terminal is known to support clickable links." },
      ],
    },
    blocks: [
      {
        type: "table",
        headers: ["Topic", "How it works"],
        rows: [
          ["Supported", "Headings, bold, italic, strikethrough, inline code, nested lists, task lists, tables, quotes, fenced and indented code, rules, links, and images as their alt text."],
          ["Not supported", "Footnotes, math, definition lists and front matter."],
          ["Tables", "They shrink and wrap. In a narrow terminal, each row becomes a list of `Header: value` lines."],
          ["Links", "Clickable where the terminal is known to support it. Elsewhere the address follows the text. `FORCE_HYPERLINK=1` or `0` overrides that."],
          ["Text from outside", "Escape codes, control characters and bidirectional overrides are removed. Only `http`, `https` and `mailto` links are clickable."],
          ["Colours", "They follow a light or dark background. Change them with `MarkdownStyles` and `SyntaxStyles`. Themes do not set them yet."],
          ["Another width", "Render again when the window changes. `example/markdown.dart` shows how."],
        ],
      },
      { type: "heading", text: "Syntax highlighting" },
      { type: "gif", src: "highlight.gif" },
      {
        type: "prose",
        md: "Fenced code gets its colours by the language after the three backticks: `dart`, `json`, `yaml`, `sh` or `diff`, and their usual other names. `highlightCode()` keeps the text as it is, apart from escape codes, control characters and bidirectional overrides. It does not wrap lines.",
      },
    ],
    related: ["show-markdown", "viewport", "gum-helpers"],
  },
  {
    slug: "images",
    name: "Images",
    category: "blocks",
    order: 4.8,
    tagline: "Pictures in a program or a script.",
    description:
      "`ImageModel` shows a PNG in your program, and `printImage()` prints one from a script. The terminal decides how it looks: a real picture, half blocks, or the alt text.",
    gif: "image.gif",
    snippets: [
      {
        label: "Usage",
        lang: "dart",
        code: `// In a program: run its init, pass it every message, put its view in yours.
final cover = ImageModel(
  bytes: File('cover.png').readAsBytesSync(),
  width: 30,
  alt: 'Album cover',
);

// In a script. A pipe gets \`[image: Album cover]\`.
printImage(File('cover.png').readAsBytesSync(), alt: 'Album cover');`,
      },
    ],
    blocks: [
      { type: "gif", src: "image_ghostty.png", caption: "A real picture in Ghostty. The recording above is the same program with half blocks." },
      {
        type: "table",
        headers: ["Terminal", "In a program", "printImage", "How we know"],
        rows: [
          ["Ghostty", "Real picture", "Real picture", "Tested in a window, 1.4.0"],
          ["kitty 0.28 or later", "Real picture", "Real picture", "From its documentation and source"],
          ["iTerm2, WezTerm", "Half blocks", "Real picture", "From their documentation or source"],
          ["VS Code", "Half blocks", "Half blocks", "From its source"],
          ["tmux, screen, Zellij", "Half blocks", "Half blocks", "tmux in Ghostty tested; the others by detection only"],
          ["Other terminals with 256 colours or more", "Half blocks", "Half blocks", "Unit tests"],
          ["Other terminals with fewer than 256 colours, or a pipe", "Alt text", "Alt text", "Unit tests"],
        ],
      },
      {
        type: "table",
        headers: ["Topic", "How it works"],
        rows: [
          ["Files", "PNG. `printImage` also sends JPEG and GIF to iTerm2 and WezTerm. A file over 10 MiB, over 10,000 pixels wide or high, or cut off gives the alt text. With half blocks, so does an interlaced PNG or one over 16 million pixels."],
          ["Override", "`DART_TUI_IMAGES` set to `kitty`, `iterm2`, `blocks` or `none`. A pipe never gets a picture."],
          ["Cleaning up", "Run the command from `dispose()` to remove one picture. A full-screen program removes the rest when it ends, also after Ctrl+C and SIGTERM."],
          ["`NO_COLOR`", "Turns off half blocks, which are coloured text, but not real pictures."],
        ],
      },
    ],
    related: ["show-a-picture", "markdown", "canvas"],
  },
  {
    slug: "package-manager",
    name: "Package manager",
    category: "blocks",
    order: 5,
    tagline: "Multi-step spinner + progress flow.",
    description:
      "A worked example composing a `SpinnerModel` and a `ProgressModel` into a realistic multi-step install flow — the kind of layered, stateful UI dart_tui is built for. Study it to see how child components are embedded and advanced through their own updates.",
    gif: "package_manager.gif",
    snippets: [
      {
        label: "Run it",
        lang: "bash",
        code: `dart run example/package_manager.dart`,
      },
    ],
    blocks: [
      {
        type: "prose",
        md: "The full source lives in `example/package_manager.dart`. It advances through a list of steps, showing a spinner while each 'downloads' and a progress bar for the overall install — a compact template for any long-running, multi-phase task.",
      },
    ],
    related: ["spinner", "progress-bar", "showcase"],
  },
  {
    slug: "showcase",
    name: "Showcase gallery",
    category: "blocks",
    order: 6,
    tagline: "A gallery of the component library.",
    description:
      "This program shows styles, borders, gradients, components and animation together. Run it to see many parts of the library at once.",
    gif: "showcase.gif",
    snippets: [
      {
        label: "Run it",
        lang: "bash",
        code: `dart run example/showcase.dart

# The same, compiled first, so that it starts faster
make kernel EXAMPLE=showcase && dart run tool/bin/showcase.dill`,
      },
    ],
    blocks: [
      {
        type: "prose",
        md: "See also `example/all_features.dart` for a component-integration demo, and the [Examples](/guides/examples) guide for more programs.",
      },
    ],
    related: ["canvas", "styling"],
  },
];
