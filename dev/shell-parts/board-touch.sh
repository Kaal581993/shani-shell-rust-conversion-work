# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=board-touch)
# ---- a classroom board under many hands (dev/vtouch.py) ----
# Two people writing at once, a hand resting on the board, a finger writing
# beside it, and the hand that wipes. The contacts carry no size, as on most
# infrared panels (the harness cannot send one: tests/test_pen.py has those).
settings '{"formFactors": {"winit": "board"}}'
waitfor "d['formFactor'] == 'board'" 5
VT="python3 /work/dev/vtouch.py"
strokes() { q "['whiteboardStrokes']"; }
ipc whiteboard true; waitfor "d['whiteboard']" 4; sleep 0.6
$VT swipes 2 400 200 400 420 400; sleep 0.3
[ "$(strokes)" = 2 ] && result board-two-write-at-once PASS || result board-two-write-at-once FAIL "$(strokes) lines"
$VT palm 900 400 500; sleep 0.3
[ "$(strokes)" = 2 ] && result board-resting-hand-draws-nothing PASS || result board-resting-hand-draws-nothing FAIL "$(strokes) lines"
# the hand down (fingers 1-5), a finger (0) writing above it
$VT down@1 900 500 down@2 922 486 down@3 880 488 down@4 914 520 down@5 884 518 wait 300 \
    down@0 760 330 move@0 800 340 move@0 850 330 move@0 880 340 up@0 up@1 up@2 up@3 up@4 up@5; sleep 0.3
[ "$(strokes)" = 3 ] && result board-writes-beside-its-hand PASS || result board-writes-beside-its-hand FAIL "$(strokes) lines"
shot board-touch-written 0.3
# wiping does nothing until asked for, then rubs out
$VT wipe 300 300 1000 335 500; sleep 0.3
[ "$(strokes)" = 3 ] && result board-wipe-is-off-at-first PASS || result board-wipe-is-off-at-first FAIL "$(strokes) lines"
settings '{"formFactors": {"winit": "board"}, "palmErases": true}'; sleep 0.6
$VT wipe 300 300 1000 335 500; sleep 0.3
[ "$(strokes)" = 0 ] && result board-hand-wipes PASS || result board-hand-wipes FAIL "$(strokes) lines left"
shot board-touch-wiped 0.3
ipc whiteboard false; ipc closeAll; settings '{}'
