import 'dart:math' as math;

import '../cmd.dart';
import '../layout.dart' show CellRect;
import '../model.dart';
import '../msg.dart';
import '../program.dart';
import '../view.dart';
import 'canvas.dart';
import 'style.dart';

// ── Modal ────────────────────────────────────────────────────────────────────

/// Style configuration for [ModalModel].
final class ModalStyles {
  /// Styles of a modal. Each defaults to no styling. [ModalStyles.defaults]
  /// has a rounded box and a dim backdrop.
  const ModalStyles({
    this.box = const Style(),
    this.backdrop = const Style(),
  });

  /// The frame around the content: border, padding and margin. The modal sets
  /// its width.
  final Style box;

  /// Replaces the styling of the view behind while [ModalModel.dim] is on.
  final Style backdrop;

  /// A rounded border in the Catppuccin Mocha palette. The view behind turns
  /// faint (SGR 2), which needs no colour, so it also works with `NO_COLOR`.
  static const ModalStyles defaults = ModalStyles(
    box: Style(
      border: Border.rounded,
      borderForeground: RgbColor(203, 166, 247), // Mauve
      padding: EdgeInsets.symmetric(horizontal: 1),
    ),
    backdrop: Style(isDim: true),
  );
}

/// Sent when a [ModalModel] closes itself, or when another
/// [ModalModel.open] replaces its content.
final class ModalClosedMsg extends Msg {
  /// A message that a modal closed. [id] is the id it was opened with, and
  /// [value] is its answer, or null when it had none.
  ModalClosedMsg({this.id, this.value});

  /// The id given to [ModalModel.open].
  final Object? id;

  /// The [OutcomeModel.outcome] of the content, such as the value of a
  /// [DialogModel] button. `null` means it closed without an answer.
  final Object? value;
}

/// Shows any [Model] in a box over the app, and keeps the keyboard and the
/// mouse to it while it is open.
///
/// Keep one in your model. Forward every message to it, stop when it
/// [captures] the message, and draw it with [over]:
///
/// ```dart
/// (Model, Cmd?) update(Msg msg) {
///   final (next, cmd) = modal.update(msg);
///   if (modal.captures(msg)) return (copyWith(modal: next), cmd);
///   switch (msg) {
///     case KeyPressMsg(key: 'd'):
///       final (opened, openCmd) =
///           next.open(DialogModel.confirm('Delete it?'), id: 'delete');
///       return (copyWith(modal: opened), batch([cmd, openCmd]));
///     case ModalClosedMsg(id: 'delete', value: true):
///       return (copyWith(modal: next, items: const []), cmd);
///   }
///   return (copyWith(modal: next), cmd);
/// }
///
/// View view() => modal.over(newView(body));
/// ```
///
/// **Closing.** The modal closes on Esc (unless `closeOnEsc` is false), when
/// its content is an [OutcomeModel] with an outcome (a [DialogModel], a
/// `Form`), or on [close]. The first two send a [ModalClosedMsg]. When the
/// content returns a command with its outcome, the command runs after that
/// message is sent, so the app gets the [ModalClosedMsg] before any message of
/// the command, also when the command is [quit].
///
/// **Messages.** Keys, pastes and mouse events go only to the content; all
/// others reach both it and the app. The content works in its own
/// coordinates: a [WindowSizeMsg] tells it the largest size it can use, a
/// [MouseMsg] counts from its own top left cell, and its [View.cursor] and
/// [View.onMouse] work the same way. Clicks and wheel events outside the
/// content are dropped; motion and releases are not, so their position can be
/// outside it.
///
/// **Size.** The view it returns is never larger than the terminal. Content
/// that does not fit is cut at the right and the bottom, and the border goes
/// when it would leave less than 4 columns or 1 row.
///
/// **Plain mode.** It is full-screen only. A [Program] in plain mode writes
/// only its last frame, so an open modal shows there and nowhere before. Ask
/// for a decision a script needs with [DialogModel.run] instead.
final class ModalModel extends Model {
  /// A modal with nothing on show. [dim] fades the view behind it, and
  /// [fillScreen] stretches the view to the screen height. [passKeys] go to the
  /// app and not to the content. [styles] are the box and the backdrop.
  ModalModel({
    this.dim = true,
    this.fillScreen = true,
    Set<String> passKeys = const {'ctrl+c'},
    this.styles = ModalStyles.defaults,
  })  : passKeys = Set<String>.unmodifiable(passKeys),
        _content = null,
        _size = null,
        _closedBy = null;

  ModalModel._(ModalModel from, this._content, this._size, this._closedBy,
      [ModalStyles? styles])
      : dim = from.dim,
        fillScreen = from.fillScreen,
        passKeys = from.passKeys,
        styles = styles ?? from.styles;

  /// Whether the view behind takes [ModalStyles.backdrop]. Default true.
  final bool dim;

  /// Whether a view shorter than the terminal is filled up to its height, so
  /// the box sits on the whole screen. Default true.
  ///
  /// Pass false in a program that does not use the alternate screen: the view
  /// then keeps its height, and grows only when the box needs more rows.
  /// [rect] is null then, and mouse events are dropped, because the program
  /// does not know on which row of the terminal its view starts.
  final bool fillScreen;

  /// Keys that still go to the app while the modal is open, and not to the
  /// content. Default `ctrl+c`, so the app can always be stopped.
  final Set<String> passKeys;

