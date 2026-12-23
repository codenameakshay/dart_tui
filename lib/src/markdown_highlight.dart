import 'bubbles/style.dart';
import 'markdown_parser.dart' show cleanCode;

/// What a piece of source code is, for [SyntaxStyles]. Internal.
enum SyntaxKind {
  /// A comment.
  comment,

  /// A documentation comment.
  docComment,

  /// A keyword.
  keyword,

  /// A type name.
  type,

  /// A function name.
  function,

  /// A string.
  string,

  /// An escape sequence inside a string.
  escape,

  /// A number.
  number,

  /// A constant, such as `true`, `false` or `null`.
  constant,

  /// A variable.
  variable,

  /// A property or key.
  property,

  /// An annotation, tag or marker.
  annotation,

  /// An added line of a diff.
  inserted,

  /// A removed line of a diff.
  deleted,

  /// The `@@` header of a diff hunk.
  hunk,

  /// A line before the first hunk of a diff, such as `diff` or `---`.
  header,
}

/// Style configuration for [highlightCode].
///
/// Only colours and text attributes of a [Style] are used: its padding,
/// margin, border, width, height, tab width, hyperlink and transform are
/// ignored.
final class SyntaxStyles {
  /// Creates a set of styles. Each style defaults to a plain [Style], with no
  /// colour and no attributes, so [defaults] gives the usual look.
  const SyntaxStyles({
    this.comment = const Style(),
    this.docComment = const Style(),
    this.keyword = const Style(),
    this.type = const Style(),
    this.function = const Style(),
    this.string = const Style(),
    this.escape = const Style(),
    this.number = const Style(),
    this.constant = const Style(),
    this.variable = const Style(),
    this.property = const Style(),
    this.annotation = const Style(),
    this.inserted = const Style(),
    this.deleted = const Style(),
    this.hunk = const Style(),
    this.header = const Style(),
  });

  /// Applied to comments.
  final Style comment;

  /// Applied to Dart documentation comments.
  final Style docComment;

  /// Applied to keywords.
  final Style keyword;

  /// Applied to the names of types.
  final Style type;

  /// Applied to functions where they are named, and to shell commands.
  final Style function;

  /// Applied to strings, and to YAML values that are text.
  final Style string;

  /// Applied to escapes in strings, such as `\n`.
  final Style escape;

  /// Applied to numbers.
  final Style number;

  /// Applied to constants such as `true`, `false` and `null`.
  final Style constant;

  /// Applied to shell variables, YAML anchors and Dart interpolation.
  final Style variable;

  /// Applied to JSON and YAML keys, and to shell options such as `--force`.
  final Style property;

  /// Applied to Dart annotations, YAML tags and document markers.
  final Style annotation;

  /// Applied to the added lines of a diff.
  final Style inserted;

  /// Applied to the removed lines of a diff.
  final Style deleted;

  /// Applied to the `@@` hunk headers of a diff.
  final Style hunk;

  /// Applied to the file headers of a diff.
  final Style header;

  /// Defaults for light and dark terminal backgrounds.
  ///
  /// Every colour has a contrast of at least 4.5:1 on white and on black. Text
  /// with no style of its own, such as operators, keeps the colour around it.
  static const SyntaxStyles defaults = SyntaxStyles(
    comment: Style(adaptiveForeground: _grey, isItalic: true),
    docComment: Style(adaptiveForeground: _grey, isItalic: true),
    keyword: Style(adaptiveForeground: _violet),
    type: Style(adaptiveForeground: _gold),
    function: Style(adaptiveForeground: _blue),
    string: Style(adaptiveForeground: _green),
    escape: Style(adaptiveForeground: _pink),
    number: Style(adaptiveForeground: _orange),
    constant: Style(adaptiveForeground: _orange),
    variable: Style(adaptiveForeground: _pink),
    property: Style(adaptiveForeground: _blue),
    annotation: Style(adaptiveForeground: _teal),
    inserted: Style(adaptiveForeground: _green),
    deleted: Style(adaptiveForeground: _red),
    hunk: Style(adaptiveForeground: _teal),
    header: Style(isBold: true),
  );

  static const _grey = AdaptiveColor(
    light: RgbColor(92, 95, 119),
    dark: RgbColor(147, 153, 178),
  );
  static const _violet = AdaptiveColor(
    light: RgbColor(112, 60, 220),
    dark: RgbColor(203, 166, 247),
  );
  static const _gold = AdaptiveColor(
    light: RgbColor(138, 90, 0),
    dark: RgbColor(249, 226, 175),
  );
  static const _blue = AdaptiveColor(
    light: RgbColor(20, 90, 200),
    dark: RgbColor(137, 180, 250),
  );
  static const _green = AdaptiveColor(
    light: RgbColor(30, 115, 30),
    dark: RgbColor(166, 227, 161),
  );
  static const _pink = AdaptiveColor(
    light: RgbColor(170, 30, 130),
    dark: RgbColor(245, 194, 231),
  );
  static const _orange = AdaptiveColor(
    light: RgbColor(176, 64, 0),
    dark: RgbColor(250, 179, 135),
  );
  static const _teal = AdaptiveColor(
    light: RgbColor(0, 110, 100),
    dark: RgbColor(148, 226, 213),
  );
  static const _red = AdaptiveColor(
    light: RgbColor(200, 20, 50),
    dark: RgbColor(243, 139, 168),
  );

  /// This with the given styles replaced.
  SyntaxStyles copyWith({
    Style? comment,
    Style? docComment,
    Style? keyword,
    Style? type,
    Style? function,
    Style? string,
    Style? escape,
    Style? number,
    Style? constant,
    Style? variable,
    Style? property,
    Style? annotation,
    Style? inserted,
    Style? deleted,
    Style? hunk,
    Style? header,
  }) =>
      SyntaxStyles(
        comment: comment ?? this.comment,
        docComment: docComment ?? this.docComment,
        keyword: keyword ?? this.keyword,
        type: type ?? this.type,
        function: function ?? this.function,
        string: string ?? this.string,
        escape: escape ?? this.escape,
        number: number ?? this.number,
        constant: constant ?? this.constant,
        variable: variable ?? this.variable,
        property: property ?? this.property,
        annotation: annotation ?? this.annotation,
        inserted: inserted ?? this.inserted,
        deleted: deleted ?? this.deleted,
        hunk: hunk ?? this.hunk,
        header: header ?? this.header,
      );
}

