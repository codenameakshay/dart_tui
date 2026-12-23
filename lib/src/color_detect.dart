import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'msg.dart';

/// Detects the [ColorProfile] of the terminal from environment variables.
///
/// [environment] defaults to [Platform.environment] and [isTerminal] to
/// whether stdout is a terminal (`stdout.hasTerminal`, plus `isatty` on Linux
/// and macOS). Passing both avoids reading the process environment and stdout;
/// the result then depends only on them and, by rule 7, on whether this is
/// Windows and its build number.
///
/// The rules, first match wins:
///
/// 1. `FORCE_COLOR` set to a value other than empty, `0` or `false` (trimmed,
///    case-insensitive) forces colour, even when output is not a terminal or
///    `TERM=dumb`: `2` gives at least [ColorProfile.ansi256], `3` gives
///    [ColorProfile.trueColor], and other values give at least
///    [ColorProfile.ansi]. Rules 5 to 7 can raise it further.
/// 2. `NO_COLOR` set to any non-empty value gives [ColorProfile.noColor]
///    (https://no-color.org).
/// 3. `CLICOLOR_FORCE` forces colour like `FORCE_COLOR`.
/// 4. Output that is not a terminal, or `TERM=dumb`, gives
///    [ColorProfile.noColor].
/// 5. `COLORTERM=truecolor` or `24bit`, a `TERM` ending in `direct` or
///    containing `alacritty`, `contour`, `foot`, `ghostty`, `kitty` or
///    `wezterm` (all case-insensitive), exact `TERM_PROGRAM` of `iTerm.app`,
///    `WezTerm`, `ghostty` or `vscode`, or a non-empty `WT_SESSION`, give
///    [ColorProfile.trueColor].
/// 6. A `TERM` ending in `256color` or starting with `tmux` or `screen`
///    (case-insensitive), or `TERM_PROGRAM=Apple_Terminal`, gives
///    [ColorProfile.ansi256].
/// 7. On Windows, when output is a terminal and both `TERM` and `COLORTERM`
///    are unset or empty (the Windows console), Windows build 14931 and up
///    gives [ColorProfile.trueColor] and build 10586 to 14930 gives
///    [ColorProfile.ansi256]. Git Bash and interactive SSH set `TERM`, so
///    there this rule does not apply.
/// 8. Anything else gives [ColorProfile.ansi].
///
/// Mirrors the env rules of charmbracelet/colorprofile `env.go`
/// (https://github.com/charmbracelet/colorprofile/blob/main/env.go), with
/// three differences: it adds `FORCE_COLOR` and `TERM_PROGRAM`, it trusts
/// `COLORTERM` inside tmux instead of running `tmux info`, and an unset
/// `TERM` is not treated as dumb (Windows terminals do not set it).
ColorProfile detectColorProfile({
  Map<String, String>? environment,
  bool? isTerminal,
}) =>
    detectColorProfileLazy(
      environment: environment,
      isTerminal: isTerminal == null ? stdoutIsTerminal : () => isTerminal,
    );

/// Internal: [detectColorProfile] taking an [isTerminal] callback, skipped
/// when `FORCE_COLOR`, `NO_COLOR` or `CLICOLOR_FORCE` decides without the
/// Windows console check.
ColorProfile detectColorProfileLazy({
  Map<String, String>? environment,
  required bool Function() isTerminal,
}) {
  final (system, version) = switch (Zone.current[colorSystemKey]) {
    final (String, String) system => system,
    _ => (Platform.operatingSystem, Platform.operatingSystemVersion),
  };
  return _detectColorProfile(
    system,
    version,
    environment ?? Platform.environment,
    isTerminal,
  );
}

/// Internal zone key: the `(system, version)` that [detectColorProfile] takes
/// instead of this machine's, for tests.
final Object colorSystemKey = Object();

/// Internal: [detectColorProfile] on [system], a [Platform.operatingSystem],
/// with [version], its [Platform.operatingSystemVersion].
ColorProfile colorProfileOn(
  String system,
  String version, {
  required Map<String, String> environment,
  required bool isTerminal,
}) =>
    _detectColorProfile(system, version, environment, () => isTerminal);

ColorProfile _detectColorProfile(
  String system,
  String version,
  Map<String, String> env,
  bool Function() isTerminal,
) {
  ColorProfile? console() {
    if (system != 'windows') return null;
    final profile = _windowsConsoleProfile(version);
    return profile != null && isTerminal() ? profile : null;
  }

  ColorProfile atLeast(ColorProfile forced) => forced == ColorProfile.trueColor
      ? forced
      : _max(forced, _terminalProfile(env, console));

  if (_forcedProfile(env['FORCE_COLOR']) case final forced?) {
    return atLeast(forced);
  }
  if (_isSet(env['NO_COLOR'])) return ColorProfile.noColor;
  if (_forcedProfile(env['CLICOLOR_FORCE']) case final forced?) {
    return atLeast(forced);
  }
  if (isPlainOutput(env, isTerminal())) return ColorProfile.noColor;
  return _terminalProfile(env, console);
}

