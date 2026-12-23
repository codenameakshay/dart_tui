import '../cmd.dart';
import '../cmd.dart' as cmd show tick;
import '../model.dart';
import '../msg.dart';
import '../view.dart';
import 'style.dart';

/// Style configuration for [SpinnerModel].
final class SpinnerStyles {
  /// Creates styles for the frame, the prefix and the suffix. Each one defaults
  /// to no styling.
  const SpinnerStyles({
    this.frame = const Style(),
    this.prefix = const Style(),
    this.suffix = const Style(),
  });

  /// Applied to the animated spinner character.
  final Style frame;

  /// Applied to the text before the spinner.
  final Style prefix;

  /// Applied to the text after the spinner.
  final Style suffix;

  /// Default styles using the Catppuccin Mocha palette.
  static const SpinnerStyles defaults = SpinnerStyles(
    frame: Style(
      foregroundRgb: RgbColor(203, 166, 247), // Mauve
      isBold: true,
    ),
  );
}

/// A spinner's frames and the time between them.
///
/// The presets match Bubble Tea's `bubbles/spinner` (`spinner.go`): the same
/// speeds (Bubble Tea's `FPS` field is an interval) and the same frames, except
/// [ellipsis] is padded to three cells so every frame in a preset has the same
/// display width and text after the spinner does not move.
final class Spinner {
  /// Creates a spinner that shows [frames] in order, with [interval] between
  /// them.
  const Spinner(this.frames, this.interval);

  /// The text of each frame, in order. Frames are drawn as they are, so keep
  /// them the same display width, or text after the spinner moves.
  final List<String> frames;

  /// The time between frames when the spinner runs its own tick chain, that is
  /// when [SpinnerModel.id] is set. Without an id the speed comes from the tick
  /// interval of the program, and this value is not used.
  final Duration interval;

  /// ASCII bar: `|`, `/`, `-` and `\`. The interval is 100 milliseconds.
  static const line = Spinner(
    ['|', '/', '-', r'\'],
    Duration(milliseconds: 100),
  );

  /// Braille dots that turn, two cells wide. The interval is 100 milliseconds.
  static const dot = Spinner(
    ['⣾ ', '⣽ ', '⣻ ', '⢿ ', '⡿ ', '⣟ ', '⣯ ', '⣷ '],
    Duration(milliseconds: 100),
  );

  /// Braille dots that turn, one cell wide. The interval is about 83
  /// milliseconds.
  static const miniDot = Spinner(
    ['⠋', '⠙', '⠹', '⠸', '⠼', '⠴', '⠦', '⠧', '⠇', '⠏'],
    Duration(microseconds: 83333),
  );

  /// Braille dots that jump across one cell. The interval is 100 milliseconds.
  static const jump = Spinner(
    ['⢄', '⢂', '⢁', '⡁', '⡈', '⡐', '⡠'],
    Duration(milliseconds: 100),
  );

  /// Block shades that fade from solid to light. The interval is 125
  /// milliseconds.
  static const pulse = Spinner(
    ['█', '▓', '▒', '░'],
    Duration(milliseconds: 125),
  );

  /// Three dots, with one filled in turn, three cells wide. The interval is
  /// about 143 milliseconds.
  static const points = Spinner(
    ['∙∙∙', '●∙∙', '∙●∙', '∙∙●'],
    Duration(microseconds: 142857),
  );

  /// Earth emoji that turn, two cells wide. The interval is 250 milliseconds.
  static const globe = Spinner(
    ['🌍', '🌎', '🌏'],
    Duration(milliseconds: 250),
  );

  /// Moon phase emoji, two cells wide. The interval is 125 milliseconds.
  static const moon = Spinner(
    ['🌑', '🌒', '🌓', '🌔', '🌕', '🌖', '🌗', '🌘'],
    Duration(milliseconds: 125),
  );

  /// Monkey emoji, two cells wide. The interval is about 333 milliseconds.
  static const monkey = Spinner(
    ['🙈', '🙉', '🙊'],
    Duration(microseconds: 333333),
  );

  /// A bar that fills and then empties, three cells wide. The interval is about
  /// 143 milliseconds.
  static const meter = Spinner(
    ['▱▱▱', '▰▱▱', '▰▰▱', '▰▰▰', '▰▰▱', '▰▱▱', '▱▱▱'],
    Duration(microseconds: 142857),
  );

  /// Trigram symbols that change in turn, two cells wide. The interval is about
  /// 333 milliseconds.
  static const hamburger = Spinner(
    ['☱', '☲', '☴', '☲'],
    Duration(microseconds: 333333),
  );

  /// Bubble Tea's first frame is empty; here every frame is three cells wide.
  /// The interval is about 333 milliseconds.
  static const ellipsis = Spinner(
    ['   ', '.  ', '.. ', '...'],
    Duration(microseconds: 333333),
  );
}

/// Indeterminate spinner driven by [TickMsg].
///
/// Without an [id] it advances on every [TickMsg] that has no id, such as the
/// ticks from `withTickInterval`. With an [id] it runs its own chain: return
/// the command from [tick] once (from `init` or `update`), forward every
/// [TickMsg] to it, and return the [Cmd] its `update` gives back. It then
/// advances only on ticks with its [id], at its [spinner]'s interval. As in
/// Bubble Tea, each tick carries a tag, and a tick from an older chain is
/// dropped, so calling [tick] again does not start a second chain.
///
/// ```dart
/// var spinner = SpinnerModel(spinner: Spinner.dot, id: 'load');
/// final first = spinner.tick(); // return this from init
/// final (next, nextTick) = spinner.update(msg);
/// spinner = next as SpinnerModel; // return nextTick from update
/// ```
final class SpinnerModel extends Model {
  /// Creates a spinner. [frames] replaces the frames of [spinner] and keeps its
  /// interval. Without [spinner] it uses [Spinner.miniDot]. [index] is the
  /// first frame shown, and [id] routes ticks to this spinner.
  SpinnerModel({
    List<String>? frames,
    Spinner? spinner,
    this.index = 0,
    this.prefix = '',
    this.suffix = '',
    this.styles = SpinnerStyles.defaults,
    this.id,
  })  : spinner = frames == null
            ? spinner ?? Spinner.miniDot
            : Spinner(frames, (spinner ?? Spinner.miniDot).interval),
        _tag = 0;

