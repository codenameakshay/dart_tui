import 'dart:math' as math;

import 'package:characters/characters.dart';

import '../cmd.dart';
import '../fuzzy.dart';
import '../model.dart';
import '../msg.dart';
import '../view.dart';
import 'key_map.dart';
import 'nested_style.dart';
import 'overlay.dart';
import 'style.dart';
import 'text_input.dart';

/// One entry of a [CommandPaletteModel].
///
/// It carries a [value], a [cmd], both or neither. The palette hands back the
/// command itself, so an app can also tell commands apart by [title].
///
/// ```dart
/// const PaletteCommand('Quit', keywords: ['exit'], cmd: quit)
/// ```
final class PaletteCommand<T> {
  /// A command titled [title]. It can carry a [value], a [cmd], both or
  /// neither. It is not in a group, and it is enabled, unless the arguments say
  /// otherwise.
  const PaletteCommand(
    this.title, {
    this.group = '',
    this.description = '',
    this.keyHint = '',
    this.keywords = const [],
    this.enabled = true,
    this.value,
    this.cmd,
  });

  /// A command for an action that also has a shortcut, so the shortcut is
  /// written once, in the app's [KeyMap].
  ///
  /// [keyHint] is the key of the binding's help. [title] defaults to the
  /// description of that help, and [enabled] to whether the binding is
  /// enabled.
  PaletteCommand.forBinding(
    KeyBinding binding, {
    String? title,
    this.group = '',
    this.description = '',
    this.keywords = const [],
    bool? enabled,
    this.value,
    this.cmd,
  })  : title = title ?? binding.help.description,
        keyHint = binding.help.key,
        enabled = enabled ?? binding.enabled;

  /// What the list shows and the search looks in.
  final String title;

  /// The heading it goes under, such as `Git`. Default `''`, no heading.
  final String group;

  /// A line about the command, shown below the list while it is selected.
  /// The search does not look in it. Default `''`.
  final String description;

  /// The shortcut to show at the end of the row, such as `ctrl+s`. It is only
  /// text: the app handles the key. Default `''`.
  final String keyHint;

  /// More words that find the command, such as `exit` for `Quit`. A search
  /// word has to be the start of one of them. Default none.
  final List<String> keywords;

  /// Whether it can be chosen. A disabled command uses
  /// [CommandPaletteStyles.disabled], and the selection skips it. Default true.
  final bool enabled;

  /// What the app gets when it is chosen. Default null.
  final T? value;

  /// Runs when it is chosen. Default null.
  final Cmd? cmd;

  @override
  String toString() => 'PaletteCommand($title)';
}

/// Style configuration for [CommandPaletteModel].
///
/// Inline text styling applies (colours, bold, italic, underline, etc.); box
/// padding, borders, margins and height are ignored. Set the box around the
/// palette with [ModalStyles.box].
final class CommandPaletteStyles {
  /// Styles of the palette. Each defaults to no styling; [defaults] has
  /// colours.
  const CommandPaletteStyles({
    this.prompt = const Style(),
    this.query = const Style(),
    this.placeholder = const Style(),
    this.rule = const Style(),
    this.group = const Style(),
    this.title = const Style(),
    this.selected = const Style(),
    this.disabled = const Style(),
    this.match = const Style(),
    this.keyHint = const Style(),
    this.description = const Style(),
    this.noResults = const Style(),
  });

  /// [dark] when [isDark] is true, otherwise [light].
  factory CommandPaletteStyles.forDarkBackground(bool isDark) =>
      isDark ? dark : light;

  /// [dark] or [light], by whether the background colour [rgb] (`0xRRGGBB`) is
  /// dark.
  factory CommandPaletteStyles.forBackground(int rgb) =>
      CommandPaletteStyles.forDarkBackground(isDarkRgb(rgb));

  /// Applied to the `>` before the query.
  final Style prompt;

  /// Applied to the query.
  final Style query;

  /// Applied to the placeholder while the query is empty. Where its colour is
  /// not written, such as with `NO_COLOR`, it is faint.
  final Style placeholder;

  /// Applied to the line below the query and the count in it.
  final Style rule;

