import 'dart:io';

import 'view.dart';

/// Owns terminal modes shared by the terminal renderers. Updates write an
/// escape sequence only when a mode changes; [reset] restores all modes.
final class TerminalModeState {
  /// Creates the state, with the modes that every view starts from. A view's
  /// own settings are combined with these defaults.
  TerminalModeState({
    required bool defaultAltScreen,
    required bool defaultHideCursor,
    MouseMode defaultMouseMode = MouseMode.none,
    bool defaultReportFocus = false,
    this.takesInput = true,
  })  : _defaultAltScreen = defaultAltScreen,
        _defaultHideCursor = defaultHideCursor,
        _defaultMouseMode = defaultMouseMode,
        _defaultReportFocus = defaultReportFocus;

  /// Whether the program reads the terminal's input. If not, the mouse, focus
  /// and paste reports stay off.
  final bool takesInput;

  final bool _defaultAltScreen;
  final bool _defaultHideCursor;
  final MouseMode _defaultMouseMode;
  final bool _defaultReportFocus;

  /// Whether the alternate screen is on, as last written to the output.
  bool get altScreenEnabled => _altScreenEnabled;

  bool _altScreenEnabled = false;
  bool _cursorHidden = false;
  bool _focusReportingEnabled = false;
  bool _bracketedPasteEnabled = false;
  MouseMode _mouseMode = MouseMode.none;

  /// Whether [view] uses the alternate screen: its own setting, or the default.
  bool effectiveAltScreen(View view) => view.altScreen || _defaultAltScreen;

  /// Applies the modes of [view] and writes only the ones that change. Returns
  /// whether the alternate screen changed, which means the screen buffer has
  /// changed too.
  bool apply(IOSink output, View view) {
    final screenChanged = _setAltScreen(
      output,
      effectiveAltScreen(view),
    );

    final wantsHiddenCursor = view.cursor == null && _defaultHideCursor;
    _setCursorHidden(output, wantsHiddenCursor);

    if (!takesInput) return screenChanged;

    final wantsFocus = view.reportFocus || _defaultReportFocus;
    if (wantsFocus != _focusReportingEnabled) {
      output.write(wantsFocus ? '\x1b[?1004h' : '\x1b[?1004l');
      _focusReportingEnabled = wantsFocus;
    }

    final wantsBracketedPaste = !view.disableBracketedPasteMode;
    if (wantsBracketedPaste != _bracketedPasteEnabled) {
      output.write(wantsBracketedPaste ? '\x1b[?2004h' : '\x1b[?2004l');
      _bracketedPasteEnabled = wantsBracketedPaste;
    }

    final effectiveMouseMode = view.mouseMode.index >= _defaultMouseMode.index
        ? view.mouseMode
        : _defaultMouseMode;
    if (effectiveMouseMode != _mouseMode) {
      output.write('\x1b[?1000l\x1b[?1002l\x1b[?1003l\x1b[?1006l');
      switch (effectiveMouseMode) {
        case MouseMode.none:
          break;
        case MouseMode.cellMotion:
          output.write('\x1b[?1002h\x1b[?1006h');
        case MouseMode.allMotion:
          output.write('\x1b[?1003h\x1b[?1006h');
      }
      _mouseMode = effectiveMouseMode;
    }

    return screenChanged;
  }

  /// Turns the alternate screen on or off. Returns true when it changed.
  bool setAltScreen(IOSink output, bool enabled) =>
      _setAltScreen(output, enabled);

  /// Shows or hides the cursor. Returns true when it changed.
  bool setCursorVisibility(IOSink output, bool visible) =>
      _setCursorHidden(output, !visible);

  /// Restores the terminal: shows the cursor, leaves the alternate screen if
  /// it is on, and turns off mouse, focus and bracketed-paste reporting.
  void reset(IOSink output) {
    output.write('\x1b[?25h');
    if (_altScreenEnabled) {
      output.write('\x1b[?1049l');
    }
    output.write('\x1b[?1000l\x1b[?1002l\x1b[?1003l\x1b[?1006l');
    output.write('\x1b[?1004l');
    output.write('\x1b[?2004l');
    _cursorHidden = false;
    _altScreenEnabled = false;
    _focusReportingEnabled = false;
    _bracketedPasteEnabled = false;
    _mouseMode = MouseMode.none;
  }

  bool _setAltScreen(IOSink output, bool enabled) {
    if (enabled == _altScreenEnabled) return false;
    output.write(enabled ? '\x1b[?1049h' : '\x1b[?1049l');
    _altScreenEnabled = enabled;
    return true;
  }

  bool _setCursorHidden(IOSink output, bool hidden) {
    if (hidden == _cursorHidden) return false;
    output.write(hidden ? '\x1b[?25l' : '\x1b[?25h');
    _cursorHidden = hidden;
    return true;
  }
}
