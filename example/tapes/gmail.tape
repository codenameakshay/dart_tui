Output example/tapes/output/gmail.gif

# The gmail example's two panes, laid out with CellLayout. The mail is made up: it
# comes from the stand-in `gws` in example/gmail/demo.

Set FontSize 14
Set Width 1100
Set Height 520
Set Theme "Dracula"
Set PlaybackSpeed 1.0

Hide
Type "dart compile kernel example/gmail/main.dart -o /tmp/gmail.dill >/dev/null && export COLORTERM=truecolor PATH=$PWD/example/gmail/demo:$PATH && clear"
Enter
Wait@60s
Type "dart run /tmp/gmail.dill"
Enter
Sleep 5s
Show

Sleep 2s
Type@900ms "jjj"
Sleep 1.5s
Type@500ms "kkk"
Sleep 800ms
Tab
Sleep 1.5s
Type "/"
Sleep 500ms
Type "from:ada is:unread"
Sleep 1s
Escape
Sleep 1s
Type "q"
Sleep 500ms
