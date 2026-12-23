import 'dart:convert';

import 'key_buffer_parser.dart';
import 'kitty_keyboard.dart';
import 'msg.dart';

/// Decodes terminal input bytes into [Msg]s. A sequence that is cut short
/// stays in the decoder until the rest of it arrives.
final class TerminalInputDecoder {
  final List<int> _buffer = <int>[];
  int _bufferStart = 0;
  int? _csiScanIndex;
  int? _oscScanIndex;
  int? _dcsScanIndex;
  // Pasted bytes accumulate RAW: terminals send UTF-8, so mapping each byte
  // to a char code (Latin-1) mangles multi-byte text — the paste content is
  // decoded as UTF-8 once, at the end marker.
  final List<int> _pasteBytes = <int>[];
  bool _inPaste = false;

  /// How many bytes were still undecoded after each message that the last
  /// [feed] or [takeLoneEscapeIfStillPending] returned.
  final List<int> heldAfter = <int>[];

  /// How many bytes are undecoded now. The text of a paste is not counted.
  int get heldLength => _buffer.length - _bufferStart;

  /// Adds [data] and returns the messages that it completes. Incomplete
  /// sequences stay buffered for the next call; complete unrecognized ones
  /// are dropped.
  List<Msg> feed(List<int> data) {
    _buffer.addAll(data);
    final out = <Msg>[];
    heldAfter.clear();

    while (true) {
      // Each round decodes at most one sequence.
      while (heldAfter.length < out.length) {
        heldAfter.add(heldLength);
      }
      if (_inPaste) {
        final endMatch = _matchesPrefix(_buffer, _bufferStart, _pasteEnd);
        if (endMatch == _PrefixMatch.partial) break;
        if (endMatch == _PrefixMatch.full) {
          _consume(_pasteEnd.length);
          out.add(
            PasteMsg(utf8.decode(_pasteBytes, allowMalformed: true)),
          );
          out.add(PasteEndMsg());
          _pasteBytes.clear();
          _inPaste = false;
          continue;
        }

        if (_bufferStart == _buffer.length) break;
        _pasteBytes.add(_buffer[_bufferStart++]);
        continue;
      }

      if (_startsWithTwoEscapes) {
        final altKey = _tryParseAltKey();
        if (altKey == null) break;
        out.add(altKey);
        continue;
      }

      final pasteStartMatch =
          _matchesPrefix(_buffer, _bufferStart, _pasteStart);
      if (pasteStartMatch == _PrefixMatch.partial) break;
      if (pasteStartMatch == _PrefixMatch.full) {
        _consume(_pasteStart.length);
        _inPaste = true;
        out.add(PasteStartMsg());
        continue;
      }

      final focusInMatch = _matchesPrefix(_buffer, _bufferStart, _focusIn);
      if (focusInMatch == _PrefixMatch.partial) break;
      if (focusInMatch == _PrefixMatch.full) {
        _consume(_focusIn.length);
        out.add(FocusMsg());
        continue;
      }

      final focusOutMatch = _matchesPrefix(_buffer, _bufferStart, _focusOut);
      if (focusOutMatch == _PrefixMatch.partial) break;
      if (focusOutMatch == _PrefixMatch.full) {
        _consume(_focusOut.length);
        out.add(BlurMsg());
        continue;
      }

      final osc = _tryParseOsc(_buffer, _bufferStart, _oscScanIndex);
      if (osc is _ParseState && osc.kind == 1) {
        _oscScanIndex = osc.scanIndex;
        break;
      }
      if (osc case _ParsedMessages(:final consumed, :final msgs)) {
        _oscScanIndex = null;
        _consume(consumed);
        out.addAll(msgs);
        continue;
      }

      final dcs = _tryParseDcs(_buffer, _bufferStart, _dcsScanIndex);
      if (dcs is _ParseState && dcs.kind == 1) {
        _dcsScanIndex = dcs.scanIndex;
        break;
      }
      if (dcs case _ParsedMessages(:final consumed, :final msgs)) {
        _dcsScanIndex = null;
        _consume(consumed);
        out.addAll(msgs);
        continue;
      }

      final csi = _tryParseCsi(_buffer, _bufferStart, _csiScanIndex);
      if (csi is _ParseState && csi.kind == 1) {
        _csiScanIndex = csi.scanIndex;
        break;
      }
      if (csi case _ParsedMessages(:final consumed, :final msgs)) {
        _csiScanIndex = null;
        _consume(consumed);
        out.addAll(msgs);
        continue;
      }

      final parsedKey = parseKeyFromBufferAt(_buffer, _bufferStart);
      if (parsedKey != null) {
        _bufferStart += parsedKey.consumed;
        out.add(KeyPressMsg(parsedKey.key));
        continue;
      }

      break;
    }

    _compactBuffer();
    return out;
  }

