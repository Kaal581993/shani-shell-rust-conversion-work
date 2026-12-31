# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=phone-player)
# ---- a video on a phone held on its side ------------------------------------
# Run with SHANI_WIDTH=915 SHANI_SCREEN=412. The picture has the whole window:
# the header and the controls lie over it and go while it plays, and a tap
# brings them back; the dock and the navigation keys are out of its way.
settings '{"formFactors": {"winit": "phone"}}'
waitfor "d['formFactor'] == 'phone'" 6 && result player-phone-profile PASS || result player-phone-profile FAIL
ipc dismissAll; ipc closeAll; sleep 1
V=/tmp/phone-player.mp4
ffmpeg -loglevel error -y -f lavfi -i "testsrc=size=1280x576:rate=25" -t 60 -c:v libx264 -preset ultrafast -pix_fmt yuv420p "$V"
SHANI_QS_CONFIG=/work/shani python3 /work/bin/shani app media-player "$V" >/dev/null 2>&1
AC="${A11Y:-/testbed/lib/a11y_client.py}"
controls() { timeout 20 python3 "$AC" find "button:^More playback controls$" 2>/dev/null | grep -q .; }
gone() { i=0; while controls && [ $i -lt 12 ]; do sleep 0.5; i=$((i+1)); done; ! controls; }
sleep 1; shot phone-player-controls 0.2
gone && result player-controls-go-while-playing PASS || result player-controls-go-while-playing FAIL
shot phone-player-playing 0.3
whole=$(niri msg -j focused-window | python3 -c "import json,sys; print(int(json.load(sys.stdin)['layout']['tile_size'][1]))")
[ "$whole" -ge 408 ] && result player-sideways-is-full-screen PASS || result player-sideways-is-full-screen FAIL "$whole px tall"
# the picture is as tall as the window, not a strip between toolbars: the bright
# part of the middle column of the test bars
ffmpeg -loglevel error -y -i /work/out/shots/phone-player-playing.png -vf "crop=1:ih:iw/2:0,format=gray" -f rawvideo /tmp/col 2>/dev/null
python3 - <<'PY' && result player-picture-fills PASS "$(cat /tmp/pic)" || result player-picture-fills FAIL "$(cat /tmp/pic)"
import json, subprocess
h = json.loads(subprocess.check_output(["niri", "msg", "-j", "focused-window"]))["layout"]["tile_size"][1]
lit = sum(1 for v in open("/tmp/col", "rb").read()[-int(h) - 16:] if v > 20)
open("/tmp/pic", "w").write(f"{lit} of {h}")
assert lit >= h * 0.85
PY
VT="python3 /work/dev/vtouch.py"
$VT tap 430 200 >/dev/null 2>&1; sleep 0.7
controls && result player-tap-brings-controls PASS || result player-tap-brings-controls FAIL
shot phone-player-tapped 0.1
gone
vol() { q "['playerVolume']"; }
pos() { q "['mediaPosition']"; }
v0=$(vol); $VT swipe 700 120 700 260 300; sleep 0.4; v1=$(vol)
python3 -c "import sys; sys.exit(0 if float('$v1') < float('$v0') - 0.1 else 1)" && result player-drag-down-is-quieter PASS "$v0 -> $v1" \
    || result player-drag-down-is-quieter FAIL "$v0 -> $v1"
p0=$(pos); $VT swipe 300 200 600 200 300; sleep 0.6; p1=$(pos)
python3 -c "import sys; sys.exit(0 if float('$p1') > float('$p0') + 10 else 1)" && result player-drag-along-seeks PASS "$p0 -> $p1" \
    || result player-drag-along-seeks FAIL "$p0 -> $p1"
p0=$(pos); $VT tap 120 200 wait 90 tap 120 200; sleep 0.5; p1=$(pos)
python3 -c "import sys; sys.exit(0 if float('$p1') < float('$p0') - 5 else 1)" && result player-double-tap-goes-back PASS "$p0 -> $p1" \
    || result player-double-tap-goes-back FAIL "$p0 -> $p1"
press() { timeout 20 python3 "$AC" press "$1" >/dev/null 2>&1; }
gone; $VT tap 430 120; sleep 0.4; press "button:^More playback controls$"; sleep 0.5; shot phone-player-more 0.2
timeout 20 python3 "$AC" find "Sleep timer and bookmarks" 2>/dev/null | grep -q . && result player-more-is-named PASS || result player-more-is-named FAIL
$VT tap 60 200; sleep 0.6
# held: twice the speed, and back
$VT down 430 120 wait 1100; r=$(q "['mediaRate']"); $VT up; sleep 0.3
[ "$r" = 2 ] && [ "$(q "['mediaRate']")" = 1 ] && result player-hold-is-twice-the-speed PASS || result player-hold-is-twice-the-speed FAIL "$r, then $(q "['mediaRate']")"
# locked: a drag changes nothing, and a tap offers the way out
gone; $VT tap 430 120; sleep 0.4; press "button:^Lock the screen to touches$"; sleep 0.4
v0=$(vol); $VT swipe 700 260 700 100 300; sleep 0.3
[ "$(vol)" = "$v0" ] && result player-lock-holds PASS || result player-lock-holds FAIL "$v0 -> $(vol)"
$VT tap 430 120; sleep 0.4; shot phone-player-locked 0.1; press "button:^Unlock the screen$"; sleep 0.3
controls && result player-unlocks PASS || result player-unlocks FAIL
gone; $VT pinch 430 200 100 320 300; shot phone-player-filled 0.2
waitfor "d['mediaFilling']" 2 && result player-pinch-fills PASS || result player-pinch-fills FAIL
$VT pinch 430 200 320 80 300
waitfor "not d['mediaFilling']" 2 && result player-pinch-back PASS || result player-pinch-back FAIL
[ "$(q "['dockShown']")" = False ] && result player-dock-hidden PASS || result player-dock-hidden FAIL
ipc closeAll; settings '{}'
