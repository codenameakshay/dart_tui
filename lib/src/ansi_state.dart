import 'package:characters/characters.dart';

import 'grapheme_width.dart';

const _escape = '\x1b';
const _osc8Close = '\x1b]8;;\x1b\\';

/// A printable grapheme, line break, or zero-width terminal control sequence.
final class AnsiToken {
  /// Creates a token for [value], which is [width] cells wide.
  const AnsiToken(this.value, this.width, {this.isControl = false});

  /// The text: one grapheme, a line break, or an escape sequence.
  final String value;

  /// The width in terminal cells. Zero for an escape sequence.
  final int width;

  /// Whether this is a whole escape sequence that a terminal acts on. False
  /// for text, and for the start of a sequence that is cut short.
  final bool isControl;

  /// Whether the token is a newline (`\n`).
  bool get isNewline => value == '\n';

  /// Whether the token is a plain space.
  bool get isSpace => !isControl && value == ' ';
}

/// Splits terminal text without breaking graphemes or escape sequences.
List<AnsiToken> tokenizeAnsi(String input) {
  final tokens = <AnsiToken>[];
  final unended = _UnendedStrings();
  var index = 0;
  while (index < input.length) {
    final nextEscape = input.indexOf(_escape, index);
    final plainEnd = nextEscape < 0 ? input.length : nextEscape;
    if (plainEnd > index) {
      final plain = index == 0 && plainEnd == input.length
          ? input
          : input.substring(index, plainEnd);
      for (final grapheme in plain.characters) {
        tokens.add(AnsiToken(grapheme, graphemeWidth(grapheme)));
      }
      index = plainEnd;
      continue;
    }

    final end = _escapeSequenceEnd(input, index, unended);
    if (end != null && end > index) {
      final value = input.substring(index, end);
      tokens.add(AnsiToken(value, 0, isControl: !_isUnfinished(value)));
      index = end;
      continue;
    }

    // An incomplete or broken escape is treated as a zero-width printable
    // token, which lets the following text recover.
    tokens.add(const AnsiToken(_escape, 0));
    index++;
  }
  return tokens;
}

/// Removes terminal control sequences while preserving printable Unicode.
String stripAnsiSequences(String input) {
  if (!input.contains(_escape)) return input;
  final output = StringBuffer();
  final unended = _UnendedStrings();
  var index = 0;
  while (index < input.length) {
    final escape = input.indexOf(_escape, index);
    if (escape < 0) {
      output.write(input.substring(index));
      break;
    }
    if (escape > index) output.write(input.substring(index, escape));
    final end = _escapeSequenceEnd(input, escape, unended);
    if (end == null) {
      // Preserve incomplete escapes exactly as the tokenized implementation
      // did, while allowing the following text to be measured normally.
      output.write(_escape);
      index = escape + 1;
    } else {
      // A broken escape loses its ESC, which could otherwise form a new
      // sequence with the text after it.
      index = end > escape ? end : escape + 1;
    }
  }
  return output.toString();
}

/// Closes active SGR and OSC 8 state at `\n` newlines and reopens it after.
///
/// Active state is also closed at the end so callers cannot leak it into the
/// rest of a terminal frame.
///
/// Text that never fully resets opens every earlier style again on each line.
/// With [limitStyles], once the open SGR sequence reaches 256 characters,
/// that newline and later ones collapse it via
/// [AnsiStateTracker.dropEndedStyles] (`keepEnds: true`). Renderers leave it
/// off to keep the bytes unchanged.
String balanceAnsiState(String input, {bool limitStyles = false}) {
  if (!input.contains(_escape)) return input;
  final state = AnsiStateTracker();
  final output = StringBuffer();
  var isLong = false;
  for (final token in tokenizeAnsi(input)) {
    if (token.isNewline) {
      output
        ..write(state.closeSequence)
        ..write('\n');
      isLong = isLong || limitStyles && state.sgrOpenSequence.length >= 256;
      if (isLong) state.dropEndedStyles(keepEnds: true);
      output.write(state.openSequence);
      continue;
    }
    output.write(token.value);
    if (token.isControl) state.accept(token.value);
  }
  output.write(state.closeSequence);
  return output.toString();
}

