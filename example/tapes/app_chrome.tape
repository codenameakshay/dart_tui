Output example/tapes/output/app_chrome.gif

# Two panes, a scrollbar, a draggable divider, clickable rows and a status bar.
# VHS has no mouse: `play` sends the bytes a terminal sends for one, through
# tmux. The divider and the thumb change colour while they are dragged.

Set FontSize 14
Set Width 1100
Set Height 400
Set Theme "Dracula"
Set PlaybackSpeed 1.0
Set Framerate 12
Set TypingSpeed 1ms

Hide
# m <button> <column> <row> [m]: one mouse event, from 1 at the top left.
Type `m() { tmux -L dart-tui-app-chrome send-keys -t demo -l "$(printf '\033[<%s;%s;%s%s' $1 $2 $3 ${4:-M})"; sleep 0.06; }`
Enter
Type `click() { m 0 $1 $2; m 0 $1 $2 m; sleep 0.9; }`
Enter
# drag <from column> <to column> <from row> <to row>, 10 steps.
Type `drag() { m 0 $1 $3; for i in $(seq 1 10); do m 32 $(($1 + ($2 - $1) * i / 10)) $(($3 + ($4 - $3) * i / 10)); done; sleep 0.4; m 0 $2 $4 m; sleep 0.6; }`
Enter
Type `play() { i=0; until tmux -L dart-tui-app-chrome capture-pane -t demo -p 2>/dev/null | grep -q Chapters; do i=$((i + 1)); [ $i -ge 150 ] && return 1; sleep 0.2; done; sleep 2; w=$(tmux -L dart-tui-app-chrome display -t demo -p '#{window_width}'); h=$(tmux -L dart-tui-app-chrome display -t demo -p '#{window_height}'); d=$(((w * 3 + 5) / 10 + 1)); click 5 3; click 5 4; drag $d $((w / 2)) 8 12; drag $w $w 1 $((h - 1)); drag $w $w $((h - 1)) 1; drag $((w / 2)) $d 12 8; click 8 $h; click 8 $h; }`
Enter
Type `play > /dev/null 2>&1 & play_pid=$!; env -u TMUX tmux -L dart-tui-app-chrome -f /dev/null new -s demo 'COLORTERM=truecolor dart tool/bin/app_chrome.dill' \; set status off \; set -as terminal-features ',*:RGB'; kill "$play_pid" 2>/dev/null; env -u TMUX tmux -L dart-tui-app-chrome kill-server 2>/dev/null`
Enter
Wait+Screen@60s /Chapters/
Sleep 1s
Show

Sleep 17s
Hide
Type "q"
Sleep 500ms
