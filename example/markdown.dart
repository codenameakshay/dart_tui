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
  final source = args.isEmpty ? _sample : File(args.first).readAsStringSync();
  if (!stdout.hasTerminal) {
    format(source);
    return;
  }
  await Program(options: [withAltScreen()]).run(MarkdownViewer(source));
}

final class MarkdownViewer extends Model {
  MarkdownViewer(this.source, {ViewportModel? page})
      : page = page ?? ViewportModel(width: 0, height: 0);

  final String source;
  final ViewportModel page;

  /// The page for a [width] x [height] window, at the same place in the text.
  MarkdownViewer _layout(int width, int height) {
    final textWidth = (width - 4).clamp(1, 90);
    final next = ViewportModel(
      content: renderMarkdown(source, width: textWidth),
      width: textWidth,
      height: (height - 2).clamp(1, height < 1 ? 1 : height),
    );
    final line =
        page.atTop ? 0 : page.scrollPercent * (next.totalLines - next.height);
    return MarkdownViewer(source, page: next.scrollTo(line.round()));
  }

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case WindowSizeMsg(:final width, :final height):
        return (_layout(width, height), null);
      case BackgroundColorMsg():
        // Colours are chosen when the text is rendered, so render it again.
        return (_layout(page.width + 4, page.height + 2), null);
      case KeyMsg(key: 'q' || 'ctrl+c' || 'esc'):
        return (this, () => quit());
      default:
        final (next, cmd) = page.update(msg);
        return (MarkdownViewer(source, page: next as ViewportModel), cmd);
    }
  }

  @override
  View view() {
    final percent = (page.scrollPercent * 100).round();
    final help =
        truncate('↑/↓ scroll · space page · q quit   $percent%', page.width);
    return newView([
      for (final line in page.view().content.split('\n')) '  $line',
      '',
      '  ${const Style(isDim: true).render(help)}',
    ].join('\n'));
  }
}