/// The style in [styles] for [kind]. Internal.
Style syntaxStyle(SyntaxStyles styles, SyntaxKind kind) => switch (kind) {
      SyntaxKind.comment => styles.comment,
      SyntaxKind.docComment => styles.docComment,
      SyntaxKind.keyword => styles.keyword,
      SyntaxKind.type => styles.type,
      SyntaxKind.function => styles.function,
      SyntaxKind.string => styles.string,
      SyntaxKind.escape => styles.escape,
      SyntaxKind.number => styles.number,
      SyntaxKind.constant => styles.constant,
      SyntaxKind.variable => styles.variable,
      SyntaxKind.property => styles.property,
      SyntaxKind.annotation => styles.annotation,
      SyntaxKind.inserted => styles.inserted,
      SyntaxKind.deleted => styles.deleted,
      SyntaxKind.hunk => styles.hunk,
      SyntaxKind.header => styles.header,
    };

/// Colours [code] for the terminal.
///
/// ```dart
/// print(highlightCode("final name = 'Ada';", language: 'dart'));
/// ```
///
/// [language] is a name as in a fenced code block, in any case: `dart`;
/// `json`, `jsonc` or `json5`; `yaml` or `yml`; `sh`, `bash`, `shell` or `zsh`;
/// `diff` or `patch`. Code in any other language gets no colours.
///
/// Escape sequences, control characters and bidirectional overrides in [code]
/// are removed, for every language, so code from outside cannot drive the
/// terminal. Apart from that it only adds styles: without them the result is
/// exactly [code], with the same tabs, spaces and line breaks (`\n` or
/// `\r\n`; a `\r` alone is a control character).
///
/// Each line opens and closes its own styles, so the lines can be cut apart.
/// It does not wrap. It never throws: code that is wrong or incomplete just
/// gets fewer or odd colours.
///
/// In plain output, where no escape codes are wanted at all, print
/// `highlightCode(code, language: '')`: it is cleaned, but has no styles.
String highlightCode(
  String code, {
  required String language,
  SyntaxStyles styles = SyntaxStyles.defaults,
}) {
  code = cleanCode(code);
  final tokens = tokenizeCode(code, language);
  final cached = <SyntaxKind, Style>{};
  final out = StringBuffer();
  var at = 0;
  for (final token in tokens) {
    out.write(code.substring(at, token.start));
    at = token.end;
    final style =
        cached[token.kind] ??= textOnlyStyle(syntaxStyle(styles, token.kind));
    final lines = code.substring(token.start, token.end).split('\n');
    for (var i = 0; i < lines.length; i++) {
      if (i > 0) out.write('\n');
      if (lines[i].isNotEmpty) out.write(style.render(lines[i]));
    }
  }
  out.write(code.substring(at));
  return out.toString();
}

/// The colours and attributes of [style], with those of [base] where [style]
/// has none. Layout is dropped, and tabs stay tabs. Internal.
///
/// Like [Style.inherit] (and unlike [Style.copyWith]), a colour of any kind
/// replaces the colour of [base], so an RGB colour wins over an adaptive one.
Style textOnlyStyle(Style style, [Style base = const Style()]) {
  final fg = style.foregroundComplete != null ||
          style.adaptiveForeground != null ||
          style.foregroundRgb != null ||
          style.foreground256 != null
      ? style
      : base;
  final bg = style.backgroundComplete != null ||
          style.adaptiveBackground != null ||
          style.backgroundRgb != null ||
          style.background256 != null
      ? style
      : base;
  final line =
      style.underlineStyle != null || style.isUnderline != null ? style : base;
  return Style(
    foreground256: fg.foreground256,
    foregroundRgb: fg.foregroundRgb,
    foregroundComplete: fg.foregroundComplete,
    adaptiveForeground: fg.adaptiveForeground,
    background256: bg.background256,
    backgroundRgb: bg.backgroundRgb,
    backgroundComplete: bg.backgroundComplete,
    adaptiveBackground: bg.adaptiveBackground,
    isBold: style.isBold ?? base.isBold,
    isDim: style.isDim ?? base.isDim,
    isItalic: style.isItalic ?? base.isItalic,
    isUnderline: line.isUnderline,
    underlineStyle: line.underlineStyle,
    underlineColor: style.underlineColor ?? base.underlineColor,
    underlineSpaces: line.underlineSpaces,
    isStrikethrough: style.isStrikethrough ?? base.isStrikethrough,
    strikethroughSpaces: style.isStrikethrough != null
        ? style.strikethroughSpaces
        : base.strikethroughSpaces,
    isReverse: style.isReverse ?? base.isReverse,
    isBlink: style.isBlink ?? base.isBlink,
    isOverline: style.isOverline ?? base.isOverline,
    profile: style.profile ?? base.profile,
    inline: true,
    tabWidth: 0,
  );
}

// ── Tokens ───────────────────────────────────────────────────────────────────

/// A coloured range of the source. Internal.
typedef SyntaxToken = ({int start, int end, SyntaxKind kind});

/// The coloured ranges of [code], in order and without overlap. Internal.
///
/// Each tokenizer moves forward only, keeps nesting on a list and not on the
/// call stack, and has a limit on every look ahead, so it is linear.
List<SyntaxToken> tokenizeCode(String code, String language) =>
    switch (language.toLowerCase()) {
      'dart' => _Dart(code).run(),
      'json' || 'jsonc' || 'json5' => _Json(code).run(),
      'yaml' || 'yml' => _Yaml(code).run(),
      'sh' || 'bash' || 'shell' || 'zsh' => _Shell(code).run(),
      'diff' || 'patch' => _Diff(code).run(),
      _ => const [],
    };

const _newline = 0x0a;

bool _isDigit(int c) => c >= 0x30 && c <= 0x39;

bool _isWordStart(int c) =>
    c >= 0x61 && c <= 0x7a || c >= 0x41 && c <= 0x5a || c == 0x5f;

bool _isWord(int c) => _isWordStart(c) || _isDigit(c);

bool _isBlank(int c) => c == 0x20 || c == 0x09 || c == 0x0d;