  /// Box and backdrop styles. Default [ModalStyles.defaults].
  final ModalStyles styles;

  final _ModalContent? _content;
  final (int, int)? _size;

  /// The press that closed it. Its release must not reach the app either.
  final Msg? _closedBy;

  /// Whether a model is on show.
  bool get isOpen => _content != null;

  /// The model on show, or null when closed.
  Model? get child => _content?.child;

  /// The id given to [open], or null when closed.
  Object? get id => _content?.id;

  /// The box, or null when it is closed, [fillScreen] is false, or no
  /// [WindowSizeMsg] came yet.
  CellRect? get rect => _knownLayout?.rect;

  /// The content inside the box. Null when [rect] is.
  CellRect? get contentRect => _knownLayout?.contentRect;

  _ModalLayout? get _knownLayout {
    final (content, size) = (_content, _size);
    if (content == null || size == null || !fillScreen) return null;
    return _layout(content, size.$1, size.$2, size.$2);
  }

  /// Shows [child]. Run the returned command: it holds [child]'s own `init`.
  ///
  /// [id] comes back in the [ModalClosedMsg]. [title] (default `''`) goes in
  /// the top border. [width] fixes the content width in columns; by default
  /// the box fits the content. [align] and [alignVertical] place the box, by
  /// default in the middle. With [closeOnEsc] false (default true), Esc goes
  /// to [child].
  ///
  /// When the modal is already open, [child] replaces the content, and a
  /// [ModalClosedMsg] without a value is sent for the old one.
  (ModalModel, Cmd?) open(
    Model child, {
    Object? id,
    String title = '',
    int? width,
    Align align = Align.center,
    AlignVertical alignVertical = AlignVertical.middle,
    bool closeOnEsc = true,
  }) {
    final replaced = _content;
    final opened = _with(_ModalContent(
        child, id, title, width, align, alignVertical, closeOnEsc));
    final (next, cmd) = opened._sizeChild();
    return (
      next,
      batch([
        if (replaced != null) () => ModalClosedMsg(id: replaced.id),
        child.init(),
        cmd,
      ]),
    );
  }

  /// Closes the modal without a [ModalClosedMsg].
  ModalModel close() => _with(null);

  /// Whether [msg] belongs to the modal, so the app must not act on it.
  ///
  /// Ask the model that has not handled [msg] yet: the Enter that closes a
  /// dialog is still the dialog's.
  bool captures(Msg msg) {
    if (isOpen) {
      return switch (msg) {
        KeyMsg() => !passKeys.contains(msg.key),
        MouseMsg() || PasteMsg() || PasteStartMsg() || PasteEndMsg() => true,
        _ => false,
      };
    }
    return switch ((_closedBy, msg)) {
      (final KeyMsg press, final KeyReleaseMsg release) =>
        press.key == release.key,
      (MouseMsg(), MouseReleaseMsg()) => true,
      _ => false,
    };
  }

  @override
  (ModalModel, Cmd?) update(Msg msg) {
    if (msg is WindowSizeMsg) {
      final size =
          msg.width > 0 && msg.height > 0 ? (msg.width, msg.height) : null;
      return ModalModel._(this, _content, size, _closedBy)._sizeChild();
    }
    final content = _content;
    if (content == null) {
      final done = switch ((_closedBy, msg)) {
        (final KeyMsg press, final KeyReleaseMsg release) =>
          press.key == release.key,
        (KeyMsg(), KeyPressMsg()) => true,
        (MouseMsg(), MouseClickMsg() || MouseReleaseMsg()) => true,
        _ => false,
      };
      return (done ? _with(null) : this, null);
    }
    if (msg is KeyMsg && passKeys.contains(msg.key)) return (this, null);
    if (content.closeOnEsc && msg is KeyPressMsg && msg.key == 'esc') {
      return _finish(msg, content.id, null, null);
    }
    if (msg is MouseMsg) {
      final local = _toLocal(msg, contentRect);
      return local == null ? (this, null) : _forward(local);
    }
    return _forward(msg);
  }

  ModalModel _with(_ModalContent? content) =>
      ModalModel._(this, content, _size, null);

  (ModalModel, Cmd?) _finish(Msg by, Object? id, Object? value, Cmd? cmd) => (
        ModalModel._(this, null, _size,
            by is KeyPressMsg || by is MouseClickMsg ? by : null),
        sequence([() => ModalClosedMsg(id: id, value: value), cmd]),
      );

  (ModalModel, Cmd?) _forward(Msg msg) {
    final content = _content!;
    final (child, cmd) = content.child.update(msg);
    if (child is OutcomeModel) {
      final value = (child as OutcomeModel<Object?>).outcome;
      if (value != null) return _finish(msg, content.id, value, cmd);
    }
    return (_with(content.withChild(child)), cmd);
  }

  /// Tells the content the largest size it can use, when that is known.
  (ModalModel, Cmd?) _sizeChild() {
    final size = _size;
    final content = _content;
    if (size == null || content == null) return (this, null);
    final inner = _innerSize(size.$1, size.$2);
    final width = content.width?.clamp(1, inner.width) ?? inner.width;
    return _forward(WindowSizeMsg(width, inner.height));
  }

  /// The space inside the box on a [width] x [height] screen; `boxed` is
  /// false when there is no room for the box itself.
  ({int width, int height, bool boxed}) _innerSize(int width, int height) {
    final chrome = _chrome(styles.box);
    final w = width - chrome.left - chrome.right;
    final h = height - chrome.top - chrome.bottom;
    return w < 4 || h < 1
        ? (width: width, height: height, boxed: false)
        : (width: w, height: h, boxed: true);
  }

