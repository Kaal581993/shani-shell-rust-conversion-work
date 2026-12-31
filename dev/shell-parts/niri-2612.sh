# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=niri-2612)
# ---- what niri 26.12 brought: Super tapped on its own, the keyboard round the
#      panels, Alt+F4, a new workspace for a window, a covered window's own picture
#      (dock and Alt+Tab), typing into the overview's search, and the rules the
#      shell writes for games and full-screen refresh ----
W="$HOME/.config/niri/shani-windows.kdl"
# niri asks that the modifier is held as the key arrives; a real keyboard map
# sets it, wtype's own map does not: -M says it beside the key
tap() { wtype -M logo -P Super_L -s 60 -p Super_L -m logo; }
ipc closeAll; niri msg action close-overview 2>/dev/null; sleep 0.5

# Super alone; and Super with another key is that key's shortcut, not the tap
tap; waitfor "d['launcher']" 4 && result super-tap-opens-the-launcher PASS || result super-tap-opens-the-launcher FAIL "$(q "['launcher']")"
tap; waitfor "not d['launcher']" 4 && result super-tap-closes-it PASS || result super-tap-closes-it FAIL "$(q "['launcher']")"
wtype -M logo -P Super_L -k 9 -p Super_L -m logo; sleep 0.8
[ "$(q "['launcher']")" = "False" ] && result super-with-a-key-is-no-tap PASS || result super-with-a-key-is-no-tap FAIL "$(q "['launcher']")"
settings '{"superTap":"overview","startHintsDone":true}'; sleep 0.5
tap; waitfor "d['overview']" 4 && result super-tap-overview PASS || result super-tap-overview FAIL "$(q "['overview'], d['launcher']")"
tap; waitfor "not d['overview']" 4 && result super-tap-leaves-overview PASS || result super-tap-leaves-overview FAIL "$(q "['overview']")"
settings '{"superTap":"none","startHintsDone":true}'; sleep 0.5
tap; sleep 0.8; [ "$(q "['launcher'] or d['overview']")" = "False" ] && result super-tap-off PASS || result super-tap-off FAIL
settings '{"superTap":"launcher","startHintsDone":true,"gameKeepPointer":true}'; sleep 0.8

# the overview's search: every letter lands, the first one too; arrows stay niri's
niri msg action open-overview; waitfor "d['overview']" 4; sleep 0.6
shot overview-unfocused-search 0.2
wtype calc
waitfor "d['launcher'] and not d['overview'] and d['launcherText'] == 'calc'" 5 && result overview-type-to-search PASS \
    || result overview-type-to-search FAIL "$(q "['launcher'], d['overview'], d['launcherText']")"
ipc closeAll; sleep 0.4

# Ctrl+Alt+Tab: bar, dock, windows
panel() { wtype -M ctrl -M alt -k Tab -m alt -m ctrl; }
panel; waitfor "d['barFocus']" 3 && result panel-keys-bar PASS || result panel-keys-bar FAIL "$(q "['barFocus'], d['dockFocus']")"
panel; waitfor "d['dockFocus'] and not d['barFocus']" 3 && result panel-keys-dock PASS || result panel-keys-dock FAIL "$(q "['barFocus'], d['dockFocus']")"
panel; waitfor "not d['dockFocus'] and not d['barFocus']" 3 && result panel-keys-back PASS || result panel-keys-back FAIL "$(q "['barFocus'], d['dockFocus']")"