  bool get _startsWithTwoEscapes =>
      _buffer.length - _bufferStart >= 2 &&
      _buffer[_bufferStart] == 0x1b &&
      _buffer[_bufferStart + 1] == 0x1b;

  /// Reads the first of two `ESC` bytes.
  ///
  /// Some terminals send Alt+Up as `ESC ESC [ A`, so a key sequence after the
  /// first `ESC` gives that key with Alt. Before anything else, such as a
  /// reply of the terminal, the first `ESC` was the Escape key, and what
  /// follows stays in the buffer. Null while it can still become a key.
  Msg? _tryParseAltKey() {
    final next = _bufferStart + 1;
    final length = _buffer.length - next;
    if (length < 2) return null;
    TeaKey? key;
    var consumed = 0;
    switch (_buffer[next + 1]) {
      case 0x5b: // CSI
        if (length < 3) return null;
        // A parameter that starts with < = > or ? is never a key's.
        final first = _buffer[next + 2];
        if (first >= 0x3c && first <= 0x3f) break;
        final csi = _tryParseCsi(_buffer, next, _csiScanIndex);
        if (csi is _ParseState) {
          _csiScanIndex = csi.scanIndex;
          return null;
        }
        _csiScanIndex = null;
        if (csi
            case _ParsedMessages(
              consumed: final count,
              msgs: [KeyPressMsg(:final keyEvent)]
            )) {
          key = keyEvent;
          consumed = count;
        }
      case 0x4f: // SS3
        final parsed = parseKeyFromBufferAt(_buffer, next);
        if (parsed == null) return null;
        key = parsed.key;
        consumed = parsed.consumed;
    }
    if (key == null ||
        key.code == KeyCode.unknown ||
        key.modifiers.contains(KeyMod.alt)) {
      _consume(1);
      return KeyPressMsg(const TeaKey(code: KeyCode.escape));
    }
    _consume(1 + consumed);
    return KeyPressMsg(TeaKey(
      code: key.code,
      text: key.text,
      modifiers: {...key.modifiers, KeyMod.alt},
      codePoint: key.codePoint,
      baseCode: key.baseCode,
      shiftedCode: key.shiftedCode,
      associatedText: key.associatedText,
      isRepeat: key.isRepeat,
    ));
  }

  /// Whether the decoder is holding an `ESC` byte that might be either a lone
  /// Escape key or the start of a sequence (e.g. arrow keys) not yet read.
  /// A second `ESC`, and an unfinished sequence that it starts, can follow.
  ///
  /// Callers schedule a short timer after input; if no further bytes arrive,
  /// they call [takeLoneEscapeIfStillPending] to emit [KeyPressMsg] for Escape
  /// without breaking split `ESC [` sequences across stdin chunks. Always
  /// false during a bracketed paste.
  bool get hasPendingLoneEscape =>
      !_inPaste &&
      (_startsWithTwoEscapes ||
          (_buffer.length - _bufferStart == 1 &&
              _buffer[_bufferStart] == 0x1b));

