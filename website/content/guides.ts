import type { DocEntry } from "./registry";

export const guides: DocEntry[] = [
  {
    slug: "get-started",
    name: "Get started in one minute",
    category: "guides",
    order: 0,
    featured: true,
    tagline: "Install the dart_tui command and make a working app with tests.",
    description:
      "`dart_tui create` asks three questions and writes a starter project that runs, passes `dart analyze` and has tests. Pick a script, a CLI with commands, or a full-screen app.",
    gif: "start.gif",
    blocks: [
      { type: "heading", text: "Install and create" },
      {
        type: "compare",
        items: [
          {
            label: "zsh or bash",
            lang: "bash",
            code: `dart pub global activate dart_tui
export PATH="$PATH:$HOME/.pub-cache/bin"
dart_tui create`,
          },
          {
            label: "PowerShell",
            lang: "powershell",
            code: `dart pub global activate dart_tui
$env:PATH += ";$env:LOCALAPPDATA\\Pub\\Cache\\bin"
dart_tui create`,
          },
        ],
      },
      {
        type: "prose",
        md: "The second line lets the shell find `dart_tui`, in this window only. To keep it, add that line to the file that your shell reads at the start: `~/.zshrc`, `~/.bashrc`, or the file that `$PROFILE` names in PowerShell. If you moved pub's cache, use the folder that the first command prints.",
      },
      {
        type: "prose",
        md: "The wizard asks for the project name, the starter and whether to run `git init`. Then it writes the files, runs `dart pub get` and prints the next steps. For the `app` starter:",
      },
      {
        type: "code",
        lang: "bash",
        code: `cd my_app\ndart_tui dev    # run it, and reload it when you save\ndart test`,
      },
      { type: "heading", text: "Change it while it runs" },
      {
        type: "prose",
        md: "Keep the app open that you started with `dart_tui dev`. Tick an item with Enter. Then change the title `Checklist` in `lib/my_app.dart` and save. The screen shows the new title, and the item stays ticked. [Hot reload](/guides/hot-reload) says what a reload keeps.",
      },
      { type: "heading", text: "The starters" },
      {
        type: "table",
        headers: ["Starter", "What you get", "Run it"],
        rows: [
          ["`script`", "One file in `bin/` that asks with `Logger` prompts and prints a result. Its test answers the prompts with `TuiTester`.", "`dart run`"],
          ["`cli`", "A `CliRunner` app with two commands in one category, a progress line, styled `--help`, `--plain`, `--no-color` and shell completions. Its tests check the help and run a command.", "`dart run my_app --help`"],
          ["`app`", "A full-screen `Program`: a checklist with a help bar and quit keys. Its tests press keys with `TuiTester` and read the screen. In a pipe, it draws nothing until it ends. See [Pipes, CI and Windows](/guides/pipes-ci-and-windows).", "`dart run`"],
        ],
      },
      {
        type: "prose",
        md: "Each starter has a `pubspec.yaml` that depends on `dart_tui`, `analysis_options.yaml` with `package:lints`, a `.gitignore` and a short README. It needs the same Dart SDK as dart_tui: 3.5 or later.",
      },
      { type: "heading", text: "Without questions (CI and agents)" },
      {
        type: "prose",
        md: "Give the directory and `--template`, and nothing is asked:",
      },
      {
        type: "code",
        lang: "bash",
        code: `dart_tui create my_app --template app\ndart_tui create tools --template cli --name my_tool --no-git --no-pub-get`,
      },
      {
        type: "table",
        headers: ["Flag", "Meaning"],
        rows: [
          ["`-t, --template`", "`script`, `cli` or `app`. `--starter` is another name for it."],
          ["`--name`", "The package name. The default is made from the directory name (`My-App` becomes `my_app`)."],
          ["`--[no-]git`", "Run `git init` (default on)."],
          ["`--[no-]pub-get`", "Run `dart pub get` (default on)."],
          ["`--force`", "Write into a directory that is not empty."],
          ["`--plain`", "Never show the terminal UI."],
        ],
      },
      {
        type: "prose",
        md: "In a pipe, in CI or with `--plain`, it never prompts. A missing directory or `--template` then exits with code 64 and names what is missing. The exit code is the number that a program gives back to the shell: 0 means that all went well.",
      },
      { type: "heading", text: "Safety" },
      {
        type: "prose",
        md: "The name must be a valid Dart package name and not a reserved word. It cannot be underscores only, or the name of a dependency of the starter, such as `dart_tui`, `lints` or `test`. A directory that is not empty is refused (exit 73) unless you pass `--force`. Even then nothing is deleted: the starter's files are added or overwritten, and each one is listed. When `dart pub get` or `git init` fails, the files stay, the command's output and the command to run again are printed, and the exit code is 1.",
      },
      {
        type: "prose",
        md: "Next: [the MVU architecture](/guides/mvu-architecture), [building a CLI with commands](/guides/cli-commands) and [testing](/guides/testing).",
      },
    ],
  },
  {
    slug: "hot-reload",
    name: "Hot reload with dart_tui dev",
    category: "guides",
    order: 0.5,
    tagline: "Save a file and the running app redraws with the new code. Its state stays.",
    description:
      "`dart_tui dev` runs your app with the Dart VM service on, watches your code, and reloads it when you save. The model is kept, so a counter at 5 is still 5 after you change the view.",
    gif: "dev.gif",
    blocks: [
      { type: "heading", text: "Run it" },
      {
        type: "code",
        lang: "bash",
        code: `dart pub global activate dart_tui\ncd my_app\ndart_tui dev                        # runs bin/<package>.dart\ndart_tui dev example/counter.dart   # or a file you name\ndart_tui dev -- --name Ada          # app arguments go after --`,
      },
      {
        type: "prose",
        md: "The app owns the terminal, as with `dart run`. `dart_tui dev` watches `lib/`, `bin/` and the file it runs. 100 ms after the last `.dart` change it reloads the code into the running app and redraws every `Program`. Files in hidden directories, such as `.dart_tool`, and editor backup files do not count.",
      },
      { type: "heading", text: "What a reload keeps" },
      {
        type: "prose",
        md: "After you save, the app draws itself again. No message says so: you see the change, or nothing. If you see nothing, look for your change in this table.",
      },
      {
        type: "table",
        headers: ["You change", "After you save"],
        rows: [
          ["`view()`", "The next frame uses the new code. The app redraws at once."],
          ["`update()`", "The next message uses the new code."],
          ["Fields of the model, global variables, static fields", "They keep their values, so you do not see a new default. For example, an item that you add to the default list of the starter shows only after a restart."],
          ["`init()`", "It does not run again. Restart the app (quit and run `dart_tui dev` again) to run it."],
          ["A field added to or removed from a class, an enum, generic type parameters", "The VM can refuse some of these changes. Then the app restarts with the new code, its state is lost, and the banner shows `restarted: <reason>`."],
          ["Code with a compile error", "Nothing changes. The app keeps running the old code, and the banner shows the first error."],
          ["A reload with no reply for 30 seconds (the app hangs)", "The app restarts, and the banner shows `restarted: reload timed out`."],
        ],
      },
      { type: "heading", text: "Errors" },
      {
        type: "prose",
        md: "On a compile error, a one-line banner at the bottom of the app shows the first error and the path of the log file, for example `Compile error: bin/app.dart:12:30: Expected ';' after this. (.dart_tool/dart_tui/dev.log)`. The log file has the full compiler output. Fix the error and save: the banner goes away and the app reloads.",
      },
      { type: "heading", text: "Quitting" },
      {
        type: "prose",
        md: "Quit the app as usual. `dart_tui dev` exits when the app exits, with the app's exit code. Ctrl+C goes to the app, not to `dart_tui dev`. When `dart_tui dev` gets SIGTERM or SIGHUP, it sends the signal to the app and waits for it, so the app restores the terminal. When the app crashes, `dart_tui dev` exits with its exit code. If the app ends without restoring the terminal, for example because it calls `exit()`, `dart_tui dev` restores the terminal settings, shows the cursor and leaves the alternate screen. It does this only when the app changed the terminal settings, as an app that reads keys does.",
      },
      { type: "heading", text: "How it works" },
      {
        type: "prose",
        md: "`dart_tui dev` starts `dart run` with `--enable-vm-service` and `--write-service-info`, and talks JSON-RPC to the VM service over a WebSocket. It adds no dependency. After a reload it calls the service extension `ext.dart_tui.reassemble`, which redraws each running `Program`. The banner uses `ext.dart_tui.devStatus`. [`dart_tui devtools`](/guides/devtools) uses two more. A `Program` registers them once per isolate, and only when the VM service runs, so `dart run`, `dart compile exe` and tests without the service pay nothing.",
      },
      {
        type: "callout",
        variant: "note",
        md: "Only the main isolate reloads. `dart_tui dev` works on Windows, macOS and Linux. CI runs it in a pseudo-terminal on Linux and in a real console on Windows. With Dart 3.5 on Windows, it misses an edit that you save in the same second as the last reload: save again.",
      },
    ],
    related: ["devtools", "get-started", "mvu-architecture", "testing"],
  },
  {
    slug: "devtools",
    name: "Inspect a running app",
    category: "guides",
    order: 0.6,
    tagline: "Watch the messages, commands and frames of your app in a second terminal.",
    description:
      "`dart_tui devtools` shows what a running app does: each message with its update time, each command with its result and the message that caused it, and each frame with its times and bytes.",
    gif: "devtools.gif",
    blocks: [
      { type: "heading", text: "Run it" },
      {
        type: "code",
        lang: "bash",
        code: `dart_tui dev         # terminal 1\ndart_tui devtools    # terminal 2, in the same directory`,
      },
      {
        type: "prose",
        md: "If the second terminal cannot find `dart_tui`, run the `PATH` line from [Get started](/guides/get-started#install-and-create) there too.",
      },
      {
        type: "prose",
        md: "It finds the app by itself and follows it through reloads and restarts. The app needs dart_tui 3.6.0 or later. To watch an app that runs with `--enable-vm-service`, give its address: `dart_tui devtools <uri>`.",
      },
      {
        type: "table",
        headers: ["Tab", "Shows"],
        rows: [
          ["Messages", "Each message, its `update()` time, and what a `withFilter` did to it. No time means the filter or the runtime handled it before `update()`."],
          ["Commands", "How long each command took, its result or error, and the message that caused it, also through `batch` and `sequence`."],
          ["Frames", "The `view()` time, the render time without the frame-rate wait, and the bytes written. Frames over 16 ms are red."],
          ["Model", "The type of the model, and with `--raw` its `toString()`."],
        ],
      },
      {
        type: "table",
        headers: ["Key", "Action"],
        rows: [
          ["`tab`, or `1` to `4`", "Change the tab"],
          ["`↑` / `↓`", "Select a row"],
          ["`enter`", "Open the details"],
          ["`/`", "Filter"],
          ["`p`", "Pause"],
          ["`c`", "Clear"],
          ["`q`", "Quit"],
        ],
      },
      { type: "heading", text: "What stays hidden" },
      {
        type: "prose",
        md: "A password field gets ordinary key messages, so typed characters show as `[hidden]`. So do pasted and copied text, printed lines, window titles, exec commands, error text and the model's text. Your own messages show only their type. Keys that type nothing, such as `enter` and `ctrl+c`, show their name. The number of keys and their timing do show.",
      },
      {
        type: "callout",
        variant: "warn",
        md: "`dart_tui devtools --raw` shows the text. Do not use it while you share your screen. Environment values never show.",
      },
      { type: "heading", text: "The service file" },
      {
        type: "prose",
        md: "`dart_tui dev` writes the app's address to `.dart_tool/dart_tui/service.json`. Whoever has the address can run code in your app, so only you can open the file, on macOS, Linux and Windows. An administrator can still get at it. On an external drive on macOS, other accounts on the same Mac may be able to open it. If `dart_tui dev` was killed, the file stays, and `devtools` tells you to start the app again.",
      },
      {
        type: "prose",
        md: "On a drive without file permissions, such as FAT, `dart_tui dev` does not write the file. There, start the app with `dart run --enable-vm-service` and give the address it prints: `dart_tui devtools <uri>`.",
      },
      { type: "heading", text: "Exit codes" },
      {
        type: "table",
        headers: ["Code", "Meaning"],
        rows: [
          ["`64`", "There is no app here, or the arguments are wrong."],
          ["`69`", "The app does not answer, or another program has the service file locked."],
          ["`77`", "You may not read the service file. This is so when another user started the app."],
        ],
      },
      { type: "heading", text: "In a pipe" },
      {
        type: "prose",
        md: "`dart_tui devtools --plain`, or a pipe, prints one line per event and exits when the app ends.",
      },
      { type: "heading", text: "In a small terminal" },
      {
        type: "prose",
        md: "`devtools` cuts long rows at the edge of the window. Make the window wider, or open the details with `enter`.",
      },
      { type: "heading", text: "Limits" },
      {
        type: "prose",
        md: "Sync prompts have no message loop, so they do not show. The history keeps the last 2000 entries of each list. More than 500 events in 100 ms are counted as dropped. While you watch, a frame takes a few percent longer.",
      },
    ],
    related: ["hot-reload", "commands", "mvu-architecture"],
  },
  {
    slug: "installation",
    name: "Installation",
    category: "guides",
    order: 1,
    featured: true,
    tagline: "Add dart_tui to your project and render your first view.",
    description:
      "Add dart_tui to a project you already have. It is on pub.dev, is written in Dart only, and needs no native build step. For a new project, [dart_tui create](/guides/get-started) is quicker.",
    blocks: [
      { type: "heading", text: "Add the dependency" },
      { type: "prose", md: "Add dart_tui to your `pubspec.yaml`:" },
      {
        type: "code",
        lang: "yaml",
        code: `dependencies:\n  dart_tui: ^3.7.0`,
      },
      { type: "prose", md: "Then fetch it:" },
      { type: "code", lang: "bash", code: `dart pub get` },
      { type: "prose", md: "Or add it in one command:" },
      { type: "code", lang: "bash", code: `dart pub add dart_tui` },
      { type: "heading", text: "Requirements" },
      {
        type: "prose",
        md: "dart_tui targets the **Dart SDK ≥ 3.5**. It runs on macOS, Linux and Windows.",
      },
      {
        type: "prose",
        md: "**Windows.** dart_tui runs in Windows Terminal and in the classic console on Windows 11. CI drives it in a real Windows console: keys, emoji, resizing, prompts, child processes, `dart_tui create`, `dart_tui dev` and `dart_tui devtools`. Windows 10 is not tested. In Git Bash, set `MSYS=enable_pcon`. Without it, programs do not get a real console.",
      },
      {
        type: "prose",
        md: "Not sure dart_tui is the right package? See [Choosing a Dart terminal package](/guides/choosing-a-dart-terminal-package).",
      },
      { type: "heading", text: "From an older version" },
      {
        type: "prose",
        md: "- **From 2.x to 3.0:** Ctrl+C and Ctrl+Z reach `update` as keys, so your app decides what they do. Each Unicode code point is one key event. Timers and forms check their arguments when you create them. `View.setContent` is gone: assign `view.content`. Default stdin belongs to the main isolate, so pass `withInput` in other isolates. `SIGTERM` quits cleanly. `meta` is no longer a dependency.\n- **From 1.x to 2.0:** `TeaModel`, `LegacyKeyMsg`, `TuiStyle` and `ProgramOptions` are gone. Use `Model`, `KeyPressMsg` or `KeyMsg`, `Style`, and `Program(options: [...])`.\n\nThe [changelog](/changelog) has the full notes for each version.",
      },
      { type: "heading", text: "A first program" },
      {
        type: "prose",
        md: "Every app is a `Program` that runs a `Model`. This one counts once a second and ends at 5:",
      },
      {
        type: "code",
        lang: "dart",
        code: `import 'package:dart_tui/dart_tui.dart';

void main() async {
  await Program(
    options: [withAltScreen()],
  ).run(CounterModel());
}

final class CounterModel extends Model {
  CounterModel({this.count = 0});
  final int count;

  @override
  Cmd? init() => tick(const Duration(seconds: 1), (_) => _TickMsg());

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is _TickMsg) {
      if (count >= 5) return (this, () => quit());
      return (CounterModel(count: count + 1),
          tick(const Duration(seconds: 1), (_) => _TickMsg()));
    }
    if (msg is KeyMsg && (msg.key == 'q' || msg.key == 'ctrl+c')) {
      return (this, () => quit());
    }
    return (this, null);
  }

  @override
  View view() => newView('Count: $count\\n\\nPress q to quit.');
}

final class _TickMsg extends Msg {}`,
      },
      {
        type: "callout",
        variant: "note",
        md: "Next: learn how `Model`, `update` and `view` fit together in the [Model–Update–View](/guides/mvu-architecture) guide.",
      },
    ],
    related: ["mvu-architecture", "commands"],
  },
  {
    slug: "mvu-architecture",
    name: "Model–Update–View",
    category: "guides",
    order: 2,
    featured: true,
    tagline: "The Elm-style architecture at the heart of dart_tui.",
    description:
      "dart_tui uses the same architecture as Elm and Bubble Tea: immutable state, a pure update function, and a pure view. You can test a screen by calling `update` and reading `view`.",
    blocks: [
      { type: "heading", text: "The loop" },
      {
        type: "code",
        lang: "text",
        code: `┌──────────────┐   Msg    ┌──────────────┐
│    Model     │ ──────▶  │    update    │
│  (your state)│          │  (pure fn)   │
└──────────────┘          └──────┬───────┘
        ▲                        │ (Model, Cmd?)
        │                        ▼
        │                 ┌──────────────┐
        └──── render ───  │     view     │
                          │  (pure fn)   │
                          └──────────────┘`,
      },
      { type: "heading", text: "The pieces" },
      {
        type: "table",
        headers: ["Concept", "Description"],
        rows: [
          ["Model", "Immutable state. Implement init(), update(Msg) and view()."],
          ["Msg", "A tagged event: key press, window resize, tick or custom data."],
          ["Cmd", "FutureOr<Msg?> Function() — an async side-effect that delivers one message back."],
          ["View", "Declared output string plus optional cursor position, mouse mode and window title."],
          ["Program", "Owns the event loop, the renderer, the signals and the raw mode of the terminal. In raw mode, a program gets each key at once, and the terminal does not show it."],
        ],
      },
      {
        type: "prose",
        md: "`update` is a **pure function**: it gets the current model and a message, and returns a new model and an optional command. It does not change the old model and does not write to the terminal.",
      },
      { type: "heading", text: "Returning a value (prompt-style)" },
      {
        type: "prose",
        md: "A model that extends `OutcomeModel<T>` gives a value back when it ends. The prompts are built this way. After Esc, `ask()` gives `null`:",
      },
      {
        type: "code",
        lang: "dart",
        code: `final class YesOrNo extends OutcomeModel<bool> {
  YesOrNo([this.outcome]);

  @override
  final bool? outcome; // The program ends when this is not null.

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) => switch (msg) {
        KeyPressMsg(key: 'y') => (YesOrNo(true), null),
        KeyPressMsg(key: 'n') => (YesOrNo(false), null),
        KeyPressMsg(key: 'esc' || 'ctrl+c') => (this, () => quit()),
        _ => (this, null),
      };

  @override
  View view() => newView('Go on? y/n');
}

Future<bool?> ask() => Program().runForResult<bool>(YesOrNo());`,
      },
      {
        type: "callout",
        variant: "note",
        md: "Because `update` is pure, you can unit-test your UI by feeding it messages and asserting on the returned model, with no terminal. [Testing your app](/guides/testing) shows a tester that also runs the commands.",
      },
    ],
    related: ["installation", "commands", "architecture"],
  },
  {
    slug: "commands",
    name: "Commands",
    category: "guides",
    order: 3,
    tagline: "Run async work and control the terminal with Cmd.",
    description:
      "A `Cmd` is a function that returns a message, now or later: `FutureOr<Msg?> Function()`. Return one from `update` or `init` for a timer, a request, another program or a change to the terminal. Its result comes back to `update` as a message.",
    blocks: [
      { type: "heading", text: "Built-in helpers" },
      {
        type: "code",
        lang: "dart",
        code: `quit; // end the program
interrupt; // also ends the program and sends InterruptMsg instead of QuitMsg
tick(const Duration(seconds: 1), (time) => TickMsg(time)); // once
every(const Duration(seconds: 1), (time) => TickMsg(time)); // once, on the next full second. Return it again for more
batch([image.init(), requestBackgroundColor]); // both at the same time
sequence([setWindowTitle('Saving'), quit]); // one after the other
execProcess('vim', ['notes.txt']); // give the terminal to another program
requestBackgroundColor; // the answer is a BackgroundColorMsg`,
      },
      { type: "heading", text: "Terminal control" },
      {
        type: "code",
        lang: "dart",
        code: `enterAltScreen; // take over the screen
exitAltScreen; // go back to the shell's screen
hideCursor;
showCursor;
setWindowTitle('Notes'); // the title of the window or tab
clearScrollArea; // clear the screen, or only the view when inline
scrollUp(3); // only on the alternate screen
scrollDown(3);`,
      },
      {
        type: "prose",
        md: "A name without parentheses, such as `quit`, is the command itself. `batch` and `sequence` skip `null` in their lists. `scrollUp()` and `scrollDown()` move one line. `execProcess` also takes `environment`, `inheritStdio` and `onExit`. A terminal that does not know its background colour sends no answer.",
      },
      {
        type: "callout",
        variant: "note",
        md: "dart_tui starts each command without blocking `update` and queues its returned `Msg` when it completes. Commands still run on the same Dart isolate, so slow synchronous work blocks the UI. Return `batch([...])` to run several at once, or `sequence([...])` to chain them.",
      },
    ],
    related: ["mvu-architecture", "program-options"],
  },
  {
    slug: "program-options",
    name: "Program options",
    category: "guides",
    order: 4,
    tagline: "Configure the runtime — alt screen, mouse, FPS, focus and more.",
    description:
      "Configure a `Program` with one composable `options` list for renderer behaviour, input tracking and message filtering. Each helper returns a `ProgramOption`.",
    blocks: [
      { type: "heading", text: "Configuring a Program" },
      {
        type: "code",
        lang: "dart",
        code: `Program(
  options: [
    withFps(60),              // default 60, max 120
    withCellRenderer(),       // cell-level diff (less flicker on older terminals)
    withAltScreen(),          // enter alternate screen buffer
    withHideCursor(false),    // cursor is hidden by default. Pass false to keep it visible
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
).run(MyModel());`,
      },
      {
        type: "table",
        headers: ["Option", "Effect"],
        rows: [
          ["withFps(n)", "Cap screen output frame rate (default 60, max 120)."],
          ["withCellRenderer()", "Use the cell-level diff renderer for older terminals."],
          ["withAltScreen()", "Render on the alternate screen buffer."],
          ["withHideCursor([hide])", "Hide the terminal cursor (default true). Pass `false` to keep it visible."],
          ["withTickInterval(duration)", "Deliver TickMsg values on a fixed interval."],
          ["withMouseCellMotion() / withMouseAllMotion()", "Enable mouse tracking."],
          ["withReportFocus()", "Deliver FocusMsg / BlurMsg on focus changes."],
          ["withWindowSize(w, h)", "Inject a fixed window size, for tests."],
          ["withoutRenderer()", "Disable terminal output, for tests."],
          ["withLogFile(file)", "Append renderer output to a file."],
          ["withFilter(fn)", "Intercept, transform or suppress messages globally."],
        ],
      },
      { type: "heading", text: "Inline mode" },
      {
        type: "prose",
        md: "Without `withAltScreen()`, a program draws inline: its view starts on the row of the cursor, below your shell history, and redraws in place. Text from `println` goes above the view and stays in the history. When the program ends, its last frame stays on the screen and the shell prompt comes back below it. So `promptSelect` and then `promptInput` leave their answers one below the other.",
      },
      { type: "gif", src: "inline.gif", caption: "Prompts that draw inline, below the shell history" },
      {
        type: "prose",
        md: "A view that is taller than the terminal shows its last rows, and lines wider than the terminal are cut off. Known limit: some terminals wrap old lines again when you make the window narrower. Then rows of an old frame can stay above the view.",
      },
      {
        type: "callout",
        variant: "note",
        md: "To give the program its own input, pass a stream to `withInput`, or `withInput(null)` for no input.",
      },
    ],
    related: ["commands", "architecture"],
  },
  {
    slug: "styling",
    name: "Styling",
    category: "guides",
    order: 5,
    featured: true,
    tagline: "Lipgloss-inspired, composable, immutable text styling.",
    description:
      "All styling is composable and immutable, inspired by Lipgloss. Compose a `Style` with colours, attributes, borders, padding, width and alignment, then `.render(text)`.",
    gif: "border_style.gif",
    blocks: [
      { type: "heading", text: "A styled block" },
      {
        type: "code",
        lang: "dart",
        code: `// True-color foreground, bold, 40-char centered block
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
).render(content);`,
      },
      { type: "heading", text: "Border styles" },
      {
        type: "prose",
        md: "These are the borders. A border can also have a title, a foreground or background colour (`borderForeground` and `borderBackground`), and only some of its sides:",
      },
      {
        type: "code",
        lang: "dart",
        code: `Border.box;      // ┌─┐ └─┘ │
Border.rounded;  // ╭─╮ ╰─╯ │
Border.thick;    // ┏━┓ ┗━┛ ┃
Border.double;   // ╔═╗ ╚═╝ ║
Border.normal;   // +--+ | (ASCII-only)
Border.hidden;   // space-padded (preserves geometry)
Border.none;     // no border

// Draw only specific sides
style.withBorderSides(showLeft: false, showRight: false);
Border.rounded.topOnly;
Border.rounded.sidesOnly;`,
      },
      { type: "heading", text: "SGR text attributes" },
      {
        type: "prose",
        md: "SGR is the name of the escape codes that make text bold, italic or coloured.",
      },
      {
        type: "code",
        lang: "dart",
        code: `const Style(isBold: true);          // bold
const Style(isDim: true);           // dim / faint
const Style(isItalic: true);        // italic
const Style(isUnderline: true);     // underline
const Style(isStrikethrough: true); // strikethrough
const Style(isReverse: true);       // swap fg/bg
const Style(isBlink: true);         // blinking text
const Style(isOverline: true);      // overline decoration`,
      },
      { type: "gif", src: "sgr_attrs.gif", caption: "SGR attributes and Style.inherit()" },
      { type: "heading", text: "Style inheritance" },
      {
        type: "prose",
        md: "`child.inherit(parent)` fills what the child leaves unset from the parent. A colour that the child sets, in any form, wins.",
      },
      {
        type: "code",
        lang: "dart",
        code: `const base = Style(
  foregroundRgb: RgbColor(203, 166, 247),
  isBold: true,
  isItalic: true,
);
const child = Style(
  foregroundRgb: RgbColor(166, 227, 161), // overrides fg
);
final resolved = child.inherit(base); // green + bold + italic`,
      },
      { type: "heading", text: "Layout helpers" },
      {
        type: "code",
        lang: "dart",
        code: `final ui  = joinHorizontal(AlignVertical.top, [leftPane, rightPane]);
final mid = place(termWidth, termHeight, Align.center, AlignVertical.middle, content);`,
      },
    ],
    related: ["themes", "colors-and-gradients", "text-and-layout", "canvas"],
  },
  {
    slug: "themes",
    name: "Themes",
    category: "guides",
    order: 5.5,
    featured: true,
    tagline: "One theme for a whole app, on light and dark terminals.",
    description:
      "Pick a theme once and style your components from it. There are light, dark and high-contrast themes, and `Theme.auto` follows the terminal.",
    gif: "themes.gif",
    blocks: [
      {
        type: "code",
        lang: "dart",
        code: `static const theme = Theme.auto; // or Theme.githubLight, Theme.nord, ...
final list = ListModel(items: items, styles: theme.listStyles);
final form = Form(groups, styles: theme.formStyles);

@override
View view() => theme.paint(
    newView(theme.pane(focused: true).render(list.view().content)));`,
      },
      {
        type: "table",
        headers: ["Theme", "For"],
        rows: [
          ["`Theme.auto`", "A light or dark terminal: it follows the background."],
          ["`catppuccin`, `nord`, `dracula`", "Dark"],
          ["`catppuccinLatte`, `githubLight`", "Light"],
          ["`highContrastDark`, `highContrastLight`", "Text with a contrast of at least 7:1 in true colour"],
        ],
      },
      { type: "heading", text: "What a theme gives you" },
      {
        type: "prose",
        md: "- `theme.listStyles`, `tableStyles`, `inputStyles`, `chartStyles`, `formStyles`, `modalStyles` and so on: the styles of each styled component.\n- `theme.pane(focused: true)`: a bordered box. The focused one also has another border shape, so it shows without colour. Call it in `view`.\n- `theme.paint(view)`: the theme's background and text colour for the whole terminal while the app runs. Use it with `withAltScreen()` only. It does nothing for `Theme.auto`.\n- `Theme.builtIn`: all eight, for a switcher.",
      },
      { type: "heading", text: "Switch while the app runs" },
      {
        type: "prose",
        md: "Give each component its new styles: `list.withStyles(next.listStyles)`. It keeps the cursor and the rest of the component's state. An open modal keeps its content's styles until you open it again. `TextInputModel`, `TextAreaModel` and `TableModel` have `copyWith(styles: ...)`. Dialogs, palettes and status bars get their styles when you make them.",
      },
      { type: "heading", text: "In a pipe and in a small terminal" },
      {
        type: "prose",
        md: "Plain text has no colours, so a theme changes nothing in a pipe. With `NO_COLOR`, the focused pane still shows by the shape of its border. A theme has no sizes: your layout decides what a small window shows.",
      },
      { type: "heading", text: "Limits" },
      {
        type: "prose",
        md: "- `Theme.auto` learns the background after the first frame. In a terminal that does not answer, `COLORFGBG` decides, and without it the background counts as dark.\n- A program asks once. To notice a later change, return `requestBackgroundColor` from `update`, for example on `FocusMsg`, but not while another theme is painted.\n- Themes do not set the colours of markdown yet. It follows light and dark on its own.\n- Nord, Dracula and Catppuccin Mocha keep their known colours, except for muted text in Nord. Some of them have a low contrast, such as muted text in Dracula.\n- The file picker has no styles. It uses the terminal's text colour.",
      },
    ],
    related: ["styling", "colors-and-gradients", "colour-and-terminals"],
  },
  {
    slug: "colors-and-gradients",
    name: "Colors & gradients",
    category: "guides",
    order: 6,
    tagline: "True-color text, per-character gradients and background detection.",
    description:
      "dart_tui speaks 24-bit true color. Paint per-character gradients across any number of stops, fill gradient backgrounds, and branch your palette on the terminal's detected background.",
    gif: "gradient.gif",
    blocks: [
      { type: "heading", text: "Gradient text & backgrounds" },
      {
        type: "code",
        lang: "dart",
        code: `// Per-character true-color gradient across any number of colors
final rainbow = gradientText('dart_tui', [
  const RgbColor(203, 166, 247), // mauve
  const RgbColor(116, 199, 236), // sky
  const RgbColor(166, 227, 161), // green
]);

// Gradient background fill
final banner = gradientBackground('  Welcome!  ', [
  const RgbColor(30, 30, 46),
  const RgbColor(49, 50, 68),
], foreground: const Style(foregroundRgb: RgbColor(205, 214, 244)));`,
      },
      { type: "heading", text: "Light / dark background detection" },
      {
        type: "prose",
        md: "`Program` sends an OSC 11 query at startup; the reply arrives automatically as `BackgroundColorMsg` in your `update()`. Branch your styles with `isDarkRgb()`:",
      },
      {
        type: "code",
        lang: "dart",
        code: `case BackgroundColorMsg(:final rgb):
  final dark = isDarkRgb(rgb);
  return (MyModel(darkTheme: dark), null);`,
      },
      {
        type: "callout",
        variant: "note",
        md: "`CompleteColor` lets you specify one color per profile (true-color / 256 / ANSI) so output degrades gracefully on limited terminals. Without it, an RGB color becomes the nearest one the terminal has. With 16 colors, some strong colors become grey: set `ansi` where the hue matters. `Style.foregroundComplete`, `Style.backgroundComplete` and `Style.borderForegroundComplete` take one.",
      },
    ],
    related: ["styling", "text-and-layout", "colour-and-terminals"],
  },
  {
    slug: "colour-and-terminals",
    name: "Colour and terminals",
    category: "guides",
    order: 6.5,
    tagline: "Detect the colour profile and the light or dark background.",
    description:
      "A `Program` finds out how many colours the terminal supports and whether its background is light or dark. Every `Style` follows both, with no code in your model.",
    gif: "color_profile.gif",
    blocks: [
      { type: "heading", text: "What the Program does" },
      {
        type: "prose",
        md: "When a `Program` writes to the real stdout, it calls `detectColorProfile()` at startup and sets `Style.defaultProfile` for the run. Each `Style` without its own `profile` uses that value, so RGB colours step down to 256 colours, to 16 colours, or to no colour. This includes border, margin and underline colours, and `gradientText` / `gradientBackground`. Bold, italic and underline stay. Your model also gets the value as `ColorProfileMsg`. When the run ends, the previous value comes back, also when `update` throws or SIGTERM stops the program.",
      },
      { type: "heading", text: "Detection rules" },
      {
        type: "prose",
        md: "The first rule that matches wins. The rules follow [charmbracelet/colorprofile](https://github.com/charmbracelet/colorprofile), plus `FORCE_COLOR` and `TERM_PROGRAM`.",
      },
      {
        type: "table",
        headers: ["Environment", "Profile"],
        rows: [
          ["`FORCE_COLOR=1` (or any non-zero value)", "at least `ansi`, also when output is not a terminal"],
          ["`FORCE_COLOR=2` / `FORCE_COLOR=3`", "at least `ansi256` / `trueColor`"],
          ["`NO_COLOR` set to any non-empty value", "`noColor`"],
          ["`CLICOLOR_FORCE` (same levels as `FORCE_COLOR`)", "forces colour, but `NO_COLOR` wins"],
          ["Output is not a terminal, or `TERM=dumb`", "`noColor`"],
          ["`COLORTERM=truecolor` or `24bit`", "`trueColor`"],
          ["kitty, Ghostty, WezTerm, Alacritty, iTerm2, VS Code, Windows Terminal (`WT_SESSION`)", "`trueColor`"],
          ["`TERM` ending in `256color`, tmux, screen, Apple Terminal", "`ansi256`"],
          ["Windows console without `TERM` and `COLORTERM`", "`trueColor` from Windows 10 build 14931, `ansi256` from 10586"],
          ["Anything else", "`ansi`"],
        ],
      },
      {
        type: "callout",
        variant: "note",
        md: "`FORCE_COLOR` sets a minimum. `FORCE_COLOR=1` in a true-colour terminal still gives `trueColor`. `FORCE_COLOR=0` and `false` do not force anything.",
      },
      { type: "heading", text: "Light and dark backgrounds" },
      {
        type: "prose",
        md: "`AdaptiveColor` picks its `light` or `dark` value. It uses the style's own background when the style has one. If not, it uses `Style.hasDarkBackground`. That value starts from `COLORFGBG` (for example `15;0` is dark) and is otherwise dark. The `Program` asks the terminal for its background colour at startup (OSC 11, `\\x1b]11;?\\x07`). When the reply arrives as `BackgroundColorMsg`, the `Program` updates `Style.hasDarkBackground` before your `update` sees the message, so the next frame uses the correct variant.",
      },
      {
        type: "code",
        lang: "dart",
        code: `const accent = Style(
  adaptiveForeground: AdaptiveColor(
    light: RgbColor(30, 30, 160), // navy on a light terminal
    dark: RgbColor(255, 220, 120), // gold on a dark terminal
  ),
);`,
      },
      { type: "heading", text: "Override the profile" },
      {
        type: "prose",
        md: "Pin a profile for the whole run with `withColorProfile`, or for one style with `Style(profile: ...)`. A style's own profile always wins.",
      },
      {
        type: "code",
        lang: "dart",
        code: `await Program(options: [
  withColorProfile(ColorProfile.ansi256),
]).run(MyModel());

final plain = Style(profile: ColorProfile.noColor).bold();`,
      },
      {
        type: "prose",
        md: "Outside a `Program`, styles use `trueColor`, or `noColor` when `NO_COLOR` is set. A script that prints styled text can opt in to detection:",
      },
      {
        type: "code",
        lang: "dart",
        code: `Style.defaultProfile = detectColorProfile();
print(const Style().foregroundColorRgb(107, 80, 255).render('Hello'));`,
      },
      { type: "heading", text: "Pin a profile in tests" },
      {
        type: "prose",
        md: "A `Program` that writes to a custom sink (`withOutput`) does not detect anything. It uses `trueColor`, so golden frames do not change with the machine that runs them. To test another profile, add `withColorProfile`. To test detection itself, call `detectColorProfile` with an explicit environment:",
      },
      {
        type: "code",
        lang: "dart",
        code: `expect(
  detectColorProfile(
    environment: {'TERM': 'xterm-256color'},
    isTerminal: true,
  ),
  ColorProfile.ansi256,
);

await Program(options: [
  withOutput(sink),
  withColorProfile(ColorProfile.noColor),
]).run(MyModel());`,
      },
      {
        type: "callout",
        variant: "note",
        md: "`Style.defaultProfile` and `Style.hasDarkBackground` are shared by the whole isolate. A test that sets them must restore them, for example in `addTearDown`. Programs that overlap in one isolate share them too.",
      },
    ],
    related: ["colors-and-gradients", "styling", "program-options"],
  },
  {
    slug: "plain-mode",
    name: "Plain mode: CI, pipes, screen readers and agents",
    category: "guides",
    order: 6.6,
    tagline: "Line questions and plain text, with no escape codes.",
    description:
      "In plain mode the one-shot helpers and `Form.run` ask plain line questions and write no escape codes. Use it for pipes, CI, screen readers and AI agents.",
    gif: "plain_mode.gif",
    blocks: [
      { type: "heading", text: "What plain mode does" },
      {
        type: "prose",
        md: "In plain mode, `promptSelect`, `promptConfirm`, `promptInput`, `filter`, `spin`, `pager` and `Form.run` do not draw a terminal UI. They write a question, read one line, and go on. They write no escape codes at all. The output is plain text that a log, a screen reader or an AI agent can read.",
      },
      { type: "heading", text: "When it turns on" },
      {
        type: "prose",
        md: "The first rule that matches wins.",
      },
      {
        type: "table",
        headers: ["Rule", "Result"],
        rows: [
          ["`withPlainMode()`", "plain mode on"],
          ["`withPlainMode(false)`", "plain mode off, over everything else"],
          ["`DART_TUI_ACCESSIBLE` or `ACCESSIBLE` set to a true value (for example `1`)", "plain mode on"],
          ["The helper uses the real stdin and stdout, and either is not a terminal", "plain mode on"],
          ["The helper uses the real stdin and stdout, and `TERM=dumb`", "plain mode on"],
          ["The helper has `withInput` or `withOutput`", "terminal UI, unless you force plain mode"],
        ],
      },
      {
        type: "callout",
        variant: "note",
        md: "`0`, `false` and an empty value do not count as true. The environment comes from `withEnvironment`, or from the process environment. The `TERM=dumb` rule is the same rule that colour detection uses. Existing tests that pass `withInput` or `withOutput` do not change.",
      },
      { type: "heading", text: "What each helper writes" },
      {
        type: "table",
        headers: ["Helper", "Output and input"],
        rows: [
          ["`promptSelect`, `filter`", "The title, then `1. a`, `2. b` ... lines, then `Enter a number: `. A wrong answer prints `Enter a number from 1 to N.` and asks again. `filter` also takes text that matches exactly one option."],
          ["`promptConfirm`", "`Ship? (y/N) `. The capital letter is the default, no. Empty input takes it. `y`, `yes`, `n` and `no` work."],
          ["`promptInput`", "The label, then one line. Empty input gives an empty string."],
          ["`spin`", "`Working…` at the start, then `✓ Working` or `✗ Working: <error>`. It returns the value or throws again."],
          ["`pager`", "The content, as it is."],
        ],
      },
      { type: "heading", text: "Forms" },
      {
        type: "prose",
        md: "`Form.run` shows group titles as headings and notes as text. It skips hidden fields. Input fields show `Name [default]: ` or `Name (placeholder): `. Select fields show numbered options and `Enter a number [2]: `, and empty input keeps the current choice. Multi-select fields take numbers with commas, and empty input keeps the defaults. Confirm fields show `Title (Y/n) ` or `Title (y/N) ` based on the current value; empty input keeps that value. A failed validator prints `✗ message` and asks again. Dynamic titles and options follow the answers so far. A multi-line text field takes one line. A file field takes a path. A password input does not echo on a terminal. The values are the same as the terminal form gives for the same answers.",
      },
      { type: "heading", text: "Pipe the answers" },
      {
        type: "prose",
        md: "When the input is not a terminal, the helper writes each answer to the output. A log then reads like a transcript.",
      },
      {
        type: "code",
        lang: "bash",
        code: `printf '2\\ny\\nAda\\n' | dart run example/prompts_chain.dart

# stdout is a pipe: the form is plain, and you type the answers
dart run example/form.dart | cat`,
      },
      {
        type: "prose",
        md: "The questions go to stdout, like the result of your program. In `name=$(dart run bin/app.dart)`, the variable then holds both. If another program reads your output, take the answers from flags and ask nothing, or write the result to a file that the user names.",
      },
      { type: "heading", text: "Force it on or off" },
      {
        type: "code",
        lang: "dart",
        code: `final pick = await promptSelect(
  ['apple', 'banana'],
  title: 'Pick one',
  options: [withPlainMode()], // withPlainMode(false) keeps the terminal UI
);`,
      },
      {
        type: "prose",
        md: "Or set the variable for the whole process: `DART_TUI_ACCESSIBLE=1 dart run app.dart`.",
      },
      {
        type: "callout",
        variant: "warn",
        md: "The end of the input cancels. A prompt helper returns `null`, like `Esc`. `Form.run` returns `null` in plain mode, which is also what `</dev/null`, or `NUL` on Windows, gives in a terminal. Check for `null` in scripts. Outside plain mode, a form goes on waiting, for example when you gave it an input stream of your own and that closes.",
      },
      { type: "heading", text: "Custom programs" },
      {
        type: "prose",
        md: "A custom `Program` is in plain mode when you pass `withPlainMode()`, or when it uses the default stdin and its real stdout is not a terminal. It then writes no cursor, erase or query codes while it runs. It prints `println` lines as plain text at once. On exit it writes the final frame once, as plain text. Input is read as usual.",
      },
      {
        type: "prose",
        md: "Plain prompts read through the same stdin owner as `Program`. A plain prompt and a full `Program` can run one after the other in one process. Input that the first reader did not use goes to the next reader.",
      },
      { type: "heading", text: "Ask a Logger" },
      {
        type: "prose",
        md: "Use `logger.isPlain` when your app has both a full-screen view and a line-by-line path. It follows the same rule as the logger's prompts: `--plain`, `ACCESSIBLE` or `DART_TUI_ACCESSIBLE`, a pipe instead of a terminal, or `TERM=dumb`. A logger with its own `stdin` or `stdout` is plain only by the first two.",
      },
      {
        type: "code",
        lang: "dart",
        code: `if (logger.isPlain) {
  await askLineByLine(logger);
} else {
  await Program(options: [withAltScreen()]).run(PickerModel());
}`,
      },
      { type: "heading", text: "Hidden answers" },
      {
        type: "prose",
        md: "`promptInput(label, hidden: true)` turns the terminal's echo off while you type. On macOS and Linux the echo comes back after Ctrl+C, Ctrl+Z, SIGTERM, SIGHUP and an uncaught error. After `fg` the prompt asks again. The echo can still stay off after SIGKILL, SIGQUIT, a crash of the Dart VM, or when your app calls `exit()` during the prompt. Keys typed in the first 0.1 second after `fg` are shown.",
      },
      {
        type: "prose",
        md: "On Windows, pressing Ctrl+C in a hidden prompt in plain mode ends the app with the console's echo off. cmd.exe, Windows PowerShell, PowerShell 7 and Git Bash (with `MSYS=enable_pcon`) turn it back on. A program that starts your app, keeps running after Ctrl+C and reads a line itself has to turn it on again.",
      },
      { type: "heading", text: "Test plain mode" },
      {
        type: "code",
        lang: "dart",
        code: `final choice = await promptSelect(
  ['a', 'b'],
  options: [
    withPlainMode(),
    withInput(Stream.value(utf8.encode('2\\n'))),
    withOutput(sink),
  ],
);
expect(choice, 'b');`,
      },
    ],
    related: ["colour-and-terminals", "program-options", "examples"],
  },
  {
    slug: "testing",
    name: "Testing your app",
    category: "guides",
    order: 6.7,
    tagline: "Press keys, read the screen, compare with golden files.",
    description:
      "`package:dart_tui/testing.dart` runs your model in a real `Program`, headless, so a test can press keys, wait for the screen and compare it with a golden file. It is the dart_tui answer to Bubble Tea's teatest and Textual's snapshot tests.",
    gif: "testing.gif",
    blocks: [
      { type: "heading", text: "What the tester does" },
      {
        type: "prose",
        md: "`TuiTester(model)` runs the real `Program`, so commands, batches, sequences and quitting behave as they do in your app. Each program gets a fixed size (80x24 by default, also sent as the first `WindowSizeMsg`), an empty environment, plain mode off, no renderer and no stdin. The colour profile is pinned to `noColor` (pass `profile: ColorProfile.trueColor` for colour), and `Style.defaultProfile` and `Style.hasDarkBackground` are restored when the run ends, also when your model throws.",
      },
      {
        type: "prose",
        md: "The library imports no test framework. It returns plain values and throws `TuiTestFailure`, so it works with `package:test` or any other runner. It is not exported from `dart_tui.dart`.",
      },
      { type: "heading", text: "Test a counter" },
      {
        type: "code",
        lang: "dart",
        code: `import 'package:dart_tui/dart_tui.dart';
import 'package:dart_tui/testing.dart';
import 'package:test/test.dart';

final class CounterModel extends Model {
  CounterModel([this.count = 0]);
  final int count;

  @override
  (Model, Cmd?) update(Msg msg) => switch (msg) {
        KeyMsg(key: 'up') => (CounterModel(count + 1), null),
        KeyMsg(key: 'q') => (this, () => quit()),
        _ => (this, null),
      };

  @override
  View view() => newView('Count: $count');
}

void main() {
  test('up counts, q quits', () async {
    final t = TuiTester(CounterModel());
    addTearDown(t.dispose);

    await t.press('up');
    await t.press('up');
    expect(t.screen, 'Count: 2');

    await t.press('q');
    final result = await t.done();
    expect((result.model! as CounterModel).count, 2);
  });
}`,
      },
      {
        type: "table",
        headers: ["Call", "What it does"],
        rows: [
          ["`press('enter')`", "One key by its keystroke name: `ctrl+c`, `shift+tab`, `alt+left`, `pgdown`, `f5`, `space`, `a`. It goes through the real input decoder, so your model gets the same `KeyPressMsg` as from a keyboard."],
          ["`type('héllo👋')`", "One key per Unicode scalar, as a terminal sends text."],
          ["`paste(text)`", "A bracketed paste: `PasteStartMsg`, `PasteMsg`, `PasteEndMsg`."],
          ["`send(msg)`, `resize(w, h)`", "Any message, or a `WindowSizeMsg`."],
          ["`screen`, `styledScreen`, `model`", "The current view as plain text (escape codes removed, trailing spaces trimmed), with its escape codes, and the current model."],
          ["`waitFor(test, timeout:)`", "Waits until `test(screen)` is true (default 2 s). On timeout it throws with the last screen."],
          ["`quit()`, `done()`", "End the run (or wait for it to end) and return the final model, screen and outcome."],
        ],
      },
      {
        type: "callout",
        variant: "note",
        md: "Each input call completes once the program has handled the message, so `screen` is current right after `await t.press(...)`. Commands still run asynchronously: use `waitFor` for what they send back.",
      },
      {
        type: "callout",
        variant: "note",
        md: "`t.screen` has no escape codes. A `CaptureSink` can have them: text that your app styles itself keeps its codes, because a `Style` does not know where the text goes. Compare `stripAnsi(out.text)`. `stripAnsi` is in `package:dart_tui/dart_tui.dart`.",
      },
      { type: "heading", text: "Test a form or a prompt" },
      {
        type: "prose",
        md: "A `Form` is a model, so `TuiTester(form)` works and `(await t.done()).outcome` is its `FormValues`. For code that makes its own `Program`, such as `promptSelect`, `filter` or `Form.run`, use `TuiTester.run`: it drives programs constructed inside the body, and `(await t.done()).value` is what the body returns. Construct the `Program` inside the body rather than reusing one created earlier.",
      },
      {
        type: "code",
        lang: "dart",
        code: `test('the signup form', () async {
  final t = TuiTester(Form([
    Group([
      Field.input(key: 'name', title: 'Name'),
      Field.confirm(key: 'ok', title: 'Subscribe?', initial: true),
    ]),
  ]));
  addTearDown(t.dispose);

  await t.type('Ada');
  await t.press('tab');
  expectScreen(t.screen, 'test/goldens/signup.txt');
  await t.press('enter');

  final values = (await t.done()).outcome as FormValues;
  expect(values.get<String>('name'), 'Ada');
});

test('promptSelect', () async {
  final t = TuiTester.run(() => promptSelect(['a', 'b', 'c']));
  addTearDown(t.dispose);
  await t.press('down');
  await t.press('enter');
  expect((await t.done()).value, 'b');
});`,
      },
      { type: "heading", text: "Golden files" },
      {
        type: "prose",
        md: "`expectScreen(t.screen, 'test/goldens/name.txt')` compares the screen with a file. A missing file throws a `TuiTestFailure` that names the path. A different file throws one that names the first differing line, with the expected and actual text. Pass `t.styledScreen` to keep the colours in the golden.",
      },
      {
        type: "code",
        lang: "text",
        code: `TuiTestFailure: screen does not match golden file example/test/goldens/simple_start.txt
first difference at line 3 (expected 3 lines, got 3):
  expected: "Press q to quit."
  actual:   "Press q to stop."
Run with DART_TUI_UPDATE_GOLDENS=1 to accept the new screen.`,
      },
      { type: "heading", text: "Update golden files" },
      {
        type: "prose",
        md: "When a screen changes on purpose, write the new files, read the diff and commit them:",
      },
      {
        type: "code",
        lang: "bash",
        code: `DART_TUI_UPDATE_GOLDENS=1 dart test
git diff test/goldens`,
      },
      { type: "heading", text: "Timers and spinners" },
      {
        type: "callout",
        variant: "warn",
        md: "There is no fake clock. Ticks and `tick()` commands run in real time. Give the program a short `withTickInterval` through `options`, and wait for the screen to change with `waitFor`.",
      },
      {
        type: "code",
        lang: "dart",
        code: `final t = TuiTester(SpinnerApp(),
    options: [withTickInterval(const Duration(milliseconds: 5))]);
final first = t.screen;
await t.waitFor((screen) => screen != first);`,
      },
      { type: "heading", text: "Run it in CI" },
      {
        type: "prose",
        md: "The tester needs no terminal, so a plain `dart test` step is enough. Goldens are compared with `\\n` line endings, so a Windows checkout with CRLF still matches. A missing golden fails unless updates are enabled. Keep `DART_TUI_UPDATE_GOLDENS` unset in CI, or pass `update: false` to prevent writes.",
      },
      {
        type: "code",
        lang: "yaml",
        code: `- uses: dart-lang/setup-dart@v1
- run: dart pub get
- run: dart test`,
      },
      {
        type: "callout",
        variant: "note",
        md: "`Style` defaults are process-wide, so run one tester at a time in an isolate (the default within one test file) and always `addTearDown(t.dispose)`. `CaptureSink` is an in-memory `IOSink` for tests that pass `withOutput`.",
      },
    ],
    related: ["plain-mode", "program-options", "examples"],
  },
  {
    slug: "migrating-from-mason-logger",
    name: "Migrating from mason_logger, interact or prompts",
    category: "guides",
    order: 6.8,
    tagline: "Switch a Dart CLI to dart_tui with an import change and `await`.",
    description:
      "`package:dart_tui/cli.dart` has a `Logger` shaped like mason_logger's. This guide maps each call of mason_logger, interact and prompts to its dart_tui equivalent, lists every difference, and says where there is no equivalent.",
    gif: "cli_logger.gif",
    blocks: [
      {
        type: "prose",
        md: "Not sure yet that you want to move? [Choosing a Dart terminal package](/guides/choosing-a-dart-terminal-package) says when mason_logger or another package is the better choice.",
      },
      { type: "heading", text: "The short version" },
      {
        type: "prose",
        md: "`package:dart_tui/cli.dart` exports `Logger`, `Level`, `Progress` and `ProgressOptions`. They are shaped like the ones in mason_logger 0.3.6. For most CLIs you change the import and then either add `await` before each prompt, or rename it to its `Sync` twin (`promptSync`, `confirmSync`, `chooseOneSync`) and keep the code synchronous. The library is not exported from `dart_tui.dart`, so a plain `import 'package:dart_tui/dart_tui.dart'` does not add these names.",
      },
      {
        type: "code",
        lang: "diff",
        code: `-import 'package:mason_logger/mason_logger.dart';
+import 'package:dart_tui/cli.dart';

 final logger = Logger();
-final name = logger.prompt('Project name?', defaultValue: 'my_app');
+final name = await logger.prompt('Project name?', defaultValue: 'my_app');
+// Or stay synchronous: logger.promptSync('Project name?', defaultValue: 'my_app')`,
      },
      {
        type: "prose",
        md: "Add the package with `dart pub add dart_tui`. On a terminal, prompts are a small TUI. In pipes, CI and with `ACCESSIBLE=1`, they ask plain numbered line questions.",
      },
      { type: "heading", text: "From mason_logger" },
      {
        type: "table",
        headers: ["mason_logger", "dart_tui", "Note"],
        rows: [
          ["`Logger()`, `logger.level = Level.verbose`", "Same", "`Level` has the same values."],
          ["`info`, `detail`, `success`, `write`", "Same", "They write to stdout."],
          ["`warn(msg, tag: 'WARN')`, `err`, `alert`", "Same", "They write to stderr. `warn` writes `[WARN] msg`."],
          ["`delayed(msg)`, `flush()`", "Same", ""],
          ["`info(msg, style: (m) => ...)`", "Same", "`style` is `String? Function(String?)`. Use dart_tui `Style` inside it."],
          ["`progress(msg)`, `update`, `complete`, `fail`, `cancel`", "Same", "See difference 5."],
          ["`ProgressOptions(animation: ProgressAnimation(frames: f, interval: i))`", "`ProgressOptions(animation: Spinner(f, i))`", "Any `Spinner` preset works, for example `Spinner.dot`."],
          ["`logger.prompt(msg, defaultValue:, hidden:)`", "`logger.promptSync(...)` (or `await logger.prompt(...)`)", "`promptSync` is a rename with no `await`. Same parameters and return type as mason_logger. `prompt` returns a `Future<String>`."],
          ["`logger.promptAny(msg, separator:)`", "`logger.promptAnySync(...)` (or `await logger.promptAny(...)`)", "`promptAnySync` is a rename with no `await`. Same parameters and return type as mason_logger. `promptAny` returns a `Future<List<String>>`."],
          ["`logger.confirm(msg, defaultValue:)`", "`logger.confirmSync(...)` (or `await logger.confirm(...)`)", "`confirmSync` is a rename with no `await`. Same parameters and return type as mason_logger. `confirm` returns a `Future<bool>`."],
          ["`logger.chooseOne(msg, choices:, defaultValue:, display:)`", "`logger.chooseOneSync(...)` (or `await logger.chooseOne(...)`)", "`chooseOneSync` is a rename with no `await`. Same parameters and return type as mason_logger. `chooseOne` returns a `Future<T>`."],
          ["`logger.chooseAny(msg, choices:, defaultValues:, display:)`", "`logger.chooseAnySync(...)` (or `await logger.chooseAny(...)`)", "`chooseAnySync` is a rename with no `await`. Same parameters and return type as mason_logger. `chooseAny` returns a `Future<List<T>>`."],
          ["`Logger(theme: LogTheme(...))`", "No equivalent", "Pass `style:` per call, or colour the text with dart_tui `Style`."],
          ["`lightCyan.wrap('x')`, `styleBold.wrap('x')`, `link(uri: ...)`", "No equivalent", "mason's ansi helpers are not copied. Use `Style(foreground256: 14, isBold: true).render('x')`."],
        ],
      },
      { type: "heading", text: "What stays the same" },
      {
        type: "prose",
        md: "The `Level` enum has the same values. `info`, `detail`, `success` and `write` go to stdout. `warn`, `err` and `alert` go to stderr. `warn` writes `[WARN] msg`, and `tag: ''` writes the message alone. `delayed` and `flush` work the same. A finished progress shows the elapsed time as `(42ms)` below 100 ms and `(1.2s)` above. An answered prompt collapses to one line: `message answer`.",
      },
      { type: "heading", text: "Differences from mason_logger" },
      {
        type: "prose",
        md: "These are on purpose. Each one is checked against the mason_logger source.",
      },
      {
        type: "table",
        headers: ["#", "Topic", "mason_logger", "dart_tui"],
        rows: [
          ["1", "Prompts", "Synchronous.", "Async: they return a `Future`, so write `await logger.prompt(...)`. The sync twins `promptSync`, `promptAnySync`, `confirmSync`, `chooseOneSync` and `chooseAnySync` have the same parameters and return types as mason_logger, so migrating is a rename. They only read the process stdin: a `Logger` built with a custom `stdin:` stream throws `StateError` from them. They throw `StateError` too while a `Program` or an async prompt is reading stdin."],
          ["2", "Cancel and end of input", "Ctrl+C exits with code 130. Esc does nothing. On end of input, only `prompt` and `confirm` return the default. `chooseOne`, `chooseAny` and `promptAny` throw `NoTerminalAttachedError` without a terminal.", "In the TUI, Esc or Ctrl+C exits the process with code 130. In plain mode, when input ends (for example `cli < /dev/null`), every prompt returns its default: `prompt` returns `defaultValue` or `''`, `confirm` returns `defaultValue`, `chooseOne` returns `defaultValue` or the first choice, `chooseAny` returns `defaultValues` or `[]`, `promptAny` returns `[]`. dart_tui never throws `NoTerminalAttachedError`. Without a terminal (pipes, CI, `ACCESSIBLE=1`), prompts ask plain numbered line questions."],
          ["3", "Theme and ansi helpers", "`LogTheme`, `theme:`, `lightCyan.wrap`, `styleBold`, `link`.", "None of them. The per-call `style:` stays. Use dart_tui `Style` for colours."],
          ["4", "Progress animation", "`ProgressAnimation(frames:, interval:)`.", "`ProgressOptions.animation` is a `Spinner(frames, interval)`. The default frames, interval and trailing text (`...`) are the same as mason's."],
          ["5", "Progress output", "Waits one interval before the first frame. Turns line wrap off (`\\x1b[?7l`). Without a terminal it writes the frame with no newline, then `\\r✓ ...`.", "Draws at once. Never turns line wrap off: it cuts the message to the width instead. Never hides the cursor, reads stdin, enters raw mode or installs signal handlers, so Ctrl+C stops the CLI as usual and the terminal stays intact. A `Logger` write during a progress clears the line, prints, then draws the progress again. Without a terminal it writes one start line (`message...`) and one end line (`✓ message (0.9s)`)."],
          ["6", "confirm", "Also accepts `yea`, `yeah`, `yep`, `yup` and `nope`. An unknown answer returns the default.", "TUI keys: `y`, `n`, Enter (the default). Plain mode accepts `y`, `yes`, `n` and `no`, and asks again on anything else."],
          ["7", "promptAny", "Inserts `<separator> ` as you type.", "Only splits the answer on the separator. Items are trimmed and empty ones are dropped."],
          ["8", "chooseOne and chooseAny", "", "Empty `choices` in `chooseOne` throws `ArgumentError`. Space does not confirm. `chooseAny` returns the picks in list order, not in the order you toggled them. The `a` key toggles all."],
          ["9", "Hidden prompt", "Shows nothing while you type.", "Shows `•` for each character while you type. The answered line shows `******`, as in mason."],
          ["10", "Colour", "mason's own checks.", "Follows dart_tui's `detectColorProfile`: `NO_COLOR`, `FORCE_COLOR`, `CLICOLOR_FORCE`, `TERM=dumb` and pipes. With no colour and no terminal, the output has no escape codes at all."],
          ["11", "Test parameters", "None.", "The constructor also takes `stdout`, `stderr` (an `IOSink`), `stdin` (a `Stream<List<int>>`), `environment` and `exit`. The defaults are the real ones."],
        ],
      },
      {
        type: "callout",
        variant: "warn",
        md: "A custom `stdin` is listened to once per prompt. To answer several prompts from one stream, pass a broadcast stream.",
      },
      { type: "heading", text: "Show colour with Style" },
      {
        type: "prose",
        md: "mason's `lightCyan.wrap(...)` becomes a dart_tui `Style`. The per-call `style:` parameter keeps its shape.",
      },
      {
        type: "code",
        lang: "dart",
        code: `import 'package:dart_tui/cli.dart';
import 'package:dart_tui/dart_tui.dart' show Style;

const accent = Style(foreground256: 14, isBold: true);

logger.info('Ready', style: (m) => accent.render(m ?? ''));`,
      },
      { type: "heading", text: "A full flow" },
      {
        type: "prose",
        md: "This is the create-project flow from `example/cli_logger.dart`. On a terminal each prompt is a TUI. Piped through `cat`, the same code asks numbered questions and the progress writes two lines.",
      },
      {
        type: "code",
        lang: "dart",
        code: `import 'package:dart_tui/cli.dart';

Future<void> main() async {
  final logger = Logger();
  final name = await logger.prompt('Project name?', defaultValue: 'my_app');
  final template = await logger.chooseOne(
    'Template?',
    choices: const ['cli', 'server', 'package'],
    defaultValue: 'cli',
  );
  final features = await logger.chooseAny(
    'Features?',
    choices: const ['tests', 'lints', 'ci', 'docker'],
    defaultValues: const ['tests', 'lints'],
  );
  if (!await logger.confirm('Create $name?', defaultValue: true)) {
    logger.warn('Cancelled.');
    return;
  }
  final files = logger.progress('Writing $template files');
  // ... do the work ...
  files.complete('Wrote \${3 + features.length} files');
  logger.success('Created $name.');
}`,
      },
      { type: "heading", text: "From interact 2.2.0" },
      {
        type: "prose",
        md: "interact components are objects with a synchronous `interact()` method. dart_tui has one-shot functions that return a `Future`. They return `null` when the user cancels with Esc or Ctrl+C. They do not exit the process. (`Logger` exits with code 130 instead.) If your code is synchronous, use the sync twins (`promptInputSync`, `promptConfirmSync`, `promptSelectSync`, `promptMultiSelectSync`) and keep the call chain as it is. See [Sync prompts](/blocks/prompts).",
      },
      {
        type: "code",
        lang: "dart",
        code: `import 'package:dart_tui/dart_tui.dart';

// A fvm-style helper that wrapped Confirm(...).interact().
bool confirm(String prompt, {bool defaultValue = false}) =>
    promptConfirmSync(prompt, defaultValue: defaultValue) ?? defaultValue;

// Select(...).interact() returned an index.
int select(String prompt, List<String> options) {
  final answer = promptSelectSync(options, title: prompt);
  return answer == null ? -1 : options.indexOf(answer);
}`,
      },
      {
        type: "table",
        headers: ["interact", "dart_tui", "Note"],
        rows: [
          ["`Input(prompt:, defaultValue:).interact()`", "`await promptInput(prompt, defaultValue: ...)`", "Empty input returns `defaultValue`."],
          ["`Input(initialText:)`", "No equivalent", "`promptInput` starts empty."],
          ["`Input(validator:)` with `ValidationError`", "No equivalent in `promptInput`", "Ask again in a loop, or use `Field.input(validate:)` in a `Form`."],
          ["`Confirm(prompt:, defaultValue:).interact()`", "`await promptConfirm(prompt, defaultValue: ...)`, or `promptConfirmSync(...)` with no `await`", "`defaultValue` is `false` unless set. There is no \"no default\" mode, so Enter always answers."],
          ["`Confirm(waitForNewLine:)`", "No equivalent", "In the TUI, `y` and `n` answer at once."],
          ["`Select(prompt:, options:, initialIndex:).interact()`", "`await promptSelect(options, title: prompt, initial: index)`", "interact returns the index. `promptSelect` returns the chosen string: use `options.indexOf(answer)` if you need the index. An empty list returns `null`."],
          ["`MultiSelect(prompt:, options:, defaults:).interact()`", "`await promptMultiSelect(options, title: prompt, initial: {0, 2})`", "`defaults` is a `List<bool>`. `initial` is a `Set<int>` of indexes. The result is a list of strings in list order, not indexes."],
          ["`Password(prompt:).interact()`", "`await promptInput(prompt, hidden: true)`", "Shows `•` for each character."],
          ["`Password(confirmation: true)`", "No equivalent", "Call `promptInput(hidden: true)` twice and compare the answers."],
          ["`Sort(prompt:, options:)`", "No equivalent", "dart_tui has no one-shot sort prompt."],
          ["`Spinner(icon:).interact()` and `state.done()`", "`await spin(task, label: ...)`, or `logger.progress(...)`", "`spin` takes a `Future` and stops by itself when it ends. `Logger.progress` stops with `complete`, `fail` or `cancel`."],
          ["`Progress(length:).interact()` with `increase`", "No one-shot equivalent", "`Logger.progress` is a spinner with a message, not a bar. For a bar, use the `ProgressModel` component inside a `Program`."],
          ["`MultiSpinner`, `MultiProgress`", "No equivalent", "`Logger` keeps one progress at a time: a new one takes over the line."],
          ["`Theme`, `Theme.colorfulTheme`", "No equivalent", "Colour your text with dart_tui `Style`."],
        ],
      },
      { type: "heading", text: "From prompts 2.0.0" },
      {
        type: "prose",
        md: "The `prompts` package reads lines from stdin with `readLineSync`. Its functions are synchronous. If your code wraps them in helpers, such as melos does, keep the helpers synchronous and change only their bodies to the sync functions of dart_tui. No caller needs `async`. See [Sync prompts](/blocks/prompts) for what they can and cannot do.",
      },
      {
        type: "code",
        lang: "dart",
        code: `import 'package:dart_tui/dart_tui.dart';

// A melos-style helper. Callers stay as they are.
bool promptBool(String message, {bool defaultsTo = false}) =>
    promptConfirmSync(message, defaultValue: defaultsTo) ?? defaultsTo;

String promptString(String message, {String? defaultsTo}) =>
    promptInputSync(message, defaultValue: defaultsTo ?? '') ??
    defaultsTo ??
    '';`,
      },
      {
        type: "table",
        headers: ["prompts", "dart_tui", "Note"],
        rows: [
          ["`get(message, defaultsTo:)`", "`await promptInput(message, defaultValue: ...)`", "Or `await logger.prompt(...)`."],
          ["`get(conceal: true)`", "`await promptInput(message, hidden: true)`", ""],
          ["`get(validate:)`", "No equivalent in `promptInput`", "Ask again in a loop, or use `Field.input(validate:)` in a `Form`."],
          ["`get(allowMultiline: true)`", "No equivalent", "`promptInput` reads one line."],
          ["`get(chevron:, color:, inputColor:)`", "No equivalent", "dart_tui draws its own prompt. Colour follows the colour profile."],
          ["`getBool(message, defaultsTo:)`", "`await promptConfirm(message, defaultValue: ...)`, or `promptConfirmSync(...)` with no `await`", "dart_tui adds the `[y/N]` or `(y/N)` hint itself. There is no `appendYesNo`."],
          ["`getInt(message)`, `getDouble(message)`", "No equivalent", "Use `int.tryParse(await promptInput(...) ?? '')` and ask again if it is `null`."],
          ["`choose(message, options, defaultsTo:)`", "`await promptSelect(strings, title: message, initial: index)`", "For other types use `await logger.chooseOne(message, choices: options, defaultValue: ..., display: ...)`."],
          ["`choose(names:)`", "No equivalent", "The numbered list in plain mode uses numbers only."],
          ["`choose(interactive: false)`", "Plain mode", "Pass `withPlainMode()` in `options`. A `Logger` uses plain mode in pipes and CI."],
          ["`chooseShorthand(...)`", "No equivalent", "Use `promptSelect` or `filter`."],
        ],
      },
      { type: "heading", text: "Plain mode and CI" },
      {
        type: "prose",
        md: "You do not configure anything for CI. When stdin or stdout is not a terminal, when `TERM=dumb`, or when `ACCESSIBLE=1` (or `DART_TUI_ACCESSIBLE=1`) is set, prompts ask plain line questions and write no escape codes. The [plain mode](/guides/plain-mode) guide lists all the rules.",
      },
      {
        type: "code",
        lang: "bash",
        code: `printf 'demo\\n2\\n1,3\\ny\\n' | dart run example/cli_logger.dart   # answers from a pipe
dart run example/cli_logger.dart < /dev/null               # every prompt returns its default
ACCESSIBLE=1 dart run example/cli_logger.dart              # plain questions on a terminal`,
      },
      {
        type: "table",
        headers: ["Situation", "What happens"],
        rows: [
          ["Esc or Ctrl+C in the TUI", "The process exits with code 130."],
          ["Input ends in plain mode", "Every prompt returns its default. No exit, no error."],
          ["No terminal", "Numbered line questions. `NoTerminalAttachedError` is never thrown."],
          ["`NO_COLOR` set, or output is a pipe", "No colour. With no colour and no terminal, there are no escape codes at all."],
          ["`FORCE_COLOR` or `CLICOLOR_FORCE` set", "Colour is on."],
          ["`progress` without a terminal", "One start line (`message...`) and one end line (`✓ message (0.9s)`)."],
        ],
      },
      { type: "heading", text: "Test your CLI" },
      {
        type: "prose",
        md: "Pass `stdout` and `stderr` as `CaptureSink` objects from `package:dart_tui/testing.dart`, and read what the logger wrote with `.text`. To answer a prompt in the TUI, build the logger with fake output and run the call inside `TuiTester.run`. See the [testing](/guides/testing) guide for the tester.",
      },
      {
        type: "code",
        lang: "dart",
        code: `import 'dart:convert';

import 'package:dart_tui/cli.dart';
import 'package:dart_tui/testing.dart';
import 'package:test/test.dart';

void main() {
  test('writes to stdout and stderr', () {
    final out = CaptureSink(), err = CaptureSink();
    Logger(stdout: out, stderr: err, environment: const {})
      ..info('hello')
      ..warn('careful');
    expect(out.text, 'hello\\n');
    expect(err.text, '[WARN] careful\\n');
  });

  test('prompt in the TUI', () async {
    final logger = Logger(
      stdout: CaptureSink(),
      stderr: CaptureSink(),
      environment: const {},
    );
    final t = TuiTester.run(() => logger.prompt('Name?', defaultValue: 'app'));
    addTearDown(t.dispose);
    await t.type('demo');
    await t.press('enter');
    expect((await t.done()).value, 'demo');
  });

  test('plain mode reads answers from stdin', () async {
    final logger = Logger(
      stdout: CaptureSink(),
      stderr: CaptureSink(),
      stdin: Stream.value(utf8.encode('2\\n')),
      environment: const {'ACCESSIBLE': '1'},
    );
    expect(await logger.chooseOne('Pick', choices: ['a', 'b']), 'b');
  });
}`,
      },
      {
        type: "callout",
        variant: "note",
        md: "To test the cancel path, pass `exit: (code) => throw MyExit(code)` and expect the throw. The default `exit` ends the process.",
      },
      { type: "heading", text: "New one-shot options" },
      {
        type: "prose",
        md: "The `Logger` is built on the one-shot prompts, and they gained options you can use directly. `promptMultiSelect(choices, title:, initial:)` is new: Space or `x` toggles, `a` toggles all, Enter confirms, and it returns the checked strings in list order. `promptSelect` takes `initial:`, `promptConfirm` takes `defaultValue:`, and `promptInput` takes `hidden:` and `defaultValue:`.",
      },
    ],
    related: ["plain-mode", "testing", "colour-and-terminals"],
  },
  {
    slug: "cli-commands",
    name: "Build a CLI with commands",
    category: "guides",
    order: 6.85,
    tagline: "A command runner with styled help, a logger and standard flags.",
    description:
      "`CliRunner` and `CliCommand` in `package:dart_tui/cli.dart` replace `CommandRunner` and `Command` from args. This guide shows how to port an app, what the runner adds, how the help looks, which exit codes it uses, and how to test it.",
    gif: "cli_app.gif",
    blocks: [
      { type: "heading", text: "The short version" },
      {
        type: "prose",
        md: "`CliRunner<T>` extends args' `CommandRunner<T>`, and `CliCommand<T>` extends `Command<T>`. Rename the two classes and the app runs as before. You also get a `Logger` on every command, help in the layout of Cobra and gh, five global flags, and `runAndExit`, which prints errors and exits with a standard code. `package:dart_tui/cli.dart` also exports `UsageException` from args.",
      },
      {
        type: "code",
        lang: "dart",
        code: `import 'package:dart_tui/cli.dart';

Future<void> main(List<String> args) {
  final runner = CliRunner<int>('notes', 'Keep a short list of notes.',
      version: '1.0.0')
    ..addCommand(AddCommand());
  return runner.runAndExit(args);
}`,
      },
      {
        type: "prose",
        md: "The full app is `example/cli_app/notes.dart`. Run it with `dart run example/cli_app/notes.dart --help`.",
      },
      { type: "heading", text: "Port an args app" },
      {
        type: "prose",
        md: "Keep `args` in your `pubspec.yaml`. You still use `ArgParser` and `ArgResults` from it. Import `package:args` only when you name its types, such as `ArgResults`. dart_tui needs `args: ^2.5.0`, the lowest version with `ArgResults.flag` and `ArgResults.option`.",
      },
      {
        type: "code",
        lang: "diff",
        code: `-import 'package:args/command_runner.dart';
+import 'package:dart_tui/cli.dart';

-class BuildCommand extends Command<int> {
+class BuildCommand extends CliCommand<int> {
   // name, description, argParser and run() stay as they are.
 }

-final runner = CommandRunner<int>('tool', 'Builds and ships projects.');
+final runner = CliRunner<int>('tool', 'Builds and ships projects.');`,
      },
      { type: "heading", text: "The logger" },
      {
        type: "prose",
        md: "The runner has a `logger`. Every `CliCommand` reads the same one as `logger`. Pass your own with `CliRunner(..., logger: Logger(...))`. See [Migrating from mason_logger](/guides/migrating-from-mason-logger) for its methods.",
      },
      {
        type: "code",
        lang: "dart",
        code: `class AddCommand extends CliCommand<int> {
  @override
  String get name => 'add';
  @override
  String get description => 'Add a note.';

  @override
  Future<int> run() async {
    final text = await logger.prompt('What should the note say?');
    final progress = logger.progress('Saving');
    // ... do the work ...
    progress.complete('Saved');
    logger.detail('Only shown with --verbose.');
    return 0;
  }
}`,
      },
      {
        type: "callout",
        variant: "note",
        md: "A `CliCommand` that is not added to a `CliRunner` throws a `StateError` when you read `logger`.",
      },
      { type: "heading", text: "Your own colours, and prompts without a user" },
      {
        type: "prose",
        md: "This tool colours one word and asks a question when a flag is missing. `Style` is in `package:dart_tui/dart_tui.dart`, so it needs a second import.",
      },
      {
        type: "code",
        lang: "dart",
        code: `import 'package:dart_tui/cli.dart';
import 'package:dart_tui/dart_tui.dart';

const _good = Style(foreground256: 2, isBold: true);

Future<void> main(List<String> args) =>
    (CliRunner<int>('tool', 'Ships projects.')..addCommand(DeployCommand()))
        .runAndExit(args);

class DeployCommand extends CliCommand<int> {
  DeployCommand() {
    argParser.addOption('to', allowed: ['staging', 'production']);
  }

  @override
  String get name => 'deploy';
  @override
  String get description => 'Upload the build.';

  @override
  Future<int> run() async {
    var target = argResults!.option('to');
    target ??= await promptSelect(
      ['staging', 'production'],
      title: 'Where to?',
      options: [if (logger.isPlain) withPlainMode()], // for --plain
    );
    if (target == null) {
      if (logger.isPlain) {
        usageException('Say where to: --to staging or --to production.');
      }
      return 130; // cancelled with Esc or Ctrl+C
    }
    logger.info('Deployed to \${_good.render(target)}.');
    return 0;
  }
}`,
      },
      {
        type: "prose",
        md: "In a pipe, the logger removes colours and bold from your text (unless `--color`, `FORCE_COLOR` or `CLICOLOR_FORCE` asks for colour). `--no-color` and `NO_COLOR` also turn colours off, while bold stays on a terminal.",
      },
      {
        type: "callout",
        variant: "warn",
        md: "Without a terminal, `Logger` prompts can give an answer that nobody chose, so use them only where that does no harm. In plain mode (a pipe or CI), a `Logger` prompt returns its `defaultValue` (or `defaultValues` for `chooseAny`) when the input ends. Without a default, `chooseOne` returns the first choice, `prompt` returns an empty string, and `confirm` returns `false`. `chooseAny` and `promptAny` return an empty list. For a question that matters, use `promptSelect`, `promptInput` or `promptConfirm`, as above. They return `null` when the input ends, so the tool can stop.",
      },
      { type: "heading", text: "Group commands and add examples" },
      {
        type: "prose",
        md: "`category` is the `Command.category` getter from args. Commands with the same category appear under one heading. The headings and the commands in each are sorted by name. Commands with no category come first, under `Commands:`. Hidden commands and aliases are not listed. `examples` is new in `CliCommand`: a list of command lines shown at the end of that command's help. `usageFooter` on the runner or on a command adds a last line.",
      },
      {
        type: "code",
        lang: "dart",
        code: `class DoneCommand extends CliCommand<int> {
  @override
  String get name => 'done';
  @override
  String get description => 'Mark a note as done.';
  @override
  String get category => 'Write';
  @override
  String get invocation => 'notes done <number>';
  @override
  List<String> get examples => ['notes done 2'];

  @override
  int run() => 0;
}`,
      },
      { type: "heading", text: "Global flags" },
      {
        type: "prose",
        md: "The runner adds these flags to its own parser. They apply while `run` runs, and the runner restores the logger afterwards.",
      },
      {
        type: "table",
        headers: ["Flag", "What it does"],
        rows: [
          ["`-v`, `--verbose`", "Sets `Level.verbose`: `detail` lines show, and a stack trace shows on an unexpected error."],
          ["`-q`, `--quiet`", "Sets `Level.quiet`. It hides what a command logs, errors from `logger.err` too. An error that ends the command still shows."],
          ["`--[no-]color`", "`--no-color` turns colour off. `--color` turns it on, even in a pipe, as `FORCE_COLOR=1` does."],
          ["`--plain`", "The logger's prompts ask plain line questions, as in [plain mode](/guides/plain-mode)."],
          ["`--version`", "Prints `<name> version <version>` and exits. Only added when you pass `version:`."],
        ],
      },
      {
        type: "prose",
        md: "**The clash rule.** The runner skips a global flag when its `argParser`, or the parser of any command (at any depth), already has an option with that name. For `--color` it also checks `no-color`. Your option wins. When the abbreviation `-v` or `-q` is taken, the flag is added without it. So a `--verbose` flag you define yourself keeps its meaning, and the runner does not set `Level.verbose` for it.",
      },
      { type: "heading", text: "Help" },
      {
        type: "prose",
        md: "`notes --help`, `notes help <command>` and a run with no command print help to stdout. The layout has the description, `Usage:`, commands grouped by category in aligned columns, flags with their defaults and allowed values, `Examples:`, and the footer. Flags of the runner show under `Global flags:` in a command's help.",
      },
      {
        type: "code",
        lang: "text",
        code: `Builds and ships projects.

Usage:
  tool <command> [arguments]

Commands:
  completion   Set up shell completion.
  status       Show what changed since the last deploy.

Project:
  build        Compile the project.
  deploy       Upload the latest build to the server.

Flags:
  -h, --help             Print this usage information.
  -c, --config=<value>   Read settings from this file. (default: tool.yaml)
  -v, --verbose          Show all log output, and stack traces on errors.
  -q, --quiet            Hide log output and logged errors.
      --[no-]color       Force colour on, even in pipes, or off with --no-color.
      --plain            Ask prompts as plain lines, without the terminal UI.
      --version          Print the version and exit.

Run "tool help <command>" for more information about a command.

Docs: https://example.com/tool`,
      },
      {
        type: "prose",
        md: "Help wraps to the terminal width, or 80 columns when there is no terminal. Pass `usageLineLength:` to set it. Text wraps at word boundaries, and a flag's help continues under its own column.",
      },
      {
        type: "prose",
        md: "Colour follows the logger. There is none in a pipe, with `NO_COLOR` set, with `--no-color`, or in plain mode. The text and line breaks are the same with or without colour, so you can diff the plain output.",
      },
      { type: "heading", text: "Task lists" },
      {
        type: "prose",
        md: "`logger.tasks` runs a list of tasks and shows them as a live list, like `pnpm install` or `docker pull`. Each `Task` has a title and a `run` function. `run` gets a `TaskContext`. Use `task.title = ...` to change the title, `task.log(line)` to show a line of output under the task, `task.skip('reason')` to end the task as skipped, and `task.tasks([...])` to run nested steps. You can nest to any depth. Tasks show in the order you declare them, even when they run at the same time. `concurrency` is how many run at once. The default is 1. A `Task` with `enabled: () => false` is skipped, not run.",
      },
      {
        type: "code",
        lang: "dart",
        code: `await logger.tasks([
  Task(
    'Check',
    (task) => task.tasks(concurrency: 3, [
      Task('Resolve dependencies', (task) async {
        task.log('Resolving args 2.7.0');
        // ... do the work ...
      }),
      Task('Run tests', (task) async {
        task.log('+97: test/renderer_test.dart');
        if (failed) throw Exception('1 test failed');
      }),
      Task('Analyze', (task) async { /* ... */ }),
    ]),
  ),
  Task('Build', (task) => task.tasks([
    Task('Compile', (task) async {
      for (final target in ['linux-x64', 'macos-arm64']) {
        task.title = 'Compile $target';
        // ... do the work ...
      }
      task.title = 'Compile 2 targets';
    }),
  ])),
  Task('Publish', (task) => task.skip('dry run')),
]);`,
      },
      {
        type: "prose",
        md: "The full flow is `example/cli_tasks.dart`. Run it with `dart run example/cli_tasks.dart`, or add `--fail` to make a test fail. A task that finishes well collapses to one line. A task that fails stays open and shows its output. This is the last frame of a run, first when all tasks pass, then with `--fail`, and then the same run with the output piped, which is plain mode.",
      },
      {
        type: "compare",
        items: [
          {
            label: "Terminal, all tasks pass",
            lang: "text",
            code: `✓ Check (0.6s)
✓ Build (1.4s)
↓ Publish skipped: dry run
✓ 8 tasks, 1 skipped (2.0s)`,
          },
          {
            label: "Plain (pipe, CI, ACCESSIBLE=1, --plain), shortened",
            lang: "text",
            code: `Check > Run tests | +97: test/renderer_test.dart
✓ Check > Analyze (0.3s)
✓ Check > Run tests (0.5s)
✓ Check (0.6s)
Build > Archive | Wrote release.tar.gz (8.2 MB)
✓ Build > Archive (0.6s)
✓ Build (1.4s)
- Publish skipped: dry run
✓ 8 tasks, 1 skipped (2.0s)`,
          },
        ],
      },
      {
        type: "compare",
        items: [
          {
            label: "Terminal, a test fails",
            lang: "text",
            code: `✗ Check (0.6s)
  ✓ Resolve dependencies (0.6s)
  ✗ Run tests (0.6s)
    +12: test/cli_logger_test.dart
    +48: test/cli_runner_test.dart
    -1: test/cli_tasks_test.dart: summary line
    +97: test/renderer_test.dart
    Exception: 1 test failed
  ✓ Analyze (0.2s)
↓ Build skipped
↓ Publish skipped
✗ 1 of 6 failed (0.6s)`,
          },
          {
            label: "Plain (pipe, CI, ACCESSIBLE=1, --plain), shortened",
            lang: "text",
            code: `Check > Run tests | -1: test/cli_tasks_test.dart: summary line
✓ Check > Resolve dependencies (0.6s)
✗ Check > Run tests: Exception: 1 test failed
✗ Check
- Build skipped
- Publish skipped
✗ 1 of 6 failed (0.6s)`,
          },
        ],
      },
      {
        type: "prose",
        md: "While the tasks run, the live list looks like this. `⠧` is a spinner, and `·` is a task that has not started.",
      },
      {
        type: "code",
        lang: "text",
        code: `⠧ Check
  ⠧ Resolve dependencies
    › Got dependencies
  ⠧ Run tests
    › +97: test/renderer_test.dart
  ✓ Analyze (0.2s)
· Build
· Publish`,
      },
      { type: "gif", src: "cli_tasks.gif", caption: "example/cli_tasks.dart" },
      {
        type: "prose",
        md: "**Failures.** With `exitOnError: true`, the default, a failure starts no new tasks. The tasks that did not start show as skipped. The tasks that run now finish, the list draws its last frame, and `logger.tasks` throws `TasksFailed`. It lists every failure. A nested one reads `Parent > Child`. `CliRunner.runAndExit` turns `TasksFailed` into exit code 70 with one line. With `exitOnError: false`, every task runs, and `logger.tasks` returns when all are done. It does not throw. The failures show in the last frame.",
      },
      {
        type: "prose",
        md: "**Plain mode.** In a pipe, in CI, with `ACCESSIBLE=1` and with `--plain`, there are no escape codes. The logger writes one line for each task that ends: `✓ Build (1.2s)`, `✗ Test: <error>` or `- Lint skipped: <reason>`. A line from `task.log` starts with the task title and ` | `.",
      },
      {
        type: "prose",
        md: "**Log levels.** With `--quiet`, or any level above info, only failures and the summary show, on stderr. With `--verbose`, every line from `task.log` is also printed above the list.",
      },
      {
        type: "prose",
        md: "**Limits.** The live list is never taller than the terminal height minus 1. Tasks that are done fold into one line, `… n done`. Each line is cut to the terminal width minus 1. The list does not read stdin, does not set raw mode, does not install signal handlers and does not hide the cursor. When you press Ctrl+C, the last frame stays on screen. A `logger.progress` started inside a task writes a plain start line and an end line above the list. Calling `logger.tasks` while another list runs on the same logger throws a `StateError`.",
      },
      { type: "heading", text: "Run and exit codes" },
      {
        type: "prose",
        md: "`run(args)` works as in args: it returns the command's result, and errors reach you as exceptions. `runAndExit(args)` is for `main`. It runs, prints errors, flushes the logger and exits.",
      },
      {
        type: "table",
        headers: ["Outcome", "Exit code", "Output"],
        rows: [
          ["The command returns an `int`", "That `int`", ""],
          ["The command returns anything else", "0", ""],
          ["`UsageException` (unknown command, bad option, `usageException(...)` in a command)", "64", "A one-line `Error: ...` on stderr, then \"Did you mean\" names when there are any, then the usage of the command."],
          ["Any other error", "70", "A one-line `Error: ...` on stderr. The stack trace shows only with `--verbose`."],
        ],
      },
      {
        type: "code",
        lang: "text",
        code: `$ notes lsit
Error: Could not find a command named "lsit".

Did you mean this?
  list

Usage:
  notes <command> [arguments]
  ...`,
      },
      { type: "heading", text: "Test your CLI" },
      {
        type: "prose",
        md: "Build the runner with a `Logger` that writes to `CaptureSink` objects from `package:dart_tui/testing.dart`. Pass `exit:` to catch the exit code, and `usageLineLength:` to fix the width. Compare help with a golden file using `expectScreen`. If the app styles text itself, compare `stripAnsi(out.text)`, from `package:dart_tui/dart_tui.dart`. The [testing](/guides/testing) guide covers the tester.",
      },
      {
        type: "code",
        lang: "dart",
        code: `import 'package:dart_tui/cli.dart';
import 'package:dart_tui/testing.dart';
import 'package:test/test.dart';

// NotesRunner is the runner from example/cli_app/notes.dart.
final class Exit implements Exception {
  Exit(this.code);
  final int code;
}

void main() {
  late CaptureSink out, err;
  late NotesRunner app;

  setUp(() {
    out = CaptureSink();
    err = CaptureSink();
    app = NotesRunner(
      logger: Logger(
        stdout: out,
        stderr: err,
        environment: const {'ACCESSIBLE': '1'},
        exit: (code) => throw Exit(code),
      ),
      usageLineLength: 80,
    );
  });

  test('help matches the golden file', () {
    expectScreen(app.usage, 'test/goldens/help.txt');
  });

  test('a typo exits with 64', () async {
    await expectLater(
      app.runAndExit(['lsit']),
      throwsA(isA<Exit>().having((e) => e.code, 'code', 64)),
    );
    expect(err.text, contains('Did you mean this?\\n  list'));
  });
}`,
      },
      {
        type: "prose",
        md: "A prompt in a test needs its input from the `Logger`. Give it the answer as `stdin:` with `utf8` from `dart:convert`. Set `ACCESSIBLE` so that it asks a plain question:",
      },
      {
        type: "code",
        lang: "dart",
        code: `test('a prompt gets its answer', () async {
  final logger = Logger(
    stdout: CaptureSink(),
    stderr: CaptureSink(),
    stdin: Stream.value(utf8.encode('Buy milk\\n')),
    environment: const {'ACCESSIBLE': '1'},
  );
  expect(await logger.prompt('What should the note say?'), 'Buy milk');
});`,
      },
      {
        type: "prose",
        md: "To press keys in the terminal version of a prompt, use `TuiTester.run(() => logger.prompt(...))`. For a command that asks more than once, send each answer after its question, as `example/test/notes_test.dart` does.",
      },
      { type: "heading", text: "Shell completions" },
      {
        type: "prose",
        md: "A runner with at least one command of its own adds a `completion` command. It supports bash, zsh and fish. Tab completes commands, flags, and the `allowed` values of options. Your commands can add values only the app knows, such as note numbers.",
      },
      {
        type: "prose",
        md: "`notes completion [bash|zsh|fish]` prints the script. `notes completion install [shell]` and `notes completion uninstall [shell]` add and remove it. With no shell named, the command uses `$SHELL`. `-y`, `--yes` skips the question in the zsh install and uninstall.",
      },
      {
        type: "table",
        headers: ["Shell", "Load it yourself", "Or run `notes completion install`"],
        rows: [
          ["bash", "Add `eval \"$(notes completion bash)\"` to `~/.bashrc`. It also works on the bash 3.2 of macOS, where `source <(...)` does not.", "Writes `${XDG_DATA_HOME:-~/.local/share}/bash-completion/completions/notes`. The bash-completion package (version 2) loads it on demand. On macOS: `brew install bash-completion@2`. No rc file changes."],
          ["zsh", "Add `source <(notes completion zsh)` to `~/.zshrc`, after `compinit`.", "Writes `_notes` to `${XDG_DATA_HOME:-~/.local/share}/notes/zsh/`, then adds one block to `${ZDOTDIR:-~}/.zshrc`. Then run `exec zsh`."],
          ["fish", "Run `notes completion fish | source`.", "Writes `${XDG_CONFIG_HOME:-~/.config}/fish/completions/notes.fish`. Open a new shell."],
        ],
      },
      {
        type: "prose",
        md: "Only zsh needs a change in an rc file, which install makes and uninstall takes back. The block sits between `# >>> notes completion >>>` and `# <<< notes completion <<<`. It puts the directory on `fpath` and calls `compdef`, or runs `compinit` when it has not run. Before the edit, the command prints the lines and asks. `--yes` skips the question. In plain mode (a pipe, CI, `ACCESSIBLE=1` or `--plain`), it never edits the file. It prints the lines for you to add or remove.\n\nInstall twice changes nothing. Uninstall removes what install added: the script, the zsh directory when it is empty, and the rc block. Your `.zshrc` is then byte for byte what it was.",
      },
      { type: "heading", text: "What Tab completes" },
      {
        type: "prose",
        md: "- Commands and aliases, with their descriptions. Hidden commands are left out.\n- Flags for the command the typed words reach, and the global flags: `--name`, `-a`, and `--no-name` for negatable flags.\n- Values from `allowed`, after `--opt=` and after `--opt `. `allowedHelp` gives the descriptions.\n- `help <command>`.\n- The shell's file completion, for an option with no `allowed` values and no values from the hook.\n\nzsh and fish show descriptions. bash shows only the values.",
      },
      { type: "heading", text: "Complete your own values" },
      {
        type: "prose",
        md: "Override `completeValue` in a `CliCommand`. `option` is the option name, or empty for a positional argument. `partial` is the text typed so far. An entry can add a description after a tab. The runner keeps only entries that start with `partial`. Return nothing to get file completion. This is the hook of `notes done`:",
      },
      {
        type: "code",
        lang: "dart",
        code: `/// Tab after "notes done" lists the open notes: "2\\tCall Sam".
@override
Iterable<String> completeValue(String option, String partial) => [
      if (option.isEmpty)
        for (final (i, note) in load().indexed)
          if (note['done'] != true) '\${i + 1}\\t\${note['text']}',
    ];`,
      },
      {
        type: "callout",
        variant: "note",
        md: "The hook runs on every Tab. Keep it fast. Never prompt, read stdin or print. Completion skips the normal parse, so `argResults` and `globalResults` are null in the hook. The notes app reads the default `~/.notes.json`. It does not see a `-f` on the line.",
      },
      { type: "heading", text: "How it works" },
      {
        type: "prose",
        md: "The script runs `notes __complete <words...>` on each Tab. The command prints one `value<TAB>description` line per candidate, then `:<directive>`. `:4` means no file completion. `:0` means the shell's default files. This is the protocol of Cobra. The script does not change when your commands change, so it never goes stale. On any error, the command prints nothing and exits with 0.",
      },
      {
        type: "prose",
        md: "The script calls the executable name (`executableName` of the runner) from `PATH`. So `dart run bin/notes.dart` gets no completions. Compile the app with `dart compile exe bin/notes.dart -o ~/.local/bin/notes`. Or run `dart pub global activate` with an `executables:` entry in `pubspec.yaml`. That puts `notes` in `~/.pub-cache/bin`.",
      },
      {
        type: "prose",
        md: "To turn it off, pass `CliRunner(..., completions: false)`. A command of yours named `completion` or `__complete` wins, as with the global flags. A runner with no commands of its own adds neither.",
      },
      { type: "heading", text: "When Tab does nothing" },
      {
        type: "prose",
        md: "- Run `command -v notes`. The shell must find the executable.\n- Run `notes __complete ''`. It must print lines that end with `:4`.\n- zsh: `compinit` must run before `source <(...)`. Add `autoload -Uz compinit && compinit`. After an install, run `exec zsh`. Delete `~/.zcompdump` if an old one is cached.\n- bash: `complete -p notes` shows whether the script is loaded. Without the bash-completion package, use the `eval` line.",
      },
      { type: "heading", text: "Limits" },
      {
        type: "prose",
        md: "- Styled help is only for `CliCommand`. A plain args `Command` added to a `CliRunner` still prints args' own help.\n- `--plain` and `--color` apply to the runner's `Logger` and its prompts. They do not change `promptSelect` and the other one-shot helpers when you call them directly.\n- Text added with `ArgParser.addSeparator` is not shown, because args does not expose it.\n- Completions do not support PowerShell yet.\n- bash shows no descriptions.\n- A value glued to a short option (`-phigh`) is not completed.\n- The hook does not see the earlier words.",
      },
    ],
    related: ["migrating-from-mason-logger", "plain-mode", "testing"],
  },
  {
    slug: "choosing-a-dart-terminal-package",
    name: "Choosing a Dart terminal package",
    category: "guides",
    order: 6.75,
    tagline: "Seven Dart packages for terminal programs, and when to use each one.",
    description: "Seven Dart packages help you build terminal programs. They solve different problems, so the right one depends on what you are making.",
    blocks: [
      { type: "prose", md: "The dart_tui project wrote this page, so check it. The tables link to the source behind each claim. It describes dart_tui 3.7.0. The numbers, and the versions of the other packages, are from 22 December 2026." },
      { type: "heading", text: "Which one should I use?" },
      { type: "prose", md: "**A few prompts, a spinner and coloured logs in a command-line tool:** mason_logger. It is small, synchronous and the most downloaded package here." },
      { type: "prose", md: "**A full-screen app, and you know Flutter:** nocterm. It has the same widget style, a real layout system and the most built-in pieces for big screens." },
      { type: "prose", md: "**Tab completion for a tool that already uses `CommandRunner`:** cli_completion. It does that one job for bash and zsh." },
      { type: "prose", md: "**Your own drawing and key handling:** dart_console. It gives you the cursor, colours, raw keys and tables, and leaves the rest to you." },
      { type: "prose", md: "**Prompts, commands, completions and full-screen apps from one package, or the Elm style:** dart_tui. It is the youngest package here and has few users. Read [where it is weaker](#where-dart-tui-is-weaker) first." },
      { type: "prose", md: "**You already use interact or prompts:** both still install and pass analysis on Dart 3.13. For new code, note that their last releases were in 2023 and 2021." },
      { type: "prose", md: "You can also mix them. dart_tui, nocterm, mason_logger and dart_console install together in one project at the versions below." },
      { type: "heading", text: "How to read the tables" },
      { type: "prose", md: "\"Not found\" means \"not found in the docs or source at this version\". It does not mean \"impossible\". Links go to the exact released version." },
      { type: "heading", text: "What each one is" },
      {
        type: "table",
        headers: ["Package", "Style", "What it is for"],
        rows: [
          ["dart_tui", "[Elm style](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/model.dart#L32): model, update, view", "Prompts, command-line tools and full-screen apps"],
          ["nocterm", "[Flutter style](https://github.com/Norbert515/nocterm/blob/v0.9.0/README.md#quick-start): components and `setState`", "Full-screen apps"],
          ["mason_logger", "[Method calls](https://github.com/felangel/mason/blob/mason_logger-v0.3.6/packages/mason_logger/README.md) on a `Logger`", "Logs, prompts and progress in a tool"],
          ["interact", "[Prompt objects](https://github.com/frencojobs/interact/blob/v2.2.0/README.md#components) with `interact()`", "Prompts, spinners and progress bars"],
          ["prompts", "[Functions](https://github.com/thosakwe/prompts/blob/2.0.0/lib/prompts.dart#L41)", "Simple questions"],
          ["dart_console", "[Method calls](https://github.com/onepub-dev/dart_console/blob/5.1.2/README.md) on a `Console`", "Low-level terminal control"],
          ["cli_completion", "[A base class](https://github.com/VeryGoodOpenSource/cli_completion/blob/v0.7.0/README.md) for your `CommandRunner`", "Tab completion"],
        ],
      },
      { type: "heading", text: "Use and activity" },
      { type: "prose", md: "Downloads are pub.dev's 30-day count. They include CI machines and packages that depend on the package, so they do not count people." },
      {
        type: "table",
        headers: ["Package", "Likes", "Downloads (30 days)", "GitHub stars"],
        rows: [
          ["[dart_tui](https://pub.dev/packages/dart_tui/score)", "7", "5,436", "[19](https://github.com/codenameakshay/dart_tui)"],
          ["[nocterm](https://pub.dev/packages/nocterm/score)", "72", "214,181", "[414](https://github.com/Norbert515/nocterm)"],
          ["[mason_logger](https://pub.dev/packages/mason_logger/score)", "53", "1,494,328", "[1,139](https://github.com/felangel/mason) (all of mason)"],
          ["[interact](https://pub.dev/packages/interact/score)", "95", "362,558", "[92](https://github.com/frencojobs/interact)"],
          ["[prompts](https://pub.dev/packages/prompts/score)", "29", "1,252,117", "[38](https://github.com/thosakwe/prompts)"],
          ["[dart_console](https://pub.dev/packages/dart_console/score)", "147", "447,252", "[19](https://github.com/onepub-dev/dart_console), and [261](https://github.com/timsneath/dart_console) on the original repo"],
          ["[cli_completion](https://pub.dev/packages/cli_completion/score)", "72", "871,624", "[53](https://github.com/VeryGoodOpenSource/cli_completion)"],
        ],
      },
      {
        type: "table",
        headers: ["Package", "Latest version", "First release", "Releases in the last 12 months"],
        rows: [
          ["[dart_tui](https://pub.dev/packages/dart_tui/versions)", "3.7.0, 23 Dec 2026", "Mar 2026", "14"],
          ["[nocterm](https://pub.dev/packages/nocterm/versions)", "0.9.0, 10 Aug 2026", "Sep 2025", "18"],
          ["[mason_logger](https://pub.dev/packages/mason_logger/versions)", "0.3.6, 15 Sep 2026", "Nov 2021 (0.1.0 in Jul 2022)", "3"],
          ["[interact](https://pub.dev/packages/interact/versions)", "2.2.0, 5 Feb 2023", "Dec 2020", "0"],
          ["[prompts](https://pub.dev/packages/prompts/versions)", "2.0.0, 5 Jun 2021", "May 2018", "0 ([repo archived](https://github.com/thosakwe/prompts))"],
          ["[dart_console](https://pub.dev/packages/dart_console/versions)", "5.1.2, 26 Oct 2026", "Aug 2019", "5"],
          ["[cli_completion](https://pub.dev/packages/cli_completion/versions)", "0.7.0, 10 Dec 2026", "Dec 2022", "2"],
        ],
      },
      { type: "heading", text: "What it adds to your project" },
      {
        type: "table",
        headers: ["Package", "Dart SDK", "Direct dependencies", "Licence"],
        rows: [
          ["dart_tui", "[3.5 or later](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/pubspec.yaml)", "4", "[MIT](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/LICENSE)"],
          ["nocterm", "[3.5 or later](https://github.com/Norbert515/nocterm/blob/v0.9.0/pubspec.yaml)", "14", "[MIT](https://github.com/Norbert515/nocterm/blob/v0.9.0/LICENSE)"],
          ["mason_logger", "[3.10 or later](https://github.com/felangel/mason/blob/mason_logger-v0.3.6/packages/mason_logger/pubspec.yaml)", "3", "[MIT](https://github.com/felangel/mason/blob/mason_logger-v0.3.6/packages/mason_logger/LICENSE)"],
          ["interact", "[2.18 or later](https://github.com/frencojobs/interact/blob/v2.2.0/pubspec.yaml)", "3", "[MIT](https://github.com/frencojobs/interact/blob/v2.2.0/LICENSE)"],
          ["prompts", "[2.12 or later](https://github.com/thosakwe/prompts/blob/2.0.0/pubspec.yaml)", "2", "[MIT](https://github.com/thosakwe/prompts/blob/2.0.0/LICENSE)"],
          ["dart_console", "[3.10 or later](https://github.com/onepub-dev/dart_console/blob/5.1.2/pubspec.yaml)", "4", "[BSD-3-Clause](https://github.com/onepub-dev/dart_console/blob/5.1.2/LICENSE)"],
          ["cli_completion", "[3.14 or later](https://github.com/VeryGoodOpenSource/cli_completion/blob/v0.7.0/pubspec.yaml)", "5", "[MIT](https://github.com/VeryGoodOpenSource/cli_completion/blob/v0.7.0/LICENSE)"],
        ],
      },
      { type: "prose", md: "interact and prompts declare `<3.0.0`. Pub still installs them on Dart 3, because they use null safety. interact 2.2.0 does not install next to mason_logger 0.3.6 or dart_console 5.1.2: it needs an older dart_console, which needs an older win32." },
      { type: "heading", text: "Prompts" },
      {
        type: "table",
        headers: ["Package", "Prompts", "Synchronous"],
        rows: [
          ["dart_tui", "[Text, yes/no, pick one, pick many](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/prompts.dart#L67), [forms](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/forms/form.dart#L150) and a [mason_logger-shaped `Logger`](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/cli.dart#L141)", "[Yes](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/prompts.dart#L253) ([same for `Logger`](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/cli.dart#L550)), and async"],
          ["nocterm", "One-shot prompts: not found. You build the screen from parts such as [`TextField`](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/components/text_field.dart#L109)", "Not found"],
          ["mason_logger", "[Text, hidden text, list of texts, yes/no, pick one, pick many](https://github.com/felangel/mason/blob/mason_logger-v0.3.6/packages/mason_logger/lib/src/mason_logger.dart#L185)", "[Yes](https://github.com/felangel/mason/blob/mason_logger-v0.3.6/packages/mason_logger/lib/src/mason_logger.dart#L185)"],
          ["interact", "[Text, password, yes/no, pick one, pick many, sort](https://github.com/frencojobs/interact/blob/v2.2.0/README.md#components)", "[Yes](https://github.com/frencojobs/interact/blob/v2.2.0/lib/src/framework/component.dart#L39)"],
          ["prompts", "[Text, hidden text, yes/no, numbers, pick one](https://github.com/thosakwe/prompts/blob/2.0.0/lib/prompts.dart#L41)", "[Yes](https://github.com/thosakwe/prompts/blob/2.0.0/README.md)"],
          ["dart_console", "[Read a line](https://github.com/onepub-dev/dart_console/blob/5.1.2/lib/src/console.dart#L606) or [a key](https://github.com/onepub-dev/dart_console/blob/5.1.2/lib/src/console.dart#L370). Ready-made questions: not found", "[Yes](https://github.com/onepub-dev/dart_console/blob/5.1.2/lib/src/console.dart#L606), and [a key stream](https://github.com/onepub-dev/dart_console/blob/5.1.2/lib/src/console.dart#L533)"],
          ["cli_completion", "Not found", "Not found"],
        ],
      },
      { type: "heading", text: "Progress and task lists" },
      {
        type: "table",
        headers: ["Package", "Spinners and progress", "Several tasks at once"],
        rows: [
          ["dart_tui", "[One-line progress](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/cli.dart#L386), [spinner](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/gum.dart#L78), [bar](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/bubbles/progress.dart#L57)", "[Task list](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/cli.dart#L411) with nested steps and output"],
          ["nocterm", "[Progress bar](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/components/progress_bar.dart#L15) for full-screen apps", "Not found"],
          ["mason_logger", "[One-line progress](https://github.com/felangel/mason/blob/mason_logger-v0.3.6/packages/mason_logger/lib/src/progress.dart#L59) with elapsed time", "Not found"],
          ["interact", "[Spinner](https://github.com/frencojobs/interact/blob/v2.2.0/lib/src/spinner.dart#L11) and [bar](https://github.com/frencojobs/interact/blob/v2.2.0/lib/src/progress.dart#L12)", "[Several spinners](https://github.com/frencojobs/interact/blob/v2.2.0/lib/src/multi_spinner.dart#L5) or [bars](https://github.com/frencojobs/interact/blob/v2.2.0/lib/src/multi_progress.dart#L5)"],
          ["prompts", "Not found", "Not found"],
          ["dart_console", "[Progress bar](https://github.com/onepub-dev/dart_console/blob/5.1.2/lib/src/progressbar.dart#L25) with a spinner", "Not found"],
          ["cli_completion", "Not found", "Not found"],
        ],
      },
      { type: "heading", text: "Commands and tab completion" },
      { type: "prose", md: "Most Dart tools get commands and help from [`package:args`](https://pub.dev/packages/args). You can use it with any package here." },
      {
        type: "table",
        headers: ["Package", "Commands and help", "Tab completion"],
        rows: [
          ["dart_tui", "[`CliRunner`](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/cli_runner.dart#L54), built on args", "[bash, zsh and fish](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/cli_completion.dart#L6)"],
          ["cli_completion", "[Your args `CommandRunner`](https://github.com/VeryGoodOpenSource/cli_completion/blob/v0.7.0/lib/src/command_runner/completion_command_runner.dart#L27)", "[bash and zsh](https://github.com/VeryGoodOpenSource/cli_completion/blob/v0.7.0/lib/src/system_shell.dart#L10)"],
          ["The other five", "Not found", "Not found"],
        ],
      },
      { type: "prose", md: "cli_completion [installs its script on the first run](https://github.com/VeryGoodOpenSource/cli_completion/blob/v0.7.0/lib/src/command_runner/completion_command_runner.dart#L69) unless you turn that off. dart_tui installs it only when the user runs `completion install`. PowerShell completion was not found in either." },
      { type: "heading", text: "Full-screen apps" },
      {
        type: "table",
        headers: ["Package", "Full screen", "Layout"],
        rows: [
          ["dart_tui", "[Yes](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/program.dart#L580)", "[Flexible rows and columns](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/layout.dart#L277), and [joined blocks of text](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/bubbles/style.dart#L1927)"],
          ["nocterm", "[Yes](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/binding/terminal_binding.dart#L153)", "[`Row`, `Column`, `Expanded`](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/components/basic.dart#L183), [`Stack`](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/components/render_stack.dart#L319), as in Flutter"],
          ["dart_console", "[The parts](https://github.com/onepub-dev/dart_console/blob/5.1.2/lib/src/console.dart#L113), and you write the loop ([example editor](https://github.com/onepub-dev/dart_console/blob/5.1.2/example/kilo.dart))", "[Tables](https://github.com/onepub-dev/dart_console/blob/5.1.2/lib/src/table.dart#L56) and [aligned text](https://github.com/onepub-dev/dart_console/blob/5.1.2/lib/src/console.dart#L343)"],
          ["The other four", "Not found", "Not found"],
        ],
      },
      {
        type: "table",
        headers: ["Package", "Ready-made components"],
        rows: [
          ["dart_tui", "[See the list](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/README.md#component-library), with table, tree, tabs, filtered list, file picker, text area, charts, [modals, dialogs and toasts](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/bubbles/overlay.dart#L103), [a command palette](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/bubbles/command_palette.dart#L307) and [split panes](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/bubbles/split_pane.dart#L72). Also [markdown](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/markdown.dart#L287) and [images](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/bubbles/image.dart#L58): real pictures in Ghostty and kitty, half blocks or alt text elsewhere"],
          ["nocterm", "[Text field, lists, scrollbars](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/nocterm.dart), [markdown](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/components/markdown_text.dart#L31), [images](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/components/image.dart#L346), [navigation](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/navigation/navigator.dart#L14), [dialogs](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/navigation/navigator.dart#L342), [text selection](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/components/selection_area.dart#L29), [an embedded terminal](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/components/terminal_xterm.dart#L12). Table, tree, tabs, toasts, a command palette and split panes: not found"],
          ["dart_console", "[Table](https://github.com/onepub-dev/dart_console/blob/5.1.2/lib/src/table.dart#L56), [calendar](https://github.com/onepub-dev/dart_console/blob/5.1.2/lib/src/calendar.dart#L8), [progress bar](https://github.com/onepub-dev/dart_console/blob/5.1.2/lib/src/progressbar.dart#L25)"],
        ],
      },
      {
        type: "table",
        headers: ["Package", "Mouse", "Inline mode"],
        rows: [
          ["dart_tui", "[Off until you turn it on](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/program.dart#L613). Your app gets mouse messages, and [lists](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/bubbles/list.dart#L288), tables and trees handle clicks and the wheel. [Parts of the text can be clickable](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/bubbles/mouse_zones.dart#L83)", "[Yes](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/program.dart#L574)"],
          ["nocterm", "[On by default](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/binding/terminal_binding.dart#L164), with [tap, double tap, long press](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/components/gesture_detector.dart#L33) and [hover](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/components/mouse_region.dart#L26)", "Not found. [It starts on the alternate screen](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/binding/terminal_binding.dart#L153)"],
          ["dart_console", "Not found", "You control what is drawn"],
        ],
      },
      { type: "prose", md: "Inline mode means the app draws below your shell history instead of taking over the screen. mason_logger, interact and prompts also draw inline." },
      { type: "prose", md: "nocterm can also [run in a browser](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/backend/web_backend.dart). Browser support was not found in dart_tui." },
      { type: "heading", text: "Development and tests" },
      {
        type: "table",
        headers: ["Package", "Hot reload", "Inspector", "Test tools"],
        rows: [
          ["dart_tui", "[`dart_tui dev`](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/dev/dev.dart#L21) keeps the app's state", "[`dart_tui devtools`](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/dev/devtools.dart#L25), in a second terminal: messages, commands, frames and their times", "[`TuiTester`](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/testing.dart#L168) sends keys and reads the screen, with [golden files](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/testing.dart#L595)"],
          ["nocterm", "[`dart --enable-vm-service`](https://github.com/Norbert515/nocterm/blob/v0.9.0/docs-site/content/docs/fundamentals/hot-reload.mdx) keeps the app's state", "[Debug overlay](https://github.com/Norbert515/nocterm/blob/v0.9.0/docs-site/content/docs/fundamentals/debug-overlay.mdx) in the app (Ctrl+G): frame rate, build, layout and paint times, memory and CPU, and it colours what repaints. `nocterm logs` shows logs in a second terminal", "[`testNocterm`](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/test/nocterm_tester.dart#L291) sends keys and reads the screen, with [snapshots](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/test/matchers.dart#L288)"],
          ["The other five", "Not found", "Not found", "Not found as a public library"],
        ],
      },
      { type: "heading", text: "Pipes, CI and colour" },
      {
        type: "table",
        headers: ["Package", "With no terminal", "Colour detection"],
        rows: [
          ["dart_tui", "[Plain mode](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/plain.dart#L20): prompts ask plain line questions (numbered for choices), with no escape codes", "[`NO_COLOR`, `FORCE_COLOR`, `TERM` and more](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/color_detect.dart#L7)"],
          ["nocterm", "Plain mode: not found. It [assumes 80×24](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/backend/stdio_backend.dart#L90) and draws as usual", "[True colour or 256 colours](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/utils/terminal_color_support_internal.dart#L3). `NO_COLOR`: not found"],
          ["mason_logger", "[Progress stops moving](https://github.com/felangel/mason/blob/mason_logger-v0.3.6/packages/mason_logger/lib/src/progress.dart#L72). `prompt` and `confirm` [throw a clear error](https://github.com/felangel/mason/blob/mason_logger-v0.3.6/packages/mason_logger/lib/src/mason_logger.dart#L542); the others throw a [`StdinException`](https://github.com/felangel/mason/blob/mason_logger-v0.3.6/packages/mason_logger/lib/src/mason_logger.dart#L345) when input is piped", "[On or off](https://github.com/dart-lang/tools/blob/io-v1.1.0/pkgs/io/lib/src/ansi_code.dart#L20), from `package:io`. `NO_COLOR`: not found"],
          ["interact", "Not found. A piped `Select` still [wrote cursor codes](https://github.com/frencojobs/interact/blob/v2.2.0/lib/src/select.dart#L65)", "[On or off](https://github.com/frencojobs/tint/blob/v2.0.1/lib/src/supports_ansi_io.dart#L9), from `package:tint`. `NO_COLOR`: not found"],
          ["prompts", "[Numbered choices](https://github.com/thosakwe/prompts/blob/2.0.0/lib/prompts.dart#L391) without ANSI support. Piped input [throws](https://github.com/thosakwe/prompts/blob/2.0.0/lib/prompts.dart#L60)", "[On or off](https://github.com/dart-lang/tools/blob/io-v1.1.0/pkgs/io/lib/src/ansi_code.dart#L20), from `package:io`, and a `color` flag. `NO_COLOR`: not found"],
          ["dart_console", "[The progress bar is not drawn](https://github.com/onepub-dev/dart_console/blob/5.1.2/lib/src/progressbar.dart#L68). [Key reads stop at the end of input](https://github.com/onepub-dev/dart_console/blob/5.1.2/lib/src/console.dart#L390)", "Not found"],
          ["cli_completion", "Does not draw a screen", "Does not apply"],
        ],
      },
      { type: "prose", md: "The piped results are from small test programs run on macOS on 22 December 2026." },
      { type: "heading", text: "Windows" },
      {
        type: "table",
        headers: ["Package", "What the source and CI show"],
        rows: [
          ["dart_tui", "[CI runs the unit tests on Windows](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/.github/workflows/ci.yml#L13), and [keys, emoji, resizing, prompts and child processes in a real console](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/tool/windows_console_test.py) (ConPTY). Most of them also passed in Windows Terminal and in the classic console on Windows 11, but not in CI. Windows 10: not tested"],
          ["nocterm", "[Has its own Windows key and mouse reader](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/backend/win32_ansi_stdin.dart#L8), and [lists Windows as supported](https://github.com/Norbert515/nocterm/blob/v0.9.0/docs-site/content/docs/index.mdx). A Windows CI job: not found"],
          ["mason_logger", "[Has Windows raw-mode code](https://github.com/felangel/mason/blob/mason_logger-v0.3.6/packages/mason_logger/lib/src/ffi/windows_terminal.dart#L7). A Windows CI job: not found"],
          ["interact", "Uses the Windows code in dart_console 1.x. A CI test job: not found"],
          ["prompts", "[Arrow-key choice is off on Windows](https://github.com/thosakwe/prompts/blob/2.0.0/lib/prompts.dart#L305). You type a number instead"],
          ["dart_console", "[CI runs tests on Windows, x64 and ARM64](https://github.com/onepub-dev/dart_console/blob/5.1.2/.github/workflows/dart.yml#L25-L26)"],
          ["cli_completion", "[Recognises bash on Windows](https://github.com/VeryGoodOpenSource/cli_completion/blob/v0.7.0/lib/src/system_shell.dart#L51). A Windows CI job: not found"],
        ],
      },
      { type: "heading", text: "Where dart_tui is weaker" },
      { type: "prose", md: "**It is young.** The first release was in March 2026. It has had two major versions with breaking changes since then." },
      { type: "prose", md: "**It has few users.** It has the fewest downloads and likes on this page." },
      { type: "prose", md: "**One person maintains it.** On 22 December 2026, GitHub credited one account with all but 4 of the commits it linked to an account." },
      { type: "prose", md: "**Layout is newer.** Flexible rows and columns arrived in 3.6.0. nocterm has had them for longer and has more layout components." },
      { type: "prose", md: "**Windows is proven only in part.** Windows 10, a real keyboard and mouse, and the terminal in VS Code were not tested." },
      { type: "prose", md: "**Browser support was not found.** nocterm has it." },
      { type: "prose", md: "**Markdown and images are new,** since 3.6.0. Real pictures were tested in Ghostty only." },
      { type: "heading", text: "When another package is the better choice" },
      { type: "prose", md: "**nocterm** beats dart_tui for large screens with nested layout, for mouse-heavy apps, and for teams that already think in Flutter widgets." },
      { type: "prose", md: "**mason_logger** beats dart_tui when you need a few prompts and logs. It has a smaller API and far more use behind it. dart_tui's [migration guide](/guides/migrating-from-mason-logger) lists the differences." },
      { type: "prose", md: "**cli_completion** beats dart_tui when you have a `CommandRunner`, want only completion and can require Dart 3.14." },
      { type: "prose", md: "**dart_console** beats dart_tui when you want no framework, or need tests on Windows ARM64 in CI." },
      { type: "prose", md: "**interact** has a sort prompt and several progress bars at once, which are not ready-made in dart_tui." },
      { type: "heading", text: "Check the numbers" },
      { type: "prose", md: "Replace `nocterm` with any package name:" },
      { type: "code", lang: "bash", code: "curl -s https://pub.dev/api/packages/nocterm        # versions, dates, dependencies\ncurl -s https://pub.dev/api/packages/nocterm/score  # likes and 30-day downloads\ncurl -s https://api.github.com/repos/Norbert515/nocterm  # stars, archived or not" },
      { type: "prose", md: "The numbers were fetched on 22 December 2026 at 20:07 UTC. For the other six packages, the source in the pub.dev archive matched the Git tag linked here." },
      { type: "prose", md: "Is something wrong or out of date? [Open an issue](https://github.com/codenameakshay/dart_tui/issues)." },
    ],
    related: ["migrating-from-mason-logger", "cli-commands", "testing"],
  },
  {
    slug: "text-and-layout",
    name: "Text & layout",
    category: "guides",
    order: 7,
    tagline: "Rows and columns, word wrap, width measurement and truncation.",
    description:
      "Split the screen into rows and columns, and measure and shape text. All of it respects ANSI escape codes and wide characters, so your layouts line up no matter what's in the string.",
    gif: "layout.gif",
    blocks: [
      { type: "heading", text: "Rows and columns" },
      {
        type: "prose",
        md: "`CellLayout` splits a width and a height between its children. A size is `fixed`, `percent` or `fill` (weighted), with an optional `min` and `max`. Rows and columns take a `gap` and can be nested.",
      },
      {
        type: "code",
        lang: "dart",
        code: `CellLayout get layout => CellLayout.column([
      CellLayout(header, size: const LayoutSize.fixed(1)),
      CellLayout.row(gap: 1, [
        CellLayout(list, id: 'list', size: const LayoutSize.percent(30, min: 20)),
        CellLayout(detail, id: 'detail'), // fill, the default
      ]),
    ]);

@override
View view() => newView(layout.render(width, height));

`,
      },
      {
        type: "code",
        lang: "dart",
        code: `// In update: is this click in the list?
case MouseClickMsg(:final mouse)
    when layout.rects(width, height)['list']!.contains(mouse.x, mouse.y):
  return (this, null);`,
      },
      {
        type: "prose",
        md: "`header`, `list` and `detail` are functions that take a width and a height and return a string. The result is exactly the size you ask for when width and height are above 0 (empty at 0 or less). What a child returns is padded or clipped to its size, without cutting an escape sequence or a wide character. `splitCells` is the arithmetic alone.",
      },
      {
        type: "prose",
        md: "**Rounding.** Shares are rounded down, and the cells left over go to the largest dropped fractions. The earlier child wins a tie: 50% and 50% of 81 is 41 and 40.",
      },
      {
        type: "prose",
        md: "**Too small.** Space is taken from fill children (down to `min`), then percent children (down to `min`), then gaps, then fixed sizes and minimums from the last child back to the first. A child of size 0 is not built, but keeps an empty rectangle.",
      },
      { type: "heading", text: "Word wrap" },
      {
        type: "code",
        lang: "dart",
        code: `const Style(
  wordWrap: true,
  width: 40,
  border: Border.rounded,
  borderTitle: ' Notes ',
).render(longText);`,
      },
      { type: "heading", text: "Measuring & truncating" },
      {
        type: "prose",
        md: "These helpers count **visible terminal columns**, stripping ANSI codes and accounting for wide glyphs:",
      },
      {
        type: "code",
        lang: "dart",
        code: `getWidth('hello');             // → 5  (visible columns)
getWidth('\\x1b[31mhi\\x1b[0m');  // → 2  (ANSI stripped)
getHeight('line1\\nline2');      // → 2
getWidth('✓');                 // → 1  (emoji such as ✅ are 2)

truncate('hello world', 5);     // → 'hello'   (drop right)
truncateLeft('hello world', 5); // → 'world'   (drop left)`,
      },
      {
        type: "prose",
        md: "Widths follow Unicode 16. In scripts such as Hindi or Thai, spacing marks and joined consonants take a cell of their own where most terminals give them one. Symbols that terminals draw as text, such as ✓ ✗ ★ ⚠, are one cell. With U+FE0F after them they are two. Before 3.6.0 they counted as two: if you added spaces to make up for that, remove them.",
      },
      { type: "heading", text: "Tab width & margin background" },
      {
        type: "code",
        lang: "dart",
        code: `const Style(tabWidth: 4);                             // expand \\t to 4 spaces (default 4)
const Style(marginBackground: RgbColor(30, 30, 46)); // tint the margin area`,
      },
    ],
    related: ["styling", "colors-and-gradients"],
  },
  {
    slug: "readline-keys",
    name: "Readline keys",
    category: "guides",
    order: 8,
    tagline: "Emacs-style editing bindings in text input & text area.",
    description:
      "`TextInputModel` and `TextAreaModel` understand the common emacs/readline bindings, so power users feel at home immediately.",
    blocks: [
      {
        type: "table",
        headers: ["Key", "Action"],
        rows: [
          ["ctrl+a / ctrl+e", "Jump to start / end of line"],
          ["ctrl+b / ctrl+f", "Move one character left / right"],
          ["alt+← / alt+→", "Move one word left / right"],
          ["ctrl+w / alt+backspace", "Delete the previous word"],
          ["ctrl+k", "Kill to end of line (text area)"],
        ],
      },
    ],
    related: ["text-input", "text-area"],
  },
  {
    slug: "file-logging",
    name: "File logging",
    category: "guides",
    order: 9,
    tagline: "Write diagnostics to a file without corrupting the UI.",
    description:
      "A running `Program` owns stdout, so `print()` corrupts the rendered UI. Write diagnostics to a file with `FileLog` and `tail -f` it in another terminal.",
    gif: "file_log.gif",
    blocks: [
      {
        type: "code",
        lang: "dart",
        code: `final log = FileLog('debug.log');
log('got message: $msg');

// on shutdown:
await log.close();`,
      },
      {
        type: "callout",
        variant: "note",
        md: "`FileLog.none()` returns a logger that silently discards everything — handy for toggling diagnostics off without changing call sites.",
      },
    ],
    related: ["program-options"],
  },
  {
    slug: "architecture",
    name: "Architecture notes",
    category: "guides",
    order: 10,
    tagline: "How the event loop and renderers actually work.",
    description:
      "A look under the hood: how input becomes messages, how the loop drains and renders, and the two renderer strategies.",
    blocks: [
      { type: "heading", text: "Event loop" },
      {
        type: "code",
        lang: "text",
        code: `stdin bytes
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
renderer.render(model.view())`,
      },
      {
        type: "prose",
        md: "**Key properties:** all pending messages are drained before each render, so rapid key presses never block each other. Commands are fire-and-forget; their result arrives as the next message. The FPS cap only throttles screen output, not message processing.",
      },
      { type: "heading", text: "Renderers" },
      {
        type: "table",
        headers: ["Renderer", "Strategy", "When to use"],
        rows: [
          ["AnsiRenderer (default)", "Line-level diff", "Most terminals"],
          ["CellRenderer", "Cell-level diff (per grapheme)", "Terminals without ?2026 sync"],
        ],
      },
      {
        type: "prose",
        md: "The default renderer diffs line by line; the opt-in cell-level renderer (`withCellRenderer()`) writes only changed cells, which reduces flicker. `Synchronized updates (CSI ?2026)` are used automatically where the terminal supports them.",
      },
    ],
    related: ["mvu-architecture", "program-options"],
  },
  {
    slug: "examples",
    name: "Examples",
    category: "guides",
    order: 11,
    tagline: "Small programs for each feature, two small apps, and a complete one.",
    description:
      "The repository has a small program for each component and feature. Clone it and run any of them. The [example list](https://github.com/codenameakshay/dart_tui/blob/main/example/README.md) has the recordings.",
    blocks: [
      { type: "heading", text: "Running an example" },
      {
        type: "code",
        lang: "bash",
        code: `dart run example/simple.dart

# The same, compiled first, so that it starts faster
make kernel EXAMPLE=simple
dart run tool/bin/simple.dill

# Compile all examples, or remove tool/bin/
make kernels
make clean`,
      },
      {
        type: "prose",
        md: "If you use FVM, run `DART='fvm dart' make <target>`. Run `make coverage` to measure `lib/` line coverage and fail below `FLOOR` (default 90%).",
      },
      { type: "heading", text: "The catalogue" },
      {
        type: "table",
        headers: ["Example", "What it shows"],
        rows: [
          ["simple.dart", "Tick-driven countdown, minimal model"],
          ["textinput.dart", "Single-line text input"],
          ["textinputs.dart", "Multi-field form with Tab focus"],
          ["textarea.dart", "Multi-line editor"],
          ["readline.dart", "Readline editing keys"],
          ["autocomplete.dart", "Tab-completion suggestions"],
          ["list_filter.dart", "ListModel with fuzzy filtering"],
          ["list_mutation.dart", "Add / remove list items live"],
          ["multi_select.dart", "Checkbox list with toggle-all"],
          ["table.dart", "City data table"],
          ["tree.dart", "Expandable language/framework tree"],
          ["layout.dart", "Rows and columns that reflow, with click to focus"],
          ["themes.dart", "One theme for a whole app, with a switcher"],
          ["markdown.dart / highlight.dart", "A markdown page / code in five languages"],
          ["image.dart", "A picture in a program, or printed with `--print`"],
          ["booking.dart", "A form with dates, times, columns and a slow check"],
          ["overlays.dart", "A dialog, a form in a modal, and toasts"],
          ["command_palette.dart", "A made-up git client with every action in a palette"],
          ["app_chrome.dart", "Split panes, scrollbar, status bar, clickable zones"],
          ["dashboard.dart", "Live sparklines, a line chart and bar charts"],
          ["cursor_model.dart", "Blinking block/underline/bar cursor"],
          ["spinner.dart / spinners.dart", "One spinner / all presets"],
          ["progress_bar.dart / progress_animated.dart", "Interactive / auto-incrementing progress"],
          ["spring.dart", "Harmonica-style eased motion"],
          ["gum.dart", "filter / spin / pager helpers"],
          ["file_picker.dart", "Directory browser"],
          ["help.dart", "HelpModel + KeyMap"],
          ["timer.dart / stopwatch.dart", "Countdown / elapsed time"],
          ["paginator.dart", "Page dot indicator"],
          ["gradient.dart", "Per-character gradient text"],
          ["canvas.dart", "Canvas compositing with z-index"],
          ["tabs.dart", "TabsModel tabbed interface"],
          ["border_style.dart", "All Border variants + titles + colours"],
          ["word_wrap.dart", "Style.wordWrap at multiple widths"],
          ["sgr_attrs.dart", "SGR text attributes + Style.inherit()"],
          ["mouse.dart", "Mouse click / scroll events"],
          ["exec_cmd.dart", "External editor via execProcess"],
          ["http.dart", "HTTP fetch with spinner"],
          ["file_log.dart", "Write diagnostics to a file, not the UI"],
          ["form.dart", "huh-style fields, validation, wizard, dynamic pages"],
          ["hot_reload.dart", "A counter to change while `dart_tui dev` runs it"],
          ["devtools.dart", "A login form to watch with `dart_tui devtools`"],
          ["sync_prompts.dart", "Prompts in code that is not async"],
          ["cli_logger.dart / cli_tasks.dart", "`Logger` prompts and progress / a live task list"],
          ["cli_app/notes.dart", "A notes CLI with `CliRunner`, completions and tests"],
          ["gmail/main.dart", "A two-pane mail reader with `CellLayout` (needs the `gws` CLI)"],
          ["showcase.dart / all_features.dart", "Component galleries"],
        ],
      },
      {
        type: "prose",
        md: "Plus more: `window_size`, `fullscreen`, `cursor_style`, `pipe`, `send_msg`, `realtime`, `prevent_quit`, `sequence`, `focus_blur`, `vanish`, `print_key`, `views`, `set_window_title`, `altscreen_toggle`, `prompts_chain`, `shopping_list`, `package_manager`, `composable_views`, `color_profile`, `result`, `isbn_form`, `list_simple`, `list_default`, `pager`. `example/bench_quick_exit.dart` prints one line and exits, for startup benchmarks.",
      },
      { type: "heading", text: "A complete app: pubgrade" },
      { type: "gif", src: "pubgrade.gif" },
      {
        type: "prose",
        md: "[pubgrade](https://github.com/codenameakshay/dart_tui/tree/main/apps/pubgrade) upgrades the dependencies of a Dart or Flutter project. Press `c` to read what changed between your version and the new one, with breaking changes marked. Then apply, test, and roll back with one key when something breaks. It uses `renderMarkdown` in a `ViewportModel` for changelogs, `ModalModel` and `DialogModel` for help and questions, and `CellLayout` for the picker. It uses `CliRunner` and `Logger` for its commands, and `TuiTester` for its tests. It is not on pub.dev, and its name can still change:",
      },
      {
        type: "code",
        lang: "bash",
        code: `dart pub global activate --source git https://github.com/codenameakshay/dart_tui --git-path apps/pubgrade\npubgrade    # in the folder with your pubspec.yaml`,
      },
    ],
    related: ["installation", "showcase"],
  },
  {
    slug: "performance",
    name: "Performance",
    category: "guides",
    order: 12,
    featured: true,
    tagline:
      "How long a frame and a start take, and how to measure it yourself.",
    description:
      "dart_tui writes only what changed and keeps work from the last frame. This page shows what that saves, and how much faster a compiled program starts.",
    blocks: [
      { type: "heading", text: "Why not print every frame" },
      {
        type: "prose",
        md: "Reprint-the-screen loops pay for every cell on every tick. dart_tui writes only the lines that changed, or only the changed cells with the cell renderer. It measures grapheme width without reallocating on every call. Components such as TextArea and Viewport also cache their row models, so each update and view does less work.",
      },
      { type: "heading", text: "Run the benches" },
      {
        type: "code",
        lang: "bash",
        code: `make bench-hotpath                  # or: dart run tool/hotpath_bench.dart
make bench-startup-pty              # first visible frame via tool/bench_command.py
make bench EXAMPLE=simple           # 3 runs via tool/startup_bench.dart
bash tool/build.sh --kernel example/simple.dart`,
      },
      {
        type: "table",
        headers: ["Workload", "Naive", "dart_tui", "Ratio"],
        rows: [
          ["getWidth plain x10000", "37845 µs", "3023 µs", "12.5x"],
          ["getWidth ANSI x10000", "46039 µs", "4759 µs", "9.7x"],
          ["textarea update+view x300", "27304 µs", "5817 µs", "4.7x"],
          ["viewport soft-wrap scroll+view x20", "36358 µs", "1880 µs", "19.3x"],
          ["decoder plain 100000 bytes", "7856571 µs", "11574 µs", "678.8x"],
        ],
      },
      { type: "heading", text: "Startup (first visible frame)" },
      {
        type: "table",
        headers: ["Mode", "Median first visible"],
        rows: [
          ["`dart run` on the source", "840 ms"],
          ["Kernel snapshot", "132 ms"],
          ["`dart compile exe`", "11 ms"],
        ],
      },
      {
        type: "callout",
        variant: "note",
        md: "Both tables are from one run on 23 December 2026: a Mac with an Apple chip, Dart 3.14.4, with other programs running. Startup is the median of 5 runs of `example/simple.dart`. Naive is the simple version of the same work in `tool/hotpath_bench.dart`, not another package. Your numbers will differ, so run the benchmarks yourself.",
      },
      {
        type: "prose",
        md: "For the full audit vs `e00de92`, see [docs/performance.md](https://github.com/codenameakshay/dart_tui/blob/main/docs/performance.md).",
      },
    ],
    related: ["installation", "architecture"],
  },
];
