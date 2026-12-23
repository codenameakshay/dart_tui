import 'package:characters/characters.dart';
import '../cmd.dart';
import '../grapheme_width.dart';
import '../model.dart';
import '../msg.dart';
import '../typed_text.dart';
import '../view.dart';
import 'nested_style.dart';
import 'style.dart';

/// How the text input renders its value.
enum EchoMode {
  /// Normal: display the value as typed.
  normal,

  /// Password: display bullet characters (•) instead of the value.
  password,

  /// None: display nothing (value is tracked but not shown).
  none,
}

/// Style configuration for [TextInputModel].
final class InputStyles {
  /// Creates styles for the label, the focused label, the text, the placeholder
  /// and the suggestion.
  const InputStyles({
    this.label = const Style(),
    this.focusedLabel = const Style(),
    this.text = const Style(),
    this.placeholder = const Style(),
    this.suggestion = const Style(),
  });

  /// Returns [dark] when [isDark] is true, and [light] otherwise.
  factory InputStyles.forDarkBackground(bool isDark) => isDark ? dark : light;

  /// Picks [dark] or [light] from a packed RGB background colour, such as the
  /// `rgb` of `BackgroundColorMsg`. A colour with a luminance under 128 counts
  /// as dark.
  factory InputStyles.forBackground(int rgb) =>
      InputStyles.forDarkBackground(isDarkRgb(rgb));

  /// Applied to the label when unfocused and the value is not empty.
  final Style label;

  /// Applied to the label when the field is focused.
  final Style focusedLabel;

  /// Applied to the typed text.
  final Style text;

  /// Applied to the label and placeholder when value is empty and unfocused.
  /// Where its colour is not written, such as with `NO_COLOR`, it is faint.
  final Style placeholder;

  /// Applied to the autocomplete suggestion after the text. Where its colour is
  /// not written, such as with `NO_COLOR`, it is faint, like [placeholder].
  final Style suggestion;

  /// Colours for a dark terminal background.
  static const InputStyles dark = InputStyles(
    label: Style(
      foregroundRgb: RgbColor(166, 173, 200), // Subtext0
      foregroundComplete: CompleteColor(ansi: 8),
    ),
    focusedLabel: Style(
      foregroundRgb: RgbColor(203, 166, 247), // Mauve
      isBold: true,
    ),
    text: Style(
      foregroundRgb: RgbColor(205, 214, 244), // Text
    ),
    placeholder: Style(
      foregroundRgb: RgbColor(108, 112, 134), // Overlay0
      isItalic: true,
    ),
    suggestion: Style(
      foregroundRgb: RgbColor(108, 112, 134), // Overlay0
    ),
  );

  /// Colours for a light terminal background.
  static const InputStyles light = InputStyles(
    label: Style(foregroundRgb: RgbColor(108, 111, 133)),
    focusedLabel: Style(
      foregroundRgb: RgbColor(136, 57, 239),
      isBold: true,
    ),
    text: Style(
        foregroundRgb: RgbColor(76, 79, 105),
        foregroundComplete: CompleteColor(ansi: 0)),
    placeholder: Style(
      foregroundRgb: RgbColor(108, 111, 133),
      isItalic: true,
    ),
    suggestion: Style(foregroundRgb: RgbColor(108, 111, 133), isItalic: true),
  );

  /// Defaults remain optimized for dark terminal backgrounds.
  static const InputStyles defaults = dark;
}

/// Single-line text field with autocomplete, a grapheme limit, and three echo
/// modes: normal, password and hidden.
///
/// ```dart
/// var name = TextInputModel(label: 'Name', placeholder: 'Ada');
/// name = name.update(msg).$1 as TextInputModel;
/// ```
final class TextInputModel extends Model {
  /// Creates an empty, focused field with no label, no limit and no
  /// suggestions. The cursor starts before the first grapheme.
  TextInputModel({
    this.value = '',
    this.cursorPos = 0,
    this.placeholder = '',
    this.label = '',
    this.echoMode = EchoMode.normal,
    this.charLimit = 0,
    this.focused = true,
    this.validate,
    List<String> suggestions = const [],
    this.suggestionIndex = 0,
    this.styles = InputStyles.defaults,
  })  : suggestions = List<String>.unmodifiable(suggestions),
        assert(suggestionIndex >= 0, 'suggestionIndex must not be negative');