# two windows, a red one under a full-width blue one: the red one's picture is red
idof() { niri msg -j windows | python3 -c "import json,sys; print(next((w['id'] for w in json.load(sys.stdin) if w['app_id'] == '$1'), ''))"; }
foot -a peek-red -o colors-dark.background=cc0000 sleep 90 >/dev/null 2>&1 &
sleep 0.8; red=$(idof peek-red); niri msg action move-window-to-workspace --window-id "$red" --focus false 2 2>/dev/null
foot -a peek-blue -o colors-dark.background=0000cc sleep 90 >/dev/null 2>&1 &
sleep 0.8; blue=$(idof peek-blue)
hue() { magick "$1" -gravity center -crop 1x1+0+40 +repage -format '%[fx:int(255*r)] %[fx:int(255*g)] %[fx:int(255*b)]' info: 2>&1 \
    | awk '{ print ($1 > 120 && $3 < 80) ? "red" : ($3 > 120 && $1 < 80) ? "blue" : $0 }'; }
ipc switcher
waitfor "len(d['thumbs']) >= 2" 5 && result switcher-has-pictures PASS "$(q "['thumbs']")" || result switcher-has-pictures FAIL "$(q "['thumbs']")"
D="${XDG_RUNTIME_DIR:-/tmp}/shani-shell-preview"
r=$(hue "$(ls -t "$D"/tile-*-"$red".png 2>/dev/null | head -1)" 2>&1 | tail -1); b=$(hue "$(ls -t "$D"/tile-*-"$blue".png 2>/dev/null | head -1)" 2>&1 | tail -1)
[ "$r" = red ] && [ "$b" = blue ] && result hidden-window-shows-itself PASS || result hidden-window-shows-itself FAIL "red window: $r, blue window: $b"
shot switcher-pictures 0.5
wtype -k Escape; sleep 0.8
[ -z "$(ls "$D"/tile-* 2>/dev/null)" ] && result switcher-pictures-dropped PASS || result switcher-pictures-dropped FAIL "$(ls "$D")"

# a new workspace just below for the focused column, and Alt+F4
niri msg action focus-window --id "$blue"; sleep 0.3
wsidx() { niri msg -j windows | python3 -c "import json,sys,subprocess; ws={w['id']:w['idx'] for w in json.loads(subprocess.run(['niri','msg','-j','workspaces'],capture_output=True,text=True).stdout)}; print(next((ws[w['workspace_id']] for w in json.load(sys.stdin) if w['id'] == $1), ''))"; }
foot -a peek-mate sleep 90 >/dev/null 2>&1 & sleep 0.8; mate=$(idof peek-mate)
i0=$(wsidx "$mate"); wtype -M logo -M ctrl -M shift -k Page_Down -m shift -m ctrl -m logo; sleep 0.8; i1=$(wsidx "$mate")
[ -n "$i0" ] && [ "$i1" = $((i0 + 1)) ] && result new-workspace-below PASS || result new-workspace-below FAIL "'$i0' > '$i1'"
wtype -M alt -k F4 -m alt; k=0; until [ -z "$(idof peek-mate)" ] || [ $k -ge 20 ]; do sleep 0.2; k=$((k+1)); done
[ -z "$(idof peek-mate)" ] && result alt-f4-closes PASS || result alt-f4-closes FAIL

# the rules written, read by niri, and kept
o=$(niri msg -j outputs | python3 -c "import json,sys; print(next(iter(json.load(sys.stdin))))")
ipc display "$o" vrr fullscreen; sleep 1.5
grep -q 'variable-refresh-rate "fullscreen-only"' "$W" && grep -q 'grab-mouse-when-focused true' "$W" && grep -q 'focus-on-type-in-overview true' "$W" \
    && result niri-rules-written PASS || result niri-rules-written FAIL "$(tr '\n' ' ' < "$W")"
grep -q 'variable-refresh-rate on-demand=true' "$HOME/.config/niri/shani-input.kdl" && result vrr-on-demand PASS || result vrr-on-demand FAIL
ipc displayKeep
niri validate -c /work/dev/niri/session.kdl >/tmp/v.txt 2>&1 && result niri-2612-config-valid PASS || result niri-2612-config-valid FAIL "$(tail -4 /tmp/v.txt | tr '\n' ' ')"
pkill -f "foot -a peek-" 2>/dev/null; settings '{"startHintsDone":true}'; ipc closeAll