  /// If [hasPendingLoneEscape] is still true, consume the byte and return a
  /// [KeyPressMsg] for Escape; otherwise returns an empty list. Two `ESC`
  /// bytes and nothing more are two key presses. An unfinished sequence after
  /// the first `ESC` stays.
  List<Msg> takeLoneEscapeIfStillPending() {
    heldAfter.clear();
    if (!hasPendingLoneEscape) return const <Msg>[];
    final count = heldLength == 2 ? 2 : 1;
    for (var i = 1; i <= count; i++) {
      heldAfter.add(heldLength - i);
    }
    _consume(count);
    _compactBuffer();
    return <Msg>[
      for (var i = 0; i < count; i++)
        KeyPressMsg(const TeaKey(code: KeyCode.escape)),
    ];
  }

  void _consume(int count) {
    _bufferStart += count;
  }

  void _compactBuffer() {
    if (_bufferStart == 0) return;
    if (_bufferStart == _buffer.length) {
      _buffer.clear();
      _bufferStart = 0;
      _csiScanIndex = null;
      _oscScanIndex = null;
      _dcsScanIndex = null;
      return;
    }
    // Keep a small unread tail in place; periodic compaction avoids the
    // quadratic front-shifting cost while preserving bounded retained input.
    if (_bufferStart < 4096 && _bufferStart * 2 < _buffer.length) return;
    _buffer.removeRange(0, _bufferStart);
    _bufferStart = 0;
    _csiScanIndex = null;
    _oscScanIndex = null;
    _dcsScanIndex = null;
  }
}

const List<int> _pasteStart = <int>[0x1b, 0x5b, 0x32, 0x30, 0x30, 0x7e];
const List<int> _pasteEnd = <int>[0x1b, 0x5b, 0x32, 0x30, 0x31, 0x7e];
const List<int> _focusIn = <int>[0x1b, 0x5b, 0x49];
const List<int> _focusOut = <int>[0x1b, 0x5b, 0x4f];

sealed class _ParseResult {
  const _ParseResult();
}

final class _ParseState extends _ParseResult {
  const _ParseState._(this.kind, [this.scanIndex]);
  final int kind;
  final int? scanIndex;

  static const _ParseState none = _ParseState._(0);
  static _ParseState partialAt(int scanIndex) => _ParseState._(1, scanIndex);
}

final class _ParsedMessages extends _ParseResult {
  const _ParsedMessages({
    required this.consumed,
    required this.msgs,
  });

  final int consumed;
  final List<Msg> msgs;
}

enum _PrefixMatch {
  none,
  partial,
  full,
}

_PrefixMatch _matchesPrefix(List<int> buffer, int offset, List<int> seq) {
  final available = buffer.length - offset;
  final len = available < seq.length ? available : seq.length;
  for (var i = 0; i < len; i++) {
    if (buffer[offset + i] != seq[i]) return _PrefixMatch.none;
  }
  if (available < seq.length) return _PrefixMatch.partial;
  return _PrefixMatch.full;
}

_ParseResult _tryParseCsi(List<int> buffer, int offset, int? scanIndex) {
  final length = buffer.length - offset;
  if (length < 2) return _ParseState.none;
  if (buffer[offset] != 0x1b || buffer[offset + 1] != 0x5b) {
    return _ParseState.none;
  }

  var i = scanIndex == null ? 2 : scanIndex - offset;
  if (i < 2 || i > length) i = 2;
  while (i < length) {
    final b = buffer[offset + i];
    if (b >= 0x40 && b <= 0x7e) {
      final seq = String.fromCharCodes(
        buffer.sublist(offset + 2, offset + i + 1),
      );
      final msgs = _decodeCsi(seq);
      return _ParsedMessages(consumed: i + 1, msgs: msgs);
    }
    i++;
  }
  return _ParseState.partialAt(offset + i);
}