abstract base class _Scanner {
  _Scanner(this.code);

  final String code;
  final _tokens = <SyntaxToken>[];
  int pos = 0;

  List<SyntaxToken> run() {
    scan();
    return _tokens;
  }

  void scan();

  bool get atEnd => pos >= code.length;

  /// The code unit at [i], or 0 outside the source.
  int at(int i) => i >= 0 && i < code.length ? code.codeUnitAt(i) : 0;

  /// Colours the source from [start] to [pos].
  void add(SyntaxKind kind, int start) {
    if (pos > code.length) pos = code.length;
    if (pos <= start) return;
    if (_tokens.isNotEmpty) {
      final last = _tokens.last;
      if (last.kind == kind && last.end == start) {
        _tokens.last = (start: last.start, end: pos, kind: kind);
        return;
      }
    }
    _tokens.add((start: start, end: pos, kind: kind));
  }

  int lineEnd(int from) {
    final end = code.indexOf('\n', from);
    return end < 0 ? code.length : end;
  }

  void toLineEnd(SyntaxKind kind) {
    final start = pos;
    pos = lineEnd(pos);
    add(kind, start);
  }

  int skipBlanks(int i) {
    while (_isBlank(at(i))) {
      i++;
    }
    return i;
  }

  int wordEnd(int i) {
    while (_isWord(at(i))) {
      i++;
    }
    return i;
  }

  /// A `/* */` comment. With [nested], comments inside it count.
  void blockComment(SyntaxKind kind, {required bool nested}) {
    final start = pos;
    var depth = 1;
    for (pos += 2; !atEnd && depth > 0;) {
      final c = at(pos);
      if (c == 0x2a && at(pos + 1) == 0x2f) {
        depth--;
        pos += 2;
      } else if (nested && c == 0x2f && at(pos + 1) == 0x2a) {
        depth++;
        pos += 2;
      } else {
        pos++;
      }
    }
    add(kind, start);
  }

  /// A number as in Dart and JSON.
  void number() {
    final start = pos;
    if (at(pos) == 0x30 && (at(pos + 1) | 0x20) == 0x78) {
      pos = wordEnd(pos + 2);
    } else {
      void digits() {
        while (_isDigit(at(pos)) || at(pos) == 0x5f) {
          pos++;
        }
      }

      digits();
      if (at(pos) == 0x2e && _isDigit(at(pos + 1))) {
        pos++;
        digits();
      }
      if ((at(pos) | 0x20) == 0x65) {
        final sign = at(pos + 1) == 0x2b || at(pos + 1) == 0x2d ? 1 : 0;
        if (_isDigit(at(pos + 1 + sign))) {
          pos += 1 + sign;
          digits();
        }
      }
    }
    add(SyntaxKind.number, start);
  }
}

// ── Dart ─────────────────────────────────────────────────────────────────────

/// A string that is open, or the code of a `${}` inside one.
final class _DartContext {
  _DartContext.code()
      : quote = 0,
        triple = false,
        raw = false;
  _DartContext.string(this.quote, {required this.triple, required this.raw});

  /// The quote character, or 0 for code.
  final int quote;
  final bool triple, raw;

  /// Open braces, in code.
  int braces = 0;
}

final class _Dart extends _Scanner {
  _Dart(super.code);

  static const _reserved = {
    'assert', 'await', 'break', 'case', 'catch', 'class', 'const', //
    'continue', 'default', 'do', 'else', 'enum', 'extends', 'final', 'finally',
    'for', 'if', 'in', 'is', 'new', 'rethrow', 'return', 'super', 'switch',
    'this', 'throw', 'try', 'var', 'while', 'with', 'yield',
  };

  /// Keywords only where something follows: `show` can also be a method.
  static const _contextual = {
    'abstract', 'as', 'async', 'base', 'covariant', 'deferred', 'export', //
    'extension', 'external', 'factory', 'get', 'hide', 'implements', 'import',
    'interface', 'late', 'library', 'mixin', 'of', 'on', 'operator', 'part',
    'required', 'sealed', 'set', 'show', 'static', 'sync', 'typedef', 'when',
  };
  static const _types = {
    'bool', 'double', 'dynamic', 'int', 'num', 'void', //
  };
  static const _constants = {'true', 'false', 'null'};

  /// Whether the last token was `extension`, so that `type` may follow it.
  bool _afterExtension = false;

  final _stack = [_DartContext.code()];

  @override
  void scan() {
    if (code.startsWith('#!')) toLineEnd(SyntaxKind.comment);
    while (!atEnd) {
      final context = _stack.last;
      context.quote == 0 ? _code(context) : _string(context);
    }
  }

  void _code(_DartContext context) {
    final c = at(pos);
    final next = at(pos + 1);
    if (!_isBlank(c) && c != _newline && !_isWordStart(c) && c != 0x24) {
      _afterExtension = false;
    }
    if (c == 0x2f && next == 0x2f) {
      toLineEnd(at(pos + 2) == 0x2f && at(pos + 3) != 0x2f
          ? SyntaxKind.docComment
          : SyntaxKind.comment);
    } else if (c == 0x2f && next == 0x2a) {
      final doc = at(pos + 2) == 0x2a && at(pos + 3) != 0x2f;
      blockComment(doc ? SyntaxKind.docComment : SyntaxKind.comment,
          nested: true);
    } else if (c == 0x27 || c == 0x22) {
      _open(c, 0);
    } else if (c == 0x72 && (next == 0x27 || next == 0x22)) {
      _open(next, 1);
    } else if (_isDigit(c) || c == 0x2e && _isDigit(next)) {
      number();
    } else if (c == 0x40 && _isWordStart(next)) {
      final start = pos;
      pos = wordEnd(pos + 1);
      while (at(pos) == 0x2e && _isWordStart(at(pos + 1))) {
        pos = wordEnd(pos + 1);
      }
      add(SyntaxKind.annotation, start);
    } else if (_isWordStart(c) || c == 0x24) {
      _word();
    } else if (c == 0x7b) {
      context.braces++;
      pos++;
    } else if (c == 0x7d) {
      pos++;
      if (context.braces > 0) {
        context.braces--;
      } else if (_stack.length > 1) {
        add(SyntaxKind.variable, pos - 1);
        _stack.removeLast();
      }
    } else {
      pos++;
    }
  }

  void _word() {
    final start = pos;
    final afterExtension = _afterExtension;
    _afterExtension = false;
    while (_isWord(at(pos)) || at(pos) == 0x24) {
      pos++;
    }
    final word = code.substring(start, pos);
    // `..set` is a cascade, `...const` a spread: only the first is a member.
    final member = at(start - 1) == 0x2e &&
        !(at(start - 2) == 0x2e && at(start - 3) == 0x2e);
    final follow = skipBlanks(pos);
    final next = at(follow);
    if (!member) {
      if (_reserved.contains(word) ||
          word == 'type' && afterExtension && _isContextual(word, follow) ||
          _contextual.contains(word) && _isContextual(word, follow)) {
        add(SyntaxKind.keyword, start);
        _afterExtension = word == 'extension';
        return;
      }
      if (_constants.contains(word)) {
        add(SyntaxKind.constant, start);
        return;
      }
      if (_types.contains(word)) {
        add(SyntaxKind.type, start);
        return;
      }
    }
    var first = 0;
    while (at(start + first) == 0x5f || at(start + first) == 0x24) {
      first++;
    }
    final initial = at(start + first);
    if (first < word.length && initial >= 0x41 && initial <= 0x5a) {
      add(SyntaxKind.type, start);
    } else if (next == 0x28 || next == 0x3c && _isGenericCall(follow)) {
      add(SyntaxKind.function, start);
    }
  }

