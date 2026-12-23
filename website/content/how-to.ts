import type { DocEntry } from "./registry";

// Guides that start from a task. Each has one whole program, and says what it
// does in a pipe and in a small terminal.
export const howTo: DocEntry[] = [
  {
    slug: "ask-for-a-date",
    name: "Ask for a date, and check the answers",
    category: "guides",
    tagline: "A form with two dates side by side, a slow check, and a rule between fields.",
    description:
      "Your program needs a day from the user, and the day must make sense. A `Form` asks for it, checks it and gives you a typed value.",
    gif: "booking.gif",
    blocks: [
      { type: "prose", md: "The recording shows a longer form, `example/booking.dart`. This is a whole program with the same parts:" },
      {
        type: "code",
        lang: "dart",
        code: `import 'package:dart_tui/dart_tui.dart';

Future<void> main() async {
  final today = CalendarDate.today();
  final form = Form([
    Group.rows([
      [
        Field.date(key: 'from', title: 'First day', min: today),
        Field.date(key: 'to', title: 'Last day', min: today),
      ],
      [
        Field.input(
          key: 'code',
          title: 'Team code',
          validateAsync: const AsyncCheck(checkCode),
        ),
      ],
    ], title: 'Ask for days off'),
  ], styles: Theme.auto.formStyles, validate: (values) {
    final from = values.get<CalendarDate>('from')!;
    final to = values.get<CalendarDate>('to')!;
    return {
      'to': to.compareTo(from) < 0 ? 'This is before the first day.' : null,
    };
  });

  final values = await form.run();
  if (values == null) return; // Esc, Ctrl+C or no more input
  print('Off from \${values.get<CalendarDate>('from')} '
      'to \${values.get<CalendarDate>('to')}.');
}

/// Stands in for a request to your server.
Future<String?> checkCode(String code) async {
  await Future<void>.delayed(const Duration(milliseconds: 800));
  return code == 'blue' ? null : 'There is no team "$code".';
}`,
      },
      { type: "heading", text: "How to answer" },
      { type: "prose", md: "Type a date as `2027-01-14`, or press the up and down arrows to change the part under the cursor. Tab goes to the next field, and Enter in the last field submits the form." },
      { type: "heading", text: "The three kinds of check" },
      {
        type: "table",
        headers: ["Check", "When it runs", "In the program"],
        rows: [
          ["`min` and `max`", "When you move forward from the field or submit", "A day before today is refused."],
          ["`validateAsync`", "400 ms after you stop changing the value, or at once when you leave the field", "`checkCode` stands in for a question to your server. The form waits for the answer before it submits."],
          ["`Form(validate: ...)`", "When you leave a page or submit the form", "It sees all values, and returns a map from the key of a field to its error."],
        ],
      },
      { type: "prose", md: "The value is a `CalendarDate`, not a `DateTime`, so a time zone cannot move the day. `Field.time` asks for a time in the same way and gives a `ClockTime`." },
      { type: "heading", text: "In a pipe and in a small terminal" },
      { type: "prose", md: "Without a terminal, the same form asks one question per line. A wrong answer prints the reason and asks again:" },
      { type: "code", lang: "text", code: `Ask for days off
First day (YYYY-MM-DD): 2027-01-14
Last day (YYYY-MM-DD): 2027-01-15
Team code: blue
Checking Team code…` },
      { type: "prose", md: "When the input of a pipe ends, `form.run()` returns `null`, as it does for Esc. So it does with `</dev/null`, or `NUL` on Windows. In a narrow terminal, the two dates go below each other. A row needs 24 columns for each field, or the value of `minColumnWidth`, plus 2 columns between them (50 columns for two fields)." },
    ],
    related: ["forms", "prompts", "pipes-ci-and-windows"],
  },
  {
    slug: "show-markdown",
    name: "Show markdown in a pane",
    category: "guides",
    tagline: "A README or a changelog, wrapped to the window, with keys to scroll.",
    description:
      "You have a markdown file and want to show it in the terminal. `renderMarkdown` turns it into styled text, and a `ViewportModel` scrolls it.",
    gif: "markdown.gif",
    blocks: [
      {
        type: "code",
        lang: "dart",
        code: `import 'dart:io';

import 'package:dart_tui/dart_tui.dart';

Future<void> main(List<String> args) async {
  final text = File(args.firstOrNull ?? 'README.md').readAsStringSync();
  if (!stdout.hasTerminal) return format(text); // plain text for a pipe
  await Program(options: [withAltScreen()]).run(Reader(text));
}

final class Reader extends Model {
  Reader(this.text, [ViewportModel? page])
      : page = page ?? ViewportModel(width: 0, height: 0);

  final String text;
  final ViewportModel page;

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      // The text gets its width and its colours when it is rendered, so
      // render it again when the window or the known background changes.
      case WindowSizeMsg(:final width, :final height):
        return (_render(width, height), null);
      case BackgroundColorMsg():
        return (_render(page.width, page.height), null);
      case KeyPressMsg(key: 'q' || 'esc' || 'ctrl+c'):
        return (this, () => quit());
    }
    // The page scrolls with the arrows, space, page up and page down.
    final (next, cmd) = page.update(msg);
    return (Reader(text, next as ViewportModel), cmd);
  }

  Reader _render(int width, int height) {
    final next = ViewportModel(
      content: renderMarkdown(text, width: width),
      width: width,
      height: height,
    );
    return Reader(text, next.scrollTo(page.yOffset));
  }

  @override
  View view() => page.view();
}`,
      },
      { type: "code", lang: "bash", code: `dart run bin/reader.dart CHANGELOG.md` },
      { type: "prose", md: "The recording shows `example/markdown.dart`, which adds margins and a line with help." },
      { type: "heading", text: "Why it renders again" },
      { type: "prose", md: "`renderMarkdown` wraps the text for one width, and picks colours for a light or a dark terminal. When the window changes, `update` gets a `WindowSizeMsg`. When the terminal answers what its background is, `update` gets a `BackgroundColorMsg`. The program renders the file again for both. To show the page in one part of the screen, use the width and height of that part. [Split the screen](/guides/split-the-screen) shows how to get them." },
      { type: "heading", text: "One line instead" },
      { type: "prose", md: "A script that only prints the text needs no model:" },
      { type: "code", lang: "dart", code: `format(File('README.md').readAsStringSync());` },
      { type: "heading", text: "In a pipe and in a small terminal" },
      { type: "prose", md: "In a pipe, `format` writes plain text without colours. The program above uses it when the output is not a terminal. In a narrow terminal, the columns of a table shrink and wrap. When there is no room for columns, each row becomes a short list." },
    ],
    related: ["markdown", "viewport", "split-the-screen"],
  },
  {
    slug: "ask-before-you-delete",
    name: "Ask before you delete",
    category: "guides",
    tagline: "A yes or no dialog over your app, and a message when it is done.",
    description:
      "One wrong key must not delete anything. Open a dialog over the app, and act only when the answer is yes.",
    gif: "overlays.gif",
    blocks: [
      {
        type: "code",
        lang: "dart",
        code: `import 'package:dart_tui/dart_tui.dart';

// Follows the light or dark background of the terminal.
const theme = Theme.auto;

Future<void> main() async {
  await Program(options: [withAltScreen()]).run(Notes());
}

final class Notes extends Model {
  Notes({
    this.notes = const ['Buy milk', 'Call Ada', 'Water the plants'],
    ModalModel? modal,
    ToastModel? toasts,
  })  : modal = modal ?? ModalModel(styles: theme.modalStyles),
        toasts = toasts ?? ToastModel(styles: theme.toastStyles);

  final List<String> notes;
  final ModalModel modal;
  final ToastModel toasts;

  Notes copyWith(
          {List<String>? notes, ModalModel? modal, ToastModel? toasts}) =>
      Notes(
        notes: notes ?? this.notes,
        modal: modal ?? this.modal,
        toasts: toasts ?? this.toasts,
      );

  @override
  (Model, Cmd?) update(Msg msg) {
    // The dialog and the toasts see every message first.
    final (nextModal, modalCmd) = modal.update(msg);
    final (nextToasts, _) = toasts.update(msg); // it never returns a command
    final next = copyWith(modal: nextModal, toasts: nextToasts);
    // An open dialog keeps the keys for itself.
    if (modal.captures(msg)) return (next, modalCmd);
    final (model, cmd) = next._handle(msg);
    return (model, batch([modalCmd, cmd]));
  }

  (Notes, Cmd?) _handle(Msg msg) {
    switch (msg) {
      case KeyPressMsg(key: 'q' || 'ctrl+c'):
        return (this, () => quit());
      case KeyPressMsg(key: 'd') when notes.isNotEmpty:
        final (opened, cmd) = modal.open(
          DialogModel.confirm(
            'Delete "\${notes.first}"?',
            styles: theme.dialogStyles,
          ),
          id: 'delete',
        );
        return (copyWith(modal: opened), cmd);
      case ModalClosedMsg(id: 'delete', value: true):
        final (shown, cmd) = toasts.show('Deleted.', level: ToastLevel.success);
        return (copyWith(notes: notes.sublist(1), toasts: shown), cmd);
    }
    return (this, null);
  }

  @override
  View view() {
    final body = '\${notes.join('\\n')}\\n\\nd deletes the first note, q quits';
    return toasts.over(modal.over(newView(body)));
  }
}`,
      },
      { type: "heading", text: "How it works" },
      { type: "prose", md: "- `modal.open` shows the dialog and gives it an `id`.\n- `modal.captures(msg)` is true while the dialog is open and the message is for the dialog. The app then does nothing with it. Ctrl+C still reaches the app.\n- The answer comes back as a `ModalClosedMsg` with the same `id`. `value` is `true` for yes, `false` for no and `null` for Esc.\n- `toasts.show` returns a command that removes the message later. Return that command from `update`, or the message stays.\n- The styles of `Theme.auto` make the dialog and the message readable on light and dark terminals. Without them, the colours are made for a dark terminal only." },
      { type: "prose", md: "No is selected when the dialog opens. Left, right and Tab move between the buttons, and Enter chooses one." },
      { type: "heading", text: "In a script" },
      { type: "prose", md: "Outside a full-screen app, ask with one line. In a pipe, this is a plain question:" },
      { type: "code", lang: "dart", code: `final sure = await promptConfirm('Delete the note?');
if (sure != true) return; // no, Esc or the end of the input` },
      { type: "heading", text: "In a pipe and in a small terminal" },
      { type: "prose", md: "In a pipe, a full-screen program draws only its last screen, so nobody sees the dialog. Use `promptConfirm` there. In a small terminal, the text of the dialog wraps, and the button with the focus always shows." },
    ],
    related: ["overlays", "add-a-command-palette", "testing"],
  },
  {
    slug: "add-a-command-palette",
    name: "Add a command palette",
    category: "guides",
    tagline: "One key opens a list of every command, and a few letters find the right one.",
    description:
      "Your app has more commands than people can remember keys for. A palette lists them all, and a search finds one from a few letters.",
    gif: "command_palette.gif",
    blocks: [
      {
        type: "code",
        lang: "dart",
        code: `import 'package:dart_tui/dart_tui.dart';

// Follows the light or dark background of the terminal.
const theme = Theme.auto;

Future<void> main() async {
  await Program(options: [withAltScreen()]).run(Counter());
}

enum Action { add, reset, exit }

final class Counter extends Model {
  Counter({this.count = 0, ModalModel? modal})
      : modal = modal ?? ModalModel(styles: theme.modalStyles);

  final int count;
  final ModalModel modal;

  @override
  (Model, Cmd?) update(Msg msg) {
    final (next, cmd) = modal.update(msg);
    if (modal.captures(msg)) return (Counter(count: count, modal: next), cmd);
    switch (msg) {
      case KeyPressMsg(key: 'q' || 'ctrl+c'):
        return (this, () => quit());
      case KeyPressMsg() when CommandPaletteModel.openKey.matches(msg):
        final (opened, openCmd) = next.open(
          CommandPaletteModel<Action>(
              styles: theme.commandPaletteStyles,
              commands: const [
                PaletteCommand('Add one', value: Action.add),
                PaletteCommand('Start again',
                    keywords: ['reset'], value: Action.reset),
                PaletteCommand('Quit', keyHint: 'q', value: Action.exit),
              ]),
          id: 'palette',
        );
        return (Counter(count: count, modal: opened), batch([cmd, openCmd]));
      case ModalClosedMsg(value: PaletteCommand<Action>(value: final action?)):
        return switch (action) {
          Action.add => (Counter(count: count + 1, modal: next), cmd),
          Action.reset => (Counter(modal: next), cmd),
          Action.exit => (this, () => quit()),
        };
    }
    return (Counter(count: count, modal: next), cmd);
  }

  @override
  View view() =>
      modal.over(newView('Count: $count\\n\\nctrl+k commands, q quit'));
}`,
      },
      { type: "prose", md: "Press Ctrl+K, type `add` and press Enter. The chosen `PaletteCommand` comes back as `ModalClosedMsg.value`, and its `value` field is the `Action` you gave it. `keywords` are other words that find the command: `reset` finds \"Start again\"." },
      { type: "prose", md: "The recording shows `example/command_palette.dart`, which has groups, descriptions and the shortcut of each command." },
      { type: "heading", text: "If your app has text fields" },
      { type: "prose", md: "In a text area, Ctrl+K deletes to the end of the line. To keep that, open the palette only while no field has the focus, or use another key." },
      { type: "heading", text: "In a pipe and in a small terminal" },
      { type: "prose", md: "A palette needs a full-screen program. In a script or a pipe, use `promptSelect`, which asks for a number there. In a small terminal, the palette gets narrower and shows fewer rows, and the list scrolls." },
    ],
    related: ["command-palette", "overlays", "help"],
  },
  {
    slug: "split-the-screen",
    name: "Split the screen into two panes",
    category: "guides",
    tagline: "A list on one side, the details on the other, and a divider that moves.",
    description:
      "Show two things side by side and let the user decide how much room each one gets. The keys and the mouse both move the divider.",
    gif: "app_chrome.gif",
    blocks: [
      {
        type: "code",
        lang: "dart",
        code: `import 'package:dart_tui/dart_tui.dart';

// Follows the light or dark background of the terminal.
const theme = Theme.auto;

Future<void> main() async {
  await Program(
    options: [withAltScreen(), withMouseCellMotion()], // the mouse is optional
  ).run(TwoPanes());
}

final class TwoPanes extends Model {
  TwoPanes({this.width = 0, this.height = 0, SplitPaneModel? split})
      : split = split ??
            SplitPaneModel(
                ratio: 0.3,
                minFirst: 12,
                minSecond: 20,
                styles: theme.splitPaneStyles);

  final int width, height;
  final SplitPaneModel split;

  // \`view\` draws this, and \`update\` asks it where things are.
  CellLayout get layout => CellLayout.column([
        split.layout(
          CellLayout((width, height) => 'Inbox\\nSent\\nDrafts'),
          CellLayout(
              (width, height) => 'This pane has $width x $height cells.'),
        ),
        CellLayout(
          size: const LayoutSize.fixed(1),
          (width, height) => StatusBarModel(
            styles: theme.statusBarStyles,
            left: 'Mail',
            right: 'q quit',
            center: 'shift+left/right moves the divider',
          ).render(width),
        ),
      ]);

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case WindowSizeMsg(:final width, :final height):
        return (TwoPanes(width: width, height: height, split: split), null);
      case KeyPressMsg(key: 'q' || 'ctrl+c'):
        return (this, () => quit());
    }
    final rect = layout.rects(width, height)[split.id];
    final (next, cmd) = split.copyWith(rect: rect).update(msg);
    return (TwoPanes(width: width, height: height, split: next), cmd);
  }

  @override
  View view() => newView(layout.render(width, height));
}`,
      },
      { type: "prose", md: "Each `CellLayout` gets a function that receives the width and the height of its pane and returns the text. The recording shows `example/app_chrome.dart`, which adds a list to click, a scrollbar and buttons." },
      { type: "heading", text: "How it works" },
      { type: "prose", md: "- `SplitPaneModel` holds the position of the divider. `split.layout` puts the two panes next to each other. `SplitPaneModel(stacked: true)` puts them one above the other.\n- Shift+left and Shift+right move the divider (Shift+up and Shift+down when `stacked` is true).\n- Both keys and mouse drag need to know where the split is on the screen. That is why `update` passes it `layout.rects(...)`.\n- `withMouseCellMotion()` turns the mouse on. While it is on, most terminals select text only with an extra key, often Shift." },
      { type: "heading", text: "In a pipe and in a small terminal" },
      { type: "prose", md: "`minFirst` and `minSecond` keep both panes usable. When there is no room for both, the second pane gets smaller first. The status bar drops or cuts its parts when space is short. In a pipe, the program draws its last screen once, at 80 by 24." },
    ],
    related: ["app-chrome", "text-and-layout", "show-markdown"],
  },
  {
    slug: "show-a-picture",
    name: "Show a picture",
    category: "guides",
    tagline: "A PNG in your app: a real picture where the terminal can, blocks elsewhere.",
    description:
      "Show a cover, a chart or a logo from a PNG file. The terminal decides how it looks: a real picture, coloured blocks, or a line of text.",
    gif: "image.gif",
    blocks: [
      {
        type: "code",
        lang: "dart",
        code: `import 'dart:io';

import 'package:dart_tui/dart_tui.dart';

Future<void> main(List<String> args) async {
  final picture = ImageModel(
    bytes: File(args.first).readAsBytesSync(),
    width: 30,
    alt: 'The cover',
  );
  await Program(options: [withAltScreen()]).run(Cover(picture));
}

final class Cover extends Model {
  Cover(this.picture);
  final ImageModel picture;

  // The picture sends itself to the terminal, so it needs init and update.
  @override
  Cmd? init() => picture.init();

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg case KeyPressMsg(key: 'q' || 'esc' || 'ctrl+c')) {
      return (this, () => quit());
    }
    final (next, cmd) = switch (msg) {
      // At most 30 columns, and fewer in a narrow window.
      WindowSizeMsg(:final width) => picture.resize(width.clamp(1, 30)),
      _ => picture.update(msg),
    };
    return (Cover(next), cmd);
  }

  @override
  View view() => newView('\${picture.view().content}\\n\\nThe cover. q quits');
}`,
      },
      { type: "code", lang: "bash", code: `dart run bin/cover.dart cover.png` },
      { type: "prose", md: "The recording shows `example/image.dart` with coloured blocks. The [images page](/blocks/images) has a real picture and a table of terminals." },
      { type: "heading", text: "What was tested" },
      { type: "prose", md: "Real pictures were tested in Ghostty. The support for kitty, iTerm2 and WezTerm follows their documentation or source, and nobody tested it in a window. In iTerm2 and WezTerm, only `printImage` sends a real picture: a program shows blocks there. If you try one of them, [tell us what you see](https://github.com/codenameakshay/dart_tui/issues)." },
      { type: "heading", text: "In a script" },
      { type: "code", lang: "dart", code: `printImage(File('cover.png').readAsBytesSync(), alt: 'The cover');` },
      { type: "heading", text: "In a pipe and in a small terminal" },
      { type: "prose", md: "In a pipe, and in a terminal with fewer than 256 colours, people see the `alt` text. Always write one. In a narrow window, `picture.resize` makes the picture smaller. In the alternate screen, a picture that is taller than the window is cut off at the bottom." },
    ],
    related: ["images", "colour-and-terminals"],
  },
  {
    slug: "pipes-ci-and-windows",
    name: "Pipes, CI and Windows",
    category: "guides",
    tagline: "What your program does without a terminal, and what is tested on Windows.",
    description:
      "People run your program in places you did not think of: in a pipe, in CI, over SSH, in the classic Windows console. This page says what happens there and what you must do yourself.",
    gif: "plain_mode.gif",
    blocks: [
      { type: "heading", text: "Without a terminal" },
      {
        type: "table",
        headers: ["You use", "In a pipe or in CI"],
        rows: [
          ["Prompts, forms and `Logger`", "They ask plain questions, one per line, with no colours and no cursor codes."],
          ["A prompt when the input ends", "It returns `null`, as for Esc. A `Logger` prompt takes its default."],
          ["A `Program` of your own", "When stdout is not a terminal, it draws nothing while it runs, and it prints lines from `println` at once. When it ends, it prints its last screen as plain text."],
          ["Styled text that you print yourself", "It has colour codes, unless you ask for the terminal first. See [Colour and terminals](/guides/colour-and-terminals)."],
        ],
      },
      { type: "callout", variant: "warn", md: "Check for a terminal first. A `Program` that quits only on a key does not stop when the input ends. In CI, where nobody presses a key, it waits until the job times out." },
      { type: "code", lang: "dart", code: `Future<void> main() async {
  if (!stdin.hasTerminal || !stdout.hasTerminal) {
    stderr.writeln('This app needs a terminal.');
    exitCode = 64;
    return;
  }
  await Program(options: [withAltScreen()]).run(MyModel());
}` },
      { type: "prose", md: "The check needs both halves. The keys come from the input, and the screen goes to the output. In `app < file` only the output is a terminal, and in `app | cat` only the input is." },
      { type: "prose", md: "Do not use this check to decide if you can ask a question. For Dart, `stdin.hasTerminal` is `true` for `/dev/null` and `NUL`, so the check passes in `tool </dev/null`, but nobody can answer. Ask with `promptSelect`, `promptInput` or `promptConfirm`. When the answer is `null`, stop. A `Logger` prompt returns its default instead, or the first choice, and your tool can save something that nobody chose. [Build a CLI with commands](/guides/cli-commands#your-own-colours-and-prompts-without-a-user) shows a whole tool." },
      { type: "prose", md: "When the reader stops early, as in `tool list | head -1`, Dart can end your program with an exception about a broken pipe. The reader gets the right lines, but the exception shows in the terminal." },
      { type: "heading", text: "Answer the questions from a script" },
      { type: "code", lang: "bash", code: `printf 'my_app\\n2\\ny\\n' | dart run bin/setup.dart` },
      { type: "prose", md: "A script that must never wait for an answer needs flags for all of them. `dart_tui create my_app --template app` does this: with all answers given, it asks nothing." },
      { type: "heading", text: "Test in GitHub Actions" },
      { type: "prose", md: "`package:dart_tui/testing.dart` needs no terminal, so your tests run in CI like any other Dart test:" },
      { type: "code", lang: "yaml", code: `jobs:
  test:
    strategy:
      matrix:
        os: [ubuntu-latest, macos-latest, windows-latest]
    runs-on: \${{ matrix.os }}
    steps:
      - uses: actions/checkout@v4
      - uses: dart-lang/setup-dart@v1
      - run: dart pub get
      - run: dart analyze
      - run: dart test` },
      { type: "prose", md: "To see the plain questions on your own terminal, set `ACCESSIBLE=1`. `NO_COLOR=1` turns only the colours off: the program still draws its full screen." },
      { type: "heading", text: "Windows" },
      {
        type: "table",
        headers: ["Where", "What is known"],
        rows: [
          ["Windows Terminal and the classic console, Windows 11", "The main tests passed there, run by hand."],
          ["A console in CI (ConPTY)", "Keys, emoji, resizing, prompts, child processes, `dart_tui create`, `dart_tui dev` and `dart_tui devtools` are tested on every pull request."],
          ["Git Bash", "Set `MSYS=enable_pcon`. Without it, programs do not get a real console."],
          ["Windows 10, the terminal in VS Code", "Not tested."],
        ],
      },
      { type: "prose", md: "Tab completion works in bash, zsh and fish. There is none for PowerShell." },
      { type: "heading", text: "Small terminals" },
      { type: "prose", md: "A window can have any size, even 20 columns. In inline mode (without `withAltScreen()`), dart_tui cuts lines that are wider than the window. In the alternate screen, your view must fit the width itself. Your model gets a `WindowSizeMsg` at the start and after each change, so it can show less. Make the window small while `dart_tui dev` runs your app to try it. You can also set a size in a test with `TuiTester(model, width: 30, height: 8)`." },
    ],
    related: ["plain-mode", "testing", "colour-and-terminals"],
  },
];
