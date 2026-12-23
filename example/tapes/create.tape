Output example/tapes/output/create.gif

# `dart_tui create`: make the app starter with the wizard, then run it.
#
# Hidden setup: a compiled dart_tui from this checkout goes first on PATH. It
# also shows that the templates work from `dart compile exe`. Do not show an
# activation from a path: it prints the folder of the checkout. Before a release,
# see start.tape for PUB_HOSTED_URL.

Set Shell "zsh"
Set FontSize 14
Set Width 860
Set Height 620
Set Theme "Dracula"
Set PlaybackSpeed 1.0

Hide
Type "export COLORTERM=truecolor DART_TUI_REPO=$PWD && rm -rf /tmp/dart_tui_create && mkdir -p /tmp/dart_tui_create/bin && dart compile exe bin/dart_tui.dart -o /tmp/dart_tui_create/bin/dart_tui >/dev/null && cd /tmp/dart_tui_create && export PATH=$PWD/bin:$PATH && clear"
Enter
Wait@120s
Show

Type "dart_tui create"
Sleep 300ms
Enter
Wait+Screen@90s /Project name/
Sleep 800ms
Type "todo"
Sleep 500ms
Enter
Sleep 900ms
Up
Sleep 400ms
Down
Sleep 500ms
Enter
Sleep 900ms
Enter
Wait+Screen@120s /dart test/
Sleep 2.5s

Type "cd todo && dart_tui dev"
Sleep 300ms
Enter
Wait+Screen@90s /Checklist/
Sleep 1.2s
Enter
Sleep 600ms
Down
Sleep 500ms
Space
Sleep 1.5s
Type "q"
Sleep 1.5s

Hide
Type "cd $DART_TUI_REPO && rm -rf /tmp/dart_tui_create"
Enter
Wait@20s
Sleep 5s