  SpinnerModel._(
    this.spinner,
    this.index,
    this.prefix,
    this.suffix,
    this.styles,
    this.id,
    this._tag,
  );

  /// Frames and interval. `frames` passed to the constructor replace the
  /// preset's frames and keep its interval.
  final Spinner spinner;

  /// The 0-based frame that is shown. When [frames] is not empty, it must be
  /// between 0 and `frames.length - 1`, or [view] throws a [RangeError].
  final int index;

  /// Text drawn before the frame, in [SpinnerStyles.prefix]. Empty for none.
  final String prefix;

  /// Text drawn after the frame, in [SpinnerStyles.suffix]. Empty for none.
  final String suffix;

  /// The colours of the frame, the prefix and the suffix.
  final SpinnerStyles styles;

  /// Routes ticks to this spinner. `null` follows the id-less global tick.
  final Object? id;

  final int _tag;

  /// The frames of [spinner], in order.
  List<String> get frames => spinner.frames;

  /// This spinner with other [styles], for example after a change of theme. Its
  /// frame and its running tick chain stay as they are.
  SpinnerModel withStyles(SpinnerStyles styles) =>
      SpinnerModel._(spinner, index, prefix, suffix, styles, id, _tag);

  /// Returns a [Cmd] that starts this spinner's tick chain by sending a
  /// [TickMsg] right away; with an [id], each [update] then returns the next
  /// tick at [Spinner.interval].
  Cmd tick() => () => TickMsg(DateTime.now(), id: id, tag: _tag);

  /// Advances to the next frame on a [TickMsg] whose id is this spinner's [id],
  /// and ignores other messages. A tagged tick from an earlier chain is also
  /// ignored. With an id, the command it returns is the tick for the next
  /// frame, at [Spinner.interval]. Without an id it returns null, and the
  /// program's ticks drive it. Returns a [SpinnerModel] as [Model], so cast it.
  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is! TickMsg || frames.isEmpty) return (this, null);
    if (msg.id != id) return (this, null);
    if (msg.tag != 0 && msg.tag != _tag) return (this, null);
    final tag = _tag + 1;
    final next = SpinnerModel._(
      spinner,
      (index + 1) % frames.length,
      prefix,
      suffix,
      styles,
      id,
      tag,
    );
    if (id == null) return (next, null);
    return (
      next,
      cmd.tick(spinner.interval, (t) => TickMsg(t, id: id, tag: tag))
    );
  }

  /// Draws the prefix, the current frame and the suffix on one line. With no
  /// frames it draws the prefix and the suffix with a space between them.
  @override
  View view() {
    final p = prefix.isEmpty ? '' : styles.prefix.render(prefix);
    final s = suffix.isEmpty ? '' : styles.suffix.render(suffix);
    if (frames.isEmpty) return newView('$p $s');
    return newView('$p${styles.frame.render(frames[index])}$s');
  }
}