/// Tracks the terminal styling needed to safely cross a layout boundary.
final class AnsiStateTracker {
  final StringBuffer _sgr = StringBuffer();
  String? _sgrOpenCache;
  String? _hyperlink;

  /// Records [sequence] when it changes the state: an SGR sequence (colours
  /// and styles) or an OSC 8 hyperlink. Other sequences are ignored.
  void accept(String sequence) {
    if (_isSgr(sequence)) {
      final parameters = sequence.substring(2, sequence.length - 1);
      final parts = parameters.isEmpty ? const ['0'] : parameters.split(';');
      var lastReset = -1;
      for (var index = 0; index < parts.length;) {
        final code = parts[index].isEmpty ? 0 : int.tryParse(parts[index]);
        if (code == 0) lastReset = index;
        if (code == 38 || code == 48 || code == 58) {
          // Extended foreground, background and underline colors consume
          // operands: their zero-valued channels/indices are not SGR resets.
          final mode =
              index + 1 < parts.length ? int.tryParse(parts[index + 1]) : null;
          index += mode == 2 ? 5 : (mode == 5 ? 3 : 2);
        } else {
          index++;
        }
      }
      if (lastReset >= 0) {
        _sgr.clear();
        if (lastReset < parts.length - 1) _sgr.write(sequence);
      } else {
        _sgr.write(sequence);
      }
      _sgrOpenCache = null;
      return;
    }

    final osc = _oscPayload(sequence);
    if (osc == null || !osc.startsWith('8;')) return;
    final separator = osc.indexOf(';', 2);
    if (separator < 0) return;
    final uri = osc.substring(separator + 1);
    _hyperlink = uri.isEmpty ? null : sequence;
  }

  /// Rewrites the open SGR sequences as what they add up to.
  ///
  /// Otherwise only a full reset drops any, so in text that ends its colours
  /// with `ESC[39m` they pile up. Callers ask for this because it changes the
  /// bytes of [sgrOpenSequence], though not what they mean.
  ///
  /// With [keepEnds], codes that end a style stay, one for each: inside another
  /// style, `ESC[39m` ends the colour of that one too. A reset before other
  /// codes, as in `ESC[0;31m`, stays for the same reason.
  void dropEndedStyles({bool keepEnds = false}) {
    if (_sgr.isEmpty) return;
    _replaceSgr(
      _formatSgr(_activeSgr(keepEnds: keepEnds), keepEnds: keepEnds),
    );
  }

  /// Drops ended SGR styles at the end of a line without clearing hyperlinks.
  ///
  /// Clears SGR when no style stays open. Otherwise replaces SGR only when
  /// keeping end codes makes the sequence shorter.
  void compactLineEnd() {
    if (_sgr.isEmpty) return;
    if (_activeSgr(keepEnds: false).isEmpty) {
      _replaceSgr('');
      return;
    }
    final compacted = _formatSgr(_activeSgr(keepEnds: true), keepEnds: true);
    if (compacted.length < sgrOpenSequence.length) _replaceSgr(compacted);
  }

  void _replaceSgr(String value) {
    _sgr.clear();
    if (value.isNotEmpty) _sgr.write(value);
    _sgrOpenCache = null;
  }

