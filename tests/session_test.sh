#!/bin/bash
# The real thing: run rs-xsession inside Xvfb with real i3 + Openbox and switch layouts back and forth.
cd "$(dirname "$0")/.." || exit 1
for t in Xvfb i3 i3-msg openbox tint2 xterm; do command -v $t >/dev/null || { echo "SKIP  $t not installed (session switch not exercised)"; echo "SESSION: SKIPPED"; exit 0; }; done
OVL=$PWD/overlay/usr/local/bin; H=$(mktemp -d); cp -a overlay/etc/skel/. "$H"/ 2>/dev/null
export HOME=$H XDG_CONFIG_HOME=$H/.config PATH=$OVL:$PATH DISPLAY=:97
Xvfb :97 -screen 0 1280x800x24 >/dev/null 2>&1 & XP=$!; sleep 2
bad=0; ck(){ if eval "$2"; then echo "PASS  $1"; else echo "FAIL  $1"; bad=$((bad+1)); fi; }
wmstate(){ echo "$(cat $H/.config/redstrike/.running 2>/dev/null) i3=$(pgrep -cx i3) ob=$(pgrep -cx openbox)"; }
wait_for(){ for _ in $(seq 1 20); do [ "$(wmstate)" = "$1" ] && return 0; sleep 0.5; done; return 1; }
setsid "$OVL/rs-xsession" >/dev/null 2>&1 </dev/null & sleep 1
ck "login starts the tiling layout (i3)" 'wait_for "tiling i3=1 ob=0"'
for i in 1 2; do setsid xterm -e sleep 120 >/dev/null 2>&1 </dev/null & done; sleep 1
for step in floating tiling floating tiling; do
  rs-mode $step >/dev/null 2>&1
  if [ $step = floating ]; then ck "switch to floating: Openbox runs, i3 stopped" 'wait_for "floating i3=0 ob=1"'; else ck "switch to tiling: i3 runs, Openbox stopped" 'wait_for "tiling i3=1 ob=0"'; fi
done
ck "open windows survived four switches" '[ "$(pgrep -cx xterm)" = 2 ]'
ck "the session wrapper is still alive (no logout happened)" 'pgrep -f rs-xsession >/dev/null'
ck "panel is running" 'for _ in $(seq 1 20); do pgrep -x tint2 >/dev/null && break; sleep 0.5; done; pgrep -x tint2 >/dev/null'
# a crashing window manager is restarted, and after repeated crashes the other layout takes over
rs-mode floating >/dev/null 2>&1; wait_for "floating i3=0 ob=1"
pkill -9 -x openbox; ck "a crashed Openbox is restarted (first crash)" 'wait_for "floating i3=0 ob=1"'; sleep 2
pkill -9 -x openbox
ck "after repeated Openbox crashes the session falls back to tiling instead of a dead screen" 'wait_for "tiling i3=1 ob=0"'
# normal exit of the window manager = log out: the wrapper ends
sleep 3; i3-msg exit >/dev/null 2>&1; sleep 4   # >2s after start, else the wrapper (rightly) treats it as a crash
ck "quitting the window manager normally ends the session (log out)" '! pgrep -f rs-xsession >/dev/null'
pkill -x xterm; pkill -x tint2; pkill -x picom; pkill -x dunst; kill $XP 2>/dev/null; rm -rf "$H"
[ $bad -eq 0 ] && echo "SESSION: ALL PASSED" || echo "SESSION: $bad FAILED"; exit $bad
