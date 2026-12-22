Output website/public/gifs/pubgrade.gif

# pubgrade: pick a breaking upgrade, read its changelog, apply it, see the tests
# fail, roll back, and then take the safe upgrades. Record from the repository
# root:
#
#     vhs apps/pubgrade/tape/pubgrade.tape
#
# Hidden setup: compile the app and make a project in /tmp (demo_project.sh).
# The quotes in rea''dy keep the wait from matching the typed command.

Set Shell "zsh"
Set FontSize 18
Set Width 960
Set Height 540
Set Theme "Dracula"
Set PlaybackSpeed 1.0

Hide
Type "sh apps/pubgrade/tape/demo_project.sh >/dev/null 2>&1; (cd apps/pubgrade && dart pub get >/dev/null && dart compile exe bin/pubgrade.dart -o /tmp/pubgrade_demo/pubgrade >/dev/null); export PATH=/tmp/pubgrade_demo:/tmp/pubgrade_demo/sdk/bin:$PATH PUB_CACHE=/tmp/pubgrade_demo/cache; cd /tmp/weather; clear; echo rea''dy"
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
Sleep 700ms
Type "c"
Wait+Screen@60s /marked breaking/
Sleep 1.8s
Type "n"
Sleep 1.6s
Type "n"
Sleep 2s
Escape
Sleep 600ms
Space
Sleep 900ms
Enter
Sleep 1.6s
Enter
Wait+Screen@120s /failed: run the tests/
Sleep 2.2s
Type "r"
Wait+Screen@30s /Rolled back/
Sleep 1.3s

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
Sleep 2s
