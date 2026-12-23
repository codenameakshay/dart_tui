import 'dart:io';

import 'package:dart_tui/dart_tui.dart';
import 'package:test/test.dart';

/// Helper: create a [KeyPressMsg] for a special key.
KeyPressMsg _special(KeyCode code) => KeyPressMsg(TeaKey(code: code));

void main() {
  group('FilePickerModel', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('file_picker_test_');
      File('${tempDir.path}/file_a.txt').createSync();
      File('${tempDir.path}/file_b.dart').createSync();
      Directory('${tempDir.path}/subdir').createSync();
    });

    tearDown(() {
      tempDir.deleteSync(recursive: true);
    });

    test('init loads directory entries', () async {
      final picker = FilePickerModel(currentDir: tempDir.path);
      final cmd = picker.init();
      expect(cmd, isNotNull);
      final msg = await cmd!();
      expect(msg, isNotNull);
      // Apply the loaded message
      final (next, _) = picker.update(msg!);
      final nextPicker = next as FilePickerModel;
      expect(nextPicker.entries, isNotEmpty);
      expect(nextPicker.loading, isFalse);
    });

    test('filters by extension', () async {
      final picker = FilePickerModel(
        currentDir: tempDir.path,
        allowedExtensions: ['.dart'],
      );
      final cmd = picker.init();
      final msg = await cmd!();
      final (next, _) = picker.update(msg!);
      final nextPicker = next as FilePickerModel;
      // Should only contain .dart files and directories
      for (final entry in nextPicker.entries) {
        if (entry is File) {
          expect(entry.path, endsWith('.dart'));
        }
      }
    });

    test('navigates up to parent', () async {
      final picker = FilePickerModel(currentDir: tempDir.path);
      // First load
      final cmd = picker.init()!;
      final loadMsg = await cmd();
      final (loaded, _) = picker.update(loadMsg!);

      // Navigate to parent using backspace key
      final (afterBack, _) =
          (loaded as FilePickerModel).update(_special(KeyCode.backspace));
      expect((afterBack as FilePickerModel).currentDir,
          isNot(equals(tempDir.path)));
    });

    test('out-of-range cursor is safely clamped when opening entries', () {
      final picker = FilePickerModel(
        currentDir: tempDir.path,
        entries: [File('${tempDir.path}/file_a.txt')],
        cursor: 99,
        height: 0,
        loading: false,
      );
      expect(picker.cursor, 0);
      expect(() => picker.update(_special(KeyCode.enter)), returnsNormally);
      expect(picker.view().content, contains('file_a.txt'));
    });

    test('selected can be explicitly cleared', () {
      final picker = FilePickerModel(currentDir: tempDir.path, selected: 'x');
      expect(picker.copyWith(clearSelected: true).selected, isNull);
    });

    test('load failures are visible and distinct from empty directories',
        () async {
      final picker = FilePickerModel(currentDir: '${tempDir.path}/missing');
      final msg = await picker.init()!();
      final (next, _) = picker.update(msg!);
      final loaded = next as FilePickerModel;
      expect(loaded.entries, isEmpty);
      expect(loaded.error, isNotNull);
      expect(loaded.view().content, contains('Unable to load directory'));
      expect(loaded.view().content, isNot(contains('(empty)')));
    });
  });

  test('allowedExtensions in capitals match, on both sides', () async {
    final dir = Directory.systemTemp.createTempSync('file_picker_caps');
    addTearDown(() => dir.deleteSync(recursive: true));
    for (final name in ['a.png', 'b.PNG', 'c.txt']) {
      File('${dir.path}/$name').writeAsStringSync('');
    }
    final picker =
        FilePickerModel(currentDir: dir.path, allowedExtensions: ['.PnG']);
    final msg = await picker.init()!();
    final loaded = picker.update(msg!).$1 as FilePickerModel;
    expect(loaded.entries.map((e) => e.path.split(RegExp(r'[/\\]')).last),
        ['a.png', 'b.PNG']);
  });
}
