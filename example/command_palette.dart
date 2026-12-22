// A git client with a command palette: every action is in it, and the keys it
// shows come from the same KeyMap that handles them. The repository is made up.
// Keys: ctrl+k palette · 1/2/3 views · space stage · c commit · q quit
// Run: dart run example/command_palette.dart

import 'dart:math';

import 'package:dart_tui/dart_tui.dart';

Future<void> main() async {
  await Program(options: [withAltScreen(), withMouseCellMotion()])
      .run(GitModel());
}

enum GitAction {
  changes,
  history,
  branches,
  stage,
  stageAll,
  commit,
  push,
  branch,
  discard,
  diff,
}

/// Each shortcut is written once: here.
final class GitKeys implements KeyMap {
  const GitKeys();

  static const Map<GitAction, KeyBinding> actions = {
    GitAction.changes:
        KeyBinding(keys: ['1'], help: (key: '1', description: 'changes')),
    GitAction.history:
        KeyBinding(keys: ['2'], help: (key: '2', description: 'history')),
    GitAction.branches:
        KeyBinding(keys: ['3'], help: (key: '3', description: 'branches')),
    GitAction.stage:
        KeyBinding(keys: ['space'], help: (key: 'space', description: 'stage')),
    GitAction.commit:
        KeyBinding(keys: ['c'], help: (key: 'c', description: 'commit')),
    GitAction.push:
        KeyBinding(keys: ['p'], help: (key: 'p', description: 'push')),
    GitAction.diff:
        KeyBinding(keys: ['d'], help: (key: 'd', description: 'diff')),
  };
  static const quitKey =
      KeyBinding(keys: ['q', 'ctrl+c'], help: (key: 'q', description: 'quit'));

  @override
  List<KeyBinding> get bindings =>
      [CommandPaletteModel.openKey, ...actions.values, quitKey];
}

typedef Change = ({String path, String mark, bool staged});

final class GitModel extends Model {
  GitModel()
      : this._(
          tab: GitAction.changes,
          cursor: 0,
          showDiff: true,
          changes: const [
            (path: 'lib/main.dart', mark: 'M', staged: true),
            (path: 'lib/src/café.dart', mark: 'A', staged: false),
            (path: 'lib/src/theme.dart', mark: 'M', staged: false),
            (path: 'test/theme_test.dart', mark: 'A', staged: false),
            (path: 'README.md', mark: 'M', staged: false),
          ],
          commits: const [
            'Add a light theme',
            'Fix the menu on small screens',
            'Read settings from a file',
            'First version',
          ],
          branches: const ['main', 'light-theme', 'faster-start'],
          unpushed: 1,
          recent: const [],
          modal: ModalModel(),
          toasts: ToastModel(alignVertical: AlignVertical.bottom),
        );

  GitModel._({
    required this.tab,
    required this.cursor,
    required this.showDiff,
    required this.changes,
    required this.commits,
    required this.branches,
    required this.unpushed,
    required this.recent,
    required this.modal,
    required this.toasts,
    this.size = (80, 24),
  });

  final GitAction tab;
  final int cursor;
  final bool showDiff;
  final List<Change> changes;
  final List<String> commits;
  final List<String> branches;
  final int unpushed;
  final List<PaletteCommand<GitAction>> recent;
  final ModalModel modal;
  final ToastModel toasts;
  final (int, int) size;

  GitModel copyWith({
    GitAction? tab,
    int? cursor,
    bool? showDiff,
    List<Change>? changes,
    List<String>? commits,
    List<String>? branches,
    int? unpushed,
    List<PaletteCommand<GitAction>>? recent,
    ModalModel? modal,
    ToastModel? toasts,
    (int, int)? size,
  }) =>
      GitModel._(
        tab: tab ?? this.tab,
        cursor: cursor ?? this.cursor,
        showDiff: showDiff ?? this.showDiff,
        changes: changes ?? this.changes,
        commits: commits ?? this.commits,
        branches: branches ?? this.branches,
        unpushed: unpushed ?? this.unpushed,
        recent: recent ?? this.recent,
        modal: modal ?? this.modal,
        toasts: toasts ?? this.toasts,
        size: size ?? this.size,
      );

  int get staged => changes.where((c) => c.staged).length;

