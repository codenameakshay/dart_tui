# dart_tui

[![pub.dev](https://img.shields.io/pub/v/dart_tui.svg)](https://pub.dev/packages/dart_tui)
[![Dart SDK](https://img.shields.io/badge/dart-%3E%3D3.5-blue)](https://dart.dev)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](https://github.com/codenameakshay/dart_tui/blob/main/LICENSE)

Build terminal programs in Dart: a script that asks a few questions, a tool with commands, or an app that fills the screen.

## Start in one minute

You need Dart 3.5 or later. Run these commands, and press Enter at each question.

In zsh or bash:

```bash
dart pub global activate dart_tui
export PATH="$PATH:$HOME/.pub-cache/bin"
dart_tui create
cd my_app
dart_tui dev
```

In PowerShell:

```powershell
dart pub global activate dart_tui
$env:PATH += ";$env:LOCALAPPDATA\Pub\Cache\bin"
dart_tui create
cd my_app
dart_tui dev
```

The second line lets the shell find `dart_tui`, in this window only. To keep it, add that line to `~/.zshrc`, `~/.bashrc` or [your PowerShell profile](https://dart-tui.vercel.app/guides/get-started#install-and-create).

A checklist now runs in your terminal. Leave it open. Change the title `Checklist` in `lib/my_app.dart` and save. The running app changes, and the items you ticked stay ticked. A reload keeps the state, so a changed starting value, such as a new item in the list, shows only after a restart.

![dart_tui create makes a project, and dart_tui dev shows a change without a restart](https://dart-tui.vercel.app/gifs/start.gif)

The project comes with tests: `dart test` runs them.

Next: [what `create` can make](https://dart-tui.vercel.app/guides/get-started), [hot reload](https://dart-tui.vercel.app/guides/hot-reload), or [all guides](https://dart-tui.vercel.app/guides).

## A real app: pubgrade

[pubgrade](https://github.com/codenameakshay/dart_tui/tree/main/apps/pubgrade) is built with dart_tui and is part of this repository. It upgrades the packages of a Dart or Flutter project. You read what changed, apply it and run your tests. If they fail, one key puts your files back.

![pubgrade: read a changelog, apply a breaking upgrade, see the tests fail, and roll back](https://dart-tui.vercel.app/gifs/pubgrade.gif)

It is not on pub.dev, and its name can still change. To try it:

```bash
dart pub global activate --source git https://github.com/codenameakshay/dart_tui --git-path apps/pubgrade
pubgrade --safe --dry-run    # in a folder with a pubspec.yaml: shows the diff, changes nothing
```

More projects: [Made with dart_tui](https://dart-tui.vercel.app/made-with).

## What the code looks like

A model holds the state. `update` takes a message, such as a key press, and returns the next model. `view` returns the text to show. This way to build an app is called the Elm architecture, after the language Elm. [Bubble Tea](https://github.com/charmbracelet/bubbletea), a terminal library for Go, works the same way.

```dart
import 'package:dart_tui/dart_tui.dart';

void main() async {
  await Program(
    options: [withAltScreen()], // use the whole window, and restore it at the end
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

The second value that `update` returns is a `Cmd`: work such as a timer or a request, whose result comes back as a message. See [Model–Update–View](https://dart-tui.vercel.app/guides/mvu-architecture) and [Commands](https://dart-tui.vercel.app/guides/commands).

A script needs no model:

```dart
final name = await promptInput('Project name');
final kind = await promptSelect(['app', 'package'], title: 'What is it?');
if (name == null || kind == null) return; // Esc or Ctrl+C
print('$name is a new $kind.');
```

After each answer, the question folds to one line.

To use dart_tui in a project you already have, run `dart pub add dart_tui`.

## What do you want to do?

| Task | Guide |
|---|---|
| Ask a few questions in a script | [Prompts](https://dart-tui.vercel.app/blocks/prompts) |
| Build a tool with commands, `--help` and tab completion | [Build a CLI with commands](https://dart-tui.vercel.app/guides/cli-commands) |
| Ask for a date, and check the answers | [Ask for a date](https://dart-tui.vercel.app/guides/ask-for-a-date) |
| Show a README or a changelog | [Show markdown in a pane](https://dart-tui.vercel.app/guides/show-markdown) |
| Ask before something is deleted | [Ask before you delete](https://dart-tui.vercel.app/guides/ask-before-you-delete) |
| Let people search your commands | [Add a command palette](https://dart-tui.vercel.app/guides/add-a-command-palette) |
| Show two things side by side | [Split the screen](https://dart-tui.vercel.app/guides/split-the-screen) |
| Show a picture | [Show a picture](https://dart-tui.vercel.app/guides/show-a-picture) |
| Pick colours for light and dark terminals | [Themes](https://dart-tui.vercel.app/guides/themes) |
| Test your app without a terminal | [Testing your app](https://dart-tui.vercel.app/guides/testing) |
| See why your app does what it does | [Inspect a running app](https://dart-tui.vercel.app/guides/devtools) |
| Run it in a pipe (`app \| cat`), in CI or on Windows | [Pipes, CI and Windows](https://dart-tui.vercel.app/guides/pipes-ci-and-windows) |
| Move from mason_logger, interact or prompts | [Migration guide](https://dart-tui.vercel.app/guides/migrating-from-mason-logger) |

## Is it the right package for you?

[Choosing a Dart terminal package](https://dart-tui.vercel.app/guides/choosing-a-dart-terminal-package) compares dart_tui with six other packages, with links to the source. In short:

- If you think in Flutter widgets, or need the app in a browser, nocterm fits better.
- If you need only a few prompts and a spinner, mason_logger is smaller and far more used.
- If you want prompts, commands and full-screen apps from one package, or you like Bubble Tea, dart_tui is made for that.

What to know before you start:

- It is young. The first release was in March 2026, and versions 2.0 and 3.0 had breaking changes.
- One person maintains it.
- Windows: CI runs the tests on Windows and drives the programs in a real console. Windows 10 and the terminal in VS Code are not tested.
- Pictures: real ones were tested in Ghostty only. The support for kitty, iTerm2 and WezTerm follows their documentation or source, and is not tested. Most other terminals show coloured blocks.

[MAINTENANCE.md](https://github.com/codenameakshay/dart_tui/blob/main/MAINTENANCE.md) has the platforms, the versions and what CI checks.

## Component library

Each name links to its page, with a recording and code.

- **Input:** [text input](https://dart-tui.vercel.app/components/text-input), [text area](https://dart-tui.vercel.app/components/text-area), [select list](https://dart-tui.vercel.app/components/select-list), [list with fuzzy filter](https://dart-tui.vercel.app/components/list), [multi-select](https://dart-tui.vercel.app/components/multi-select), [file picker](https://dart-tui.vercel.app/components/file-picker), [forms](https://dart-tui.vercel.app/blocks/forms)
- **Data:** [table](https://dart-tui.vercel.app/components/table), [tree](https://dart-tui.vercel.app/components/tree), [charts](https://dart-tui.vercel.app/components/charts), [viewport](https://dart-tui.vercel.app/components/viewport), [markdown and code](https://dart-tui.vercel.app/blocks/markdown), [images](https://dart-tui.vercel.app/blocks/images)
- **Progress:** [spinner](https://dart-tui.vercel.app/components/spinner), [progress bar](https://dart-tui.vercel.app/components/progress-bar), [timer](https://dart-tui.vercel.app/components/timer), [stopwatch](https://dart-tui.vercel.app/components/stopwatch), [spring animation](https://dart-tui.vercel.app/components/spring)
- **Screen:** [rows and columns](https://dart-tui.vercel.app/guides/text-and-layout), [split panes, scrollbar, status bar and clickable zones](https://dart-tui.vercel.app/blocks/app-chrome), [modals, dialogs and toasts](https://dart-tui.vercel.app/blocks/overlays), [command palette](https://dart-tui.vercel.app/blocks/command-palette), [tabs](https://dart-tui.vercel.app/components/tabs), [help](https://dart-tui.vercel.app/components/help), [paginator](https://dart-tui.vercel.app/components/paginator), [cursor](https://dart-tui.vercel.app/components/cursor), [canvas](https://dart-tui.vercel.app/blocks/canvas)
- **Look:** [styles and borders](https://dart-tui.vercel.app/guides/styling), [themes](https://dart-tui.vercel.app/guides/themes), [gradients](https://dart-tui.vercel.app/guides/colors-and-gradients)

There are three libraries: `package:dart_tui/dart_tui.dart` for apps, prompts and components, `package:dart_tui/cli.dart` for logs and commands, and `package:dart_tui/testing.dart` for tests. The [API reference](https://pub.dev/documentation/dart_tui/latest/) has every class and function.

![A dashboard with live charts, from example/dashboard.dart](https://dart-tui.vercel.app/gifs/dashboard.gif)

## Examples

[example/](https://github.com/codenameakshay/dart_tui/tree/main/example) has a small program for each component and feature. The [example list](https://github.com/codenameakshay/dart_tui/blob/main/example/README.md) has the recordings. To run one:

```bash
git clone https://github.com/codenameakshay/dart_tui
cd dart_tui
dart pub get
dart run example/dashboard.dart
```

## Upgrading

The [changelog](https://github.com/codenameakshay/dart_tui/blob/main/CHANGELOG.md) lists every change. Two major versions need changes to your code:

- **From 2.x to 3.0:** Ctrl+C and Ctrl+Z reach `update` as keys, so your app decides what they do. Each Unicode code point is one key event. Timers and forms check their arguments when you create them. `View.setContent` is gone: assign `view.content`. Default stdin belongs to the main isolate, and `SIGTERM` quits cleanly. `meta` is no longer a dependency. See the [notes for 3.0.0](https://github.com/codenameakshay/dart_tui/blob/main/CHANGELOG.md#300---2026-10-17).
- **From 1.x to 2.0:** `TeaModel`, `LegacyKeyMsg`, `TuiStyle` and `ProgramOptions` are gone. Use `Model`, `KeyPressMsg` or `KeyMsg`, `Style`, and `Program(options: [...])`. See the [notes for 2.0.0](https://github.com/codenameakshay/dart_tui/blob/main/CHANGELOG.md#200---2026-08-08).

## Development

### Prerequisites

- Dart 3.11 or later to work on the package. Apps that use it need Dart 3.5 or later.
- [VHS](https://github.com/charmbracelet/vhs) and [ffmpeg](https://ffmpeg.org), only to record the GIFs.

```bash
make test                     # the unit tests
make analyze                  # dart analyze
make run EXAMPLE=simple       # run example/simple.dart
make help                     # all targets
```

The [example list](https://github.com/codenameakshay/dart_tui/blob/main/example/README.md#working-on-the-examples) says how to add an example and record it. The [performance guide](https://dart-tui.vercel.app/guides/performance) has the benchmarks, and the [architecture notes](https://dart-tui.vercel.app/guides/architecture) explain the event loop and the renderers.

Questions and bugs: [GitHub issues](https://github.com/codenameakshay/dart_tui/issues).

## License

[MIT](https://github.com/codenameakshay/dart_tui/blob/main/LICENSE). The architecture follows [Bubble Tea](https://github.com/charmbracelet/bubbletea), and the styling follows [Lipgloss](https://github.com/charmbracelet/lipgloss), both by [Charm](https://charm.sh).
