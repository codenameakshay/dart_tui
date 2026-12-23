Output example/tapes/output/start.gif

# The first minute: make a project with `dart_tui create`, run it with
# `dart_tui dev`, change a line and see the running app change. tmux splits the
# screen for the second half: the app on the left, a shell on the right.
#
# Hidden setup: a compiled dart_tui goes first on PATH (see create.tape). Do not
# show an activation from a path: it prints the folder of the checkout.
#
# The new project asks pub.dev for this version of dart_tui. Before a release it
# is not there: set PUB_HOSTED_URL to a server that has it, and PUB_CACHE to an
# empty folder, and then start vhs.

Set Shell "zsh"
Set FontSize 15
Set Width 1100
Set Height 620
Set Theme "Dracula"
Set PlaybackSpeed 1.0

Hide
Type "export COLORTERM=truecolor DART_TUI_REPO=$PWD && rm -rf /tmp/dart_tui_start && mkdir -p /tmp/dart_tui_start/bin && dart compile exe bin/dart_tui.dart -o /tmp/dart_tui_start/bin/dart_tui >/dev/null && cd /tmp/dart_tui_start && export PATH=$PWD/bin:$PATH && clear"
Enter
Wait@120s
Show

Type "dart_tui create"
Sleep 300ms
Enter
Wait+Screen@90s /Project name/
Sleep 900ms
Enter
Sleep 1.1s
Enter
Sleep 1.1s
Enter
Wait+Screen@120s /dart test/
Sleep 2s
Type "cd my_app && dart_tui dev"
Sleep 900ms

Hide
Ctrl+U
Type `clear; cd my_app && tmux -f /dev/null new -s start 'dart_tui dev' \; set status off \; split-window -h -l 54 'PS1="$ " exec zsh -f'`
Enter
Sleep 6s
Show
Sleep 800ms

# Tick two items in the app, and go to "Change the title and save".
Hide
Ctrl+B
Left
Show
Sleep 400ms
Enter
Sleep 500ms
Down
Sleep 300ms
Enter
Sleep 500ms
Down
Sleep 900ms

# Change the title in the source. The ticks stay.
Hide
Ctrl+B
Right
Show
Type "sed -i.bak 's/Checklist/My first app/' lib/*.dart"
Sleep 500ms
Enter
Sleep 2.5s

# Tick that item too.
Hide
Ctrl+B
Left
Show
Sleep 300ms
Enter
Sleep 2.5s

Hide
Ctrl+B
Right
Type "tmux kill-session -t start; cd $DART_TUI_REPO && rm -rf /tmp/dart_tui_start"
Enter
Sleep 1s