  TextInputModel._copy({
    required this.value,
    required this.cursorPos,
    required this.placeholder,
    required this.label,
    required this.echoMode,
    required this.charLimit,
    required this.focused,
    required this.validate,
    required this.suggestions,
    required this.suggestionIndex,
    required this.styles,
    List<String>? graphemesCache,
    List<String>? matchedSuggestionsCache,
  })  : _graphemesCache = graphemesCache,
        _matchedSuggestionsCache = matchedSuggestionsCache,
        assert(suggestionIndex >= 0, 'suggestionIndex must not be negative');

  /// The text in the field. [charLimit] and [cursorPos] count graphemes, so
  /// one visible character counts once even across several code units.
  final String value;

  /// Grapheme index within [value] (zero is before the first grapheme).
  final int cursorPos;

  /// The text drawn when the value is empty and the field is not focused.
  final String placeholder;

  /// The text drawn before the field, followed by a space. Empty for no label.
  /// Its width counts toward the cursor position.
  final String label;

  /// How the value is drawn: as typed ([EchoMode.normal]), as bullets
  /// ([EchoMode.password]), or not at all ([EchoMode.none]).
  final EchoMode echoMode;

  /// Maximum number of graphemes in the value. 0 means no limit.
  final int charLimit;

  /// Whether the field takes typed text and pasted text. Editing keys still
  /// work when it is false, and so does Enter.
  final bool focused;

  /// Optional check run on Enter. When it returns false, Enter emits a
  /// [ValidationFailedMsg] and the value stays as it is.
  final bool Function(String value)? validate;

  /// Suggested completions. Prefix matches retain this ordering; the selected
  /// match is shown with [InputStyles.suggestion] and accepted with Tab. The
  /// match is drawn only in normal echo mode.
  final List<String> suggestions;

  /// Requested selection within [matchedSuggestions]. Must not be negative
  /// (asserted).
  final int suggestionIndex;

  /// The colours of the label, the text, the placeholder and the suggestion.
  final InputStyles styles;
  List<String>? _graphemesCache;
  List<String>? _matchedSuggestionsCache;

  /// Returns a copy with the given fields changed. A parameter that is left
  /// out, or null, keeps the current value. [validate] cannot be cleared.
  /// Passing [value] or [suggestions] resets [suggestionIndex] to 0, unless
  /// [suggestionIndex] is passed too.
  TextInputModel copyWith({
    String? value,
    int? cursorPos,
    String? placeholder,
    String? label,
    EchoMode? echoMode,
    int? charLimit,
    bool? focused,
    bool Function(String)? validate,
    List<String>? suggestions,
    int? suggestionIndex,
    InputStyles? styles,
  }) {
    final nextValue = value ?? this.value;
    final nextSuggestions = suggestions ?? this.suggestions;
    return TextInputModel._copy(
      value: nextValue,
      cursorPos: cursorPos ?? this.cursorPos,
      placeholder: placeholder ?? this.placeholder,
      label: label ?? this.label,
      echoMode: echoMode ?? this.echoMode,
      charLimit: charLimit ?? this.charLimit,
      focused: focused ?? this.focused,
      validate: validate ?? this.validate,
      suggestions: suggestions == null
          ? this.suggestions
          : List<String>.unmodifiable(nextSuggestions),
      suggestionIndex: suggestionIndex ??
          ((value != null || suggestions != null) ? 0 : this.suggestionIndex),
      styles: styles ?? this.styles,
      graphemesCache: nextValue == this.value ? _graphemesCache : null,
      matchedSuggestionsCache: nextValue == this.value &&
              suggestions == null &&
              (charLimit ?? this.charLimit) == this.charLimit
          ? _matchedSuggestionsCache
          : null,
    );
  }

  List<String> get _graphemes =>
      _graphemesCache ??= value.characters.toList(growable: false);

