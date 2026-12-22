Output example/tapes/output/overlays.gif

# Overlays: a confirm dialog, a form in a modal, and toasts.
# Needs tool/bin/overlays.dill:
#   dart compile kernel example/overlays.dart -o tool/bin/overlays.dill

Set FontSize 16
Set Width 900
Set Height 520
Set Theme "Dracula"
Set PlaybackSpeed 1.0

Hide
Type "export COLORTERM=truecolor; clear; dart run tool/bin/overlays.dill"
Enter
Sleep 6s
Show
Sleep 1s
Down@300ms 3
Sleep 600ms

# Delete, with the keyboard kept in the dialog.
Type "d"
Sleep 1.4s
Left
Sleep 900ms
Enter
Sleep 1.4s

# A form in a modal.
Type "n"
Sleep 1s
Type@90ms "notes.md"
Sleep 700ms
Enter
Sleep 1.2s

# Esc closes without an answer.
Type "d"
Sleep 1s
Escape
Sleep 2s
Hide
Type "q"
Sleep 500ms