  List<PaletteCommand<GitAction>> get commands {
    PaletteCommand<GitAction> command(
      GitAction action,
      String group,
      String title, {
      String description = '',
      List<String> keywords = const [],
      bool? enabled,
    }) =>
        PaletteCommand.forBinding(
          GitKeys.actions[action] ??
              const KeyBinding(keys: [], help: (key: '', description: '')),
          title: title,
          group: group,
          description: description,
          keywords: keywords,
          enabled: enabled,
          value: action,
        );

    return [
      command(GitAction.commit, 'Git', 'Commit staged files…',
          description: '$staged of ${changes.length} files are staged',
          keywords: ['save'],
          enabled: staged > 0),
      command(GitAction.stage, 'Git', 'Stage or unstage file',
          description: 'The file under the cursor',
          keywords: ['add'],
          enabled: tab == GitAction.changes && changes.isNotEmpty),
      command(GitAction.stageAll, 'Git', 'Stage all files',
          description: 'Everything goes in the next commit',
          keywords: ['add'],
          enabled: staged < changes.length),
      command(GitAction.push, 'Git', 'Push',
          description: '$unpushed commits to push',
          keywords: ['upload'],
          enabled: unpushed > 0),
      command(GitAction.branch, 'Git', 'Create branch…',
          description: 'Starts from ${branches.first}', keywords: ['new']),
      command(GitAction.discard, 'Git', 'Discard all changes…',
          description: 'Asks first',
          keywords: ['reset', 'revert'],
          enabled: changes.isNotEmpty),
      command(GitAction.changes, 'View', 'Show changes'),
      command(GitAction.history, 'View', 'Show commit history',
          keywords: ['log']),
      command(GitAction.branches, 'View', 'Show branches'),
      command(GitAction.diff, 'View', 'Toggle diff panel'),
      PaletteCommand.forBinding(GitKeys.quitKey,
          title: 'Quit', group: 'App', keywords: const ['exit'], cmd: quit),
    ];
  }

  @override
  (Model, Cmd?) update(Msg msg) {
    final (nextModal, modalCmd) = modal.update(msg);
    final (nextToasts, _) = toasts.update(msg);
    final next = copyWith(modal: nextModal, toasts: nextToasts);
    if (modal.captures(msg)) return (next, modalCmd);
    final (model, cmd) = next._handle(msg);
    return (model, batch([modalCmd, cmd]));
  }

  (GitModel, Cmd?) _handle(Msg msg) {
    switch (msg) {
      case WindowSizeMsg(:final width, :final height):
        return (copyWith(size: (width, height)), null);

      case KeyPressMsg() when CommandPaletteModel.openKey.matches(msg):
        return _open(
          CommandPaletteModel<GitAction>(
            commands: commands,
            suggested: recent,
            suggestedTitle: 'Recent',
            placeholder: 'What do you want to do?',
          ),
          id: 'palette',
        );
      case ModalClosedMsg(
          id: 'palette',
          value: final PaletteCommand<GitAction> command,
        ):
        final next = copyWith(recent: [
          command,
          ...recent.where((c) => c.title != command.title).take(2),
        ]);
        final action = command.value;
        return action == null ? (next, null) : next._perform(action);

      case ModalClosedMsg(id: 'commit', value: final FormValues values):
        final left = [...changes.where((c) => !c.staged)];
        return copyWith(
          changes: left,
          commits: [values.toMap()['text']! as String, ...commits],
          unpushed: unpushed + 1,
          tab: GitAction.history,
          cursor: 0,
        )._toast('Committed $staged files');
      case ModalClosedMsg(id: 'branch', value: final FormValues values):
        final name = values.toMap()['text']! as String;
        return copyWith(
          branches: [name, ...branches],
          tab: GitAction.branches,
          cursor: 0,
        )._toast('Now on $name');
      case ModalClosedMsg(id: 'discard', value: true):
        return copyWith(changes: const [], cursor: 0)
            ._toast('Discarded ${changes.length} changes', ToastLevel.warning);

      case KeyPressMsg() when GitKeys.quitKey.matches(msg):
        return (this, quit);
      case KeyPressMsg(key: 'up' || 'k'):
        return (copyWith(cursor: max(0, cursor - 1)), null);
      case KeyPressMsg(key: 'down' || 'j'):
        return (
          copyWith(cursor: max(0, min(_rows.length - 1, cursor + 1))),
          null
        );
      case KeyPressMsg():
        for (final command in commands) {
          final action = command.value;
          if (command.enabled &&
              action != null &&
              (GitKeys.actions[action]?.matches(msg) ?? false)) {
            return _perform(action);
          }
        }
    }
    return (this, null);
  }

  /// What a key and the palette both end up at.
  (GitModel, Cmd?) _perform(GitAction action) {
    switch (action) {
      case GitAction.changes || GitAction.history || GitAction.branches:
        return (copyWith(tab: action, cursor: 0), null);
      case GitAction.diff:
        return (copyWith(showDiff: !showDiff), null);
      case GitAction.stage:
        return (
          copyWith(changes: [
            for (final (i, c) in changes.indexed)
              (
                path: c.path,
                mark: c.mark,
                staged: i == cursor ? !c.staged : c.staged,
              ),
          ]),
          null,
        );
      case GitAction.stageAll:
        return copyWith(changes: [
          for (final c in changes) (path: c.path, mark: c.mark, staged: true),
        ])._toast('Staged ${changes.length} files');
      case GitAction.push:
        return copyWith(unpushed: 0)._toast('Pushed to origin');
      case GitAction.commit:
        return _open(_ask('Message'), id: 'commit', title: 'Commit');
      case GitAction.branch:
        return _open(_ask('Name'), id: 'branch', title: 'Create branch');
      case GitAction.discard:
        return _open(
          DialogModel.confirm(
            'This removes your changes to ${changes.length} files.',
            title: 'Discard all changes?',
            yes: 'Discard',
            no: 'Keep',
          ),
          id: 'discard',
        );
    }
  }

