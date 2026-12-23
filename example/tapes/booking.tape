Output example/tapes/output/booking.gif

# Columns, a wrong gift code that is checked while the next field is filled
# in, a date by keys, a time, and a confirm with a validator.

Set FontSize 14
Set Width 860
Set Height 440
Set Theme "Dracula"
Set PlaybackSpeed 1.0

# VHS does not say that it has true colour, so tell the app.
Hide
Type "export COLORTERM=truecolor; clear"
Enter
Sleep 300ms
Show

Type "dart run tool/bin/booking.dill"
Enter
Sleep 2s
Type@90ms "Ada"
Sleep 400ms
Tab
Sleep 400ms
Type@110ms "DART25"
Sleep 300ms
Tab
Sleep 500ms
Up
Sleep 500ms
Right
Sleep 300ms
Up
Sleep 400ms
Right
Sleep 300ms
# The day counts from today and must not be a Monday: the restaurant is closed.
Up@350ms 3
Sleep 900ms
Shift+Tab
Sleep 500ms
Backspace
Sleep 200ms
Type "6"
Sleep 1.8s
Tab
Sleep 500ms
Tab
Sleep 400ms
Right
Sleep 300ms
Type@200ms "30"
Sleep 600ms
Tab
Sleep 300ms
Down
Sleep 500ms
Tab
Sleep 400ms
Enter
Sleep 1.5s
Type "y"
Sleep 600ms
Enter
Sleep 2.5s