  /// Applied to headings, which start two columns before the titles, and to
  /// the group after a title in search results.
  final Style group;

  /// Applied to titles.
  final Style title;

  /// Applied to the whole selected row, which also starts with `›`.
  final Style selected;

  /// Applied to disabled commands. Where its colour is not written, such as
  /// with `NO_COLOR`, they are faint.
  final Style disabled;

  /// Applied to the letters that match the query, on top of the style of the
  /// row. Keep an underline in it, so matches show without colour.
  final Style match;

  /// Applied to key hints, on top of the style of the row.
  final Style keyHint;

  /// Applied to the description of the selected command.
  final Style description;

  /// Applied to the line that says nothing matches.
  final Style noResults;

  /// Colours for a dark terminal background, in Catppuccin Mocha.
  static const CommandPaletteStyles dark = CommandPaletteStyles(
    prompt: Style(
      foregroundRgb: RgbColor(203, 166, 247), // Mauve
      isBold: true,
    ),
    query: Style(foregroundRgb: RgbColor(205, 214, 244)), // Text
    placeholder: Style(foregroundRgb: RgbColor(127, 132, 156)), // Overlay1
    rule: Style(foregroundRgb: RgbColor(108, 112, 134)), // Overlay0
    group: Style(foregroundRgb: RgbColor(137, 180, 250)), // Blue
    title: Style(foregroundRgb: RgbColor(205, 214, 244)), // Text
    selected: Style(
      foregroundRgb: RgbColor(205, 214, 244), // Text
      backgroundRgb: RgbColor(69, 71, 90), // Surface1
      // The nearest slot is grey, which is too close to the text.
      backgroundComplete: CompleteColor(ansi: 4),
      isBold: true,
    ),
    disabled: Style(
      foregroundRgb: RgbColor(108, 112, 134), // Overlay0
    ),
    match: Style(
      foregroundRgb: RgbColor(249, 226, 175), // Yellow
      isBold: true,
      isUnderline: true,
    ),
    // Without the grey slot of the description: the selected row is blue at 16
    // colours, and grey is hard to read there.
    keyHint: Style(foregroundRgb: RgbColor(166, 173, 200)), // Subtext0
    description: Style(
        foregroundRgb: RgbColor(166, 173, 200),
        foregroundComplete: CompleteColor(ansi: 8)), // Subtext0
    noResults: Style(
        foregroundRgb: RgbColor(166, 173, 200),
        foregroundComplete: CompleteColor(ansi: 8)), // Subtext0
  );

  /// Colours for a light terminal background, in Catppuccin Latte.
  static const CommandPaletteStyles light = CommandPaletteStyles(
    prompt: Style(foregroundRgb: RgbColor(136, 57, 239), isBold: true),
    query: Style(
        foregroundRgb: RgbColor(76, 79, 105),
        foregroundComplete: CompleteColor(ansi: 0)),
    placeholder: Style(foregroundRgb: RgbColor(108, 111, 133), isItalic: true),
    rule: Style(foregroundRgb: RgbColor(140, 143, 161)),
    group: Style(foregroundRgb: RgbColor(30, 102, 245)),
    title: Style(
        foregroundRgb: RgbColor(76, 79, 105),
        foregroundComplete: CompleteColor(ansi: 0)),
    selected: Style(
      foregroundRgb: RgbColor(76, 79, 105),
      foregroundComplete: CompleteColor(ansi: 0),
      backgroundRgb: RgbColor(204, 208, 218),
      isBold: true,
    ),
    disabled: Style(foregroundRgb: RgbColor(140, 143, 161), isItalic: true),
    match: Style(
      foregroundRgb: RgbColor(136, 57, 239),
      isBold: true,
      isUnderline: true,
    ),
    keyHint: Style(
      foregroundRgb: RgbColor(92, 95, 119),
      foregroundComplete: CompleteColor(ansi: 0),
    ),
    description: Style(foregroundRgb: RgbColor(92, 95, 119)),
    noResults: Style(foregroundRgb: RgbColor(92, 95, 119)),
  );

  /// Defaults remain optimized for dark terminal backgrounds.
  static const CommandPaletteStyles defaults = dark;
}

