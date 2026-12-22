Output example/tapes/output/file_picker.gif

Set FontSize 14
Set Width 800
Set Height 500
Set Theme "Dracula"
Set PlaybackSpeed 1.0

# The picker shows the folder it is in, so it runs in a made-up one and not in
# a home folder.
Hide
Type "export COLORTERM=truecolor DILL=$PWD/tool/bin/file_picker.dill; rm -rf /tmp/my_app; mkdir -p /tmp/my_app/bin /tmp/my_app/lib/src /tmp/my_app/test; cd /tmp/my_app; touch README.md pubspec.yaml bin/my_app.dart lib/my_app.dart lib/src/model.dart lib/src/view.dart test/my_app_test.dart; clear"
Enter
Sleep 1s
Show

Type "dart run $DILL"
Enter
Sleep 3s
Down
Sleep 300ms
Down
Sleep 300ms
Down
Sleep 300ms
Enter
Sleep 1s
Escape
Sleep 500ms