  /// Lays [content] out on a screen of [width] columns and at least
  /// [minHeight], at most [maxHeight] rows.
  _ModalLayout _layout(
      _ModalContent content, int width, int minHeight, int maxHeight) {
    final limit = _innerSize(width, maxHeight);
    final style = styles.box;
    final view = content.child.view();
    // Many views end with a line break; it is not a row of its own.
    final text = view.content.endsWith('\n')
        ? view.content.substring(0, view.content.length - 1)
        : view.content;
    final title =
        content.title.isEmpty ? '' : ' ${_singleLine(content.title)} ';
    final padding = style.padding.left + style.padding.right;
    final showsTitle =
        limit.boxed && style.border.enabled && style.border.showTop;
    final titleWidth = showsTitle ? getWidth(title) - padding : 0;
    final natural = content.width ?? math.max(titleWidth, _blockWidth(text));
    final w = natural.clamp(1, limit.width);
    final h = getHeight(text).clamp(1, limit.height);

    var block = (Canvas(w, h)..paint(0, 0, text)).render();
    var (left, top) = (0, 0);
    if (limit.boxed) {
      final chrome = _chrome(style);
      (left, top) = (chrome.left, chrome.top);
      block = _box(style, title, block, w);
    }
    final boxWidth = math.min(width, _blockWidth(block));
    final boxHeight = math.min(maxHeight, getHeight(block));
    final height = math.max(minHeight, boxHeight);
    final x = ((width - boxWidth) * content.align.fraction).round();
    final y = ((height - boxHeight) * content.alignVertical.fraction).round();
    return _ModalLayout(
      view,
      block,
      height,
      CellRect(x, y, boxWidth, boxHeight),
      CellRect(x + left, y + top, w, h),
    );
  }

  /// [behind] with the modal drawn over it, or [behind] itself when closed.
  ///
  /// The result is exactly as large as the terminal (see [fillScreen] for the
  /// height), and a larger [behind] is cut to it. Before the first
  /// [WindowSizeMsg] it is exactly as large as [behind].
  ///
  /// Window title, screen and terminal modes come from [behind], except
  /// [View.mouseMode] which takes the higher of [behind] and the content. The
  /// cursor and the mouse handler come from the content.
  View over(View behind) {
    final content = _content;
    if (content == null) {
      final onMouse = behind.onMouse;
      if (_closedBy is MouseMsg && onMouse != null) {
        return _copyView(
          behind,
          behind.content,
          cursor: behind.cursor,
          onMouse: (msg) => msg is MouseReleaseMsg ? null : onMouse(msg),
          mouseMode: behind.mouseMode,
        );
      }
      return behind;
    }
    final screen = _Screen(behind.content, _size, fillScreen);
    if (screen.width == 0) return behind;
    final layout =
        _layout(content, screen.width, screen.minHeight, screen.maxHeight);
    final _ModalLayout(:rect, :contentRect, :view) = layout;
    final canvas = screen.canvas(layout.height,
        backdrop: dim ? styles.backdrop : null)
      ..paint(rect.x, rect.y, layout.block, zIndex: 1);

    final cursor = view.cursor;
    final showCursor = cursor != null &&
        cursor.x >= 0 &&
        cursor.y >= 0 &&
        cursor.x < contentRect.width &&
        cursor.y < contentRect.height;
    final onMouse = view.onMouse;
    return _copyView(
      behind,
      canvas.render(),
      cursor: !showCursor
          ? null
          : Cursor(
              x: contentRect.x + cursor.x,
              y: contentRect.y + cursor.y,
              color: cursor.color,
              shape: cursor.shape,
              blink: cursor.blink,
            ),
      onMouse: onMouse == null || !fillScreen || _size == null
          ? null
          : (msg) {
              final local = _toLocal(msg, contentRect);
              return local == null ? null : onMouse(local);
            },
      mouseMode: view.mouseMode.index > behind.mouseMode.index
          ? view.mouseMode
          : behind.mouseMode,
    );
  }

  /// This modal with other [styles], for example after a change of theme.
  ///
  /// It keeps the size of the terminal, and an open modal stays open. If the
  /// new box leaves a different size inside, the content gets a
  /// [WindowSizeMsg] for it; a command that it returns for that is not run.
  /// The content keeps its own styles until you open it again.
  ModalModel withStyles(ModalStyles styles) {
    final next = ModalModel._(this, _content, _size, _closedBy, styles);
    final (content, size) = (_content, _size);
    if (content == null || size == null) return next;
    final before = _innerSize(size.$1, size.$2);
    final after = next._innerSize(size.$1, size.$2);
    final oldW = content.width?.clamp(1, before.width) ?? before.width;
    final newW = content.width?.clamp(1, after.width) ?? after.width;
    if (newW == oldW && after.height == before.height) return next;
    final (child, _) = content.child.update(WindowSizeMsg(newW, after.height));
    return ModalModel._(next, content.withChild(child), size, _closedBy);
  }

  /// The box on its own. Draw it over the app with [over].
  @override
  View view() {
    final content = _content;
    if (content == null) return newView('');
    final (width, height) = _size ?? (80, 24);
    return newView(_layout(content, width, 1, height).block);
  }
}

