Output example/tapes/output/command_palette.gif

# A git client with a command palette: search, ranking, a changed view, a
# dialog, and recent commands on top.
# Needs tool/bin/command_palette.dill:
#   dart compile kernel example/command_palette.dart -o tool/bin/command_palette.dill

Set FontSize 16
Set Width 1000
Set Height 580
Set Padding 16
Set Theme "Catppuccin Mocha"
Set PlaybackSpeed 1.0

Hide
Type "export COLORTERM=truecolor; clear; dart run tool/bin/command_palette.dill"
Enter
Sleep 6s
Show
Sleep 1s

# All commands, in groups.
Ctrl+K
Sleep 1.4s
Down@180ms 3
Sleep 500ms

# The best match comes first as the query grows.
Type@260ms "sta"
Sleep 1.4s
Down
Sleep 600ms
Up
Sleep 500ms
Enter
Sleep 1.8s

# Change the view.
Ctrl+K
Sleep 1.2s
Type@170ms "history"
Sleep 900ms
Enter
Sleep 1.4s

# A keyword finds the command, and it opens a dialog.
Ctrl+K
Sleep 900ms
Type@170ms "revert"
Sleep 1.1s
Enter
Sleep 1.4s
Escape
Sleep 700ms

# What was used last is on top.
Ctrl+K
Sleep 2.2s
Escape
Sleep 1s
Hide
Type "q"
Sleep 500ms
