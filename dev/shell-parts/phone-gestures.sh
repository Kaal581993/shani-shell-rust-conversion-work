# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=phone-gestures)
# ---- a phone got around by finger (Modules/PhoneNav/HomeBar) -----------------
# Run with SHANI_WIDTH=412 SHANI_SCREEN=915, and the other way round. A real
# touch (dev/vtouch.py) on the home bar, the left edge and a picture.
settings '{"formFactors": {"winit": "phone"}}'
waitfor "d['formFactor'] == 'phone' and d['homeBar']" 6 && result gestures-home-bar PASS || result gestures-home-bar FAIL
ipc dismissAll; ipc closeAll; sleep 1
VT="python3 /work/dev/vtouch.py"
W=${SHANI_WIDTH:-412}; H=${SHANI_SCREEN:-915}; X=$((W / 2)); Y=$((H - 8))
here() { niri msg -j windows | python3 -c 'import json,sys
ws=[w for w in json.load(sys.stdin) if w["is_focused"]]; print(ws[0]["app_id"] if ws else "none")'; }
is() { i=0; while [ "$(here)" != "$1" ] && [ $i -lt 16 ]; do sleep 0.25; i=$((i+1)); done; [ "$(here)" = "$1" ]; }
for a in one two three; do foot --app-id=g-$a sh -c 'sleep 120' >/dev/null 2>&1 & is g-$a; done
$VT swipe $((X - 60)) $Y $((X + 60)) $Y 150
is g-two && result gestures-along-is-the-app-before PASS || result gestures-along-is-the-app-before FAIL "$(here)"
sleep 0.5; $VT swipe $((X - 60)) $Y $((X + 60)) $Y 150
is g-one && result gestures-along-again-goes-further PASS || result gestures-along-again-goes-further FAIL "$(here)"
sleep 0.5; $VT swipe $((X + 60)) $Y $((X - 60)) $Y 150
is g-two && result gestures-other-way-comes-back PASS || result gestures-other-way-comes-back FAIL "$(here)"
# a press that goes nowhere does nothing
$VT tap $X $Y; sleep 0.6
is g-two && result gestures-tap-is-nothing PASS || result gestures-tap-is-nothing FAIL "$(here)"
# held up: the open apps, before the finger lifts
$VT down $X $Y move $X $((Y - 40)) move $X $((Y - 90)) wait 900
q "['overview']" >/dev/null 2>&1
niri msg -j overview-state | grep -q true && result gestures-up-and-pause-is-the-open-apps PASS \
    || result gestures-up-and-pause-is-the-open-apps FAIL
$VT up; niri msg action close-overview; sleep 0.6
# a short quick flick is enough
$VT swipe $X $Y $X $((Y - 40)) 60
is none && result gestures-flick-up-is-home PASS || result gestures-flick-up-is-home FAIL "$(here)"
waitfor "d['dockShown']" 4 && result gestures-dock-is-home PASS || result gestures-dock-is-home FAIL
shot phone-gestures-home 0.6
$VT swipe $X $Y $X $((Y - 150)) 250
waitfor "d['launcher']" 4 && result gestures-up-from-home-is-every-app PASS || result gestures-up-from-home-is-every-app FAIL
# in from the left edge: Back, with its arrow beside the finger
$VT down 2 $((H / 2)) move 40 $((H / 2)) move 90 $((H / 2))
shot phone-gestures-back 0.2
$VT up
# the keyboard first if it is up, and it stays away; then the list
if waitfor "not d['launcher']" 1; then :; else
    sleep 1; [ "$(q "['osk']")" = False ] && result gestures-back-keeps-the-keyboard-away PASS || result gestures-back-keeps-the-keyboard-away FAIL
    $VT swipe 2 $((H / 2)) 90 $((H / 2)) 200
fi
waitfor "not d['launcher']" 4 && result gestures-left-edge-is-back PASS || result gestures-left-edge-is-back FAIL "$(q "['lastSwipe'], d['osk'], d['launcher']" 2>&1 | tail -1)"
pkill -f 'foot --app-id=g-'; sleep 0.5
# pictures: a flick is the next one, down closes
P=/tmp/gest-pics; rm -rf $P; mkdir -p $P; cp /work/assets/shani-dark.jpg $P/a.jpg; cp /work/assets/shani-dark.jpg $P/b.jpg
SHANI_QS_CONFIG=/work/shani python3 /work/bin/shani app image-viewer $P/a.jpg >/dev/null 2>&1; sleep 2
waitfor "d['viewerFile'].endswith('a.jpg')" 4
$VT pinch $X $((H / 2)) 80 260 400; sleep 0.4
waitfor "d['viewerZoom'] > 1.5" 3 && result gestures-pinch-zooms-in PASS "$(q "['viewerZoom']")" || result gestures-pinch-zooms-in FAIL "$(q "['viewerZoom']")"
shot phone-gestures-pinched 0.2
$VT pinch $X $((H / 2)) 300 60 400; sleep 0.4
waitfor "d['viewerZoom'] <= 1.05" 3 && result gestures-pinch-zooms-out PASS || result gestures-pinch-zooms-out FAIL "$(q "['viewerZoom']")"
waitfor "d['viewerFile'].endswith('a.jpg')" 1 && result gestures-pinch-keeps-the-picture PASS || result gestures-pinch-keeps-the-picture FAIL "$(q "['viewerFile']")"
$VT swipe $((X + 90)) $((H / 2)) $((X - 60)) $((H / 2)) 150
waitfor "d['viewerFile'].endswith('b.jpg')" 3 && result gestures-flick-is-the-next-picture PASS || result gestures-flick-is-the-next-picture FAIL "$(q "['viewerFile']")"
sleep 0.4; $VT swipe $X $((H / 2 - 60)) $X $((H / 2 + 90)) 150
waitfor "d['viewerFile'] == ''" 3 && result gestures-down-closes-the-picture PASS || result gestures-down-closes-the-picture FAIL "$(q "['viewerFile']")"
# on its side a page taller than the window scrolls under a finger (AppWindow.lowHeight)
if [ "$W" -gt "$H" ]; then
    ipc closeAll; sleep 0.5; SHANI_QS_CONFIG=/work/shani python3 /work/bin/shani app contacts >/dev/null 2>&1; sleep 1.5
    shot phone-low-top 0.2; $VT swipe $((X * 3 / 2)) $((H - 60)) $((X * 3 / 2)) $((H / 3)) 300; sleep 1; shot phone-low-scrolled 0.2
    # the rows under the header, not the clock in the bar
    n=$(ffmpeg -loglevel error -i /work/out/shots/phone-low-top.png -i /work/out/shots/phone-low-scrolled.png \
        -filter_complex "[0]crop=iw:ih/2:0:ih/3[a];[1]crop=iw:ih/2:0:ih/3[b];[a][b]blend=all_mode=difference,format=gray" -frames:v 1 -f rawvideo - | python3 -c "import sys; print(sum(v > 40 for v in sys.stdin.buffer.read()))")
    [ "$n" -gt 2000 ] && result gestures-low-page-scrolls PASS || result gestures-low-page-scrolls FAIL "$n points moved"
fi
# the keys, for who prefers them
settings '{"formFactors": {"winit": "phone"}, "homeBar": false}'
waitfor "not d['homeBar']" 4 && result gestures-keys-come-back PASS || result gestures-keys-come-back FAIL
shot phone-gestures-keys 0.5
ipc closeAll; settings '{}'
