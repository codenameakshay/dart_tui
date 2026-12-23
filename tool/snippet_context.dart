// The names that documentation snippets use but do not declare: the reader's
// own models, texts and callbacks. See tool/check_snippets.dart.
//
// Give a name its real type, so that a wrong member is still found.
import 'dart:io';

import 'package:dart_tui/cli.dart';
import 'package:dart_tui/dart_tui.dart';

/// The class around a snippet that is a piece of a model.
abstract class App extends Model {
  ToastModel get toasts;

  App copyWith({
    ModalModel? modal,
    ToastModel? toasts,
    SplitPaneModel? split,
    ScrollbarModel? scrollbar,
    ViewportModel? text,
    CursorModel? cursor,
    ListModel? list,
    List<ListItem>? items,
  });

  (Model, Cmd?) perform(Action action);

  // The functions around statements and `case` clauses.
  Future<dynamic> onStatements(Msg msg);
  (Model, Cmd?) onCases(Msg msg);
}

/// The class around a snippet that is a piece of a command.
abstract class AppCommand extends CliCommand<int> {}

enum Action { save }

final class AppKeys implements KeyMap {
  const AppKeys();
  final save = const KeyBinding(
      keys: ['ctrl+s'], help: (key: 'ctrl+s', description: 'save'));

  @override
  List<KeyBinding> get bindings => [save];
}

/// The answer of a command of the reader's own.
final class LoadedMsg extends Msg {
  LoadedMsg(this.text);
  final String text;
}

// Models of the reader's own.
final class MyModel extends Model {
  MyModel({this.darkTheme = true});
  final bool darkTheme;

  @override
  (Model, Cmd?) update(Msg msg) => (this, null);
  @override
  View view() => newView('');
}

final class CounterModel extends MyModel {
  CounterModel({this.count = 0});
  final int count;
}

final class LoadingModel extends MyModel {}

final class PickerModel extends MyModel {}

final class SpinnerApp extends MyModel {}

final class MyPromptModel extends MyModel implements OutcomeModel<String> {
  @override
  String? get outcome => null;
}

// Their parts, and what `update` and `view` have at hand.
late Msg msg;
Cmd? cmd;
late TickMsg tickMsg;
late int width, height, termWidth, termHeight;
late ModalModel modal, next;
late ToastModel toasts;
late SplitPaneModel split;
late ScrollbarModel scrollbar;
late ViewportModel text;
late CursorModel cursor;
late ImageModel image;
late ListModel listModel;
late CellLayout layout;
late MouseZones screen;
late Theme theme;
const keys = AppKeys();

/// A [SelectListModel] in one snippet, a [CellLayout] panel in others.
final class ListPanel {
  List<String> get items => const [];
  int get cursor => 0;
  String call(int width, int height) => '';
}

/// A [SelectListModel] in one snippet, a panel in others.
late ListPanel list;

String header(int width, int height) => '';
String detail(int width, int height) => '';
String files(int width, int height) => '';
String preview(int width, int height) => '';

// Texts, styles and data.
const longText = '', content = '', body = '', source = '';
const leftPane = '', rightPane = '', topBlock = '', bottomBlock = '';
const animatedBanner = '', banner = '';
const style = Style(), leftPanel = Style(), rightPanel = Style();
const bannerStyle = Style(), rightAlign = Style(align: Align.right);
const target = 1.0;
const failed = false;
const items = <ListItem>[];
const groups = <Group>[];
const data = <List<String>>[];
late IOSink sink;
late Logger logger;

// Callbacks.
Future<String> fetch() async => '';
Future<String> fetchData() async => '';
Future<bool> exists(String code) async => true;
Future<bool> isTaken(String name) async => true;
Future<void> askLineByLine(Logger logger) async {}
(Model, Cmd?) openMenu() => (MyModel(), null);
void handleSelection(ListItem? item) {}
void handleSelections(List<MultiSelectItem> items) {}
String rows() => '';
Msg save() => quit();
List<Map<String, dynamic>> load() => [];

// The commands of the guide "Build a CLI with commands".
abstract class AddCommand extends AppCommand {
  factory AddCommand() => throw UnimplementedError();
}

final class NotesRunner extends CliRunner<int> {
  NotesRunner({super.logger, super.usageLineLength})
      : super('notes', 'Keep a short list of notes.');
}
