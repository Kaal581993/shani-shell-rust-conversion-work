# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=feel)
# ---- how the shell feels: pace, smoothness, fit at every size, windows anywhere ----
# Motion: one pace for the shell's panels and niri's windows (Settings > Windows >
# Speed), quick enough to feel immediate, 0 with reduce motion.
# Smoothness: the frames the shell renders while its panels arrive (the render
# loop's own timings in qs.log), against a budget.
# Fit: at the smallest and largest shell sizes, every surface that shows is asked
# what does not fit (Ui.fitAudit: text cut off with no ellipsis, anything past the
# edge of its window).
# Windows anywhere: a window taken to every corner and edge, half off the screen,
# tiny and huge, by niri and by a real pointer drag: the bar stays, the dock and
# rail step aside only for what touches them and come back, and nothing errs.
VP="python3 /work/dev/vpointer.py"
# Chronoa's panel is not one closeAll closes: shut it by its state, never by a blind toggle
nochronoa() { [ "$(q "['chronoaOpen']")" = True ] && ipc toggleChronoa; sleep 0.1; return 0; }
sw=$(niri msg -j outputs | python3 -c "import json,sys; print(next(iter(json.load(sys.stdin).values()))['logical']['width'])")
sh_=$(niri msg -j outputs | python3 -c "import json,sys; print(next(iter(json.load(sys.stdin).values()))['logical']['height'])")
$VP move $((sw / 2)) $((sh_ / 2)) 2>/dev/null

# ---- pace ----
settings '{}'
waitfor "d['motion'] == [160, 300, 160]" 4 && result feel-motion-brisk-by-default PASS "$(q "['motion']")" \
    || result feel-motion-brisk-by-default FAIL "$(q "['motion']")"
settings '{"winSpeed": 1.5}'
waitfor "d['motion'] == [240, 450, 240]" 4 && result feel-motion-follows-speed PASS "relaxed $(q "['motion']")" \
    || result feel-motion-follows-speed FAIL "relaxed: $(q "['motion']")"
settings '{"winSpeed": 0.7}'
waitfor "d['motion'] == [112, 210, 112]" 4 && result feel-motion-brisk-setting PASS "$(q "['motion']")" \
    || result feel-motion-brisk-setting FAIL "brisk: $(q "['motion']")"
settings '{"reduceMotion": true}'
waitfor "d['motion'] == [0, 0, 0]" 4 && result feel-motion-off-with-reduce-motion PASS \
    || result feel-motion-off-with-reduce-motion FAIL "$(q "['motion']")"
settings '{}'; sleep 0.5

