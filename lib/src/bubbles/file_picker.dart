import 'dart:io';

import 'package:path/path.dart' as p;

import '../cmd.dart';
import '../model.dart';
import '../msg.dart';
import '../view.dart';
import 'first_visible.dart';

/// Internal message: directory listing loaded.
final class _DirLoadedMsg extends Msg {
  _DirLoadedMsg(this.loadState, this.loadToken, this.entries, this.error);
  final _FilePickerLoadState loadState;
  final Object loadToken;
  final List<FileSystemEntity> entries;
  final String? error;
}

final class _FilePickerLoadState {
  Object? latestToken;
}

/// Filesystem browser bubble.
///
/// On [init], loads the entries of [currentDir]. Navigation keys change the
/// directory or set [selected] to the chosen file path.
///
/// ```dart
/// var picker = FilePickerModel(
///   currentDir: '/tmp',
///   allowedExtensions: ['.dart'],
/// );
/// final load = picker.init(); // run this command
/// picker = picker.update(msg).$1 as FilePickerModel;
/// ```
final class FilePickerModel extends Model {
  /// Creates a picker of [currentDir] that starts in the loading state. Call
  /// [init] and run its command, or nothing is loaded. The defaults are 15
  /// rows, hidden files not shown, and no extension filter.
  FilePickerModel({
    required this.currentDir,
    this.entries = const [],
    int cursor = 0,
    int scrollOffset = 0,
    int height = 15,
    this.showHidden = false,
    this.allowedExtensions = const [],
    this.selected,
    this.loading = true,
    this.error,
  })  : cursor = cursor.clamp(0, entries.isEmpty ? 0 : entries.length - 1),
        scrollOffset = firstVisibleRow(
          offset: scrollOffset,
          cursor: cursor.clamp(0, entries.isEmpty ? 0 : entries.length - 1),
          height: height < 1 ? 1 : height,
          count: entries.length,
        ),
        height = height < 1 ? 1 : height,
        _loadState = _FilePickerLoadState();

  FilePickerModel._withLoadState({
    required this.currentDir,
    required this.entries,
    required int cursor,
    required int scrollOffset,
    required int height,
    required this.showHidden,
    required this.allowedExtensions,
    required this.selected,
    required this.loading,
    required this.error,
    required _FilePickerLoadState loadState,
  })  : cursor = cursor.clamp(0, entries.isEmpty ? 0 : entries.length - 1),
        scrollOffset = firstVisibleRow(
          offset: scrollOffset,
          cursor: cursor.clamp(0, entries.isEmpty ? 0 : entries.length - 1),
          height: height < 1 ? 1 : height,
          count: entries.length,
        ),
        height = height < 1 ? 1 : height,
        _loadState = loadState;

  /// The directory shown. [init] reads its entries.
  final String currentDir;

  /// The entries of [currentDir]. Directories come first. Within each group the
  /// entries sort by name in code-unit order, so uppercase names come before
  /// lowercase. The list is empty until a load completes.
  final List<FileSystemEntity> entries;

  /// The 0-based index of the selected entry. The constructor clamps it to the
  /// entries.
  final int cursor;

  /// The 0-based index of the first entry shown. The constructor moves it as
  /// far as needed to show the entry at [cursor] and to fill [height], and
  /// counts a negative value as 0.
  final int scrollOffset;

  /// Maximum number of entry rows shown, at least 1. The path, the rules and
  /// the footer are drawn outside these rows.
  final int height;

  /// Whether names that start with a dot are listed. The h key toggles it and
  /// reloads the directory.
  final bool showHidden;

  /// The extensions that files must have to be listed, such as `.dart`, in
  /// small letters or capitals. Directories are always listed. An empty list
  /// lists every file.
  final List<String> allowedExtensions;

  /// The path of the file that was last chosen with enter or right, or null.
  /// Moving the cursor does not clear it.
  final String? selected;

  /// Whether a directory is being read. Keys are ignored while this is true. It
  /// starts as true, until [init] has loaded the directory.
  final bool loading;

  /// Why the last load failed, such as `Directory does not exist`, or null when
  /// it did not fail.
  final String? error;
  final _FilePickerLoadState _loadState;

  /// Returns a copy with the given fields changed. A parameter that is left
  /// out, or null, keeps the current value. To set [selected] or [error] to
  /// null, use [clearSelected] or [clearError]. Changing [currentDir],
  /// [showHidden] or [allowedExtensions] makes a load that is in progress land
  /// unused, so call init again to load.
  FilePickerModel copyWith({
    String? currentDir,
    List<FileSystemEntity>? entries,
    int? cursor,
    int? scrollOffset,
    int? height,
    bool? showHidden,
    List<String>? allowedExtensions,
    String? selected,
    bool clearSelected = false,
    bool? loading,
    String? error,
    bool clearError = false,
  }) =>
      FilePickerModel._withLoadState(
        currentDir: currentDir ?? this.currentDir,
        entries: entries ?? this.entries,
        cursor: cursor ?? this.cursor,
        scrollOffset: scrollOffset ?? this.scrollOffset,
        height: height ?? this.height,
        showHidden: showHidden ?? this.showHidden,
        allowedExtensions: allowedExtensions ?? this.allowedExtensions,
        selected: clearSelected ? null : (selected ?? this.selected),
        loading: loading ?? this.loading,
        error: clearError ? null : (error ?? this.error),
        loadState: currentDir != null && currentDir != this.currentDir ||
                showHidden != null && showHidden != this.showHidden ||
                (allowedExtensions != null &&
                    !_sameStrings(allowedExtensions, this.allowedExtensions))
            ? _FilePickerLoadState()
            : _loadState,
      );