  /// Whether the contextual keyword [word] is one here, given that the next
  /// character that is not a blank is at [follow].
  bool _isContextual(String word, int follow) {
    final next = at(follow);
    if (word == 'async' || word == 'sync') {
      return next == 0x7b ||
          next == 0x2a ||
          next == 0x3d && at(follow + 1) == 0x3e;
    }
    if (word == 'operator') return next != 0x28 && next != 0x2e;
    if (word == 'library' && next == 0x3b) return true;
    if (_isWordStart(next)) {
      // `for (final part in parts)`, `part is A`, `part as A` are names,
      // except `deferred as`.
      final end = wordEnd(follow);
      if (end - follow == 2 && at(end) != 0x24) {
        final after = code.substring(follow, end);
        if (after == 'in' ||
            after == 'is' ||
            after == 'as' && word != 'deferred') {
          return false;
        }
      }
      return true;
    }
    if (word == 'when' && follow > pos) {
      if (_isDigit(next)) return true;
      if (next == 0x21 && at(follow + 1) != 0x3d) return true; // when !b
      if ((next == 0x2d || next == 0x7e) && !_isBlank(at(follow + 1))) {
        return true; // when -x, when ~x
      }
    }
    return next == 0x24 ||
        next == 0x27 ||
        next == 0x22 ||
        next == _newline &&
            (word == 'show' || word == 'hide' || word == 'implements') ||
        // `when (a > b)` and `as (int, int)`, but not `when(mock.call())`.
        next == 0x28 && follow > pos;
  }

  /// Whether type arguments and then `(` follow at [i], as in `cast<int>()`.
  bool _isGenericCall(int i) {
    var depth = 0;
    for (final limit = i + 100; i < limit; i++) {
      final c = at(i);
      if (c == 0x3c) {
        depth++;
      } else if (c == 0x3e) {
        if (--depth == 0) return at(i + 1) == 0x28;
      } else if (!_isWord(c) &&
          !_isBlank(c) &&
          c != 0x2c &&
          c != 0x3f &&
          c != 0x2e &&
          c != 0x24 &&
          c != 0x28 &&
          c != 0x29 &&
          c != 0x7b &&
          c != 0x7d &&
          c != 0x3a) {
        return false;
      }
    }
    return false;
  }

  void _open(int quote, int prefix) {
    _afterExtension = false;
    final start = pos;
    final first = pos + prefix;
    final triple = at(first + 1) == quote && at(first + 2) == quote;
    pos = first + (triple ? 3 : 1);
    add(SyntaxKind.string, start);
    _stack.add(_DartContext.string(quote, triple: triple, raw: prefix > 0));
  }

  void _string(_DartContext string) {
    final start = pos;
    while (!atEnd) {
      final c = at(pos);
      if (c == string.quote &&
          (!string.triple || at(pos + 1) == c && at(pos + 2) == c)) {
        pos += string.triple ? 3 : 1;
        add(SyntaxKind.string, start);
        _stack.removeLast();
        return;
      }
      if (c == _newline && !string.triple) {
        // Not closed: do not colour the rest of the file as a string.
        add(SyntaxKind.string, start);
        _stack.removeLast();
        return;
      }
      if (!string.raw) {
        if (c == 0x5c) {
          add(SyntaxKind.string, start);
          _escape();
          return;
        }
        if (c == 0x24 && at(pos + 1) == 0x7b) {
          add(SyntaxKind.string, start);
          pos += 2;
          add(SyntaxKind.variable, pos - 2);
          _stack.add(_DartContext.code());
          return;
        }
        if (c == 0x24 && _isWordStart(at(pos + 1))) {
          add(SyntaxKind.string, start);
          final name = pos;
          pos = wordEnd(pos + 1);
          add(SyntaxKind.variable, name);
          return;
        }
      }
      pos++;
    }
    add(SyntaxKind.string, start);
  }

  void _escape() {
    final start = pos;
    final kind = at(pos + 1);
    if (kind == _newline) {
      pos++;
    } else {
      pos += _escapeLength(code, pos, dart: true);
    }
    add(SyntaxKind.escape, start);
  }
}

/// The length of the escape at [i], which holds a backslash.
int _escapeLength(String code, int i, {bool dart = false}) {
  bool hex(int at) =>
      at < code.length &&
      (_isDigit(code.codeUnitAt(at)) ||
          (code.codeUnitAt(at) | 0x20) >= 0x61 &&
              (code.codeUnitAt(at) | 0x20) <= 0x66);
  if (i + 1 >= code.length) return 1;
  final kind = code.codeUnitAt(i + 1);
  if (kind == 0x75 && dart && i + 2 < code.length && code[i + 2] == '{') {
    var end = i + 3;
    while (end < i + 9 && hex(end)) {
      end++;
    }
    return end < code.length && code[end] == '}' ? end + 1 - i : 2;
  }
  final digits = switch (kind) { 0x75 => 4, 0x78 => 2, _ => 0 };
  for (var n = 0; n < digits; n++) {
    if (!hex(i + 2 + n)) return 2;
  }
  // Keep both halves of a surrogate pair together.
  if (kind & 0xfc00 == 0xd800 &&
      i + 2 < code.length &&
      code.codeUnitAt(i + 2) & 0xfc00 == 0xdc00) {
    return 3;
  }
  return 2 + digits;
}

// ── JSON ─────────────────────────────────────────────────────────────────────

final class _Json extends _Scanner {
  _Json(super.code);

