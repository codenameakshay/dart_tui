Output example/tapes/output/themes.gif

# Themes: "auto" on a dark terminal, then every built-in theme, then "auto"
# again after the terminal has become a light one.

Set FontSize 14
Set Width 960
Set Height 520
Set Theme "Dracula"
Set PlaybackSpeed 1.0

# VHS does not say that it has true colour, so tell the app.
Hide
Type "export COLORTERM=truecolor; clear"
Enter
Sleep 300ms
Show

Type "dart run tool/bin/themes.dill   # a dark terminal"
Enter
Sleep 2.5s
Down
Sleep 900ms
Down
Sleep 900ms
Down
Sleep 900ms
Down
Sleep 1.5s
Down
Sleep 1.5s
Down
Sleep 1.2s
Down
Sleep 1.5s
Down
Sleep 1s
Type "q"
Sleep 500ms

# OSC 10 and 11 make this terminal light, and it then says so when asked.
Hide
Type "printf '\e]10;#24292f\a\e]11;#ffffff\a'; clear"
Enter
Sleep 300ms
Show

Type "dart run tool/bin/themes.dill   # a light terminal"
Enter
Sleep 2.5s
Tab
Sleep 400ms
Down@350ms 2
Sleep 400ms
Tab
Sleep 300ms
Type@120ms "mail"
Sleep 2s
Ctrl+C
Sleep 300ms