  /// The suggestions that start with [value], ignoring letter case, in their
  /// order. A suggestion equal to the value is left out. The list is empty when
  /// the value is empty.
  /// A suggestion longer than [charLimit] is left out.
  List<String> get matchedSuggestions =>
      _matchedSuggestionsCache ??= List<String>.unmodifiable(() {
        if (value.isEmpty) return const <String>[];
        final input = value.toLowerCase();
        return suggestions.where((suggestion) {
          final candidate = suggestion.toLowerCase();
          return candidate.startsWith(input) &&
              candidate != input &&
              (charLimit <= 0 || suggestion.characters.length <= charLimit);
        });
      }());

  /// The index in [matchedSuggestions] of the selected match. [suggestionIndex]
  /// wraps into that list, so the result is 0 when nothing matches.
  int get currentSuggestionIndex => matchedSuggestions.isEmpty
      ? 0
      : suggestionIndex % matchedSuggestions.length;

  /// The selected match, or null when nothing matches.
  String? get currentSuggestion => matchedSuggestions.isEmpty
      ? null
      : matchedSuggestions[currentSuggestionIndex];

  /// Cursor position as a grapheme index. Cell width is resolved by [view].
  int get cursorColumn => cursorPos.clamp(0, _graphemes.length);

  /// Returns a field with the cursor before the first grapheme.
  TextInputModel moveToStart() => copyWith(cursorPos: 0);

  /// Returns a field with the cursor after the last grapheme.
  TextInputModel moveToEnd() => copyWith(cursorPos: _graphemes.length);

  /// Returns a field whose selected suggestion is the next match, wrapping
  /// after the last one. With no matches it returns this.
  TextInputModel nextSuggestion() {
    if (matchedSuggestions.isEmpty) return this;
    return copyWith(
      suggestionIndex: (currentSuggestionIndex + 1) % matchedSuggestions.length,
    );
  }

  /// Returns a field whose selected suggestion is the previous match, wrapping
  /// before the first one. With no matches it returns this.
  TextInputModel previousSuggestion() {
    if (matchedSuggestions.isEmpty) return this;
    return copyWith(
      suggestionIndex: (currentSuggestionIndex - 1) % matchedSuggestions.length,
    );
  }

  /// Inserts [text] at the cursor. Its scalars can merge into neighbouring
  /// graphemes (combining marks, ZWJ sequences), so the new value and cursor
  /// come from the joined string instead of counting inserted graphemes.
  TextInputModel _insert(String text) {
    final chars = _graphemes;
    final at = cursorColumn;
    final completesLeftSurrogatePair = at > 0 &&
        chars[at - 1].codeUnitAt(chars[at - 1].length - 1) >= 0xD800 &&
        chars[at - 1].codeUnitAt(chars[at - 1].length - 1) <= 0xDBFF &&
        text.codeUnitAt(0) >= 0xDC00 &&
        text.codeUnitAt(0) <= 0xDFFF;
    final completesRightSurrogatePair = at < chars.length &&
        text.codeUnitAt(text.length - 1) >= 0xD800 &&
        text.codeUnitAt(text.length - 1) <= 0xDBFF &&
        chars[at].codeUnitAt(0) >= 0xDC00 &&
        chars[at].codeUnitAt(0) <= 0xDFFF;
    if (completesLeftSurrogatePair || completesRightSurrogatePair) {
      final prefix = '${chars.take(at).join()}$text';
      final next = '$prefix${chars.skip(at).join()}';
      final nextChars = next.characters.toList(growable: false);
      if (charLimit > 0 && nextChars.length > charLimit) return this;
      final cursorPrefix = completesRightSurrogatePair
          ? '$prefix${chars[at].substring(0, 1)}'
          : prefix;
      return copyWith(value: next, cursorPos: cursorPrefix.characters.length)
        .._graphemesCache = nextChars;
    }
    // Text only merges into the grapheme before it, and appending never moves
    // earlier boundaries, so the cursor comes from re-segmenting just that
    // grapheme plus the text. At the end of the value the grapheme list is
    // reused too, which keeps typing and unbracketed pastes from re-segmenting
    // the whole value per key.
    final before = at == 0 ? 0 : at - 1;
    final joined = '${at == 0 ? '' : chars[before]}$text'.characters;
    final String next;
    final List<String> nextChars;
    if (at == chars.length) {
      next = '$value$text';
      final tail = joined.toList();
      nextChars = List<String>.filled(before + tail.length, '')
        ..setRange(0, before, chars)
        ..setRange(before, before + tail.length, tail);
    } else {
      // Mid-value text can also join the following grapheme.
      next = '${chars.take(at).join()}$text${chars.skip(at).join()}';
      nextChars = next.characters.toList(growable: false);
    }
    if (charLimit > 0 && nextChars.length > charLimit) return this;
    return copyWith(value: next, cursorPos: before + joined.length)
      .._graphemesCache = nextChars;
  }