  @override
  void scan() {
    while (!atEnd) {
      final c = at(pos);
      final next = at(pos + 1);
      if (c == 0x22 || c == 0x27) {
        _string(c);
      } else if (_isDigit(c) || c == 0x2d && _isDigit(next)) {
        final start = pos;
        if (c == 0x2d) pos++;
        number();
        // Take the sign into the number.
        if (c == 0x2d) {
          _tokens.last = (start: start, end: pos, kind: SyntaxKind.number);
        }
      } else if (c == 0x2f && next == 0x2f) {
        toLineEnd(SyntaxKind.comment);
      } else if (c == 0x2f && next == 0x2a) {
        blockComment(SyntaxKind.comment, nested: false);
      } else if (_isWordStart(c)) {
        final start = pos;
        pos = wordEnd(pos);
        final word = code.substring(start, pos);
        if (at(skipBlanks(pos)) == 0x3a) {
          add(SyntaxKind.property, start); // JSON5
        } else if (word == 'true' || word == 'false' || word == 'null') {
          add(SyntaxKind.constant, start);
        }
      } else {
        pos++;
      }
    }
  }

  void _string(int quote) {
    final start = pos;
    final escapes = <(int, int)>[];
    for (pos++; !atEnd && at(pos) != quote && at(pos) != _newline;) {
      if (at(pos) == 0x5c && at(pos + 1) != _newline) {
        final from = pos;
        pos += _escapeLength(code, pos);
        escapes.add((from, pos));
      } else {
        pos++;
      }
    }
    if (at(pos) == quote) pos++;
    final end = pos;
    final kind =
        at(skipBlanks(end)) == 0x3a ? SyntaxKind.property : SyntaxKind.string;
    var from = start;
    for (final (first, last) in escapes) {
      pos = first;
      add(kind, from);
      pos = last;
      add(SyntaxKind.escape, first);
      from = last;
    }
    pos = end;
    add(kind, from);
  }
}

// ── YAML ─────────────────────────────────────────────────────────────────────

final class _Yaml extends _Scanner {
  _Yaml(super.code);

  static final _block = RegExp(r'[|>][-+0-9]{0,2}[ \t\r]*(?=\n|$|[ \t]#)');
  static final _marker = RegExp(r'(?:---|\.\.\.)(?=[ \t\r\n]|$)');
  static final _number = RegExp(
      r'^(?:[-+]?(?:0x[0-9a-fA-F]+|0o[0-7]+|(?:\d[\d_]*)?\.?\d+(?:[eE][-+]?\d+)?|\.(?:inf|Inf|INF))|\.(?:nan|NaN|NAN))$');
  static const _constants = {
    'true', 'false', 'null', '~', 'True', 'False', 'Null', 'TRUE', 'FALSE', //
    'NULL', 'yes', 'no', 'on', 'off',
  };

  int _line = 0; // where the current line starts
  int _indent = -1; // of the last key or dash
  int _flow = 0; // open brackets
  int _keyStart = -1; // where the anchor or tag before the key starts
  final _open = <int>{}; // quotes that nothing closes

  @override
  void scan() {
    _startLine();
    while (!atEnd) {
      final c = at(pos);
      if (c == _newline) {
        pos++;
        _line = pos;
        _keyStart = -1;
        _startLine();
      } else if (_isBlank(c)) {
        pos++;
      } else if (c == 0x23 && (pos == _line || _isBlank(at(pos - 1)))) {
        toLineEnd(SyntaxKind.comment);
      } else if (c == 0x22 || c == 0x27) {
        _quoted(c);
      } else if ((c == 0x2d || c == 0x3f) && _endsWord(pos + 1)) {
        _indent = pos - _line;
        _keyStart = -1;
        pos++;
      } else if (c == 0x5b || c == 0x7b) {
        _flow++;
        _keyStart = -1;
        pos++;
      } else if (c == 0x5d || c == 0x7d) {
        if (_flow > 0) _flow--;
        _keyStart = -1;
        pos++;
      } else if (c == 0x2c || c == 0x3a && _isColon(pos)) {
        _keyStart = -1;
        pos++;
      } else if ((c == 0x26 || c == 0x2a || c == 0x21) && !_endsWord(pos + 1)) {
        final start = pos;
        if (_flow == 0 && _keyStart < 0 && start >= _line) _keyStart = start;
        while (!_endsWord(pos)) {
          pos++;
        }
        add(c == 0x21 ? SyntaxKind.annotation : SyntaxKind.variable, start);
      } else if ((c == 0x7c || c == 0x3e) &&
          _flow == 0 &&
          _block.matchAsPrefix(code, pos) != null) {
        _blockScalar();
      } else {
        _plain();
      }
    }
  }

  void _startLine() {
    if (at(pos) == 0x25) {
      toLineEnd(SyntaxKind.annotation);
    } else if (_marker.matchAsPrefix(code, pos) != null) {
      pos += 3;
      add(SyntaxKind.annotation, pos - 3);
      _flow = 0;
      _indent = -1;
    }
  }

  /// Whether a word cannot go on at [i].
  bool _endsWord(int i) {
    final c = at(i);
    return i >= code.length ||
        _isBlank(c) ||
        c == _newline ||
        _flow > 0 &&
            (c == 0x2c || c == 0x5b || c == 0x5d || c == 0x7b || c == 0x7d);
  }

  /// Whether the colon at [i] ends a key. In `{"a":1}` it needs no space.
  bool _isColon(int i) =>
      _endsWord(i + 1) || _flow > 0 && (at(i - 1) == 0x22 || at(i - 1) == 0x27);

  /// Colours from [start] to [pos] as a key when a colon follows, else as
  /// [kind].
  void _keyOr(SyntaxKind kind, int start) {
    final colon = skipBlanks(pos);
    if (at(colon) == 0x3a && _isColon(colon)) {
      add(SyntaxKind.property, start);
      // An anchor or tag before the key belongs to the key's line.
      if (_flow == 0 && start >= _line) {
        _indent = (_keyStart >= 0 ? _keyStart : start) - _line;
      }
    } else {
      add(kind, start);
    }
    _keyStart = -1;
  }

  void _quoted(int quote) {
    final start = pos;
    var end = start + 1;
    var closed = false;
    if (!_open.contains(quote)) {
      while (end < code.length) {
        final c = at(end);
        if (c == quote) {
          end++;
          if (quote == 0x27 && at(end) == quote) {
            end++;
            continue;
          }
          closed = true;
          break;
        }
        end += quote == 0x22 && c == 0x5c ? 2 : 1;
      }
    }
    if (closed) {
      pos = end;
    } else {
      // Nothing closes it, so colour one line and not the rest of the file.
      _open.add(quote);
      pos = lineEnd(start);
    }
    _keyOr(SyntaxKind.string, start);
    final newline = code.substring(start, pos).lastIndexOf('\n');
    if (newline >= 0) _line = start + newline + 1;
  }

