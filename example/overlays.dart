// Overlays: a modal dialog, a custom modal and toasts over a file list.
// Keys: d delete (dialog) · n new file (text input in a modal) · q quit
// Run: dart run example/overlays.dart

import 'package:dart_tui/dart_tui.dart';

Future<void> main() async {
  await Program(options: [withAltScreen(), withMouseCellMotion()])
      .run(FilesModel());
}

final class FilesModel extends Model {
  FilesModel({
    this.files = const [
      'README.md',
      'pubspec.yaml',
      'lib/main.dart',
      'lib/日本語.dart',
      'test/main_test.dart',
      'CHANGELOG.md',
    ],
    this.cursor = 0,
    ModalModel? modal,
    ToastModel? toasts,
  })  : modal = modal ?? ModalModel(),
        toasts = toasts ?? ToastModel(alignVertical: AlignVertical.bottom);

  final List<String> files;
  final int cursor;
  final ModalModel modal;
  final ToastModel toasts;

  FilesModel copyWith({
    List<String>? files,
    int? cursor,
    ModalModel? modal,
    ToastModel? toasts,
  }) =>
      FilesModel(
        files: files ?? this.files,
        cursor: cursor ?? this.cursor,
        modal: modal ?? this.modal,
        toasts: toasts ?? this.toasts,
      );

  @override
  (Model, Cmd?) update(Msg msg) {
    // Both overlays see every message. What the modal captures stops here.
    final (nextModal, modalCmd) = modal.update(msg);
    final (nextToasts, _) = toasts.update(msg);
    final next = copyWith(modal: nextModal, toasts: nextToasts);
    if (modal.captures(msg)) return (next, modalCmd);
    final (model, cmd) = next._handle(msg);
    return (model, batch([modalCmd, cmd]));
  }

  (FilesModel, Cmd?) _handle(Msg msg) {
    switch (msg) {
      case KeyPressMsg(key: 'q' || 'ctrl+c'):
        return (this, quit);
      case KeyPressMsg(key: 'down' || 'j') when cursor < files.length - 1:
        return (copyWith(cursor: cursor + 1), null);
      case KeyPressMsg(key: 'up' || 'k') when cursor > 0:
        return (copyWith(cursor: cursor - 1), null);

      case KeyPressMsg(key: 'd') when files.isNotEmpty:
        final target = files[cursor];
        final (opened, cmd) = modal.open(
          DialogModel.confirm('Delete $target?', title: 'Delete file'),
          id: ('delete', target),
        );
        return (copyWith(modal: opened), cmd);
      case ModalClosedMsg(id: ('delete', final String name), value: true):
        final index = files.indexOf(name);
        if (index < 0) return (this, null);
        final left = [...files]..removeAt(index);
        final nextCursor = index < cursor ? cursor - 1 : cursor;
        return copyWith(
          files: left,
          cursor: nextCursor.clamp(0, left.isEmpty ? 0 : left.length - 1),
        )._toast('Deleted $name', ToastLevel.success);

      // Any model fits in a modal. A Form closes it when it is submitted.
      case KeyPressMsg(key: 'n'):
        final (opened, cmd) = modal.open(
          Form([
            Group([
              Field.input(
                key: 'name',
                title: 'File name',
                validate: (v) => v.isEmpty ? 'Enter a name' : null,
              ),
            ]),
          ]),
          id: 'new',
          title: 'New file',
          width: 56,
        );
        return (copyWith(modal: opened), cmd);
      case ModalClosedMsg(id: 'new', value: final FormValues values):
        final name = values.toMap()['name']! as String;
        if (files.contains(name)) {
          return _toast('$name is already there', ToastLevel.error);
        }
        return copyWith(files: [...files, name], cursor: files.length)
            ._toast('Created $name', ToastLevel.success);

      case ModalClosedMsg():
        return _toast('Nothing changed', ToastLevel.info);
    }
    return (this, null);
  }

  (FilesModel, Cmd?) _toast(String text, ToastLevel level) {
    final (shown, cmd) = toasts.show(text, level: level);
    return (copyWith(toasts: shown), cmd);
  }

  @override
  View view() {
    const accent = Style(foregroundRgb: RgbColor(203, 166, 247), isBold: true);
    const green = Style(foregroundRgb: RgbColor(166, 227, 161));
    const muted = Style(foregroundRgb: RgbColor(147, 153, 178));
    final rows = [
      '${accent.render('Files')}  ${muted.render('${files.length} items')}',
      '',
      if (files.isEmpty) muted.render('  No files. Press n to add one.'),
      for (final (i, name) in files.indexed)
        '${i == cursor ? accent.render('› $name') : '  $name'}'
            '  ${green.render('+${name.length * 3}')}',
      '',
      muted.render('↑/↓ move · d delete · n new file · q quit'),
    ];
    return toasts.over(modal.over(newView(rows.join('\n'))));
  }
}
