import 'cmd.dart';
import 'msg.dart';
import 'view.dart';

/// The state of a program, and the three functions that run it: [init],
/// [update] and [view].
///
/// Keep the state in `final` fields and return a new model from [update]. A
/// component such as `ListModel` is a [Model] too: keep it in a field, pass it
/// the messages it needs, and put the content of its view into yours.
///
/// ```dart
/// final class CounterModel extends Model {
///   CounterModel([this.count = 0]);
///   final int count;
///
///   @override
///   (Model, Cmd?) update(Msg msg) => switch (msg) {
///         KeyPressMsg(key: 'up') => (CounterModel(count + 1), null),
///         KeyPressMsg(key: 'q' || 'ctrl+c') => (this, quit),
///         _ => (this, null),
///       };
///
///   @override
///   View view() => newView('Count: $count');
/// }
///
/// void main() => Program().run(CounterModel());
/// ```
///
/// Inspired by [Bubble Tea](https://github.com/charmbracelet/bubbletea).
abstract class Model {
  /// Returns a command to run at the start, or null for none, which is the
  /// default.
  ///
  /// It is called once for each run, before the first [view]. A component
  /// inside another model is not started for you: return its `init()` from
  /// yours, with `batch` when there are several.
  Cmd? init() => null;

  /// Returns the model after [msg], and a command to run or null.
  ///
  /// Return `(this, null)` for a message that changes nothing. It must be fast,
  /// because keys wait while it runs: put slow work into a [Cmd]. An error
  /// thrown here ends the program, and `Program.run` throws it after the
  /// terminal is restored.
  (Model, Cmd?) update(Msg msg);

  /// Returns what to show for the current state.
  ///
  /// It is called after each group of messages, and once before the first
  /// message, so it must work without a window size. It should only read the
  /// state: calls are not one for each message.
  View view();
}

/// A [Model] that ends with a value, such as a prompt or a form.
///
/// ```dart
/// final class AgeModel extends Model implements OutcomeModel<int> {
///   AgeModel([this.outcome]);
///   @override
///   final int? outcome;
///
///   @override
///   (Model, Cmd?) update(Msg msg) => switch (msg) {
///         KeyPressMsg(key: 'enter') => (AgeModel(36), null),
///         KeyPressMsg(key: 'esc') => (this, quit),
///         _ => (this, null),
///       };
///
///   @override
///   View view() => newView('Press enter for 36.');
/// }
///
/// Future<void> main() async {
///   final age = await Program().runForResult(AgeModel());
/// }
/// ```
///
/// Run it with `Program.runForResult`, or open it in a `ModalModel`. Each
/// checks [outcome] after every message.
abstract class OutcomeModel<T> implements Model {
  /// The result, or null while there is none yet.
  ///
  /// As soon as it is not null the program ends, and `Program.runForResult`
  /// returns it. To cancel under `Program.runForResult`, leave it null and
  /// return the `quit` command (embeddable models such as `Form` and
  /// `DialogModel` provide their own `run` method instead).
  T? get outcome;
}