  Map<int, String> _activeSgr({required bool keepEnds}) {
    final active = <int, String>{}; // Values by what they set.
    void setOff(int key, String value) {
      active.remove(key);
      if (keepEnds) active[key] = value;
    }

    for (final match in _sgrPattern.allMatches(sgrOpenSequence)) {
      final parts = match[1]!.split(';');
      for (var i = 0; i < parts.length;) {
        final code = int.tryParse(parts[i].split(':').first) ?? 0;
        var end = i + 1;
        if ((code == 38 || code == 48 || code == 58) &&
            !parts[i].contains(':')) {
          // As a number: scripts also write it as 38;05;196.
          final mode = end < parts.length ? int.tryParse(parts[end]) : null;
          end = i + (mode == 2 ? 5 : (mode == 5 ? 3 : 2));
          // Without all its operands it sets nothing, and would take the next
          // code for one.
          if (end > parts.length || (mode != 2 && mode != 5)) {
            i = end;
            continue;
          }
        }
        final value = parts.sublist(i, end).join(';');
        i = end;
        if (keepEnds && _isUnfinishedColor(value)) continue;
        switch (code) {
          case 0:
            active.clear();
            if (keepEnds) active[0] = '0';
          case 22:
            active
              ..remove(1)
              ..remove(2);
            setOff(22, value);
          case 23 || 24 || 25 || 27 || 28 || 29:
            // 23 ends the font of code 20 too.
            if (keepEnds && code == 23) active.remove(20);
            setOff(code - 20, value);
          case 39 || 49 || 59:
            setOff(code - 1, value);
          case 55:
            setOff(53, value);
          case >= 30 && <= 37 || >= 90 && <= 97:
            active[38] = value;
          case >= 40 && <= 47 || >= 100 && <= 107:
            active[48] = value;
          case 6:
            active[5] = value;
          case 21:
            active[4] = value;
          default:
            // A font or frame code can undo another one, so it moves behind
            // those that came after it.
            if (_isFontOrFrame(code) &&
                active.keys
                    .skipWhile((other) => other != code)
                    .skip(1)
                    .any(_isFontOrFrame)) {
              active.remove(code);
            }
            active[code] = value;
        }
      }
    }
    return active;
  }

  String _formatSgr(Map<int, String> active, {required bool keepEnds}) {
    if (active.isEmpty) return '';
    final joined = active.values.join(';');
    // tmux ignores a sequence with more than 63 characters or 23 numbers.
    final isTooLong = joined.length > 63 || joined.split(';').length > 23;
    if (keepEnds || isTooLong) {
      // One sequence each. Alone, a reset would clear this state when it is
      // read again.
      final reset = active.length > 1 ? active.remove(0) : null;
      final codes = active.values.join('m\x1b[');
      return '\x1b[${reset == null ? '' : '$reset;'}${codes}m';
    }
    return '\x1b[${joined}m';
  }