  void _blockScalar() {
    final start = pos;
    while (at(pos) == 0x7c ||
        at(pos) == 0x3e ||
        at(pos) == 0x2b ||
        at(pos) == 0x2d ||
        _isDigit(at(pos))) {
      pos++;
    }
    add(SyntaxKind.keyword, start);
    pos = skipBlanks(pos);
    if (at(pos) == 0x23) toLineEnd(SyntaxKind.comment);
    pos = lineEnd(pos);
    // The text: every line that is empty or deeper than its key.
    final body = pos;
    var end = pos;
    while (pos < code.length) {
      final line = pos + 1;
      var text = line;
      while (at(text) == 0x20) {
        text++;
      }
      final stop = lineEnd(line);
      if (skipBlanks(text) < stop) {
        if (text - line <= _indent) break;
        if (_marker.matchAsPrefix(code, line) != null) break;
        end = stop;
      }
      pos = stop;
    }
    pos = end;
    add(SyntaxKind.string, body);
  }

  void _plain() {
    final start = pos;
    var end = pos;
    while (pos < code.length) {
      final c = at(pos);
      if (c == _newline) break;
      if (_isBlank(c)) {
        if (at(pos + 1) == 0x23) break;
        pos++;
        continue;
      }
      if (c == 0x3a && _endsWord(pos + 1)) break;
      if (_flow > 0 && _endsWord(pos)) break;
      end = ++pos;
    }
    // A character that can only be here by mistake must not stop the scan.
    pos = end > start ? end : start + 1;
    final value = code.substring(start, pos);
    _keyOr(
      _constants.contains(value)
          ? SyntaxKind.constant
          : value.length < 40 && _number.hasMatch(value)
              ? SyntaxKind.number
              : SyntaxKind.string,
      start,
    );
  }
}

// ── Shell ────────────────────────────────────────────────────────────────────

/// What the shell scanner is inside of.
enum _ShellContext {
  code,
  substitution,
  arithmetic,
  arithCmd,
  array,
  backtick,
  quotes,
}

/// One level of nesting, and what is open in it.
final class _ShellFrame {
  _ShellFrame(this.kind);
  final _ShellContext kind;
  int parens = 0;
  int cases = 0;
  bool pattern = false;
  bool inKeyword = false;
  bool inCase = false;
  bool inTest = false;
}

final class _Shell extends _Scanner {
  _Shell(super.code);

  static const _keywords = {
    'if', 'then', 'else', 'elif', 'fi', 'for', 'while', 'until', 'do', //
    'done', 'case', 'esac', 'select', 'function', 'time', '{', '}', '!', '[[',
    ']]',
  };

  /// Keywords and commands that another command follows.
  static const _prefixes = {
    'if', 'then', 'else', 'elif', 'while', 'until', 'do', 'time', '{', '!', //
    'sudo', 'exec', 'env', 'command', 'function',
  };
  static const _declarations = {
    'export', 'local', 'readonly', 'declare', 'typeset', //
  };
  static final _heredoc = RegExp(
      r'''<<(-?)[ \t]*(?:'([^'\n]{1,99})'|"([^"\n]{1,99})"|\\?([\w.\-]{1,99}))''');
  static final _assignment =
      RegExp(r'[A-Za-z_]\w{0,99}(?:\[[^\]\s]{0,99}\])?\+?=');

  static final _leadingTabs = RegExp('^\t+');

  final _stack = [_ShellFrame(_ShellContext.code)];
  _ShellFrame get _frame => _stack.last;

  bool get _inArithmetic =>
      _frame.kind == _ShellContext.arithmetic ||
      _frame.kind == _ShellContext.arithCmd;

  /// Whether a word here is not a command: arithmetic, an array, or `[[`.
  bool get _noCommand =>
      _inArithmetic || _frame.kind == _ShellContext.array || _frame.inTest;

  /// How many backtick contexts are on [_stack].
  int _backticks = 0;
  final _pending = <({String end, bool tabs, bool raw})>[];

  /// Whether the next word is a command.
  bool _command = true;

  /// Whether the words are names to declare, as after `export`.
  bool _declaring = false;

  /// Whether the last word was `function`, so the next word is its name.
  bool _function = false;

  /// A single quote that nothing closes.
  bool _openQuote = false;

  /// A `$'` that nothing closes.
  bool _openAnsiQuote = false;

  @override
  void scan() {
    if (code.startsWith('#!')) toLineEnd(SyntaxKind.comment);
    while (!atEnd) {
      _frame.kind == _ShellContext.quotes ? _quotes() : _code();
    }
  }

  void _push(_ShellContext context) {
    _stack.add(_ShellFrame(context));
    if (context == _ShellContext.backtick) _backticks++;
    if (context == _ShellContext.arithmetic ||
        context == _ShellContext.arithCmd ||
        context == _ShellContext.array) {
      _command = false;
      _declaring = false;
    } else if (context != _ShellContext.quotes) {
      _command = true;
    }
    _function = false;
  }

  void _pop() {
    if (_stack.removeLast().kind == _ShellContext.backtick) _backticks--;
    _command = false;
    _function = false;
  }

  void _code() {
    final c = at(pos);
    switch (c) {
      case _newline:
        pos++;
        _nextCommand();
        if (_pending.isNotEmpty) _heredocs();
      case 0x23 when pos == 0 || ' \t\n;&|()`'.contains(code[pos - 1]): // #
        toLineEnd(SyntaxKind.comment);
      case 0x27: // '
        _single(pos);
      case 0x22: // "
        pos++;
        add(SyntaxKind.string, pos - 1);
        _push(_ShellContext.quotes);
      case 0x24: // $
        _dollar();
      case 0x60: // `
        _backtick();
      case 0x5c: // \
        // Keep surrogate pairs and CRLF line continuations together.
        final next = at(pos + 1);
        pos += (next & 0xfc00 == 0xd800 && at(pos + 2) & 0xfc00 == 0xdc00) ||
                (next == 0x0d && at(pos + 2) == _newline)
            ? 3
            : 2;
        if (at(pos - 1) != _newline) _command = false;
      case 0x26 when at(pos + 1) == 0x3e: // &>
        pos++;
      case 0x3b || 0x26 || 0x7c: // ; & |
        if (c == 0x3b) {
          _frame.inTest = false;
          if ((at(pos + 1) == c || at(pos + 1) == 0x26) && _frame.cases > 0) {
            _frame.pattern = true; // ;; and ;& end a case item
          }
        }
        pos++;
        _nextCommand();
      case 0x28: // (
        if (at(pos + 1) == 0x28 && !_inArithmetic && !_frame.pattern) {
          pos += 2;
          _frame.inKeyword = false;
          _push(_ShellContext.arithCmd);
        } else {
          _frame.parens++;
          pos++;
          _nextCommand();
        }
      case 0x29: // )
        pos++;
        if (_frame.pattern && _frame.parens <= 1) {
          if (_frame.parens > 0) _frame.parens--;
          _frame.pattern = false;
          _nextCommand();
        } else if (_frame.parens > 0) {
          _frame.parens--;
          _command = !_noCommand && at(pos - 2) == 0x28; // name() { ...
        } else if (_inArithmetic) {
          final isDollar = _frame.kind == _ShellContext.arithmetic;
          if (at(pos) == 0x29) {
            pos++;
            if (isDollar) add(SyntaxKind.variable, pos - 2);
          } else if (isDollar) {
            add(SyntaxKind.variable, pos - 1);
          }
          _pop();
        } else if (_frame.kind == _ShellContext.substitution) {
          add(SyntaxKind.variable, pos - 1);
          _pop();
        } else if (_frame.kind == _ShellContext.array) {
          _pop();
        } else {
          _frame.pattern = false;
          _nextCommand();
        }
      case 0x3c || 0x3e: // < >
        _redirect();
      default:
        _isBlank(c) ? pos++ : _word();
    }
  }