final class _ModalContent {
  const _ModalContent(this.child, this.id, this.title, this.width, this.align,
      this.alignVertical, this.closeOnEsc);
  final Model child;
  final Object? id;
  final String title;
  final int? width;
  final Align align;
  final AlignVertical alignVertical;
  final bool closeOnEsc;

  _ModalContent withChild(Model child) =>
      _ModalContent(child, id, title, width, align, alignVertical, closeOnEsc);
}

final class _ModalLayout {
  const _ModalLayout(
      this.view, this.block, this.height, this.rect, this.contentRect);
  final View view;
  final String block;

  /// The rows of the whole frame.
  final int height;
  final CellRect rect;
  final CellRect contentRect;
}

/// [msg] with its position counted from [rect]. Null when [rect] is unknown,
/// or for a click or wheel event outside it.
MouseMsg? _toLocal(MouseMsg msg, CellRect? rect) {
  if (rect == null) return null;
  final from = msg.mouse;
  final mouse = Mouse(
    x: from.x - rect.x,
    y: from.y - rect.y,
    button: from.button,
    modifiers: from.modifiers,
  );
  final inside = rect.contains(from.x, from.y);
  return switch (msg) {
    MouseClickMsg() => inside ? MouseClickMsg(mouse) : null,
    MouseWheelMsg() => inside ? MouseWheelMsg(mouse) : null,
    MouseReleaseMsg() => MouseReleaseMsg(mouse),
    MouseMotionMsg() => MouseMotionMsg(mouse),
    _ => null,
  };
}

// ── Dialog ───────────────────────────────────────────────────────────────────

/// Style configuration for [DialogModel].
///
/// Inline text styling applies (colours, bold, italic, underline, etc.); box
/// padding, borders, margins, width and height are ignored.
final class DialogStyles {
  /// Styles of a dialog. Each defaults to no styling; [DialogStyles.defaults]
  /// has colours.
  const DialogStyles({
    this.title = const Style(),
    this.text = const Style(),
    this.button = const Style(),
    this.focusedButton = const Style(),
  });

  /// Applied to the title line.
  final Style title;

  /// Applied to every line of text.
  final Style text;

  /// Applied to buttons without focus.
  final Style button;

  /// Applied to the focused button, which also gets `[ ]` around its label.
  final Style focusedButton;

  /// Default styles using the Catppuccin Mocha palette.
  static const DialogStyles defaults = DialogStyles(
    title: Style(
      foregroundRgb: RgbColor(203, 166, 247), // Mauve
      isBold: true,
    ),
    button: Style(
      foregroundRgb: RgbColor(166, 173, 200), // Subtext0
      foregroundComplete: CompleteColor(ansi: 8),
    ),
    focusedButton: Style(
      foregroundRgb: RgbColor(30, 30, 46), // Base (dark text on accent bg)
      backgroundRgb: RgbColor(203, 166, 247), // Mauve
      isBold: true,
    ),
  );
}