  /// What ends the open state: a reset when styles are open, and the end of
  /// the hyperlink when one is open.
  String get closeSequence =>
      '${_sgr.length == 0 ? '' : '\x1b[0m'}${_hyperlink == null ? '' : _osc8Close}';

  /// The SGR sequence that turns the open styles on again.
  String get sgrOpenSequence => _sgrOpenCache ??= _sgr.toString();

  /// The OSC 8 sequence that reopens the hyperlink, or empty when none is open.
  String get hyperlinkOpenSequence => _hyperlink ?? '';

  /// What reopens the open state: the hyperlink first, then the styles.
  String get openSequence => '$hyperlinkOpenSequence$sgrOpenSequence';
}

/// Whether [code] is one of the rare SGR codes for fonts, frames and the like.
bool _isFontOrFrame(int code) =>
    code >= 10 && code <= 20 ||
    code == 26 ||
    code >= 50 && code <= 52 ||
    code == 54 ||
    code >= 60 && code <= 89;

/// Whether [value] is a colour with colons that lacks operands, as `38:5`. It
/// sets nothing.
bool _isUnfinishedColor(String value) {
  final parts = value.split(':');
  return const ['38', '48', '58'].contains(parts.first) &&
      parts.length > 1 &&
      parts.length < (int.tryParse(parts[1]) == 2 ? 5 : 3);
}

final _sgrPattern = RegExp('\x1b\\[([0-9;:]*)m');

/// Whether [sequence] is SGR. A private marker (`<`, `=`, `>` or `?`) makes it
/// something else, such as the keyboard mode `ESC[>4;2m`.
bool _isSgr(String sequence) {
  if (!sequence.startsWith('\x1b[') || !sequence.endsWith('m')) return false;
  final first = sequence.codeUnitAt(2);
  return first < 0x3c || first > 0x3f;
}

/// Whether [sequence] is only the start of an ESC O or character set sequence.
/// It takes no cells, but it is not a control that can be copied: it would
/// swallow what comes next.
bool _isUnfinished(String sequence) {
  final last = sequence.codeUnitAt(sequence.length - 1);
  return (last >= 0x20 && last <= 0x2f) || sequence == '\x1bO';
}

String? _oscPayload(String sequence) {
  if (!sequence.startsWith('\x1b]')) return null;
  if (sequence.endsWith('\x07')) {
    return sequence.substring(2, sequence.length - 1);
  }
  if (sequence.endsWith('\x1b\\')) {
    return sequence.substring(2, sequence.length - 2);
  }
  return null;
}

/// The end of what a terminal does not draw of the escape sequence at [start]
/// in the row [input]: all of a whole one, what there is of an unfinished one,
/// and a broken one up to the character that breaks it off.
int undrawnEscapeEnd(String input, int start) {
  final end = _escapeSequenceEnd(input, start);
  if (end == null) return input.length;
  if (end > start) return end;
  var index = start + 1;
  if (input.startsWith('[', index)) {
    do {
      index++;
    } while (input.codeUnitAt(index) >= 0x20 && input.codeUnitAt(index) < 0x40);
  }
  return index;
}

/// What one pass over a text knows about its OSC and DCS strings: once a scan
/// found no end for one, a later one has none either. Without this, each start
/// would scan to the end of the text again.
final class _UnendedStrings {
  bool osc = false;
  bool dcs = false;
}

/// The end of the escape sequence at [start], null when [input] ends before
/// the sequence does, or [start] when a character that cannot be part of it
/// (a control character, another ESC, or non-ASCII text) breaks it off.
///
/// ESC O and character set sequences such as ESC ( B end before a missing last
/// character. Pass the same [unended] to every call of a pass from left to
/// right.
int? _escapeSequenceEnd(String input, int start, [_UnendedStrings? unended]) {
  if (start + 1 >= input.length) return null;
  final introducer = input.codeUnitAt(start + 1);
  if (introducer == 0x5b) {
    for (var index = start + 2; index < input.length; index++) {
      final code = input.codeUnitAt(index);
      if (code >= 0x40 && code <= 0x7e) return index + 1;
      if (code < 0x20 || code > 0x7e) return start;
    }
    return null;
  }
  if (introducer == 0x5d || introducer == 0x50) {
    final isOsc = introducer == 0x5d;
    if (unended != null && (isOsc ? unended.osc : unended.dcs)) return null;
    for (var index = start + 2; index < input.length; index++) {
      // BEL ends an OSC string. Only ST ends a DCS string.
      if (isOsc && input.codeUnitAt(index) == 0x07) {
        return index + 1;
      }
      if (input.codeUnitAt(index) == 0x1b &&
          index + 1 < input.length &&
          input.codeUnitAt(index + 1) == 0x5c) {
        return index + 2;
      }
    }
    // Without BEL and ST, no DCS string ends either.
    unended?.dcs = true;
    if (isOsc) unended?.osc = true;
    return null;
  }
  if (introducer < 0x20 || introducer > 0x7e) return start;
  if (introducer == 0x4f) {
    if (start + 2 >= input.length) return start + 2;
    final code = input.codeUnitAt(start + 2);
    return code < 0x20 || code > 0x7e ? start + 2 : start + 3;
  }
  // Intermediate characters, as in ESC ( B, come before the last one.
  var index = start + 1;
  while (index < input.length &&
      input.codeUnitAt(index) >= 0x20 &&
      input.codeUnitAt(index) <= 0x2f) {
    index++;
  }
  if (index >= input.length) return index;
  final last = input.codeUnitAt(index);
  return last < 0x20 || last > 0x7e ? index : index + 1;
}
