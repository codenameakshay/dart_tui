/// Terminal user interfaces for Dart, in the style of
/// [Bubble Tea](https://github.com/charmbracelet/bubbletea): from one question
/// in a script to an app that fills the screen.
///
/// **One question.** [promptInput], [promptSelect], [promptConfirm] and
/// [promptMultiSelect] ask and return the answer. [spin] shows that a [Future]
/// is running. In a pipe or in CI they use plain lines instead of a view, see
/// [withPlainMode].
///
/// ```dart
/// final name = await promptInput('Project name?');
/// if (name == null) return; // Esc
/// ```
///
/// **Several questions.** A [Form] has pages of [Field]s, with validation.
///
/// **An app.** Write a [Model] with `init`, `update` and `view`, and run it
/// with a [Program]. `update` gets each [Msg], such as a [KeyPressMsg], and
/// returns the next model and a [Cmd] for work that takes time.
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
/// Future<void> main() async {
///   await Program(options: [withAltScreen()]).run(CounterModel());
/// }
/// ```
///
/// **The parts of an app.** Components are models too: [ListModel],
/// [TableModel], [TextInputModel], [ViewportModel], [ModalModel] and more.
/// [Style] colours and frames text, [CellLayout] divides the screen, and
/// [Theme] gives styled components matching styles.
///
/// Command-line tools with a logger and commands start at
/// `package:dart_tui/cli.dart`, and tests at `package:dart_tui/testing.dart`.
library;

export 'src/core.dart';
export 'src/bubbles.dart';
export 'src/bubbles/style.dart';
export 'src/forms.dart';
export 'src/gum.dart';
export 'src/layout.dart';
export 'src/log.dart' hide openLogFile;
export 'src/markdown.dart';
