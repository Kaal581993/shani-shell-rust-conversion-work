# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=hot-corners)
# ---- a corner that keeps the screen awake while the pointer rests in it ----
# Through the real pointer (dev/vpointer.py): the bottom-right corner set to
# "keep awake", dimming after 4 s. Resting in the corner past that, the screen
# does not dim; leaving it, the count starts again and the screen dims.
VP="python3 /work/dev/vpointer.py"
ipc setting dimAfter 4; ipc setting dimAfterBattery 4
ipc setting hotCornerBottomRight awake
sleep 0.8
$VP move 960 500; sleep 0.3
$VP move 1919 1079
waitfor "d['cornerHold'] and d['idleAwake']" 3 \
    && result corner-awake-holds PASS || result corner-awake-holds FAIL "hold=$(q "['cornerHold']") awake=$(q "['idleAwake']")"
sleep 6
[ "$(q "['dimmed']")" = False ] && result corner-awake-no-dim PASS || result corner-awake-no-dim FAIL "dimmed while held"
$VP move 960 500
waitfor "not d['cornerHold']" 3 && result corner-awake-releases PASS || result corner-awake-releases FAIL "$(q "['cornerHold']")"
waitfor "d['dimmed']" 9 && result corner-awake-then-dims PASS || result corner-awake-then-dims FAIL "never dimmed after leaving"
$VP move 900 450; sleep 0.5
ipc setting hotCornerBottomRight none
ipc setting dimAfter 240; ipc setting dimAfterBattery 120
waitfor "not d['dimmed']" 4 || true