  /// Bracketed paste: newlines and tabs become one space each, other control
  /// characters are dropped, and the text is cut to fit [charLimit].
  TextInputModel _paste(String content) {
    final text = content
        .replaceAll(_pasteWhitespace, ' ')
        .replaceAll(_pasteControls, '');
    if (text.isEmpty) return this;
    final whole = _insert(text);
    if (!identical(whole, this)) return whole;
    final graphemes = text.characters;
    final available = charLimit - _graphemes.length;
    var count = graphemes.length;
    // The paste can merge at either cursor edge; a leading ZWJ can also
    // resegment the first pasted boundary cluster after joining the left edge.
    final maximumFittingPrefix = available + 3;
    if (count > maximumFittingPrefix) count = maximumFittingPrefix;
    if (count == graphemes.length) count--;
    while (count > 0) {
      final inserted = _insert(graphemes.take(count).join());
      if (!identical(inserted, this)) return inserted;
      if (count <= available) break;
      count--;
    }
    return this;
  }

  static final _pasteWhitespace = RegExp(r'\r\n|[\r\n\t]');
  static final _pasteControls = RegExp(r'[\x00-\x1f\x7f-\x9f]');

  /// Edits the value and moves the cursor. It handles backspace, delete, left
  /// and right, home and end, ctrl+a and ctrl+e, ctrl+b and ctrl+f, alt+left
  /// and alt+right (by word), ctrl+w and alt+backspace (delete the word before
  /// the cursor), up and ctrl+p, down and ctrl+n (move through the
  /// suggestions), tab (accepts the selected suggestion), and enter (runs
  /// [validate]). Typed text and PasteMsg are ignored unless [focused]. Enter
  /// returns a [ValidationFailedMsg] command when [validate] returns false, and
  /// null otherwise. Returns a [TextInputModel] as [Model], so cast it.
  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is PasteMsg) return (focused ? _paste(msg.content) : this, null);
    if (msg is! KeyMsg || msg is KeyReleaseMsg) return (this, null);
    final chars = _graphemes;
    final pos = cursorColumn;
    switch (msg.key) {
      case 'backspace':
        if (value.isEmpty || pos == 0) return (this, null);
        final nextChars = List<String>.from(chars)..removeAt(pos - 1);
        return (copyWith(value: nextChars.join(), cursorPos: pos - 1), null);

      case 'delete':
        if (pos >= chars.length) return (this, null);
        final nextChars = List<String>.from(chars)..removeAt(pos);
        return (copyWith(value: nextChars.join(), cursorPos: pos), null);

      case 'left':
        if (pos == 0) return (this, null);
        return (copyWith(cursorPos: pos - 1), null);

      case 'right':
        if (pos >= chars.length) return (this, null);
        return (copyWith(cursorPos: pos + 1), null);

      case 'home':
        return (moveToStart(), null);

      case 'end':
        return (moveToEnd(), null);

      // ── Readline / emacs bindings ──────────────────────────────────────────
      case 'ctrl+a':
        return (moveToStart(), null);
      case 'ctrl+e':
        return (moveToEnd(), null);
      case 'ctrl+b':
        if (pos == 0) return (this, null);
        return (copyWith(cursorPos: pos - 1), null);
      case 'ctrl+f':
        if (pos >= chars.length) return (this, null);
        return (copyWith(cursorPos: pos + 1), null);
      case 'alt+left': // Alt+B / ⌥←
        return (copyWith(cursorPos: _wordStartBefore(chars, pos)), null);
      case 'alt+right': // Alt+F / ⌥→
        return (copyWith(cursorPos: _wordEndAfter(chars, pos)), null);
      case 'ctrl+w':
      case 'alt+backspace':
        final start = _wordStartBefore(chars, pos);
        if (start == pos) return (this, null);
        final next = [...chars.sublist(0, start), ...chars.sublist(pos)];
        return (copyWith(value: next.join(), cursorPos: start), null);

      case 'down':
      case 'ctrl+n':
        return (nextSuggestion(), null);

      case 'up':
      case 'ctrl+p':
        return (previousSuggestion(), null);

      case 'tab':
        final suggestion = currentSuggestion;
        if (suggestion != null) {
          return (
            copyWith(
                value: suggestion, cursorPos: suggestion.characters.length),
            null
          );
        }
        return (this, null);

      case 'enter':
        if (validate != null && !validate!(value)) {
          return (this, () => ValidationFailedMsg(value));
        }
        return (this, null);

      case 'esc':
        return (this, null);

      default:
        if (!focused) return (this, null);
        // Insert the actual rune text: msg.key would be 'space' for the space
        // key, 'f1' for F-keys, etc.
        final text = typedText(msg.keyEvent);
        return (text == null ? this : _insert(text), null);
    }
  }

  /// Draws the label and the value, then the rest of the selected suggestion
  /// with [InputStyles.suggestion], in normal echo mode only. An unfocused
  /// empty field draws the label and the placeholder with
  /// [InputStyles.placeholder]. When focused, the terminal cursor sits after
  /// the label and the first [cursorPos] graphemes, as they are drawn: after
  /// the bullets with [EchoMode.password], and right after the label with
  /// [EchoMode.none].
  @override
  View view() {
    final chars = _graphemes;
    if (!focused && value.isEmpty) {
      final display = label.isEmpty ? placeholder : '$label $placeholder';
      return newView(faintWithoutColour(styles.placeholder).render(display));
    }

    String displayValue;
    switch (echoMode) {
      case EchoMode.normal:
        displayValue = value;
      case EchoMode.password:
        displayValue = '•' * chars.length;
      case EchoMode.none:
        displayValue = '';
    }

    final suggestion = currentSuggestion;
    final suggestionSuffix = (echoMode == EchoMode.normal && suggestion != null)
        ? faintWithoutColour(styles.suggestion)
            .render(suggestion.characters.skip(chars.length).join())
        : '';

    final labelStyle = focused ? styles.focusedLabel : styles.label;
    final prefix = label.isEmpty ? '' : '${labelStyle.render(label)} ';

    final view =
        newView('$prefix${styles.text.render(displayValue)}$suggestionSuffix');

    if (focused) {
      // Calculate cursor position in cells, not characters
      final prefixWidth = textWidth(label.isEmpty ? '' : '$label ');
      var cursorX = prefixWidth;
      for (final char in chars.take(cursorColumn)) {
        cursorX += switch (echoMode) {
          EchoMode.normal => graphemeWidth(char),
          EchoMode.password => 1, // A bullet.
          EchoMode.none => 0,
        };
      }
      view.cursor = Cursor(x: cursorX, y: 0, shape: CursorShape.bar);
    }

    return view;
  }

  /// Index of the start of the word before [pos] (skips trailing spaces, then
  /// the run of non-space characters). Used by word-motion / word-delete keys.
  static int _wordStartBefore(List<String> chars, int pos) {
    var i = pos;
    while (i > 0 && chars[i - 1] == ' ') {
      i--;
    }
    while (i > 0 && chars[i - 1] != ' ') {
      i--;
    }
    return i;
  }

  /// Index just after the word at/after [pos] (skips leading spaces, then the
  /// run of non-space characters).
  static int _wordEndAfter(List<String> chars, int pos) {
    var i = pos;
    while (i < chars.length && chars[i] == ' ') {
      i++;
    }
    while (i < chars.length && chars[i] != ' ') {
      i++;
    }
    return i;
  }
}
