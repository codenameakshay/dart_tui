import 'input_decoder.dart';
import 'msg.dart';

/// Decodes terminal input one byte at a time and says which bytes each message
/// came from, so that the ones nobody handled can go to the next reader.
final class InputSplitter {
  final TerminalInputDecoder _decoder = TerminalInputDecoder();
  bool _inPaste = false;

  /// The bytes that do not make a whole message yet, such as the first half of
  /// a terminal's reply.
  final List<int> rest = [];

  /// The messages that [byte] completes, each with its bytes. When one
  /// sequence gives several messages, the first one has the bytes. A paste is
  /// one piece: its bytes, markers included, come with the [PasteMsg]. The
  /// bytes of a sequence that gives no message are dropped.
  List<(Msg, List<int>)> feed(int byte) {
    rest.add(byte);
    return _split(_decoder.feed([byte]));
  }

  /// See [TerminalInputDecoder.hasPendingLoneEscape].
  bool get hasPendingLoneEscape => _decoder.hasPendingLoneEscape;

  /// See [TerminalInputDecoder.takeLoneEscapeIfStillPending].
  List<(Msg, List<int>)> takeLoneEscape() =>
      _split(_decoder.takeLoneEscapeIfStillPending());

  List<(Msg, List<int>)> _split(List<Msg> msgs) {
    final entries = <(Msg, List<int>)>[];
    final total = rest.length;
    var start = 0;
    for (final (i, msg) in msgs.indexed) {
      if (msg is PasteStartMsg) {
        _inPaste = true;
        entries.add((msg, const []));
        continue;
      }
      if (msg is PasteMsg) _inPaste = false;
      final end = total - _decoder.heldAfter[i];
      entries.add((msg, rest.sublist(start, end)));
      start = end;
    }
    if (!_inPaste) start = total - _decoder.heldLength;
    rest.removeRange(0, start);
    return entries;
  }

  /// What the next reader should get when only [unhandled] messages and [rest]
  /// are left: keys and pastes. Replies of the terminal and mouse events were
  /// meant for this reader. The start of a reply is kept, because without it
  /// the rest would look like typed text.
  List<int> leftover(Iterable<(Msg, List<int>)> unhandled) => [
        for (final (msg, bytes) in unhandled)
          if (msg is KeyMsg || msg is PasteMsg) ...bytes,
        ...rest,
      ];
}