List<Msg> _decodeCsi(String seq) {
  if (seq.endsWith('R')) {
    final body = seq.substring(0, seq.length - 1);
    final parts = body.split(';');
    if (parts.length == 2) {
      final row = int.tryParse(parts[0]);
      final col = int.tryParse(parts[1]);
      if (row != null && col != null) {
        return [
          CursorPositionMsg(
            x: col > 0 ? col - 1 : 0,
            y: row > 0 ? row - 1 : 0,
          ),
        ];
      }
    }
  }

  if (seq.endsWith('\$y')) {
    final body = seq.substring(0, seq.length - 2).replaceFirst('?', '');
    final parts = body.split(';');
    if (parts.length == 2) {
      final mode = int.tryParse(parts[0]);
      final value = int.tryParse(parts[1]);
      if (mode != null && value != null) {
        return [ModeReportMsg(mode: mode, value: value)];
      }
    }
    return const <Msg>[];
  }

  if (seq.startsWith('>') && seq.endsWith('c')) {
    return [TerminalVersionMsg(seq.substring(1, seq.length - 1))];
  }

  if (seq.startsWith('<') && (seq.endsWith('M') || seq.endsWith('m'))) {
    final release = seq.endsWith('m');
    final body = seq.substring(1, seq.length - 1);
    final parts = body.split(';');
    if (parts.length == 3) {
      final cb = int.tryParse(parts[0]);
      final cx = int.tryParse(parts[1]);
      final cy = int.tryParse(parts[2]);
      if (cb != null && cx != null && cy != null) {
        final mouse = Mouse(
          x: cx > 0 ? cx - 1 : 0,
          y: cy > 0 ? cy - 1 : 0,
          button: _mouseButtonFromCb(cb),
          modifiers: _mouseModifiersFromCb(cb),
        );
        if ((cb & 64) != 0) {
          return [MouseWheelMsg(mouse)];
        }
        if ((cb & 32) != 0 && !release) {
          return [MouseMotionMsg(mouse)];
        }
        if (release) {
          return [MouseReleaseMsg(mouse)];
        }
        return [MouseClickMsg(mouse)];
      }
    }
  }

  final keyboard = decodeKittyKeyboard(seq);
  if (keyboard != null) return keyboard;

  return const <Msg>[];
}

_ParseResult _tryParseOsc(List<int> buffer, int offset, int? scanIndex) {
  final length = buffer.length - offset;
  if (length < 2) return _ParseState.none;
  if (buffer[offset] != 0x1b || buffer[offset + 1] != 0x5d) {
    return _ParseState.none;
  }

  var i = scanIndex == null ? 2 : scanIndex - offset;
  if (i < 2 || i > length) i = 2;
  while (i < length) {
    final b = buffer[offset + i];
    if (b == 0x07) {
      final seq = String.fromCharCodes(buffer.sublist(offset + 2, offset + i));
      return _ParsedMessages(consumed: i + 1, msgs: _decodeOsc(seq));
    }
    if (b == 0x1b) {
      if (i + 1 >= length) {
        return _ParseState.partialAt(offset + i);
      }
      if (buffer[offset + i + 1] == 0x5c) {
        final seq =
            String.fromCharCodes(buffer.sublist(offset + 2, offset + i));
        return _ParsedMessages(consumed: i + 2, msgs: _decodeOsc(seq));
      }
    }
    i++;
  }
  return _ParseState.partialAt(offset + i);
}

_ParseResult _tryParseDcs(List<int> buffer, int offset, int? scanIndex) {
  final length = buffer.length - offset;
  if (length < 2) return _ParseState.none;
  if (buffer[offset] != 0x1b || buffer[offset + 1] != 0x50) {
    return _ParseState.none;
  }

  var i = scanIndex == null ? 2 : scanIndex - offset;
  if (i < 2 || i > length) i = 2;
  while (i < length) {
    final b = buffer[offset + i];
    if (b == 0x1b) {
      if (i + 1 >= length) {
        return _ParseState.partialAt(offset + i);
      }
      if (buffer[offset + i + 1] == 0x5c) {
        final seq =
            String.fromCharCodes(buffer.sublist(offset + 2, offset + i));
        return _ParsedMessages(consumed: i + 2, msgs: _decodeDcs(seq));
      }
    }
    i++;
  }
  return _ParseState.partialAt(offset + i);
}