# ---- smoothness: the frames rendered while each panel opens and closes ----
# The render loop's timings say sync (the shell's own work: bindings, layout,
# JavaScript) and render (drawing) apart from swap (waiting for the compositor's
# next refresh, which in this box is a software niri). A frame whose own work
# takes longer than a 60 Hz refresh (16 ms) is a stutter on any machine.
# Each open builds its windows anew (Quickshell maps a fresh layer surface; a
# panel kept mapped while closed would sit over fullscreen games and video): the
# two heaviest frames are that build, budgeted on their own, and every frame of
# the animation after it must be light.
WORK_P90=${FRAME_WORK_P90_BUDGET:-4}; WORK_MAX=${FRAME_WORK_MAX_BUDGET:-16}; BUILD_MAX=${FRAME_BUILD_BUDGET:-120}     # measured 18-87 ms here (software, a busy host)
frames_since() {   # sync+render (ms) of each frame after line $1 of qs.log
    tail -n +"$1" /work/out/logs/qs.log | grep -o 'sync=[0-9]*, render=[0-9]*' | awk -F'[=,]' '{print $2 + $4}'
}
# open and close: each its own way (Chronoa's panel is not closed by closeAll)
for p in launcher:toggleLauncher:closeAll controlcenter:toggleControlCenter:closeAll notifications:toggleNotifications:closeAll \
         chronoa:toggleChronoa:toggleChronoa; do
    name=${p%%:*}; rest=${p#*:}; cmd=${rest%%:*}; close=${rest#*:}
    # once to compile it (perf-panel-first-open's budget), then the open a person repeats all day
    ipc closeAll; nochronoa; sleep 0.4; ipc "$cmd"; sleep 1.0; ipc "$close"; sleep 0.8
    n0=$(wc -l < /work/out/logs/qs.log)
    ipc "$cmd"; sleep 0.9; ipc "$close"; sleep 0.6
    f=$(frames_since "$n0" | sort -n)
    cnt=$(printf '%s\n' "$f" | grep -c .)
    build=$(printf '%s\n' "$f" | tail -1)
    steady=$(printf '%s\n' "$f" | head -n $((cnt > 2 ? cnt - 2 : 0)))
    p90=$(printf '%s\n' "$steady" | awk 'NF {a[++n]=$1} END {i=int(n*0.9); if (i<1) i=1; print n ? a[i] : 0}')
    mx=$(printf '%s\n' "$steady" | awk 'NF {m=$1} END {print m+0}')
    if [ "$cnt" -ge 5 ] && [ "$p90" -le "$WORK_P90" ] && [ "$mx" -le "$WORK_MAX" ] && [ "${build:-0}" -le "$BUILD_MAX" ]; then
        result "feel-smooth-$name" PASS "$cnt frames: work p90 ${p90} ms, slowest ${mx} ms; window build ${build} ms"
    else
        result "feel-smooth-$name" FAIL "$cnt frames (5 at least): work p90 ${p90} ms (budget $WORK_P90), slowest ${mx} ms (budget $WORK_MAX); window build ${build} ms (budget $BUILD_MAX)"
    fi
done
ipc closeAll

# ---- fit: every surface at the smallest and the largest shell size ----
fit() { qs -p /work/shani ipc call shani fitAuditAll 2>/dev/null; }
fitcount() { printf '%s' "$1" | python3 -c "import json,sys; print(len(json.load(sys.stdin)))" 2>/dev/null || echo -1; }
for size in 1 1.5 2; do
    settings "{\"formFactorScales\": {\"winit\": $size}}"
    waitfor "abs(d['uiScale'] - $size) < 0.01" 5 || { result "feel-fit-size-$size" FAIL "shell size never became $size: $(q "['uiScale']")"; continue; }
    for p in desktop: launcher:toggleLauncher controlcenter:toggleControlCenter notifications:toggleNotifications overview:toggleOverview chronoa:toggleChronoa settings:openSettings; do
        name=${p%%:*}; cmd=${p#*:}
        ipc closeAll; nochronoa; niri msg action close-overview 2>/dev/null; sleep 0.5
        [ -n "$cmd" ] && { ipc "$cmd"; sleep 1.4; }
        out=$(fit); n=$(fitcount "$out")
        shot "feel-fit-$size-$name" 0.1
        [ "$n" = 0 ] && result "feel-fit-$name-at-$size" PASS \
            || result "feel-fit-$name-at-$size" FAIL "$n: $(printf '%s' "$out" | head -c 700)"
    done
    ipc closeAll
    niri msg -j windows | python3 -c "import json,sys; [print(w['id']) for w in json.load(sys.stdin)]" | while read -r id; do niri msg action close-window --id "$id"; done
done
settings '{}'; sleep 0.8

# ---- windows anywhere ----
ipc closeAll; nochronoa
# its own title bar, to drag it by
foot -o csd.preferred=client --app-id=feel-win sh -c 'sleep 600' >/dev/null 2>&1 &
FPID=$!
_n=0; until niri msg -j windows | grep -q '"feel-win"' || [ $_n -ge 20 ]; do sleep 0.25; _n=$((_n+1)); done
fid=$(niri msg -j windows | python3 -c "import json,sys; print(next(w['id'] for w in json.load(sys.stdin) if w['app_id'] == 'feel-win'))")
niri msg action focus-window --id "$fid"; niri msg action toggle-window-floating --id "$fid"; sleep 0.4
niri msg action set-window-width --id "$fid" 600; niri msg action set-window-height --id "$fid" 400; sleep 0.4
geom() { niri msg -j windows | python3 -c "import json,sys
w = next(w for w in json.load(sys.stdin) if w['app_id'] == 'feel-win'); l = w['layout']
print(l.get('tile_pos_in_workspace_view'), l.get('window_size'))"; }
# until niri has the window where it was sent (a huge one takes a while to draw here)
settle() { _a=; _n=0; while [ $_n -lt 20 ]; do _b=$(geom); [ "$_b" = "$_a" ] && break; _a=$_b; sleep 0.25; _n=$((_n+1)); done; }
errs0=$(grep -cE 'TypeError|ReferenceError|Binding loop|Cannot read' /work/out/logs/qs.log)
# niri keeps a floating window out of the bar's and the rail's room ("0 0" lands
# beside them, and they stay); the dock is narrow and central, so the bottom
# corners leave it be.
# niri takes a plain number as a place and +N/-N as a move: past the left or top
# edge is a move from 0; it keeps a floating window partly on screen
place() { niri msg action move-floating-window --id "$fid" -x "$1" -y "$2"; [ -n "${3:-}" ] && niri msg action move-floating-window --id "$fid" -x "$3" -y "$4"; sleep 0.8; }
bdr() { q "['barShown'], d['dockShown'], d['railShown']" | tr -d ','; }
# where: the place, then what bar dock rail should be (x = either)
for spot in "centre $((sw / 2 - 300)) $((sh_ / 2 - 200)) - - T,T,T" "top-left 0 0 - - T,T,T" "top-right $((sw - 600)) 0 - - T,T,T" \
            "bottom-left 0 $((sh_ - 400)) - - T,T,T" "bottom-right $((sw - 600)) $((sh_ - 400)) - - T,T,T" \
            "off-left 0 $((sh_ / 2 - 200)) -500 +0 T,x,F" "off-right $((sw - 100)) $((sh_ / 2 - 200)) - - T,T,T" \
            "off-bottom $((sw / 2 - 300)) $((sh_ - 60)) - - T,F,T" "off-top $((sw / 2 - 300)) 0 +0 -350 T,T,T"; do
    set -- $spot; where=$1
    if [ "$4" = - ]; then place "$2" "$3"; else place "$2" "$3" "$4" "$5"; fi
    want=$6
    got=$(bdr | sed 's/True/T/g; s/False/F/g; s/ /,/g')
    ok=1; i=1
    for w in $(echo "$want" | tr , ' '); do
        g=$(echo "$got" | cut -d, -f$i); [ "$w" = x ] || [ "$w" = "$g" ] || ok=0; i=$((i+1))
    done
    [ "$ok" = 1 ] && result "feel-window-$where" PASS "bar,dock,rail $got" || result "feel-window-$where" FAIL "bar,dock,rail $got, want $want; window $(geom)"
    shot "feel-window-$where" 0.1
done
# back in the middle, everything is back
niri msg action move-floating-window --id "$fid" -x $((sw / 2 - 300)) -y $((sh_ / 2 - 200)); sleep 0.5
waitfor "d['barShown'] and d['dockShown'] and d['railShown']" 3 && result feel-window-everything-back PASS \
    || result feel-window-everything-back FAIL "$(q "['barShown'], d['dockShown'], d['railShown']")"
# tiny and huge
niri msg action set-window-width --id "$fid" 40; niri msg action set-window-height --id "$fid" 30; sleep 0.6
waitfor "d['barShown'] and d['dockShown'] and d['railShown']" 3 && result feel-window-tiny PASS "$(geom)" \
    || result feel-window-tiny FAIL "$(q "['barShown'], d['dockShown'], d['railShown']") at $(geom)"
niri msg action set-window-width --id "$fid" $((sw * 2)); niri msg action set-window-height --id "$fid" $((sh_ * 2)); place 0 0
waitfor "d['barShown'] and not d['dockShown'] and not d['railShown']" 3 && result feel-window-huge PASS "$(geom)" \
    || result feel-window-huge FAIL "$(q "['barShown'], d['dockShown'], d['railShown']") at $(geom)"
# the pointer still brings the dock over it
settle
$VP move $((sw / 2)) $((sh_ - 1)) wait 200 move $((sw / 2 + 2)) $((sh_ - 1))     # one pointer, as a hand moves it
waitfor "d['dockShown']" 3 && result feel-window-huge-dock-at-edge PASS \
    || { grim /work/out/shots/feel-fail-huge-dock.png; result feel-window-huge-dock-at-edge FAIL "$(q "['dockShown']"); windows: $(niri msg -j windows | python3 -c "import json,sys; print([(w['app_id'], w['is_floating'], w['layout']['tile_pos_in_workspace_view']) for w in json.load(sys.stdin)])"); layers: $(niri msg -j layers | python3 -c "import json,sys; print([l['namespace'] for l in json.load(sys.stdin)])")"; }
$VP move $((sw / 2)) $((sh_ / 2)); sleep 0.4
niri msg action set-window-width --id "$fid" 600; niri msg action set-window-height --id "$fid" 400; sleep 0.3
niri msg action move-floating-window --id "$fid" -x $((sw / 2 - 300)) -y $((sh_ / 2 - 200)); sleep 0.6

# a real drag: the window pulled by its title bar to the left edge, half off the
# screen and over the rail (which sits mid-left), and back (niri's Mod + drag cannot be made here: niri reads
# no modifier from a virtual keyboard beside the virtual pointer)
tl() { niri msg -j windows | python3 -c "import json,sys
w = next(w for w in json.load(sys.stdin) if w['app_id'] == 'feel-win'); x, y = w['layout']['tile_pos_in_workspace_view']
print(int(x) + 300, int(y) + 12)"; }
settle; set -- $(tl); gx=$1; gy=$2
$VP move "$gx" "$gy" down wait 100 move $((gx - 60)) $((gy + 60)) wait 60 move $((gx - 400)) $((gy + 40)) wait 60 move 200 $((sh_ / 2 - 120)) wait 150 up
sleep 0.8
pos=$(geom)
waitfor "d['barShown'] and d['dockShown'] and not d['railShown']" 3 && result feel-drag-to-corner PASS "$pos" \
    || result feel-drag-to-corner FAIL "bar, dock, rail: $(q "['barShown'], d['dockShown'], d['railShown']"); window at $pos"
shot feel-drag-corner 0.1
set -- $(tl); gx=$1; gy=$2
$VP move "$gx" "$gy" down wait 100 move $((gx + 60)) $((gy - 60)) wait 60 move $((sw / 2)) $((sh_ / 2 - 150)) wait 150 up
sleep 0.8
waitfor "d['barShown'] and d['dockShown'] and d['railShown']" 3 && result feel-drag-back PASS "$(geom)" \
    || result feel-drag-back FAIL "$(q "['barShown'], d['dockShown'], d['railShown']") at $(geom)"
$VP move $((sw / 2)) $((sh_ / 2))
kill $FPID 2>/dev/null; sleep 0.5
errs1=$(grep -cE 'TypeError|ReferenceError|Binding loop|Cannot read' /work/out/logs/qs.log)
[ "$errs1" = "$errs0" ] && result feel-windows-no-errors PASS \
    || result feel-windows-no-errors FAIL "$((errs1 - errs0)) new: $(grep -E 'TypeError|ReferenceError|Binding loop|Cannot read' /work/out/logs/qs.log | tail -n $((errs1 - errs0)) | cut -c1-200 | head -5 | tr '\n' ';')"