  static Form _ask(String title) => Form([
        Group([
          Field.input(
            key: 'text',
            title: title,
            validate: (v) => v.trim().isEmpty ? 'Type something' : null,
          ),
        ]),
      ]);

  (GitModel, Cmd?) _open(Model child, {required String id, String title = ''}) {
    final (opened, cmd) = modal.open(child, id: id, title: title);
    return (copyWith(modal: opened), cmd);
  }

  (GitModel, Cmd?) _toast(String text,
      [ToastLevel level = ToastLevel.success]) {
    final (shown, cmd) = toasts.show(text, level: level);
    return (copyWith(toasts: shown), cmd);
  }

  // ── View ───────────────────────────────────────────────────────────────────

  List<String> get _rows => switch (tab) {
        GitAction.history => [
            for (final (i, c) in commits.indexed)
              '${_yellow.render((0xa3f1c + i * 7919).toRadixString(16))}  $c',
          ],
        GitAction.branches => [
            for (final (i, b) in branches.indexed)
              i == 0 ? '${_green.render('●')} $b' : '  $b',
          ],
        _ => [
            for (final c in changes)
              '${c.staged ? _green.render('✓') : ' '} '
                  '${(c.mark == 'A' ? _green : _yellow).render(c.mark)} '
                  '${c.path}',
          ],
      };

  String _tabs(int width, int height) {
    String item(GitAction action, String label) =>
        action == tab ? _tab.render(' $label ') : _muted.render(' $label ');
    final ahead = unpushed > 0 ? _yellow.render('  ↑$unpushed') : '';
    return ' ${_accent.render(branches.first)}$ahead   '
        '${item(GitAction.changes, '1 Changes')} '
        '${item(GitAction.history, '2 History')} '
        '${item(GitAction.branches, '3 Branches')}';
  }

  String _list(int width, int height) => _panel(width, height, tab.name, [
        for (final (i, row) in _rows.indexed)
          '${i == cursor ? _accent.render('› ') : '  '}$row',
        if (_rows.isEmpty) _muted.render('  Nothing to commit'),
      ]);

  String _diff(int width, int height) => _panel(width, height, 'diff', [
        if (tab == GitAction.changes && changes.isNotEmpty) ...[
          _muted.render(changes[min(cursor, changes.length - 1)].path),
          '',
          '  final theme = Theme(',
          _red.render("-   name: 'dark',"),
          _green.render('+   name: settings.theme,'),
          _green.render('+   accent: settings.accent,'),
          '  );',
          '',
          '  void main() {',
          _red.render('-   run(App());'),
          _green.render('+   run(App(theme: theme));'),
          '  }',
        ] else if (tab == GitAction.history) ...[
          commits[cursor],
          '',
          '${2 + cursor} files changed  '
              '${_green.render('+${42 + cursor * 17}')} '
              '${_red.render('-${7 + cursor * 3}')}',
        ] else
          _muted.render('Nothing selected'),
      ]);

  static String _panel(int w, int h, String title, List<String> lines) => Style(
        border: Border.rounded,
        borderForeground: const RgbColor(88, 91, 112),
        borderTitle: ' $title ',
        padding: const EdgeInsets.symmetric(horizontal: 1),
        width: max(0, w - 2),
        height: max(0, h - 2),
      ).render(lines.take(max(0, h - 2)).join('\n'));

  String _help(int width, int height) => ' ${[
        // The tabs show 1, 2 and 3.
        for (final b in const GitKeys().bindings)
          if (int.tryParse(b.help.key) == null)
            '${_accent.render(b.help.key)} ${_muted.render(b.help.description)}',
      ].join('  ')}';

  @override
  View view() {
    final (width, height) = size;
    final screen = CellLayout.column([
      CellLayout(_tabs, size: const LayoutSize.fixed(1)),
      CellLayout.row(size: const LayoutSize.fill(), gap: 1, [
        CellLayout(_list, size: const LayoutSize.fill(weight: 4)),
        if (showDiff && width >= 60)
          CellLayout(_diff, size: const LayoutSize.fill(weight: 5)),
      ]),
      CellLayout(_help, size: const LayoutSize.fixed(1)),
    ]);
    return toasts.over(modal.over(newView(screen.render(width, height))));
  }
}

const _accent = Style(foregroundRgb: RgbColor(203, 166, 247), isBold: true);
const _tab = Style(
  foregroundRgb: RgbColor(30, 30, 46),
  backgroundRgb: RgbColor(203, 166, 247),
  isBold: true,
);
const _green = Style(foregroundRgb: RgbColor(166, 227, 161));
const _yellow = Style(foregroundRgb: RgbColor(249, 226, 175));
const _red = Style(foregroundRgb: RgbColor(243, 139, 168));
const _muted = Style(foregroundRgb: RgbColor(147, 153, 178));