  void _nextCommand() {
    _command = !_noCommand;
    _declaring = false;
    _function = false;
  }

  void _redirect() {
    final match = _inArithmetic || _frame.inTest || code.startsWith('<<<', pos)
        ? null
        : _heredoc.matchAsPrefix(code, pos);
    if (match == null) {
      while (at(pos) == 0x3c || at(pos) == 0x3e) {
        pos++;
      }
      // 2>&1, and >| which forces a clobber.
      if (at(pos) == 0x26 || at(pos) == 0x7c && at(pos - 1) == 0x3e) pos++;
      return;
    }
    final quoted = match[2] ?? match[3];
    _pending.add((
      end: quoted ?? match[4]!,
      tabs: match[1]!.isNotEmpty,
      raw: quoted != null || match[0]!.contains('\\'),
    ));
    pos += 2 + match[1]!.length;
    pos = skipBlanks(pos);
    final name = pos;
    pos = match.end;
    add(SyntaxKind.string, name);
  }

  /// The bodies of the documents that the line before [pos] announced.
  void _heredocs() {
    for (final document in _pending) {
      while (!atEnd) {
        final stop = lineEnd(pos);
        var line = code.substring(pos, stop);
        if (line.endsWith('\r')) line = line.substring(0, line.length - 1);
        if (document.tabs) line = line.replaceFirst(_leadingTabs, '');
        final start = pos;
        if (line == document.end) {
          pos = stop;
          add(SyntaxKind.string, start);
          if (!atEnd) pos++;
          break;
        }
        document.raw ? pos = stop : _text(stop);
        if (document.raw) add(SyntaxKind.string, start);
        if (!atEnd) {
          pos++;
          add(SyntaxKind.string, pos - 1);
        }
      }
    }
    _pending.clear();
  }

  /// Text up to [stop] in which variables count, but commands do not.
  void _text(int stop) {
    var start = pos;
    while (pos < stop) {
      final c = at(pos);
      if (c == 0x5c) {
        pos = pos + 2 > stop ? stop : pos + 2;
      } else if (c == 0x24) {
        final end = _variableEnd(pos);
        if (end == null || end > stop) {
          pos++;
          continue;
        }
        add(SyntaxKind.string, start);
        start = pos;
        pos = end;
        add(SyntaxKind.variable, start);
        start = pos;
      } else {
        pos++;
      }
    }
    add(SyntaxKind.string, start);
  }

  void _quotes() {
    final start = pos;
    while (!atEnd) {
      final c = at(pos);
      if (c == 0x22) {
        pos++;
        add(SyntaxKind.string, start);
        _pop();
        return;
      }
      if (c == 0x5c && '"\\\$`\n'.contains(_char(pos + 1))) {
        add(SyntaxKind.string, start);
        final from = pos;
        pos += at(pos + 1) == _newline ? 1 : 2;
        add(SyntaxKind.escape, from);
        return;
      }
      if (c == 0x24 && (at(pos + 1) == 0x28 || _variableEnd(pos) != null) ||
          c == 0x60) {
        add(SyntaxKind.string, start);
        c == 0x60 ? _backtick() : _dollar();
        return;
      }
      pos++;
    }
    add(SyntaxKind.string, start);
  }

  /// One character, or a space at the end, where nothing special matches.
  String _char(int i) => i < code.length ? code[i] : ' ';

  void _single(int start) {
    var end = _openQuote ? -1 : code.indexOf("'", pos + 1);
    if (end < 0) {
      // An apostrophe: do not colour the rest of the file.
      _openQuote = true;
      end = pos;
      pos = end + 1;
      _command = false;
      return;
    }
    pos = end + 1;
    add(SyntaxKind.string, start);
    _command = false;
  }

  void _backtick() {
    pos++;
    add(SyntaxKind.variable, pos - 1);
    if (_frame.kind == _ShellContext.backtick) {
      _pop();
    } else if (_backticks > 0) {
      // Closes the outer one, around a quote that was left open.
      while (_stack.removeLast().kind != _ShellContext.backtick) {}
      _backticks--;
      _command = false;
      _function = false;
    } else {
      _push(_ShellContext.backtick);
    }
  }

  void _dollar() {
    final start = pos;
    if (at(pos + 1) == 0x28 && at(pos + 2) == 0x28) {
      pos += 3;
      add(SyntaxKind.variable, start);
      _push(_ShellContext.arithmetic);
      return;
    }
    if (at(pos + 1) == 0x28) {
      pos += 2;
      add(SyntaxKind.variable, start);
      _push(_ShellContext.substitution);
      return;
    }
    if (_frame.kind != _ShellContext.quotes && at(pos + 1) == 0x27) {
      // $'...' has escapes, also of the quote. Once one is unclosed, the
      // rest are not searched for again, so this stays linear.
      var end = _openAnsiQuote ? -1 : pos + 2;
      while (end >= 0 && end < code.length && at(end) != 0x27) {
        end += at(end) == 0x5c ? 2 : 1;
      }
      if (end >= 0 && end < code.length) {
        pos = end + 1;
        add(SyntaxKind.string, start);
      } else {
        _openAnsiQuote = true;
        pos += 2;
      }
      _command = false;
      return;
    }
    final end = _variableEnd(pos);
    if (end != null) {
      pos = end;
      add(SyntaxKind.variable, start);
      _command = false;
      return;
    }
    pos++;
    if (_command &&
        _isBlank(at(pos)) &&
        (start == 0 || at(start - 1) == _newline)) {
      // The prompt of an example session. A command follows.
      add(SyntaxKind.comment, start);
    }
  }