/// A searchable list of commands, to show in a [ModalModel].
///
/// The app decides when it opens, with [openKey] (`ctrl+k`) or a
/// [KeyBinding] of its own, and gets the chosen command as
/// [ModalClosedMsg.value]:
///
/// ```dart
/// (Model, Cmd?) update(Msg msg) {
///   final (next, cmd) = modal.update(msg);
///   if (modal.captures(msg)) return (copyWith(modal: next), cmd);
///   switch (msg) {
///     case KeyPressMsg() when CommandPaletteModel.openKey.matches(msg):
///       final (opened, openCmd) = next.open(
///         CommandPaletteModel<Action>(commands: [
///           PaletteCommand.forBinding(keys.save, value: Action.save),
///           const PaletteCommand('Quit', keywords: ['exit'], cmd: quit),
///         ]),
///         id: 'palette',
///       );
///       return (copyWith(modal: opened), batch([cmd, openCmd]));
///     case ModalClosedMsg(
///         id: 'palette',
///         value: PaletteCommand<Action>(value: final action?),
///       ):
///       return copyWith(modal: next).perform(action);
///   }
///   return (copyWith(modal: next), cmd);
/// }
///
/// View view() => modal.over(newView(body));
/// ```
///
/// **The choice.** It is an [OutcomeModel], as a [DialogModel] is, so the
/// modal closes on a choice and sends one message. Its [outcome] is the
/// [PaletteCommand] and not only its value, so an app can also remember
/// commands that carry a [PaletteCommand.cmd]. The app gets the
/// [ModalClosedMsg] first and the messages of that command after it, also when
/// the command is [quit]. The modal is closed by then, so such a message can
/// open a dialog in it. Esc gives a [ModalClosedMsg] without a value.
///
/// **Keys.** `↑/↓` or `ctrl+p/ctrl+n` move, `pgup/pgdown` move by a page, and
/// `ctrl+home/ctrl+end` go to the first and last command. `enter` or a click
/// chooses, and the wheel moves the selection. All other keys edit the query
/// as in a [TextInputModel]; `home` and `end` move its cursor.
///
/// **`ctrl+k` in a text field.** The app sees every key before its fields do,
/// so an app that checks [openKey] first opens the palette from everywhere,
/// and `ctrl+k` no longer deletes to the end of the line in a
/// [TextAreaModel]. To keep that, check [openKey] only while no field has the
/// focus, or open the palette with another key, such as `f1`. While the
/// palette is open, `ctrl+k` does nothing. For a key that also closes it, add
/// the key to [ModalModel.passKeys] and call [ModalModel.close].
///
/// **Search.** Every word of the query must match, in any order: as letters
/// of the title in the same order, or as the start of a word in the keywords
/// or the group. Case and accents do not count (`cafe` finds `Café`).
/// Letters at the start of the title or of a word and letters in a row come
/// before scattered ones, then shorter titles, then the order of [commands].
/// Results are one list with the best first, each with its group after it.
/// The matched letters of the title are underlined.
///
/// Without a query, commands are listed under their groups, in the order the
/// groups first appear, with [suggested] on top.
///
/// **Size.** It keeps one height while results come and go. In a small
/// terminal the description goes first, then the line below the query, then
/// rows of the list. Long titles are cut, not key hints; a hint is left out
/// only when it would leave less than 4 columns for the title.
///
/// **Plain mode.** It is full-screen only: a `Program` in plain mode writes
/// only its last frame and reads no keys. Ask with `promptSelect` or
/// [DialogModel.run] instead, or offer the actions as command-line arguments.
final class CommandPaletteModel<T> extends Model
    implements OutcomeModel<PaletteCommand<T>> {
  /// A palette over [commands]. An empty list is allowed.
  CommandPaletteModel({
    required List<PaletteCommand<T>> commands,
    List<PaletteCommand<T>> suggested = const [],
    this.suggestedTitle = 'Suggested',
    this.placeholder = 'Type a command',
    this.noResults = 'No matching commands',
    this.maxRows = 10,
    this.width = 60,
    this.styles = CommandPaletteStyles.defaults,
  })  : assert(maxRows > 0, 'maxRows must be positive'),
        assert(width > 0, 'width must be positive'),
        commands = List.unmodifiable(commands),
        suggested = List.unmodifiable(suggested),
        _input = TextInputModel(),
        _size = null,
        outcome = null {
    _index = _Index(this.commands, this.suggested, suggestedTitle);
    _rows = _index.all;
    _cursor = _selectable(0, 1);
    _top = _scrollTop(0);
  }

  CommandPaletteModel._(
    CommandPaletteModel<T> from, {
    TextInputModel? input,
    List<int>? rows,
    int? cursor,
    int? top,
    (int, int)? size,
    this.outcome,
  })  : commands = from.commands,
        suggested = from.suggested,
        suggestedTitle = from.suggestedTitle,
        placeholder = from.placeholder,
        noResults = from.noResults,
        maxRows = from.maxRows,
        width = from.width,
        styles = from.styles,
        _index = from._index,
        _input = input ?? from._input,
        _rows = rows ?? from._rows,
        _cursor = cursor ?? from._cursor,
        _top = top ?? from._top,
        _size = size ?? from._size;

  /// Opens the palette by convention: `ctrl+k`, with `commands` as its help.
  /// The palette does not listen for it; see the class description.
  static const KeyBinding openKey = KeyBinding(
    keys: ['ctrl+k'],
    help: (key: 'ctrl+k', description: 'commands'),
  );

  /// The commands, in the order they are listed, as an unmodifiable copy of
  /// the list given.
  final List<PaletteCommand<T>> commands;

  /// Commands to show first while the query is empty, such as recent ones.
  /// Default none.
  ///
  /// A command counts as the one in [commands] with the same group and title,
  /// so choices from an earlier palette can be passed back. It is then not
  /// repeated in its group. Those that are not in [commands] are left out.
  /// The app keeps this list; nothing is saved.
  final List<PaletteCommand<T>> suggested;

  /// The heading above [suggested]. Default `Suggested`.
  final String suggestedTitle;

  /// Shown while the query is empty. Default `Type a command`.
  final String placeholder;

  /// Shown when [commands] is empty or nothing matches. Default
  /// `No matching commands`.
  final String noResults;

  /// The most rows of the list on show, headings included (must be positive,
  /// asserted). Default 10.
  final int maxRows;

  /// The width in columns, without the modal's box (must be positive,
  /// asserted). It is less when the terminal is narrower. Default 60.
  final int width;

  /// Default [CommandPaletteStyles.defaults].
  final CommandPaletteStyles styles;

  /// The chosen command, or null while there is none.
  @override
  final PaletteCommand<T>? outcome;

  late final _Index<T> _index;
  final TextInputModel _input;

  /// The rows of the list: an index into [commands], or `-1 - i` for heading
  /// `i` of [_index].
  late final List<int> _rows;

  /// The selected row, or -1.
  late final int _cursor;

  /// The first row on show.
  late final int _top;
  final (int, int)? _size;

  /// What was typed.
  String get query => _input.value;

  /// The commands that match [query], best first. Without a query, all of them
  /// in the order shown: [suggested] first, then by group.
  List<PaletteCommand<T>> get results => [
        for (final row in _rows)
          if (row >= 0) commands[row],
      ];

  /// The selected command. Null when nothing matches, or all that does is
  /// disabled.
  PaletteCommand<T>? get selected =>
      _cursor < 0 ? null : commands[_rows[_cursor]];

  // ── Update ─────────────────────────────────────────────────────────────────

  @override
  (CommandPaletteModel<T>, Cmd?) update(Msg msg) {
    if (msg is WindowSizeMsg) {
      if (msg.width <= 0 || msg.height <= 0) return (this, null);
      return (
        CommandPaletteModel._(this,
                size: (msg.width, msg.height), outcome: outcome)
            ._scrolled(),
        null,
      );
    }
    if (outcome != null) return (this, null);
    switch (msg) {
      case KeyPressMsg():
        final page = math.max(1, _layout().rows);
        final next = switch (msg.key) {
          'up' || 'ctrl+p' => _move(-1),
          'down' || 'ctrl+n' => _move(1),
          'pgup' => _move(-page),
          'pgdown' => _move(page),
          'ctrl+home' => _move(-_rows.length),
          'ctrl+end' => _move(_rows.length),
          'enter' || 'ctrl+j' => null,
          _ => _edit(msg),
        };
        return next == null ? _choose(_cursor) : (next, null);
      case PasteMsg():
        return (_edit(msg), null);
      case MouseWheelMsg(:final mouse):
        return (
          switch (mouse.button) {
            MouseButton.wheelUp => _move(-1),
            MouseButton.wheelDown => _move(1),
            _ => this,
          },
          null,
        );
      case MouseClickMsg(:final mouse) when mouse.button == MouseButton.left:
        final layout = _layout();
        final y = mouse.y - layout.listTop;
        final row = _top + y;
        final hit = y >= 0 &&
            y < layout.rows &&
            row < _rows.length &&
            mouse.x >= 0 &&
            mouse.x < layout.width;
        return hit ? _choose(row) : (this, null);
      default:
        return (this, null);
    }
  }

  (CommandPaletteModel<T>, Cmd?) _choose(int row) {
    if (!_isSelectable(row)) return (this, null);
    final command = commands[_rows[row]];
    return (
      CommandPaletteModel._(this, cursor: row, outcome: command),
      command.cmd
    );
  }

  CommandPaletteModel<T> _edit(Msg msg) {
    final input = _input.update(msg).$1 as TextInputModel;
    if (input.value == _input.value) {
      return CommandPaletteModel._(this, input: input);
    }
    final next = CommandPaletteModel._(this,
        input: input, rows: _index.search(input.value), cursor: -1, top: 0);
    return CommandPaletteModel._(next, cursor: next._selectable(0, 1))
        ._scrolled();
  }

  bool _isSelectable(int row) =>
      row >= 0 &&
      row < _rows.length &&
      _rows[row] >= 0 &&
      commands[_rows[row]].enabled;

  /// The first row that can be selected from [row] on in steps of [step], or
  /// -1.
  int _selectable(int row, int step) {
    for (var i = row; i >= 0 && i < _rows.length; i += step) {
      if (_isSelectable(i)) return i;
    }
    return -1;
  }

  CommandPaletteModel<T> _move(int by) {
    if (_rows.isEmpty) return this;
    if (_cursor < 0) {
      // Nothing to select: the list still scrolls.
      return CommandPaletteModel._(this, top: _top + by)._scrolled();
    }
    final target = (_cursor + by).clamp(0, _rows.length - 1);
    var next = _selectable(target, by.sign);
    if (next < 0) next = _selectable(target, -by.sign);
    return CommandPaletteModel._(this, cursor: next)._scrolled();
  }

  /// The first row on show, starting from [from], with the selected row visible
  /// and with the heading and disabled rows around it when there is room.
  int _scrollTop(int from) {
    final rows = _layout().rows;
    var top = from;
    if (_cursor >= 0 && rows > 0) {
      final above = _selectable(_cursor - 1, -1) + 1;
      top = math.min(top, math.max(above, _cursor - rows + 1));
      final isLast = _selectable(_cursor + 1, 1) < 0;
      final below =
          isLast ? math.min(_rows.length, _cursor + rows) : _cursor + 1;
      top = math.max(top, below - rows);
    }
    return top.clamp(0, math.max(0, _rows.length - rows));
  }

  CommandPaletteModel<T> _scrolled() {
    final top = _scrollTop(_top);
    return top == _top
        ? this
        : CommandPaletteModel._(this, top: top, outcome: outcome);
  }

  // ── View ───────────────────────────────────────────────────────────────────

  /// The query takes the first row. The list keeps the height it has without a
  /// query, which is its largest.
  ({int width, bool rule, int listTop, int rows, bool description}) _layout() {
    final size = _size;
    final height = size?.$2 ?? 1 << 30;
    final wanted = math.max(1, math.min(maxRows, _index.all.length));
    final rule = height >= wanted + 2;
    final description = _index.hasDescriptions && height >= wanted + 4;
    final listTop = rule ? 2 : 1;
    final room = height - listTop - (description ? 2 : 0);
    return (
      width: size == null ? width : math.min(width, size.$1),
      rule: rule,
      listTop: listTop,
      rows: math.min(room, wanted),
      description: description,
    );
  }

  @override
  View view() {
    final layout = _layout();
    final width = layout.width;
    final (queryLine, cursorX) = _queryLine(width);
    final terms = fuzzyTerms(query);
    final lines = [
      queryLine,
      if (layout.rule) _rule(width),
      for (var i = _top; i < _top + layout.rows; i++)
        if (i < _rows.length)
          _row(i, width, terms)
        else if (i == 0)
          _paint(styles.noResults, _cut('  ${_clean(noResults)}', width))
        else
          '',
      if (layout.description) ...[
        '',
        _paint(styles.description,
            _cut('  ${_clean(selected?.description ?? '')}', width)),
      ],
    ];
    return View(
      content: [for (final line in lines) _pad(line, width)].join('\n'),
      cursor: Cursor(x: cursorX, y: 0, shape: CursorShape.bar),
    );
  }

  (String, int) _queryLine(int width) {
    final prompt = truncate('> ', width - 1);
    final left = getWidth(prompt);
    final room = width - left;
    if (query.isEmpty) {
      return (
        _paint(styles.prompt, prompt) +
            _paint(faintWithoutColour(styles.placeholder),
                _cut(_clean(placeholder), room)),
        left,
      );
    }
    // Keep the end of what is before the cursor, and a cell for the cursor.
    final chars = query.characters;
    final before = _tail(chars.take(_input.cursorColumn).toString(), room - 1);
    final after = chars.skip(_input.cursorColumn).toString();
    return (
      _paint(styles.prompt, prompt) +
          _paint(styles.query, truncate('$before$after', room)),
      left + getWidth(before),
    );
  }

  /// A line with how many commands match at its end.
  String _rule(int width) {
    final found = _rows.where((row) => row >= 0).length;
    final count = ' $found/${commands.length}';
    final line = width - getWidth(count);
    return _paint(styles.rule, line < 2 ? '─' * width : '─' * line + count);
  }

  String _row(int index, int width, List<List<String>> terms) {
    final row = _rows[index];
    if (row < 0) {
      final heading = _index.headings[-1 - row];
      return _paint(styles.group, _cut(_clean(heading), width));
    }
    final command = commands[row];
    final isSelected = index == _cursor;
    final style = isSelected
        ? styles.selected
        : command.enabled
            ? styles.title
            : faintWithoutColour(styles.disabled);
    final marker = truncate(isSelected ? '› ' : '  ', width);
    final room = width - getWidth(marker);

    var hint = _clean(command.keyHint);
    if (hint.isNotEmpty && room - getWidth(hint) - 1 < 4) hint = '';
    final titleRoom = hint.isEmpty ? room : room - getWidth(hint) - 1;

    final entry = _index.entries[row];
    final marks = <int>{};
    if (terms.isNotEmpty) entry.score(terms, marks: marks);
    final (title, titleWidth) = _title(
        entry.title, titleRoom, style, styles.match.inherit(style), marks);

    var group = terms.isEmpty ? '' : _clean(command.group);
    if (group.isNotEmpty) group = '  $group';
    if (titleWidth + getWidth(group) > titleRoom) group = '';
    final gap = room - titleWidth - getWidth(group) - getWidth(hint);
    final faded = command.enabled ? null : style;
    return _paint(style, marker) +
        title +
        _paint(faded ?? styles.group.inherit(style), group) +
        _paint(style, ' ' * gap) +
        _paint(faded ?? styles.keyHint.inherit(style), hint);
  }

  /// [title] cut to [room] columns, with the graphemes in [marks] in
  /// [matchStyle]; and its width.
  static (String, int) _title(
      String title, int room, Style style, Style matchStyle, Set<int> marks) {
    final shown = _cut(title, room);
    final kept = shown == title
        ? title.characters.length
        : math.max(0, shown.characters.length - 1);
    final out = StringBuffer();
    final run = StringBuffer();
    var marked = false;
    for (final (i, g) in shown.characters.indexed) {
      final mark = i < kept && marks.contains(i);
      if (mark != marked) {
        out.write(_paint(marked ? matchStyle : style, '$run'));
        run.clear();
        marked = mark;
      }
      run.write(g);
    }
    out.write(_paint(marked ? matchStyle : style, '$run'));
    return ('$out', getWidth(shown));
  }
}