final _windowsBuild = RegExp(r'\(Build (\d+)\)');

/// What the console of Windows [version] can show, or null when the text, such
/// as `"Windows 10 Pro" 10.0 (Build 19045)`, names no build.
///
/// The numbers are those of termenv
/// (https://github.com/muesli/termenv/blob/master/termenv_windows.go).
ColorProfile? _windowsConsoleProfile(String version) {
  final build = _windowsBuild.firstMatch(version)?[1];
  return switch (int.tryParse(build ?? '')) {
    null => null,
    >= 14931 => ColorProfile.trueColor,
    >= 10586 => ColorProfile.ansi256,
    _ => null,
  };
}

/// Whether stdout is a terminal.
///
/// `stdout.hasTerminal` is false for a terminal whose window size is 0×0,
/// such as a new pseudo-terminal. On Linux and macOS, native stdout is also
/// checked with `isatty`, which ignores size and rejects non-TTY devices.
bool stdoutIsTerminal() {
  final output = stdout;
  if (output.hasTerminal) return true;
  if (!identical(output, _NativeIO().stdout) ||
      !(Platform.isLinux || Platform.isMacOS)) {
    return false;
  }
  return DynamicLibrary.process()
          .lookupFunction<Int32 Function(Int32), int Function(int)>(
              'isatty')(1) ==
      1;
}

final class _NativeIO extends IOOverrides {}

/// Whether output cannot take escape codes: it is not a terminal, or
/// `TERM=dumb`. Colour detection and plain mode share this rule.
bool isPlainOutput(Map<String, String> environment, bool isTerminal) =>
    !isTerminal || environment['TERM'] == 'dumb';

/// The [ColorProfile] styles use outside a Program: true colour, or
/// [ColorProfile.noColor] when `NO_COLOR` is non-empty and `FORCE_COLOR` does
/// not force colour. [environment] defaults to [Platform.environment].
ColorProfile environmentDefaultProfile([Map<String, String>? environment]) {
  final env = environment ?? Platform.environment;
  return _isSet(env['NO_COLOR']) && _forcedProfile(env['FORCE_COLOR']) == null
      ? ColorProfile.noColor
      : ColorProfile.trueColor;
}

/// Whether the background is dark per `COLORFGBG`; dark when unknown.
bool environmentHasDarkBackground([Map<String, String>? environment]) =>
    darkBackgroundFromColorFgBg(
      (environment ?? Platform.environment)['COLORFGBG'],
    ) ??
    true;

/// Whether `COLORFGBG` (for example `15;0`, or rxvt's `15;default;0`) names a
/// dark background, or null when it is unset or unreadable.
///
/// Indexes 0-6 and 8 are dark, as in Vim's `background` detection.
bool? darkBackgroundFromColorFgBg(String? value) {
  if (value == null || value.isEmpty) return null;
  final bg = int.tryParse(value.split(';').last.trim());
  if (bg == null || bg < 0 || bg > 15) return null;
  return bg <= 6 || bg == 8;
}

const _trueColorTerms = [
  'alacritty',
  'contour',
  'foot',
  'ghostty',
  'kitty',
  'wezterm',
];

const _trueColorPrograms = {'iTerm.app', 'WezTerm', 'ghostty', 'vscode'};

/// The profile the terminal type supports, ignoring NO_COLOR and isatty.
/// [console] is what the Windows console supports, if that can be it.
ColorProfile _terminalProfile(
  Map<String, String> env,
  ColorProfile? Function() console,
) {
  final term = (env['TERM'] ?? '').toLowerCase();
  final program = env['TERM_PROGRAM'] ?? '';
  final colorTerm = (env['COLORTERM'] ?? '').toLowerCase();
  if (colorTerm == 'truecolor' ||
      colorTerm == '24bit' ||
      term.endsWith('direct') ||
      _trueColorTerms.any(term.contains) ||
      _trueColorPrograms.contains(program) ||
      _isSet(env['WT_SESSION'])) {
    return ColorProfile.trueColor;
  }
  if (term.endsWith('256color') ||
      term.startsWith('tmux') ||
      term.startsWith('screen') ||
      program == 'Apple_Terminal') {
    return ColorProfile.ansi256;
  }
  if (term.isEmpty && colorTerm.isEmpty) {
    if (console() case final profile?) return profile;
  }
  return ColorProfile.ansi;
}

/// `FORCE_COLOR`-style levels: unset, empty, `0` and `false` do not force.
ColorProfile? _forcedProfile(String? value) {
  final v = value?.trim().toLowerCase() ?? '';
  return switch (v) {
    '' || '0' || 'false' => null,
    '2' => ColorProfile.ansi256,
    '3' => ColorProfile.trueColor,
    _ => ColorProfile.ansi,
  };
}

bool _isSet(String? value) => value != null && value.isNotEmpty;

ColorProfile _max(ColorProfile a, ColorProfile b) => a.index >= b.index ? a : b;