  /// The end of the variable at [i], or null when there is none.
  int? _variableEnd(int i) {
    final c = at(i + 1);
    if (_isWordStart(c)) return wordEnd(i + 1);
    if (_isDigit(c)) return i + 2;
    if (c == 0x7b) {
      var depth = 1;
      for (var j = i + 2; j < i + 500 && j < code.length; j++) {
        final d = at(j);
        if (d == _newline) return null;
        if (d == 0x5c) {
          j++;
        } else if (d == 0x7b) {
          depth++;
        } else if (d == 0x7d && --depth == 0) {
          return j + 1;
        }
      }
      return null;
    }
    return c != 0 && r'@*#?-$!'.contains(String.fromCharCode(c)) ? i + 2 : null;
  }

  void _word() {
    final start = pos;
    if (_command || _declaring) {
      if (_assignment.matchAsPrefix(code, pos) case final match?) {
        pos = match.end - 1;
        if (at(pos - 1) == 0x2b) pos--;
        add(SyntaxKind.variable, start);
        pos = match.end;
        if (at(pos) == 0x28) {
          // An array: its words are not commands.
          pos++;
          _push(_ShellContext.array);
          return;
        }
        // The value belongs to it, and a command can follow.
        if (_isBlank(at(pos)) || at(pos) == _newline || atEnd) return;
        _value();
        return;
      }
    }
    while (!atEnd && !' \t\r\n;&|()<>\'"\$`\\'.contains(code[pos])) {
      pos++;
    }
    if (pos == start) {
      pos++;
      return;
    }
    // A word that goes on in quotes or a variable is not a plain word.
    final whole = atEnd || !'\'"\$\\'.contains(code[pos]);
    final word = code.substring(start, pos);
    if (_frame.inKeyword && whole && word == 'in') {
      add(SyntaxKind.keyword, start);
      _frame.inKeyword = false;
      _frame.pattern = _frame.inCase;
      return;
    }
    if (_frame.pattern && word != 'esac') return;
    if (_command) {
      final afterFunction = _function;
      _function = false;
      _command = _prefixes.contains(word);
      if (whole && _keywords.contains(word)) {
        add(SyntaxKind.keyword, start);
        if (word == 'function') _function = true;
        if (word == '[[') _frame.inTest = true;
        if (word == ']]') _frame.inTest = false;
        _frame.inCase = word == 'case';
        _frame.inKeyword = _frame.inCase || word == 'for' || word == 'select';
        if (_frame.inCase) _frame.cases++;
        if (word == 'esac') {
          if (_frame.cases > 0) _frame.cases--;
          _frame.pattern = false;
        }
      } else {
        add(SyntaxKind.function, start);
        _declaring = _declarations.contains(word);
        // `function foo {` : the brace is the body, not a word.
        if (afterFunction && at(skipBlanks(pos)) == 0x7b) _command = true;
      }
      return;
    }
    if (!_inArithmetic && word.startsWith('-') && word.length > 1) {
      final equals = word.indexOf('=');
      if (equals > 0) pos = start + equals;
      if (_isDigit(at(start + 1))) return;
      add(SyntaxKind.property, start);
    } else if (whole && (word == ']]' || word == '}')) {
      add(SyntaxKind.keyword, start);
      if (word == ']]') _frame.inTest = false;
    } else if (whole && int.tryParse(word) != null) {
      add(SyntaxKind.number, start);
    }
  }

  /// The rest of an unquoted value of an assignment, up to a blank, a quote or
  /// a variable. Those are read by [_code].
  void _value() {
    while (!atEnd && !' \t\r\n;&|()<>\'"\$`\\'.contains(code[pos])) {
      pos++;
    }
  }
}

// ── Diff ─────────────────────────────────────────────────────────────────────

final class _Diff extends _Scanner {
  _Diff(super.code);

  static final _hunk = RegExp(r'@@ -\d+(?:,(\d+))? \+\d+(?:,(\d+))? @@');

  @override
  void scan() {
    // Lines that the current hunk still has on each side. Inside a hunk,
    // `--- a` is the removed line `-- a` and not a header.
    var old = 0, new_ = 0;
    // Between `diff` and the first hunk, everything is a header.
    var header = false;
    while (!atEnd) {
      final stop = lineEnd(pos);
      final start = pos;
      final c = at(pos);
      final inHunk = old > 0 || new_ > 0;
      final match = _hunk.matchAsPrefix(code, pos);
      SyntaxKind? kind;
      if (match != null) {
        old = _count(match[1]);
        new_ = _count(match[2]);
        header = false;
        // The text after the second @@ is the function around the change.
        pos = match.end;
        add(SyntaxKind.hunk, start);
        pos = stop + 1;
        continue;
      } else if (code.startsWith('@@', pos)) {
        old = new_ = 0;
        header = false;
        kind = SyntaxKind.hunk;
      } else if (code.startsWith('diff ', pos) ||
          code.startsWith('Index: ', pos)) {
        old = new_ = 0;
        header = true;
        kind = SyntaxKind.header;
      } else if (!inHunk && code.startsWith('--- ', pos) && _isPlus(stop + 1)) {
        kind = SyntaxKind.header;
        pos = lineEnd(stop + 1);
        add(kind, start);
        pos++;
        header = false;
        continue;
      } else if (header && c != 0x2b && c != 0x2d) {
        kind = SyntaxKind.header;
      } else if (c == 0x2b) {
        header = false;
        kind = SyntaxKind.inserted;
        if (new_ > 0) new_--;
      } else if (c == 0x2d) {
        header = false;
        kind = SyntaxKind.deleted;
        if (old > 0) old--;
      } else if (c == 0x5c) {
        kind = SyntaxKind.comment;
      } else {
        if (old > 0) old--;
        if (new_ > 0) new_--;
      }
      pos = stop;
      if (kind != null) add(kind, start);
      pos = stop + 1;
    }
  }

  bool _isPlus(int i) => i < code.length && code.startsWith('+++ ', i);

  static int _count(String? lines) =>
      lines == null ? 1 : int.tryParse(lines) ?? 0;
}
