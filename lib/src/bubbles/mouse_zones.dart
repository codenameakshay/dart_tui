import 'dart:math' as math;

import '../ansi_state.dart';
import '../view.dart';

// A zone uses the OSC 8 hyperlink slot, because everything that cuts or moves
// styled text already keeps that slot right per cell: it is closed at every
// edge and opened again on the next line. Private escape sequences are not.
//
//   open  ESC ]8;<link params>;<scheme><id>;<link target> ESC \
//   end   ESC ]8;;<scheme>end ESC \
//
// The end has a target too. With a plain link end, a cut after the zone would
// not close a link that is around both.
//
// The random part keeps a link in text the app only shows (a web page, a log
// line) from posing as one of its zones.
final _scheme = 'dart-tui-zone-'
    '${math.Random.secure().nextInt(1 << 32).toRadixString(36)}:';

// Groups: link params, 'end', id, link target.
final _markRe = RegExp('\x1b\\]8;([^;\x07\x1b]*);$_scheme'
    '(?:(end)|([0-9a-f.]*)(?:;([^\x07\x1b]*))?)(?:\x07|\x1b\\\\)');

const _linkStart = '\x1b]8;';
const _linkEnd = '\x1b]8;;\x1b\\';
final _zoneEnd = '$_linkStart;${_scheme}end\x1b\\';

String _openZone(String id, {String params = '', String? link}) =>
    '$_linkStart$params;$_scheme$id${link == null ? '' : ';$link'}\x1b\\';

// Hex code units: any text, also a control character or half an emoji, comes
// back the same and cannot end the sequence.
String _encodeId(String id) =>
    id.codeUnits.map((unit) => unit.toRadixString(16)).join('.');

String _decodeId(String code) => code.isEmpty
    ? ''
    : String.fromCharCodes(
        code.split('.').map((unit) => int.parse(unit, radix: 16)));

/// The parameters and the target of an OSC 8 sequence, or null for any other
/// sequence. An empty target ends the link.
({String params, String uri})? _parseLink(AnsiToken token) {
  final sequence = token.value;
  if (!token.isControl || !sequence.startsWith(_linkStart)) return null;
  final end = sequence.length - (sequence.endsWith('\x07') ? 1 : 2);
  final separator = sequence.indexOf(';', _linkStart.length);
  if (separator < 0 || separator >= end) return null;
  // A link that never ended, and swallowed the next sequence.
  if (sequence.substring(0, end).contains('\x1b', 1)) return null;
  return (
    params: sequence.substring(_linkStart.length, separator),
    uri: sequence.substring(separator + 1, end),
  );
}

/// The tokens of [text] that are safe next to a mark: an escape sequence that
/// is cut off would swallow what comes after it, so it loses its ESC.
Iterable<AnsiToken> _tokens(String text) => tokenizeAnsi(text)
    .where((token) => token.value != '\x1b' && token.value != '\x1bO');

/// Marks [text] as the mouse zone [id], so that [MouseZones.at] finds it
/// wherever it ends up on the screen.
///
/// The mark has no width, and stays on its text through `Style.render`,
/// `truncate`, word wrap, `joinHorizontal`, `CellLayout` and a scrolled
/// `ViewportModel`. The zone is the cells of [text], which can have several
/// lines and styling of its own: mark a rendered button to make its padding
/// clickable too.
///
/// [id] can be any string, such as a file name. Several texts can share one. A
/// zone inside a zone wins over the outer one.
///
/// Always show a marked frame through [MouseZones], which takes the marks out
/// again. A terminal shows no trace of a mark that is left in, but takes its
/// text for a link. Plain mode and `TuiTester.screen` drop the marks too.
///
/// **Hyperlinks.** A link inside a zone always keeps working, so put it there:
/// `markZone('docs', style.withHyperlink(url).render('Docs'))`. A link around
/// a zone also stays, unless its line is taken apart after that: on a `Canvas`,
/// or by a word wrap or a cut inside the link, it can end at the zone.
String markZone(String id, String text) {
  if (text.isEmpty) return text;
  final code = _encodeId(id);
  final open = _openZone(code);
  if (!text.contains('\x1b')) {
    return '$open${text.replaceAll('\n', '$_zoneEnd\n$open')}$_zoneEnd';
  }

  final out = StringBuffer();
  // The link that is open in [text]. Every mark on it has to carry it.
  ({String params, String uri})? link;
  String mark(String code) =>
      _openZone(code, params: link?.params ?? '', link: link?.uri);

  for (final (i, line) in text.split('\n').indexed) {
    if (i > 0) out.write('\n');
    var zone = code;
    out.write(mark(zone));
    void write(String part) {
      for (final token in _tokens(part)) {
        if (_parseLink(token) case final found?) {
          link = found.uri.isEmpty ? null : found;
          out.write(mark(zone));
        } else {
          out.write(token.value);
        }
      }
    }

    var from = 0;
    for (final inner in _markRe.allMatches(line)) {
      write(line.substring(from, inner.start));
      from = inner.end;
      zone = inner[3] ?? code;
      out.write(inner[4] == null ? mark(zone) : inner[0]);
    }
    write(line.substring(from));
    out.write(_zoneEnd);
  }
  return out.toString();
}