List<Msg> _decodeDcs(String seq) {
  final marker = seq.indexOf('+r');
  if (marker == -1) return const <Msg>[];
  var payload = seq.substring(marker + 2);
  if (payload.startsWith(';')) {
    payload = payload.substring(1);
  }
  if (payload.isEmpty) return const <Msg>[];

  final eq = payload.indexOf('=');
  if (eq == -1) {
    final name = _decodeHexAscii(payload);
    return [CapabilityMsg(name ?? payload)];
  }

  final nameHex = payload.substring(0, eq);
  final valueHex = payload.substring(eq + 1);
  final name = _decodeHexAscii(nameHex) ?? nameHex;
  final value = _decodeHexAscii(valueHex) ?? valueHex;
  return [CapabilityMsg('$name=$value')];
}

List<Msg> _decodeOsc(String seq) {
  if (seq.startsWith('10;')) {
    final rgb = _parseOscRgb(seq.substring(3));
    if (rgb != null) return [ForegroundColorMsg(rgb)];
    return const <Msg>[];
  }
  if (seq.startsWith('11;')) {
    final rgb = _parseOscRgb(seq.substring(3));
    if (rgb != null) return [BackgroundColorMsg(rgb)];
    return const <Msg>[];
  }
  if (seq.startsWith('12;')) {
    final rgb = _parseOscRgb(seq.substring(3));
    if (rgb != null) return [CursorColorMsg(rgb)];
    return const <Msg>[];
  }

  if (seq.startsWith('52;')) {
    final parts = seq.split(';');
    if (parts.length >= 3) {
      final selection = parts[1];
      final data = parts.sublist(2).join(';');
      final content = _decodeClipboardPayload(data);
      if (content != null) {
        return [
          ClipboardMsg(
            content: content,
            selection: selection == 'p' ? 1 : 0,
          ),
        ];
      }
    }
  }

  return const <Msg>[];
}

String? _decodeHexAscii(String text) {
  if (text.isEmpty || text.length.isOdd) return null;
  final bytes = <int>[];
  for (var i = 0; i < text.length; i += 2) {
    final part = text.substring(i, i + 2);
    final value = int.tryParse(part, radix: 16);
    if (value == null) return null;
    bytes.add(value);
  }
  return utf8.decode(bytes, allowMalformed: true);
}

int? _parseOscRgb(String text) {
  final body = text.startsWith('rgb:') ? text.substring(4) : text;
  final parts = body.split('/');
  if (parts.length != 3) return null;
  final r = int.tryParse(parts[0], radix: 16);
  final g = int.tryParse(parts[1], radix: 16);
  final b = int.tryParse(parts[2], radix: 16);
  if (r == null || g == null || b == null) return null;
  final rr = parts[0].length > 2 ? (r >> (4 * (parts[0].length - 2))) : r;
  final gg = parts[1].length > 2 ? (g >> (4 * (parts[1].length - 2))) : g;
  final bb = parts[2].length > 2 ? (b >> (4 * (parts[2].length - 2))) : b;
  return ((rr & 0xff) << 16) | ((gg & 0xff) << 8) | (bb & 0xff);
}

String? _decodeClipboardPayload(String data) {
  if (data == '?') return null;
  try {
    final decoded = base64Decode(data);
    return utf8.decode(decoded, allowMalformed: true);
  } catch (_) {
    return null;
  }
}

Set<KeyMod> _mouseModifiersFromCb(int cb) {
  final mods = <KeyMod>{};
  if ((cb & 4) != 0) mods.add(KeyMod.shift);
  if ((cb & 8) != 0) mods.add(KeyMod.alt);
  if ((cb & 16) != 0) mods.add(KeyMod.ctrl);
  return mods;
}

MouseButton _mouseButtonFromCb(int cb) {
  final value = cb & 0x3;
  if ((cb & 64) != 0) {
    return switch (value) {
      0 => MouseButton.wheelUp,
      1 => MouseButton.wheelDown,
      2 => MouseButton.wheelLeft,
      _ => MouseButton.wheelRight,
    };
  }
  if ((cb & 128) != 0) {
    return switch (value) {
      0 => MouseButton.backward,
      1 => MouseButton.forward,
      2 => MouseButton.button10,
      _ => MouseButton.button11,
    };
  }
  return switch (value) {
    0 => MouseButton.left,
    1 => MouseButton.middle,
    2 => MouseButton.right,
    _ => MouseButton.none,
  };
}
