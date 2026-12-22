Output example/tapes/output/layout.gif

# Layout: fixed, percent and fill panes reflow as the arrow keys squeeze the
# space they share.

Set FontSize 14
Set Width 900
Set Height 480
Set Theme "Dracula"
Set PlaybackSpeed 1.0

Type "dart run tool/bin/layout.dill"
Enter
Sleep 2s
Left@110ms 25
Sleep 1s
Right@110ms 12
Sleep 600ms
Up@180ms 9
Sleep 1s
Down@180ms 9
Sleep 500ms
Tab
Sleep 600ms
Tab
Sleep 600ms
Right@110ms 13
Sleep 1.5s
Type "q"
Sleep 500ms
