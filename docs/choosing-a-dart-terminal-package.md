# Choosing a Dart terminal package

Seven Dart packages help you build terminal programs. They solve different
problems, so the right one depends on what you are making.

The dart_tui project wrote this page, so check it. The tables link to the
source behind each claim. It describes dart_tui 3.7.0. The numbers, and the
versions of the other packages, are from 22 December 2026.

## Which one should I use?

- **A few prompts, a spinner and coloured logs in a command-line tool:**
  mason_logger. It is small, synchronous and the most downloaded package here.
- **A full-screen app, and you know Flutter:** nocterm. It has the same widget
  style, a real layout system and the most built-in pieces for big screens.
- **Tab completion for a tool that already uses `CommandRunner`:**
  cli_completion. It does that one job for bash and zsh.
- **Your own drawing and key handling:** dart_console. It gives you the cursor,
  colours, raw keys and tables, and leaves the rest to you.
- **Prompts, commands, completions and full-screen apps from one package, or the
  Elm style:** dart_tui. It is the youngest package here and has few users. Read
  [where it is weaker](#where-dart_tui-is-weaker) first.
- **You already use interact or prompts:** both still install and pass analysis
  on Dart 3.13. For new code, note that their last releases were in 2023 and
  2021.

You can also mix them. dart_tui, nocterm, mason_logger and dart_console install
together in one project at the versions below.

## How to read the tables

"Not found" means "not found in the docs or source at this version". It does not
mean "impossible". Links go to the exact released version.

## What each one is

| Package | Style | What it is for |
|---|---|---|
| dart_tui | [Elm style](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/model.dart#L32): model, update, view | Prompts, command-line tools and full-screen apps |
| nocterm | [Flutter style](https://github.com/Norbert515/nocterm/blob/v0.9.0/README.md#quick-start): components and `setState` | Full-screen apps |
| mason_logger | [Method calls](https://github.com/felangel/mason/blob/mason_logger-v0.3.6/packages/mason_logger/README.md) on a `Logger` | Logs, prompts and progress in a tool |
| interact | [Prompt objects](https://github.com/frencojobs/interact/blob/v2.2.0/README.md#components) with `interact()` | Prompts, spinners and progress bars |
| prompts | [Functions](https://github.com/thosakwe/prompts/blob/2.0.0/lib/prompts.dart#L41) | Simple questions |
| dart_console | [Method calls](https://github.com/onepub-dev/dart_console/blob/5.1.2/README.md) on a `Console` | Low-level terminal control |
| cli_completion | [A base class](https://github.com/VeryGoodOpenSource/cli_completion/blob/v0.7.0/README.md) for your `CommandRunner` | Tab completion |

## Use and activity

Downloads are pub.dev's 30-day count. They include CI machines and packages that
depend on the package, so they do not count people.

| Package | Likes | Downloads (30 days) | GitHub stars |
|---|---|---|---|
| [dart_tui](https://pub.dev/packages/dart_tui/score) | 7 | 5,436 | [19](https://github.com/codenameakshay/dart_tui) |
| [nocterm](https://pub.dev/packages/nocterm/score) | 72 | 214,181 | [414](https://github.com/Norbert515/nocterm) |
| [mason_logger](https://pub.dev/packages/mason_logger/score) | 53 | 1,494,328 | [1,139](https://github.com/felangel/mason) (all of mason) |
| [interact](https://pub.dev/packages/interact/score) | 95 | 362,558 | [92](https://github.com/frencojobs/interact) |
| [prompts](https://pub.dev/packages/prompts/score) | 29 | 1,252,117 | [38](https://github.com/thosakwe/prompts) |
| [dart_console](https://pub.dev/packages/dart_console/score) | 147 | 447,252 | [19](https://github.com/onepub-dev/dart_console), and [261](https://github.com/timsneath/dart_console) on the original repo |
| [cli_completion](https://pub.dev/packages/cli_completion/score) | 72 | 871,624 | [53](https://github.com/VeryGoodOpenSource/cli_completion) |

| Package | Latest version | First release | Releases in the last 12 months |
|---|---|---|---|
| [dart_tui](https://pub.dev/packages/dart_tui/versions) | 3.7.0, 23 Dec 2026 | Mar 2026 | 14 |
| [nocterm](https://pub.dev/packages/nocterm/versions) | 0.9.0, 10 Aug 2026 | Sep 2025 | 18 |
| [mason_logger](https://pub.dev/packages/mason_logger/versions) | 0.3.6, 15 Sep 2026 | Nov 2021 (0.1.0 in Jul 2022) | 3 |
| [interact](https://pub.dev/packages/interact/versions) | 2.2.0, 5 Feb 2023 | Dec 2020 | 0 |
| [prompts](https://pub.dev/packages/prompts/versions) | 2.0.0, 5 Jun 2021 | May 2018 | 0 ([repo archived](https://github.com/thosakwe/prompts)) |
| [dart_console](https://pub.dev/packages/dart_console/versions) | 5.1.2, 26 Oct 2026 | Aug 2019 | 5 |
| [cli_completion](https://pub.dev/packages/cli_completion/versions) | 0.7.0, 10 Dec 2026 | Dec 2022 | 2 |

## What it adds to your project

| Package | Dart SDK | Direct dependencies | Licence |
|---|---|---|---|
| dart_tui | [3.5 or later](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/pubspec.yaml) | 4 | [MIT](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/LICENSE) |
| nocterm | [3.5 or later](https://github.com/Norbert515/nocterm/blob/v0.9.0/pubspec.yaml) | 14 | [MIT](https://github.com/Norbert515/nocterm/blob/v0.9.0/LICENSE) |
| mason_logger | [3.10 or later](https://github.com/felangel/mason/blob/mason_logger-v0.3.6/packages/mason_logger/pubspec.yaml) | 3 | [MIT](https://github.com/felangel/mason/blob/mason_logger-v0.3.6/packages/mason_logger/LICENSE) |
| interact | [2.18 or later](https://github.com/frencojobs/interact/blob/v2.2.0/pubspec.yaml) | 3 | [MIT](https://github.com/frencojobs/interact/blob/v2.2.0/LICENSE) |
| prompts | [2.12 or later](https://github.com/thosakwe/prompts/blob/2.0.0/pubspec.yaml) | 2 | [MIT](https://github.com/thosakwe/prompts/blob/2.0.0/LICENSE) |
| dart_console | [3.10 or later](https://github.com/onepub-dev/dart_console/blob/5.1.2/pubspec.yaml) | 4 | [BSD-3-Clause](https://github.com/onepub-dev/dart_console/blob/5.1.2/LICENSE) |
| cli_completion | [3.14 or later](https://github.com/VeryGoodOpenSource/cli_completion/blob/v0.7.0/pubspec.yaml) | 5 | [MIT](https://github.com/VeryGoodOpenSource/cli_completion/blob/v0.7.0/LICENSE) |

interact and prompts declare `<3.0.0`. Pub still installs them on Dart 3, because
they use null safety. interact 2.2.0 does not install next to mason_logger 0.3.6
or dart_console 5.1.2: it needs an older dart_console, which needs an older
win32.

## Prompts

| Package | Prompts | Synchronous |
|---|---|---|
| dart_tui | [Text, yes/no, pick one, pick many](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/prompts.dart#L59), [forms](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/forms/form.dart#L150) and a [mason_logger-shaped `Logger`](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/cli.dart#L141) | [Yes](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/prompts.dart#L245) ([same for `Logger`](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/cli.dart#L550)), and async |
| nocterm | One-shot prompts: not found. You build the screen from parts such as [`TextField`](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/components/text_field.dart#L109) | Not found |
| mason_logger | [Text, hidden text, list of texts, yes/no, pick one, pick many](https://github.com/felangel/mason/blob/mason_logger-v0.3.6/packages/mason_logger/lib/src/mason_logger.dart#L185) | [Yes](https://github.com/felangel/mason/blob/mason_logger-v0.3.6/packages/mason_logger/lib/src/mason_logger.dart#L185) |
| interact | [Text, password, yes/no, pick one, pick many, sort](https://github.com/frencojobs/interact/blob/v2.2.0/README.md#components) | [Yes](https://github.com/frencojobs/interact/blob/v2.2.0/lib/src/framework/component.dart#L39) |
| prompts | [Text, hidden text, yes/no, numbers, pick one](https://github.com/thosakwe/prompts/blob/2.0.0/lib/prompts.dart#L41) | [Yes](https://github.com/thosakwe/prompts/blob/2.0.0/README.md) |
| dart_console | [Read a line](https://github.com/onepub-dev/dart_console/blob/5.1.2/lib/src/console.dart#L606) or [a key](https://github.com/onepub-dev/dart_console/blob/5.1.2/lib/src/console.dart#L370). Ready-made questions: not found | [Yes](https://github.com/onepub-dev/dart_console/blob/5.1.2/lib/src/console.dart#L606), and [a key stream](https://github.com/onepub-dev/dart_console/blob/5.1.2/lib/src/console.dart#L533) |
| cli_completion | Not found | Not found |

## Progress and task lists

| Package | Spinners and progress | Several tasks at once |
|---|---|---|
| dart_tui | [One-line progress](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/cli.dart#L386), [spinner](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/gum.dart#L78), [bar](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/bubbles/progress.dart#L57) | [Task list](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/cli.dart#L411) with nested steps and output |
| nocterm | [Progress bar](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/components/progress_bar.dart#L15) for full-screen apps | Not found |
| mason_logger | [One-line progress](https://github.com/felangel/mason/blob/mason_logger-v0.3.6/packages/mason_logger/lib/src/progress.dart#L59) with elapsed time | Not found |
| interact | [Spinner](https://github.com/frencojobs/interact/blob/v2.2.0/lib/src/spinner.dart#L11) and [bar](https://github.com/frencojobs/interact/blob/v2.2.0/lib/src/progress.dart#L12) | [Several spinners](https://github.com/frencojobs/interact/blob/v2.2.0/lib/src/multi_spinner.dart#L5) or [bars](https://github.com/frencojobs/interact/blob/v2.2.0/lib/src/multi_progress.dart#L5) |
| prompts | Not found | Not found |
| dart_console | [Progress bar](https://github.com/onepub-dev/dart_console/blob/5.1.2/lib/src/progressbar.dart#L25) with a spinner | Not found |
| cli_completion | Not found | Not found |

## Commands and tab completion

Most Dart tools get commands and help from
[`package:args`](https://pub.dev/packages/args). You can use it with any package
here.

| Package | Commands and help | Tab completion |
|---|---|---|
| dart_tui | [`CliRunner`](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/cli_runner.dart#L54), built on args | [bash, zsh and fish](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/cli_completion.dart#L6) |
| cli_completion | [Your args `CommandRunner`](https://github.com/VeryGoodOpenSource/cli_completion/blob/v0.7.0/lib/src/command_runner/completion_command_runner.dart#L27) | [bash and zsh](https://github.com/VeryGoodOpenSource/cli_completion/blob/v0.7.0/lib/src/system_shell.dart#L10) |
| The other five | Not found | Not found |

cli_completion [installs its script on the first run](https://github.com/VeryGoodOpenSource/cli_completion/blob/v0.7.0/lib/src/command_runner/completion_command_runner.dart#L69)
unless you turn that off. dart_tui installs it only when the user runs
`completion install`. PowerShell completion was not found in either.

## Full-screen apps

| Package | Full screen | Layout |
|---|---|---|
| dart_tui | [Yes](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/program.dart#L580) | [Flexible rows and columns](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/layout.dart#L277), and [joined blocks of text](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/bubbles/style.dart#L1927) |
| nocterm | [Yes](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/binding/terminal_binding.dart#L153) | [`Row`, `Column`, `Expanded`](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/components/basic.dart#L183), [`Stack`](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/components/render_stack.dart#L319), as in Flutter |
| dart_console | [The parts](https://github.com/onepub-dev/dart_console/blob/5.1.2/lib/src/console.dart#L113), and you write the loop ([example editor](https://github.com/onepub-dev/dart_console/blob/5.1.2/example/kilo.dart)) | [Tables](https://github.com/onepub-dev/dart_console/blob/5.1.2/lib/src/table.dart#L56) and [aligned text](https://github.com/onepub-dev/dart_console/blob/5.1.2/lib/src/console.dart#L343) |
| The other four | Not found | Not found |

| Package | Ready-made components |
|---|---|
| dart_tui | [See the list](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/README.md#component-library), with table, tree, tabs, filtered list, file picker, text area, charts, [modals, dialogs and toasts](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/bubbles/overlay.dart#L103), [a command palette](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/bubbles/command_palette.dart#L307) and [split panes](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/bubbles/split_pane.dart#L72). Also [markdown](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/markdown.dart#L287) and [images](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/bubbles/image.dart#L58): real pictures in Ghostty and kitty, half blocks or alt text elsewhere |
| nocterm | [Text field, lists, scrollbars](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/nocterm.dart), [markdown](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/components/markdown_text.dart#L31), [images](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/components/image.dart#L346), [navigation](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/navigation/navigator.dart#L14), [dialogs](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/navigation/navigator.dart#L342), [text selection](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/components/selection_area.dart#L29), [an embedded terminal](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/components/terminal_xterm.dart#L12). Table, tree, tabs, toasts, a command palette and split panes: not found |
| dart_console | [Table](https://github.com/onepub-dev/dart_console/blob/5.1.2/lib/src/table.dart#L56), [calendar](https://github.com/onepub-dev/dart_console/blob/5.1.2/lib/src/calendar.dart#L8), [progress bar](https://github.com/onepub-dev/dart_console/blob/5.1.2/lib/src/progressbar.dart#L25) |

| Package | Mouse | Inline mode |
|---|---|---|
| dart_tui | [Off until you turn it on](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/program.dart#L613). Your app gets mouse messages, and [lists](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/bubbles/list.dart#L288), tables and trees handle clicks and the wheel. [Parts of the text can be clickable](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/bubbles/mouse_zones.dart#L83) | [Yes](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/program.dart#L574) |
| nocterm | [On by default](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/binding/terminal_binding.dart#L164), with [tap, double tap, long press](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/components/gesture_detector.dart#L33) and [hover](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/components/mouse_region.dart#L26) | Not found. [It starts on the alternate screen](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/binding/terminal_binding.dart#L153) |
| dart_console | Not found | You control what is drawn |

Inline mode means the app draws below your shell history instead of taking over
the screen. mason_logger, interact and prompts also draw inline.

nocterm can also [run in a browser](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/backend/web_backend.dart).
Browser support was not found in dart_tui.

## Development and tests

| Package | Hot reload | Inspector | Test tools |
|---|---|---|---|
| dart_tui | [`dart_tui dev`](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/dev/dev.dart#L21) keeps the app's state | [`dart_tui devtools`](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/dev/devtools.dart#L25), in a second terminal: messages, commands, frames and their times | [`TuiTester`](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/testing.dart#L168) sends keys and reads the screen, with [golden files](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/testing.dart#L595) |
| nocterm | [`dart --enable-vm-service`](https://github.com/Norbert515/nocterm/blob/v0.9.0/docs-site/content/docs/fundamentals/hot-reload.mdx) keeps the app's state | [Debug overlay](https://github.com/Norbert515/nocterm/blob/v0.9.0/docs-site/content/docs/fundamentals/debug-overlay.mdx) in the app (Ctrl+G): frame rate, build, layout and paint times, memory and CPU, and it colours what repaints. `nocterm logs` shows logs in a second terminal | [`testNocterm`](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/test/nocterm_tester.dart#L291) sends keys and reads the screen, with [snapshots](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/test/matchers.dart#L288) |
| The other five | Not found | Not found | Not found as a public library |

## Pipes, CI and colour

| Package | With no terminal | Colour detection |
|---|---|---|
| dart_tui | [Plain mode](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/plain.dart#L20): prompts ask plain line questions (numbered for choices), with no escape codes | [`NO_COLOR`, `FORCE_COLOR`, `TERM` and more](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/lib/src/color_detect.dart#L7) |
| nocterm | Plain mode: not found. It [assumes 80×24](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/backend/stdio_backend.dart#L90) and draws as usual | [True colour or 256 colours](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/utils/terminal_color_support_internal.dart#L3). `NO_COLOR`: not found |
| mason_logger | [Progress stops moving](https://github.com/felangel/mason/blob/mason_logger-v0.3.6/packages/mason_logger/lib/src/progress.dart#L72). `prompt` and `confirm` [throw a clear error](https://github.com/felangel/mason/blob/mason_logger-v0.3.6/packages/mason_logger/lib/src/mason_logger.dart#L542); the others throw a [`StdinException`](https://github.com/felangel/mason/blob/mason_logger-v0.3.6/packages/mason_logger/lib/src/mason_logger.dart#L345) when input is piped | [On or off](https://github.com/dart-lang/tools/blob/io-v1.1.0/pkgs/io/lib/src/ansi_code.dart#L20), from `package:io`. `NO_COLOR`: not found |
| interact | Not found. A piped `Select` still [wrote cursor codes](https://github.com/frencojobs/interact/blob/v2.2.0/lib/src/select.dart#L65) | [On or off](https://github.com/frencojobs/tint/blob/v2.0.1/lib/src/supports_ansi_io.dart#L9), from `package:tint`. `NO_COLOR`: not found |
| prompts | [Numbered choices](https://github.com/thosakwe/prompts/blob/2.0.0/lib/prompts.dart#L391) without ANSI support. Piped input [throws](https://github.com/thosakwe/prompts/blob/2.0.0/lib/prompts.dart#L60) | [On or off](https://github.com/dart-lang/tools/blob/io-v1.1.0/pkgs/io/lib/src/ansi_code.dart#L20), from `package:io`, and a `color` flag. `NO_COLOR`: not found |
| dart_console | [The progress bar is not drawn](https://github.com/onepub-dev/dart_console/blob/5.1.2/lib/src/progressbar.dart#L68). [Key reads stop at the end of input](https://github.com/onepub-dev/dart_console/blob/5.1.2/lib/src/console.dart#L390) | Not found |
| cli_completion | Does not draw a screen | Does not apply |

The piped results are from small test programs run on macOS on 22 December 2026.

## Windows

| Package | What the source and CI show |
|---|---|
| dart_tui | [CI runs the unit tests on Windows](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/.github/workflows/ci.yml#L13), and [keys, emoji, resizing, prompts and child processes in a real console](https://github.com/codenameakshay/dart_tui/blob/v3.7.0/tool/windows_console_test.py) (ConPTY). Most of them also passed in Windows Terminal and in the classic console on Windows 11, but not in CI. Windows 10: not tested |
| nocterm | [Has its own Windows key and mouse reader](https://github.com/Norbert515/nocterm/blob/v0.9.0/lib/src/backend/win32_ansi_stdin.dart#L8), and [lists Windows as supported](https://github.com/Norbert515/nocterm/blob/v0.9.0/docs-site/content/docs/index.mdx). A Windows CI job: not found |
| mason_logger | [Has Windows raw-mode code](https://github.com/felangel/mason/blob/mason_logger-v0.3.6/packages/mason_logger/lib/src/ffi/windows_terminal.dart#L7). A Windows CI job: not found |
| interact | Uses the Windows code in dart_console 1.x. A CI test job: not found |
| prompts | [Arrow-key choice is off on Windows](https://github.com/thosakwe/prompts/blob/2.0.0/lib/prompts.dart#L305). You type a number instead |
| dart_console | [CI runs tests on Windows, x64 and ARM64](https://github.com/onepub-dev/dart_console/blob/5.1.2/.github/workflows/dart.yml#L25-L26) |
| cli_completion | [Recognises bash on Windows](https://github.com/VeryGoodOpenSource/cli_completion/blob/v0.7.0/lib/src/system_shell.dart#L51). A Windows CI job: not found |

## Where dart_tui is weaker

- **It is young.** The first release was in March 2026. It has had two major
  versions with breaking changes since then.
- **It has few users.** It has the fewest downloads and likes on this page.
- **One person maintains it.** On 22 December 2026, GitHub credited one account
  with all but 4 of the commits it linked to an account.
- **Layout is newer.** Flexible rows and columns arrived in 3.6.0. nocterm has had
  them for longer and has more layout components.
- **Windows is proven only in part.** Windows 10, a real keyboard and mouse, and
  the terminal in VS Code were not tested.
- **Browser support was not found.** nocterm has it.
- **Markdown and images are new,** since 3.6.0. Real pictures were tested in Ghostty
  only.

## When another package is the better choice

- **nocterm** beats dart_tui for large screens with nested layout, for mouse-heavy
  apps, and for teams that already think in Flutter widgets.
- **mason_logger** beats dart_tui when you need a few prompts and logs. It has a
  smaller API and far more use behind it. dart_tui's
  [migration guide](https://dart-tui.vercel.app/guides/migrating-from-mason-logger)
  lists the differences.
- **cli_completion** beats dart_tui when you have a `CommandRunner`, want only
  completion and can require Dart 3.14.
- **dart_console** beats dart_tui when you want no framework, or need tests on
  Windows ARM64 in CI.
- **interact** has a sort prompt and several progress bars at once, which are not
  ready-made in dart_tui.

## Check the numbers

Replace `nocterm` with any package name:

```bash
curl -s https://pub.dev/api/packages/nocterm        # versions, dates, dependencies
curl -s https://pub.dev/api/packages/nocterm/score  # likes and 30-day downloads
curl -s https://api.github.com/repos/Norbert515/nocterm  # stars, archived or not
```

The numbers were fetched on 22 December 2026 at 20:07 UTC. For the other six packages, the source in the pub.dev archive matched
the Git tag linked here.

Is something wrong or out of date?
[Open an issue](https://github.com/codenameakshay/dart_tui/issues).