/// A question with buttons, to show in a [ModalModel].
///
/// [buttons] are `(label, value)` pairs. `←/→` or `↑/↓` move between them,
/// `Tab` and `Shift+Tab` go round, and `Enter` or a click picks one. The
/// button's value is then the [outcome], so the modal closes and the app gets
/// it as [ModalClosedMsg.value]:
///
/// ```dart
/// modal.open(
///   DialogModel(
///     title: 'Unsaved changes',
///     text: 'Save notes.md before closing?',
///     buttons: const [('Save', 'save'), ('Discard', 'discard')],
///   ),
///   id: 'close',
/// );
/// ```
///
/// The focused button shows as `[ Save ]`, so it can be told apart without
/// colour. When the space is small, buttons that do not fit next to each
/// other go below each other. Blank rows go first, then the end of the text
/// (marked with `…`), then the title; the focused button always shows.
///
/// A click counts from the top left of the dialog, as a [ModalModel] gives it.
/// Use [run] to ask outside a full-screen app. In plain mode, a [Program]
/// writes only its last frame, so an embedded dialog shows only there; use
/// [run] for a numbered question instead.
final class DialogModel<T extends Object> extends Model
    implements OutcomeModel<T> {
  /// Throws an [ArgumentError] when [buttons] is empty.
  DialogModel({
    this.title = '',
    this.text = '',
    required List<(String label, T value)> buttons,
    int focused = 0,
    this.maxWidth = 56,
    this.styles = DialogStyles.defaults,
  })  : buttons = List<(String, T)>.unmodifiable(buttons),
        focused = focused.clamp(0, math.max(0, buttons.length - 1)),
        _size = null,
        _picked = false {
    if (buttons.isEmpty) {
      throw ArgumentError.value(buttons, 'buttons', 'Must not be empty');
    }
  }

  DialogModel._(DialogModel<T> from, this.focused, this._size, this._picked)
      : title = from.title,
        text = from.text,
        buttons = from.buttons,
        maxWidth = from.maxWidth,
        styles = from.styles;

  /// A dialog with two buttons: [yes] (default `'Yes'`) gives `true` and
  /// [no] (default `'No'`) gives `false`.
  ///
  /// Focus starts on [no], or on [yes] when [defaultValue] is true (default
  /// false). [styles] defaults to [DialogStyles.defaults].
  static DialogModel<bool> confirm(
    String text, {
    String title = '',
    String yes = 'Yes',
    String no = 'No',
    bool defaultValue = false,
    DialogStyles styles = DialogStyles.defaults,
  }) =>
      DialogModel<bool>(
        title: title,
        text: text,
        buttons: [(yes, true), (no, false)],
        focused: defaultValue ? 0 : 1,
        styles: styles,
      );

  /// The heading in the first line, on one line and cut to the width. Empty for
  /// no heading.
  final String title;

  /// Wrapped at word boundaries to [maxWidth] or the space there is.
  final String text;

  /// The buttons, in order, as a copy of the list given to the constructor.
  final List<(String label, T value)> buttons;

  /// Index of the focused button. Default 0, clamped to the valid range.
  final int focused;

  /// The widest the dialog gets, in columns, without the modal's box.
  /// Default 56.
  final int maxWidth;

  /// Text and button styles. Default [DialogStyles.defaults].
  final DialogStyles styles;

  final (int, int)? _size;
  final bool _picked;

  @override
  T? get outcome => _picked ? buttons[focused].$2 : null;

  /// Asks the question in its own inline [Program]. Returns the value of the
  /// picked button, or `null` on Esc, Ctrl+C or the end of the input.
  ///
  /// In plain mode (see [withPlainMode]) it writes the title, the text and
  /// the numbered buttons, then reads a number; empty input picks the focused
  /// button.
  Future<T?> run({List<ProgramOption> options = const []}) async {
    final program = Program(options: [endsWithInput(), ...options]);
    final plain = PlainSession.open(program);
    if (plain != null) {
      return plain.run((io) async {
        final i = await io.askChoice(
          [title, ...text.split('\n')],
          [for (final (label, _) in buttons) label],
          defaultIndex: focused,
        );
        return i == null ? null : buttons[i].$2;
      });
    }
    return program.runForResult(_DialogRunner<T>(this));
  }

  DialogModel<T> _focus(int index) =>
      DialogModel._(this, index, _size, _picked);

  DialogModel<T> _pick(int index) => DialogModel._(this, index, _size, true);

  @override
  (DialogModel<T>, Cmd?) update(Msg msg) {
    final last = buttons.length - 1;
    switch (msg) {
      case WindowSizeMsg(:final width, :final height):
        final size = width > 0 && height > 0 ? (width, height) : null;
        return (DialogModel._(this, focused, size, _picked), null);
      case MouseClickMsg(:final mouse)
          when !_picked && mouse.button == MouseButton.left:
        final hit = _layout()
            .buttons
            .indexWhere((r) => r != null && r.contains(mouse.x, mouse.y));
        return (hit < 0 ? this : _pick(hit), null);
      case KeyPressMsg() when !_picked:
        return (
          switch (msg.key) {
            'left' || 'up' => _focus(math.max(0, focused - 1)),
            'right' || 'down' => _focus(math.min(last, focused + 1)),
            'tab' => _focus(focused == last ? 0 : focused + 1),
            'shift+tab' => _focus(focused == 0 ? last : focused - 1),
            'enter' || 'ctrl+j' => _pick(focused),
            _ => this,
          },
          null,
        );
      default:
        return (this, null);
    }
  }

  @override
  View view() => newView(_layout().lines.join('\n'));

  /// The rows, and where each button is (null when it is cut off).
  ({List<String> lines, List<CellRect?> buttons}) _layout() {
    final width = math.max(1, math.min(maxWidth, _size?.$1 ?? maxWidth));
    final count = buttons.length;
    final labels = [
      for (final (i, (label, _)) in buttons.indexed)
        _fit(i == focused ? '[ $label ]' : '  $label  ', width),
    ];
    final widths = [for (final label in labels) getWidth(label)];
    final rowWidth = widths.fold(count - 1, (sum, w) => sum + w);
    final oneRow = rowWidth <= width;

    // What gives way first when rows are short: blanks, text, title, buttons.
    var left = _size?.$2;
    int take(int rows) {
      final free = left;
      if (free == null) return rows;
      final taken = math.min(rows, free);
      left = free - taken;
      return taken;
    }

    final buttonRows = take(oneRow ? 1 : count);
    final titleRows = take(title.isEmpty ? 0 : 1);
    final wrapped = text.isEmpty ? const <String>[] : _wrap(text, width);
    final textRows = take(wrapped.length);
    final blankAboveButtons = take(titleRows + textRows > 0 ? 1 : 0);
    final blankBelowTitle = take(titleRows > 0 && textRows > 0 ? 1 : 0);

    final shown = wrapped.sublist(0, textRows);
    if (textRows > 0 && textRows < wrapped.length) {
      shown.last = _fit('${shown.last}…', width);
    }
    final lines = [
      if (titleRows > 0)
        styles.title
            .withInline(true)
            .withTabWidth(0)
            .render(_fit(title, width)),
      if (blankBelowTitle > 0) '',
      for (final line in shown)
        styles.text.withInline(true).withTabWidth(0).render(line),
      if (blankAboveButtons > 0) '',
    ];

    final rects = List<CellRect?>.filled(count, null);
    String button(int i, int x) {
      rects[i] = CellRect(x, lines.length, widths[i], 1);
      return (i == focused ? styles.focusedButton : styles.button)
          .withInline(true)
          .withTabWidth(0)
          .render(labels[i]);
    }

    if (oneRow) {
      final blockWidth =
          lines.fold(rowWidth, (w, line) => math.max(w, getWidth(line)));
      var x = (blockWidth - rowWidth) ~/ 2;
      final row = StringBuffer(' ' * x);
      for (var i = 0; i < count; i++) {
        if (i > 0) row.write(' ');
        row.write(button(i, x));
        x += widths[i] + 1;
      }
      lines.add(row.toString());
    } else {
      final first = (focused - buttonRows ~/ 2).clamp(0, count - buttonRows);
      for (var i = first; i < first + buttonRows; i++) {
        lines.add(button(i, 0));
      }
    }
    return (lines: lines, buttons: rects);
  }
}

