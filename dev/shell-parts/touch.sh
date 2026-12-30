# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=touch)
# ---- a finger (dev/vtouch.py, weston's test plugin): the shell's touch
#      gestures, run for real - niri offers no virtual touch device, so they
#      had only ever been parsed ----
VT="python3 /work/dev/vtouch.py"
sw=$(niri msg -j outputs | python3 -c "import json,sys; print(next(iter(json.load(sys.stdin).values()))['logical']['width'])")
if ! $VT wait 0 >/dev/null 2>&1; then
    result touch-finger-available FAIL "no weston_test: rebuild the image (dev/Containerfile)"
else
    result touch-finger-available PASS
    # the control centre: a finger swipes it away to the right
    ipc closeAll; sleep 0.3
    ipc toggleControlCenter
    waitfor "d['controlCenter']" 4
    sleep 0.8
    # mid-swipe the panel is where the finger has it
    $VT down $((sw - 300)) 520 move $((sw - 260)) 520 move $((sw - 200)) 520 move $((sw - 140)) 520
    mid=$(q "['controlCenterDrag']")
    python3 -c "import sys; sys.exit(0 if float('$mid') > 60 else 1)" && result touch-control-centre-follows-finger PASS "$mid px" \
        || result touch-control-centre-follows-finger FAIL "pulled $mid px with the finger 160 px along"
    $VT move $((sw - 20)) 520 up
    waitfor "not d['controlCenter']" 3 && result touch-swipe-closes-control-centre PASS \
        || result touch-swipe-closes-control-centre FAIL "still open after a swipe right"
    ipc closeAll; sleep 0.3
    # a short pull and let go: it settles back, still open
    ipc toggleControlCenter; waitfor "d['controlCenter']" 4; sleep 0.8
    $VT swipe $((sw - 300)) 520 $((sw - 250)) 520 150
    waitfor "d['controlCenterDrag'] == 0" 3 && [ "$(q "['controlCenter']")" = True ] \
        && result touch-short-pull-settles-back PASS || result touch-short-pull-settles-back FAIL "open $(q "['controlCenter']"), offset $(q "['controlCenterDrag']")"
    ipc closeAll; sleep 0.3
fi
