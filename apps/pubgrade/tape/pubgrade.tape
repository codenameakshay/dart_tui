Output website/public/gifs/pubgrade.gif

# pubgrade: upgrade everything, see the tests fail, roll back, and then take
# only the safe upgrades. Record from the repository root:
#
#     vhs apps/pubgrade/tape/pubgrade.tape
#
# Hidden setup: compile the app and make a project in /tmp (demo_project.sh).
# The quotes in rea''dy keep the wait from matching the typed command.

Set Shell "zsh"
Set FontSize 14
Set Width 960
Set Height 520
Set Theme "Dracula"
Set PlaybackSpeed 1.0

Hide
Type "sh apps/pubgrade/tape/demo_project.sh >/dev/null 2>&1; (cd apps/pubgrade && dart pub get >/dev/null && dart compile exe bin/pubgrade.dart -o /tmp/pubgrade_demo/pubgrade >/dev/null); export PATH=/tmp/pubgrade_demo:$PATH PUB_CACHE=/tmp/pubgrade_demo/cache; cd /tmp/weather; clear; echo rea''dy"
Enter
Wait+Screen@180s /ready/
Type "clear"
Enter
Sleep 500ms
Show

Type "pubgrade --test"
Sleep 300ms
Enter
Wait+Screen@60s /0 selected/
Sleep 1.2s
Down
Sleep 900ms
Down
Sleep 400ms
Down
Sleep 400ms
Type "a"
Sleep 1.5s
Enter
Sleep 3s
Enter
Wait+Screen@120s /failed: run the tests/
Sleep 3.5s
Type "r"
Wait+Screen@30s /Rolled back/
Sleep 1.5s

# Wait+Screen does not see lines after the screen has scrolled, so start with
# an empty one and wait for the prompt.
Hide
Type "clear"
Enter
Sleep 300ms
Show
Type "pubgrade --safe --test"
Sleep 300ms
Enter
Sleep 2s
Wait@120s
Sleep 3s