/// Runs a [DialogModel] on its own; Esc and Ctrl+C cancel.
final class _DialogRunner<T extends Object> extends Model
    implements OutcomeModel<T> {
  _DialogRunner(this.dialog);
  final DialogModel<T> dialog;

  @override
  T? get outcome => dialog.outcome;

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is KeyPressMsg && (msg.key == 'esc' || msg.key == 'ctrl+c')) {
      return (this, quit);
    }
    // Clicks need the row the inline view starts on, which is not known.
    if (msg is MouseMsg) return (this, null);
    final (next, cmd) = dialog.update(msg);
    return (_DialogRunner<T>(next), cmd);
  }

  @override
  View view() => dialog.view();
}

// ── Toasts ───────────────────────────────────────────────────────────────────

/// How serious a [Toast] is. The [label] names it on screen, so the levels
/// can be told apart without colour.
enum ToastLevel {
  /// Ordinary news, such as a status.
  info('Info'),

  /// An action that is done.
  success('Success'),

  /// A problem that did not stop the action.
  warning('Warning'),

  /// An action that failed.
  error('Error');

  const ToastLevel(this.label);

  /// The name of the level on screen, such as `Error`.
  final String label;
}

/// A message on show in a [ToastModel].
final class Toast {
  Toast._(this.text, this.level);

  /// The message, as given to [ToastModel.show].
  final String text;

  /// The severity, as given to [ToastModel.show].
  final ToastLevel level;
}

/// Style configuration for [ToastModel]: the box of each level. A box needs a
/// top border to show the level's label.
final class ToastStyles {
  /// The box of each level. Each defaults to a rounded border with no colour;
  /// [ToastStyles.defaults] has colours.
  const ToastStyles({
    this.info = const Style(border: Border.rounded),
    this.success = const Style(border: Border.rounded),
    this.warning = const Style(border: Border.rounded),
    this.error = const Style(border: Border.rounded),
  });

  /// The box of an info toast.
  final Style info;

  /// The box of a success toast.
  final Style success;

  /// The box of a warning toast.
  final Style warning;

  /// The box of an error toast.
  final Style error;

  /// Default styles using the Catppuccin Mocha palette.
  static const ToastStyles defaults = ToastStyles(
    info: Style(
      border: Border.rounded,
      borderForeground: RgbColor(137, 180, 250), // Blue
      padding: EdgeInsets.symmetric(horizontal: 1),
    ),
    success: Style(
      border: Border.rounded,
      borderForeground: RgbColor(166, 227, 161), // Green
      padding: EdgeInsets.symmetric(horizontal: 1),
    ),
    warning: Style(
      border: Border.rounded,
      borderForeground: RgbColor(249, 226, 175), // Yellow
      padding: EdgeInsets.symmetric(horizontal: 1),
    ),
    error: Style(
      border: Border.rounded,
      borderForeground: RgbColor(243, 139, 168), // Red
      padding: EdgeInsets.symmetric(horizontal: 1),
    ),
  );

  Style _of(ToastLevel level) => switch (level) {
        ToastLevel.info => info,
        ToastLevel.success => success,
        ToastLevel.warning => warning,
        ToastLevel.error => error,
      };
}

final class _ToastExpiredMsg extends Msg {
  _ToastExpiredMsg(this.toast);
  final Toast toast;
}

/// Short messages in a corner that go away on their own. They never take
/// keys or the mouse.
///
/// Keep one in your model, forward every message to it, and draw it last:
///
/// ```dart
/// final (toasts, cmd) = this.toasts.show('Saved', level: ToastLevel.success);
/// return (copyWith(toasts: toasts), cmd);
///
/// View view() => toasts.over(modal.over(newView(body)));
/// ```
///
/// New toasts go below older ones. When the boxes do not fit, each toast
/// becomes one line (`Success: Saved`), and the oldest ones are left out.
///
/// **Plain mode.** It is full-screen only: a [Program] in plain mode writes
/// only its last frame, so only toasts still on show at the end appear. Use
/// [println] for a message that must be in the output.
final class ToastModel extends Model {
  /// Throws an [ArgumentError] when [duration] is negative.
  ToastModel({
    this.maxVisible = 3,
    this.duration = const Duration(seconds: 4),
    this.maxWidth = 40,
    this.align = Align.right,
    this.alignVertical = AlignVertical.top,
    this.fillScreen = true,
    this.styles = ToastStyles.defaults,
  })  : assert(maxVisible > 0, 'maxVisible must be positive'),
        toasts = const [],
        _size = null {
    if (duration.isNegative) {
      throw ArgumentError.value(duration, 'duration', 'Must not be negative');
    }
  }

  ToastModel._(ToastModel from, List<Toast> toasts, this._size,
      [ToastStyles? styles])
      : toasts = List.unmodifiable(toasts),
        maxVisible = from.maxVisible,
        duration = from.duration,
        maxWidth = from.maxWidth,
        align = from.align,
        alignVertical = from.alignVertical,
        fillScreen = from.fillScreen,
        styles = styles ?? from.styles;