/// A finished frame with the zones of [markZone]: it shows the frame without
/// the marks, and knows which zone is where.
///
/// This is the one place that takes the marks out. Use it last, on the whole
/// screen. Show its [view], and ask the same screen where a click was, as with
/// `CellLayout.rects`:
///
/// ```dart
/// MouseZones get screen => MouseZones(
///       CellLayout.column([
///         CellLayout((w, h) => rows()),
///         CellLayout((w, h) => markZone('save', ' Save ')),
///       ]).render(width, height),
///     );
///
/// @override
/// View view() => screen.view();
///
/// @override
/// (Model, Cmd?) update(Msg msg) {
///   if (msg case MouseClickMsg(:final mouse)) {
///     switch (screen.at(mouse.x, mouse.y)) {
///       case 'save':
///         return (this, save);
///     }
///   }
///   return (this, null);
/// }
/// ```
///
/// Zones are read cell by cell from what is really on the screen. So a part
/// that is clipped, scrolled away or painted over is not in its zone.
///
/// A mouse event counts from the top left of the terminal, so this needs a
/// program that draws there: one on the alternate screen. A frame without
/// marks costs one text search and is not copied.
final class MouseZones {
  /// The zones of [frame], a frame drawn with the marks of [markZone]. Without
  /// marks, [content] is [frame] and there are no zones.
  factory MouseZones(String frame) {
    if (!frame.contains(_scheme)) return MouseZones._(frame, const {});
    final out = StringBuffer();
    final rows = <int, List<({int start, int end, String id})>>{};
    var link = ''; // The hyperlink that is open in [out], '' for none.
    void setLink(String next) {
      if (next != link) out.write(next.isEmpty ? _linkEnd : next);
      link = next;
    }

    for (final (y, line) in frame.split('\n').indexed) {
      if (y > 0) out.write('\n');
      var x = 0;
      String? zone;
      var around = ''; // The link the zone is in.

      void text(String part) {
        if (part.isEmpty) return;
        for (final token in _tokens(part)) {
          if (_parseLink(token) case final found?) {
            setLink(found.uri.isEmpty ? '' : token.value);
            zone = null;
            continue;
          }
          if (token.value.contains(_scheme)) continue; // A mangled mark.
          out.write(token.value);
          if (token.width == 0) continue;
          final end = x + token.width;
          if (zone case final id?) {
            final spans = rows[y] ??= [];
            final last = spans.lastOrNull;
            if (last != null && last.end == x && last.id == id) {
              spans.last = (start: last.start, end: end, id: id);
            } else {
              spans.add((start: x, end: end, id: id));
            }
          }
          x = end;
        }
      }

      // Own marks first: a broken escape before one must not swallow it.
      var from = 0;
      for (final mark in _markRe.allMatches(line)) {
        text(line.substring(from, mark.start));
        from = mark.end;
        if (mark[2] != null) {
          if (zone != null) setLink(around);
          zone = null;
          continue;
        }
        if (zone == null) around = link;
        zone = _decodeId(mark[3]!);
        final inner = mark[4];
        setLink(inner == null ? around : '$_linkStart${mark[1]};$inner\x1b\\');
      }
      text(line.substring(from));
    }
    return MouseZones._(out.toString(), rows);
  }

  const MouseZones._(this.content, this._rows);

  /// The frame without the marks. Hyperlinks and styling stay.
  final String content;

  final Map<int, List<({int start, int end, String id})>> _rows;

  /// A new [View] of [content], for `Model.view`. Set what else it needs on
  /// it, such as a cursor.
  View view() => newView(content);

  /// The id of the zone at column [x], row [y] of the frame, both from 0 as in
  /// a `Mouse` event, or null when there is none.
  String? at(int x, int y) {
    final spans = _rows[y] ?? const <({int start, int end, String id})>[];
    for (final span in spans) {
      if (x >= span.start && x < span.end) return span.id;
    }
    return null;
  }
}
