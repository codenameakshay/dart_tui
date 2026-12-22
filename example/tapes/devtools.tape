Output example/tapes/output/devtools.gif

# `dart_tui devtools`: the inspector. tmux splits the screen: a login form
# runs under `dart_tui dev` on the left, the inspector watches it on the
# right. Typed characters stay hidden, and each command shows its message.
#
# Hidden setup: copy example/devtools.dart into a package in /tmp and put a
# compiled dart_tui first on PATH (see create.tape for why).

Set Shell "zsh"
Set FontSize 14
Set Width 1440
Set Height 480
Set Theme "Dracula"
Set PlaybackSpeed 1.0

Hide
Type "rm -rf /tmp/dart_tui_devtools && mkdir -p /tmp/dart_tui_devtools/bin /tmp/dart_tui_devtools/.bin && export DART_TUI_REPO=$PWD && cp example/devtools.dart /tmp/dart_tui_devtools/bin/login.dart && cd /tmp/dart_tui_devtools && printf 'name: login\nenvironment:\n  sdk: \x27>=3.5.0 <4.0.0\x27\ndependencies:\n  dart_tui:\n    path: %s\n' $DART_TUI_REPO > pubspec.yaml && dart pub get --offline >/dev/null && dart compile exe $DART_TUI_REPO/bin/dart_tui.dart -o /tmp/dart_tui_devtools/.bin/dart_tui >/dev/null && export PATH=/tmp/dart_tui_devtools/.bin:$PATH && clear"
Enter
Wait@180s
Type `tmux -f /dev/null new -s dt 'dart_tui dev' \; set status off \; set -s escape-time 0 \; split-window -h -l 112 'until [ -f .dart_tool/dart_tui/service.json ]; do sleep 0.2; done; dart_tui devtools' \; select-pane -L`
Enter
Wait+Screen@60s /connected  LoginModel/
Sleep 1s
Show
Sleep 1s

# The inspector sees the keys arrive, but not which ones.
Type@180ms "hunter2"
Sleep 1.2s

# Enter starts three commands.
Enter
Sleep 2s

# Which message started them, and how long did they take?
Ctrl+B
Right
Sleep 400ms
Type "2"
Sleep 2.5s

# The details of the enter key.
Type "1"
Sleep 600ms
Type "/"
Type@120ms "enter"
Enter
Sleep 800ms
Enter
Sleep 3s
Escape
Sleep 300ms
Escape
Sleep 300ms

# Frames: view() and render time, and bytes written.
Type "3"
Sleep 2.5s

Hide
Ctrl+B
Type ":kill-session"
Enter
Sleep 500ms
Type "cd $DART_TUI_REPO && rm -rf /tmp/dart_tui_devtools"
Enter
Sleep 1s
