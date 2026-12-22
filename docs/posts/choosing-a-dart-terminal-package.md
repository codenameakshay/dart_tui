---
title: "Choosing a Dart package for terminal programs"
published: false
description: "Seven Dart packages for prompts, command-line tools and full-screen terminal apps, and when to pick each one."
tags: dart, cli, terminal, opensource
---

**DRAFT: not published. The numbers are from 22 December 2026. Check them again
before posting.**

You want your Dart program to ask a question, show a spinner, or fill the whole
terminal. pub.dev has several packages for that. They look alike in search
results, but they do different jobs.

I work on one of them, dart_tui, so read this with that in mind. Every fact here
comes from a [comparison page](https://github.com/codenameakshay/dart_tui/blob/main/docs/choosing-a-dart-terminal-package.md)
that links to its sources.

## The short answer

- **A few prompts, a spinner and coloured logs:** use
  [mason_logger](https://pub.dev/packages/mason_logger).
- **A full-screen app, and you know Flutter:** use
  [nocterm](https://pub.dev/packages/nocterm).
- **Tab completion for a tool that already uses `CommandRunner`:** use
  [cli_completion](https://pub.dev/packages/cli_completion).
- **Your own drawing and key handling:** use
  [dart_console](https://pub.dev/packages/dart_console).
- **Prompts, commands and full-screen apps from one package:** look at
  [dart_tui](https://pub.dev/packages/dart_tui).

Two more names come up often: [interact](https://pub.dev/packages/interact) and
[prompts](https://pub.dev/packages/prompts). Both still install on Dart 3. Their
last releases were in 2023 and 2021.

## How much each one is used

| Package | Downloads (30 days) | Latest version |
|---|---|---|
| mason_logger | 1,494,328 | 0.3.6, Sep 2026 |
| prompts | 1,252,117 | 2.0.0, Jun 2021 |
| cli_completion | 871,624 | 0.7.0, Dec 2026 |
| dart_console | 447,252 | 5.1.2, Oct 2026 |
| interact | 362,558 | 2.2.0, Feb 2023 |
| nocterm | 214,181 | 0.9.0, Aug 2026 |
| dart_tui | 5,436 | 3.6.0, Dec 2026 |

These are pub.dev numbers from 22 December 2026. They include CI machines, so
they do not count people.

## Asking a question

With mason_logger, a prompt is one synchronous call:

```dart
import 'package:mason_logger/mason_logger.dart';

void main() {
  final logger = Logger();
  final name = logger.prompt('Project name?', defaultValue: 'my_app');
  logger.success('Created $name');
}
```

dart_tui has a `Logger` with the same shape. Its prompts are async, and each has
a synchronous twin:

```dart
import 'package:dart_tui/cli.dart';

Future<void> main() async {
  final logger = Logger();
  final name = await logger.prompt('Project name?', defaultValue: 'my_app');
  logger.success('Created $name');
}
```

One difference shows up in scripts and CI. With no terminal, mason_logger stops
with a clear error. dart_tui asks a plain text question and reads a line.

## Filling the screen

nocterm and dart_tui both do this, in different styles.

nocterm works like Flutter. You write components, call `setState`, and lay things
out with `Row`, `Column` and `Expanded`. It also has markdown, images, navigation,
dialogs and text selection.

dart_tui follows the Elm style. You write a model, an `update` function that
returns the next model, and a `view` function for what to draw. It has 28
components, such as a table, a tree, charts, dialogs and a command palette, and
it shows markdown and images too. Its flexible
layout is newer than nocterm's.

Both reload your code while the app runs, and both have test tools that send keys
and read the screen. nocterm shows frame times, memory and CPU in an overlay on
the app. dart_tui shows messages, commands and frames in a second terminal.

## Where dart_tui is weaker

- It is young. The first release was in March 2026.
- It has the fewest downloads of the seven, and one person maintains it.
- Its flexible layout is newer than nocterm's, with fewer layout components.
- CI tests it in a real Windows console, but it was not tested on Windows 10.

If one of these matters to you, pick one of the others.

## Read more

The [full comparison](https://github.com/codenameakshay/dart_tui/blob/main/docs/choosing-a-dart-terminal-package.md)
also covers tab completion, mouse support, colour detection and Windows. If
something in it is wrong, please
[open an issue](https://github.com/codenameakshay/dart_tui/issues).
