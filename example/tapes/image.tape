Output example/tapes/output/image.gif

Set FontSize 14
Set Width 900
Set Height 620
Set Theme "Dracula"
Set PlaybackSpeed 1.0

# VHS cannot show real pictures (the Kitty protocol): this is the half-block
# drawing that terminals without it get.
Hide
Type "export COLORTERM=truecolor DART_TUI_IMAGES=blocks && clear"
Enter
Sleep 1s
Show
Type "dart run tool/bin/image.dill"
Enter
Sleep 5s
Type "+"
Sleep 600ms
Type "+"
Sleep 600ms
Type "+"
Sleep 1500ms
Down 4
Sleep 1s
Down 4
Sleep 1500ms
Up 8
Sleep 1s
Type "o"
Sleep 2500ms
Type "o"
Sleep 1s
Type "q"
Sleep 800ms