String _paint(Style style, String text) =>
    text.isEmpty ? '' : style.withInline(true).withTabWidth(0).render(text);

String _pad(String line, int width) =>
    line + ' ' * math.max(0, width - getWidth(line));

/// [text] cut to [width] columns, with `…` at the end when it is wider.
String _cut(String text, int width) {
  if (getWidth(text) <= width) return text;
  return width <= 0 ? '' : '${truncate(text, width - 1)}…';
}

/// The trailing part of [text] that fits in [width] columns.
String _tail(String text, int width) {
  if (width <= 0) return '';
  if (getWidth(text) <= width) return text;
  final chars = text.characters.toList(growable: false);
  var used = 0;
  var start = chars.length;
  while (start > 0) {
    final w = getWidth(chars[start - 1]);
    if (used + w > width) break;
    used += w;
    start--;
  }
  return chars.sublist(start).join();
}

final _control = RegExp(r'\r\n|[\x00-\x1f\x7f-\x9f]');

/// [text] on one line and without escape sequences.
String _clean(String text) => stripAnsi(text).replaceAll(_control, ' ');

/// What a palette works out once from its commands, and shares between its
/// copies.
final class _Index<T> {
  _Index(
      this.commands, List<PaletteCommand<T>> suggested, String suggestedTitle) {
    void addSection(String heading, Iterable<int> rows) {
      if (heading.isNotEmpty || all.isNotEmpty) {
        headings.add(heading);
        all.add(-headings.length);
      }
      all.addAll(rows);
    }

    final byName = <(String, String), int>{};
    for (final (i, c) in commands.indexed) {
      byName.putIfAbsent((c.group, c.title), () => i);
    }
    final first = {
      for (final c in suggested)
        if (byName[(c.group, c.title)] case final i?) i,
    };
    if (first.isNotEmpty) addSection(suggestedTitle, first);
    final groups = <String, List<int>>{};
    for (final (i, c) in commands.indexed) {
      if (!first.contains(i)) (groups[c.group] ??= []).add(i);
    }
    groups.forEach(addSection);
  }