  /// The toasts on show, oldest first.
  final List<Toast> toasts;

  /// How many toasts show at once (must be positive, asserted). One more
  /// removes the oldest. Default 3.
  final int maxVisible;

  /// How long a toast stays when [show] sets no time. Default 4 seconds.
  final Duration duration;

  /// The widest the text of a toast gets before it wraps. Default 40.
  final int maxWidth;

  /// Where the toasts go from left to right. Default [Align.right].
  final Align align;

  /// Where the stack of toasts is, from top to bottom. Default top.
  final AlignVertical alignVertical;

  /// Whether a view shorter than the terminal is filled up to its height.
  /// Default true. When false, the view grows only as needed and [rects] is
  /// empty; see [ModalModel.fillScreen].
  final bool fillScreen;

  /// Box styles per level. Default [ToastStyles.defaults].
  final ToastStyles styles;

  final (int, int)? _size;

  /// Adds a toast with severity [level] (default [ToastLevel.info]). Run the
  /// returned command: it removes this toast, and only this one, after
  /// [duration] (default [ToastModel.duration]).
  ///
  /// Throws an [ArgumentError] when the time is negative.
  (ToastModel, Cmd?) show(
    String text, {
    ToastLevel level = ToastLevel.info,
    Duration? duration,
  }) {
    final effective = duration ?? this.duration;
    if (effective.isNegative) {
      throw ArgumentError.value(effective, 'duration', 'Must not be negative');
    }
    final toast = Toast._(text, level);
    final expire = tick(effective, (_) => _ToastExpiredMsg(toast));
    final all = [...toasts, toast];
    final int extra = math.max(0, all.length - math.max(1, maxVisible));
    return (ToastModel._(this, all.sublist(extra), _size), expire);
  }

  /// These toasts with other [styles], for example after a change of theme.
  /// The ones on show stay, and go away at the same time as before.
  ToastModel withStyles(ToastStyles styles) =>
      ToastModel._(this, toasts, _size, styles);

  /// Removes every toast.
  ToastModel clear() => ToastModel._(this, const [], _size);

  @override
  (ToastModel, Cmd?) update(Msg msg) {
    switch (msg) {
      case _ToastExpiredMsg(:final toast):
        if (!toasts.contains(toast)) return (this, null);
        return (
          ToastModel._(
              this, [...toasts.where((t) => !identical(t, toast))], _size),
          null,
        );
      case WindowSizeMsg(:final width, :final height):
        final size = width > 0 && height > 0 ? (width, height) : null;
        return (ToastModel._(this, toasts, size), null);
      default:
        return (this, null);
    }
  }

  /// Where the visible toasts are, oldest first. Empty when [fillScreen] is
  /// false or no [WindowSizeMsg] came yet.
  List<CellRect> get rects {
    final size = _size;
    if (size == null || !fillScreen) return const [];
    return [
      for (final (rect, _) in _layout(size.$1, size.$2, size.$2).boxes) rect,
    ];
  }

  ({int height, List<(CellRect, String)> boxes}) _layout(
      int width, int minHeight, int maxHeight) {
    var blocks = [for (final toast in toasts) _block(toast, width)];
    var rows = blocks.fold(0, (sum, b) => sum + getHeight(b));
    if (rows > maxHeight || blocks.any((b) => _blockWidth(b) > width)) {
      final fitting = math.max(0, toasts.length - maxHeight);
      blocks = [
        for (final toast in toasts.skip(fitting))
          _borderColor(styles._of(toast.level))
              .withInline(true)
              .withTabWidth(0)
              .render(_fit('${toast.level.label}: ${toast.text}', width)),
      ];
      rows = blocks.length;
    }
    final height = math.max(minHeight, rows);
    var y = ((height - rows) * alignVertical.fraction).round();
    final boxes = <(CellRect, String)>[];
    for (final block in blocks) {
      final w = _blockWidth(block);
      final h = getHeight(block);
      final x = ((width - w) * align.fraction).round();
      boxes.add((CellRect(x, y, w, h), block));
      y += h;
    }
    return (height: height, boxes: boxes);
  }

  String _block(Toast toast, int width) {
    final style = styles._of(toast.level);
    final chrome = _chrome(style);
    final room = width - chrome.left - chrome.right;
    final lines = _wrap(toast.text, room.clamp(1, math.max(1, maxWidth)));
    final text = lines.join('\n');
    final title = ' ${toast.level.label} ';
    final padding = style.padding.left + style.padding.right;
    final titleWidth = style.border.enabled && style.border.showTop
        ? getWidth(title) - padding
        : 0;
    final w = math.max(_blockWidth(text), titleWidth);
    return _box(style, title, text, w);
  }

  /// [behind] with the toasts drawn over it, or [behind] itself when there
  /// are none. Its size follows the rules of [ModalModel.over]. Everything
  /// else in [behind], such as the cursor and the mouse handler, stays.
  View over(View behind) {
    if (toasts.isEmpty) return behind;
    final screen = _Screen(behind.content, _size, fillScreen);
    if (screen.width == 0) return behind;
    final (:height, :boxes) =
        _layout(screen.width, screen.minHeight, screen.maxHeight);
    final canvas = screen.canvas(height);
    for (final (rect, block) in boxes) {
      canvas.paint(rect.x, rect.y, block, zIndex: 1);
    }
    final yOffset = screen.fromTop ? 0 : math.min(0, height - screen.rows);
    final behindCursor = behind.cursor;
    Cursor? cursor;
    if (behindCursor != null) {
      final cy = behindCursor.y + yOffset;
      if (behindCursor.x >= 0 &&
          behindCursor.x < screen.width &&
          cy >= 0 &&
          cy < height) {
        cursor = yOffset == 0
            ? behindCursor
            : Cursor(
                x: behindCursor.x,
                y: cy,
                color: behindCursor.color,
                shape: behindCursor.shape,
                blink: behindCursor.blink,
              );
      }
    }
    return _copyView(
      behind,
      canvas.render(),
      cursor: cursor,
      onMouse: behind.onMouse,
      mouseMode: behind.mouseMode,
    );
  }