  static bool _sameStrings(List<String> a, List<String> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static Future<({List<FileSystemEntity> entries, String? error})> _loadDir(
    String dir,
    bool showHidden,
    List<String> allowedExtensions,
  ) async {
    try {
      final d = Directory(dir);
      if (!await d.exists()) {
        throw FileSystemException('Directory does not exist', dir);
      }
      final allowed = {for (final e in allowedExtensions) e.toLowerCase()};
      final all = (await d.list().toList()).where((e) {
        final name = p.basename(e.path);
        if (!showHidden && name.startsWith('.')) return false;
        if (e is File && allowedExtensions.isNotEmpty) {
          final ext = p.extension(e.path).toLowerCase();
          return allowed.contains(ext);
        }
        return true;
      }).toList()
        ..sort((a, b) {
          final aIsDir = a is Directory ? 0 : 1;
          final bIsDir = b is Directory ? 0 : 1;
          if (aIsDir != bIsDir) return aIsDir - bIsDir;
          return p.basename(a.path).compareTo(p.basename(b.path));
        });
      return (entries: all, error: null);
    } on FileSystemException catch (error) {
      return (entries: <FileSystemEntity>[], error: error.message);
    }
  }

  /// Returns the command that reads [currentDir]. Its result comes back as a
  /// message that [update] applies. A later call to init replaces this load,
  /// and the older result is ignored.
  @override
  Cmd? init() {
    final loadToken = Object();
    _loadState.latestToken = loadToken;
    return () async {
      final result = await _loadDir(currentDir, showHidden, allowedExtensions);
      return _DirLoadedMsg(_loadState, loadToken, result.entries, result.error);
    };
  }

  FilePickerModel _moveCursor(int delta) {
    final newCursor =
        (cursor.clamp(0, entries.isEmpty ? 0 : entries.length - 1) + delta)
            .clamp(0, entries.isEmpty ? 0 : entries.length - 1);
    var newOffset = scrollOffset;
    if (newCursor < newOffset) newOffset = newCursor;
    if (newCursor >= newOffset + height) newOffset = newCursor - height + 1;
    return copyWith(cursor: newCursor, scrollOffset: newOffset);
  }

  /// Applies a finished load, and moves with the keys: up/k and down/j move the
  /// cursor. enter or right opens a directory, which starts its load and
  /// returns that command, or selects a file, which returns no command.
  /// backspace or left goes to the parent directory, and does nothing at the
  /// root. h toggles hidden files and reloads, returning the command. Keys are
  /// ignored while loading. Other messages come back unchanged. Returns a
  /// FilePickerModel as Model, so cast it.
  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case _DirLoadedMsg(
          :final loadState,
          :final loadToken,
          :final entries,
          :final error
        ):
        if (!identical(loadState, _loadState) ||
            !identical(loadToken, _loadState.latestToken)) {
          return (this, null);
        }
        return (
          copyWith(
              entries: entries,
              cursor: 0,
              scrollOffset: 0,
              loading: false,
              error: error,
              clearError: error == null),
          null
        );

      case KeyReleaseMsg():
        return (this, null);
      case KeyMsg():
        // Entries still belong to the previous directory until the load lands.
        if (loading) return (this, null);
        switch (msg.key) {
          case 'up':
          case 'k':
            return (_moveCursor(-1), null);

          case 'down':
          case 'j':
            return (_moveCursor(1), null);

          case 'enter':
          case 'right':
            if (entries.isEmpty) return (this, null);
            final entry = entries[cursor.clamp(0, entries.length - 1)];
            if (entry is Directory) {
              final next = copyWith(
                currentDir: entry.path,
                loading: true,
              );
              return (next, next.init());
            } else {
              return (copyWith(selected: entry.path), null);
            }

          case 'backspace':
          case 'left':
            final parent = p.dirname(currentDir);
            if (parent == currentDir) return (this, null); // at root
            final next = copyWith(
              currentDir: parent,
              loading: true,
            );
            return (next, next.init());

          case 'h':
            final next = copyWith(showHidden: !showHidden, loading: true);
            return (next, next.init());

          default:
            return (this, null);
        }

      default:
        return (this, null);
    }
  }

  /// Draws the directory path, a rule, the visible entries with `>` on the
  /// cursor row, a rule and a footer. While loading it draws `Loading...`
  /// instead of the entries and footer; after a failed load it draws the error
  /// instead. An empty directory draws `(empty)`.
  @override
  View view() {
    final b = StringBuffer();
    b.writeln(currentDir);
    b.writeln('─' * 40);

    if (loading) {
      b.write('Loading...');
      return newView(b.toString());
    }

    if (error != null) {
      b.write('Unable to load directory: $error');
      return newView(b.toString());
    }

    if (entries.isEmpty) {
      b.writeln('(empty)');
    } else {
      final end = (scrollOffset + height).clamp(0, entries.length);
      for (var i = scrollOffset; i < end; i++) {
        final entry = entries[i];
        final name = p.basename(entry.path);
        final tag = entry is Directory ? '[dir] ' : '[file]';
        final pointer = i == cursor ? '>' : ' ';
        b.write('$pointer $tag $name');
        if (i < end - 1) b.writeln();
      }
    }

    b.writeln();
    b.writeln('─' * 40);
    b.write('↑↓ navigate · Enter open · ← parent');
    return newView(b.toString());
  }
}
