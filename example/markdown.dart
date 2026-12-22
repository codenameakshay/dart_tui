// Markdown in the terminal: headings, lists, tables, quotes, code and links.
//
//   dart run example/markdown.dart                  the sample below
//   dart run example/markdown.dart CHANGELOG.md     any file
//   dart run example/markdown.dart | cat            plain text in a pipe

import 'dart:io';

import 'package:dart_tui/dart_tui.dart';

const _sample = '''
# dart_tui *markdown*

Render a **README**, a changelog or any other markdown with
`renderMarkdown()`: *styled*, ~~cut off~~ wrapped to the width you give it, with
[clickable links](https://pub.dev/packages/dart_tui).

## What it reads

- Headings, **bold**, *italic*, ~~strikethrough~~ and `inline code`
- Nested lists
  1. ordered
  2. and unordered
     - to any sensible depth
- [x] Task lists
- [ ] Footnotes

> Quotes keep their bar on every line, also when the text is long enough to
> wrap in a narrow terminal.
>
> > And they nest.

## Tables

| Component | Input | What it is for |
|:----------|:-----:|----------------|
| `ViewportModel` | keys, mouse | Scrolling text, such as this page |
| `TableModel` | keys, mouse | Rows that you can select |
| `LineChartModel` | none | Trends, drawn with braille dots 📈 |

A table that is too wide shrinks its columns and wraps the cells. In a very
narrow terminal each row becomes a short list.

## Code

```dart
final page = ViewportModel(
  content: renderMarkdown(source, width: 72),
  width: 72,
  height: 20,
);
```

---

### Safe with text from outside

Escape codes in the input are removed, and only `http`, `https` and `mailto`
links are clickable. Broken markdown never throws.
''';

Future<void> main(List<String> args) async {
  final String source;
  if (args.isEmpty) {
    source = _sample;
  } else {
    try {
      source = File(args.first).readAsStringSync();
    } on FileSystemException catch (error) {
      stderr.writeln('${error.message}: ${args.first}');
      exitCode = 1;
      return;
    }
  }
  if (!stdout.hasTerminal) {
    format(source);
    return;
  }
  await Program(options: [withAltScreen()]).run(MarkdownViewer(source));
}

final class MarkdownViewer extends Model {
  MarkdownViewer(
    this.source, {
    ViewportModel? page,
    this.windowWidth = 0,
    this.windowHeight = 0,
  }) : page = page ?? ViewportModel(width: 0, height: 0);

  final String source;
  final ViewportModel page;
  final int windowWidth;
  final int windowHeight;

  /// The page for a [width] x [height] window, at the same place in the text.
  MarkdownViewer _layout(int width, int height) {
    final margin = width >= 6 ? 2 : 0;
    final footer = height >= 3 ? 2 : 0;
    final textWidth = (width - margin * 2).clamp(1, 90);
    final pageHeight = (height - footer).clamp(1, height < 1 ? 1 : height);
    final next = ViewportModel(
      content: renderMarkdown(source, width: textWidth),
      width: textWidth,
      height: pageHeight,
    );
    final line =
        page.atTop ? 0 : page.scrollPercent * (next.totalLines - next.height);
    return MarkdownViewer(
      source,
      page: next.scrollTo(line.round()),
      windowWidth: width,
      windowHeight: height,
    );
  }

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case WindowSizeMsg(:final width, :final height):
        return (_layout(width, height), null);
      case BackgroundColorMsg():
        if (windowWidth <= 0 || windowHeight <= 0) return (this, null);
        // Colours are chosen when the text is rendered, so render it again.
        return (_layout(windowWidth, windowHeight), null);
      case KeyMsg(key: 'q' || 'ctrl+c' || 'esc'):
        return (this, () => quit());
      default:
        final (next, cmd) = page.update(msg);
        return (
          MarkdownViewer(
            source,
            page: next as ViewportModel,
            windowWidth: windowWidth,
            windowHeight: windowHeight,
          ),
          cmd,
        );
    }
  }

  @override
  View view() {
    if (windowWidth <= 0 || windowHeight <= 0) return newView('');
    final pad = windowWidth >= 6 ? '  ' : '';
    final lines = [
      for (final line in page.view().content.split('\n')) '$pad$line',
    ];
    if (windowHeight >= 3) {
      final percent = (page.scrollPercent * 100).round();
      final help =
          truncate('↑/↓ scroll · space page · q quit   $percent%', page.width);
      lines
        ..add('')
        ..add('$pad${const Style(isDim: true).render(help)}');
    }
    return newView(lines.join('\n'));
  }
}