  final List<PaletteCommand<T>> commands;
  final List<String> headings = [];

  /// The rows without a query.
  final List<int> all = [];

  late final List<_Entry> entries = [for (final c in commands) _Entry(c)];
  late final bool hasDescriptions =
      commands.any((c) => c.description.isNotEmpty);

  /// The rows for [query].
  List<int> search(String query) {
    final terms = fuzzyTerms(query);
    if (terms.isEmpty) return all;
    final found = <(int score, int length, int index)>[];
    for (final (i, entry) in entries.indexed) {
      final score = entry.score(terms);
      if (score != null) found.add((score, entry.text.length, i));
    }
    found.sort((a, b) {
      if (a.$1 != b.$1) return b.$1 - a.$1;
      return a.$2 != b.$2 ? a.$2 - b.$2 : a.$3 - b.$3;
    });
    return [for (final (_, _, index) in found) index];
  }
}

/// A command made ready for the search.
final class _Entry {
  _Entry(PaletteCommand<Object?> command)
      : title = _clean(command.title),
        _words = [
          for (final word in [...command.keywords, command.group])
            if (_clean(word) case final clean when clean.isNotEmpty)
              FuzzyText(clean),
        ];

  final String title;
  final List<FuzzyText> _words;
  late final FuzzyText text = FuzzyText(title);

  /// The sum of the best match of each of [terms], or null when one has none.
  /// Adds the graphemes of [title] that match to [marks].
  int? score(List<List<String>> terms, {Set<int>? marks}) {
    var sum = 0;
    for (final term in terms) {
      final inTitle = text.match(term);
      int? best = inTitle;
      for (final word in _words) {
        final score = word.matchWordStart(term);
        if (score != null && (best == null || score > best)) best = score;
      }
      if (best == null) return null;
      if (marks != null && best == inTitle) text.match(term, marks: marks);
      sum += best;
    }
    return sum;
  }
}