  /// The toasts on their own. Draw them over the app with [over].
  @override
  View view() {
    final (width, height) = _size ?? (80, 24);
    return newView([
      for (final (_, block) in _layout(width, 0, height).boxes) block,
    ].join('\n'));
  }
}

/// The border colour of [style], as a text colour.
Style _borderColor(Style style) => Style(
      foregroundRgb: style.borderForeground,
      foregroundComplete: style.borderForegroundComplete,
      adaptiveForeground: style.adaptiveBorderForeground,
      profile: style.profile,
    );

// ── Shared layout ────────────────────────────────────────────────────────────

/// The view behind an overlay, and how large the result may be.
final class _Screen {
  factory _Screen(String behind, (int, int)? size, bool fill) {
    final rows = getHeight(behind);
    if (size == null) {
      return _Screen._(behind, rows, _blockWidth(behind), rows, rows, true);
    }
    final (width, height) = size;
    final minHeight = fill ? height : math.min(rows, height);
    return _Screen._(behind, rows, width, minHeight, height, fill);
  }

  _Screen._(this.behind, this.rows, this.width, this.minHeight, this.maxHeight,
      this.fromTop);

  final String behind;
  final int rows;
  final int width;
  final int minHeight;
  final int maxHeight;

  /// Which rows to keep when [behind] is too tall. Outside the alternate
  /// screen the renderer keeps the last ones, so the overlay does too.
  final bool fromTop;

  Canvas canvas(int height, {Style? backdrop}) {
    final text = backdrop == null
        ? behind
        : backdrop.withTabWidth(0).render(stripAnsi(behind));
    return Canvas(width, height)
      ..paint(0, fromTop ? 0 : math.min(0, height - rows), text);
  }
}

int _blockWidth(String block) =>
    block.split('\n').fold<int>(0, (w, line) => math.max(w, _lineWidth(line)));

int _lineWidth(String line) {
  if (!line.contains('\t')) return getWidth(line);
  final parts = line.split('\t');
  var col = getWidth(parts.first);
  for (var i = 1; i < parts.length; i++) {
    col += 8 - col % 8 + getWidth(parts[i]);
  }
  return col;
}

/// The cells a box style adds on each side of its content.
({int left, int top, int right, int bottom}) _chrome(Style style) {
  final Style(:border, :padding, :margin) = style;
  int side(bool shown) => border.enabled && shown ? 1 : 0;
  return (
    left: side(border.showLeft) + padding.left + margin.left,
    top: side(border.showTop) + padding.top + margin.top,
    right: side(border.showRight) + padding.right + margin.right,
    bottom: side(border.showBottom) + padding.bottom + margin.bottom,
  );
}

/// [content], [width] columns wide, in the box of [style] with [title] in the
/// top border.
String _box(Style style, String title, String content, int width) {
  final inner = width + style.padding.left + style.padding.right;
  var box = style
      .withInline(false)
      .withWordWrap(false)
      .withTabWidth(0)
      .withWidth(inner)
      .withBorderTitle(_fit(title, inner));
  if (style.height != null || style.maxHeight != null) {
    box = box.withHeight(
        getHeight(content) + style.padding.top + style.padding.bottom);
  }
  return box.render(content);
}

final RegExp _paddedAnsiClose = RegExp(r' +((?:\x1b\[0m|\x1b\]8;;\x1b\\)+)$');

List<String> _wrap(String text, int width) => [
      for (final line
          in Style(wordWrap: true, maxWidth: width).render(text).split('\n'))
        line.trimRight().replaceFirstMapped(_paddedAnsiClose, (m) => m[1]!),
    ];

final RegExp _singleLineBreak = RegExp(r'\r\n|[\r\n\t]');
String _singleLine(String value) => value.replaceAll(_singleLineBreak, ' ');

/// [value] on one line, cut to [width] columns with `…` when it is wider.
String _fit(String value, int width) {
  final text = _singleLine(value);
  if (getWidth(text) <= width) return text;
  return width <= 0 ? '' : '${truncate(text, width - 1)}…';
}

View _copyView(
  View view,
  String content, {
  required Cursor? cursor,
  required Cmd? Function(MouseMsg msg)? onMouse,
  required MouseMode mouseMode,
}) =>
    View(
      content: content,
      onMouse: onMouse,
      cursor: cursor,
      backgroundColor: view.backgroundColor,
      foregroundColor: view.foregroundColor,
      windowTitle: view.windowTitle,
      progressBar: view.progressBar,
      altScreen: view.altScreen,
      reportFocus: view.reportFocus,
      disableBracketedPasteMode: view.disableBracketedPasteMode,
      mouseMode: mouseMode,
      keyboardEnhancements: view.keyboardEnhancements,
    );
