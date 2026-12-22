// Run: dart_tui dev example/devtools.dart
// and in a second terminal: dart_tui devtools
//
// A login form to watch in the inspector. Type a password: the inspector
// shows that keys arrive, but not which. Enter starts a batch of commands
// that take 120 to 900 ms.

import 'dart:async';

import 'package:dart_tui/dart_tui.dart';

Future<void> main() async {
  await Program().run(LoginModel());
}

final class LoadedMsg extends Msg {
  LoadedMsg(this.what);
  final String what;
}

/// Pretends to load [what] from a server.
Cmd load(String what, Duration time) => () async {
      await Future<void>.delayed(time);
      return LoadedMsg(what);
    };

final class LoginModel extends Model {
  LoginModel({TextInputModel? password, this.loaded = const [], this.busy = 0})
      : password = password ??
            TextInputModel(label: 'Password', echoMode: EchoMode.password);

  final TextInputModel password;
  final List<String> loaded;

  /// Commands that have not finished.
  final int busy;

  /// What the inspector shows with --raw. Leave secrets out of a toString.
  @override
  String toString() => 'LoginModel(busy: $busy, loaded: $loaded)';

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case LoadedMsg(:final what):
        return (
          LoginModel(
            password: password,
            loaded: [...loaded, what],
            busy: busy - 1,
          ),
          null,
        );
      case KeyMsg(key: 'esc' || 'ctrl+c'):
        return (this, () => quit());
      case KeyMsg(key: 'enter'):
        return (
          LoginModel(busy: 3),
          batch([
            load('profile', const Duration(milliseconds: 120)),
            load('messages', const Duration(milliseconds: 450)),
            load('settings', const Duration(milliseconds: 900)),
          ]),
        );
    }
    final (next, cmd) = password.update(msg);
    return (
      LoginModel(
        password: next as TextInputModel,
        loaded: loaded,
        busy: busy,
      ),
      cmd,
    );
  }

  @override
  View view() {
    const title = Style(foregroundRgb: RgbColor(203, 166, 247), isBold: true);
    const good = Style(foregroundRgb: RgbColor(166, 227, 161));
    const muted = Style(foregroundRgb: RgbColor(147, 153, 178));
    return newView([
      title.render('Sign in'),
      '',
      password.view().content,
      '',
      if (busy > 0) muted.render('loading $busy…'),
      if (loaded.length == 3) 'signed in',
      for (final what in loaded) good.render('+ $what'),
      '',
      muted.render('enter sign in · esc quit'),
    ].join('\n'));
  }
}
