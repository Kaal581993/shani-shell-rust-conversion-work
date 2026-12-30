# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=motion)
# ---- one scale of motion, and what reduce motion keeps ----
# Theme.dur's steps go through the pace (Settings > Windows > Speed); with
# reduce motion, movement stops (0) but a fade stays, short (140 ms): nothing
# pops in. tests/test_motion_tokens.py keeps animations on the scale.
settings '{"reduceMotion": false, "winSpeed": 1}'
waitfor "d['motionSample'] == 220 and d['fadeSample'] == 220" 5 \
    && result motion-scale-normal PASS || result motion-scale-normal FAIL "$(q "['motionSample'], d['fadeSample']")"
settings '{"reduceMotion": false, "winSpeed": 1.5}'
waitfor "d['motionSample'] == 330 and d['fadeSample'] == 330" 5 \
    && result motion-scale-follows-pace PASS || result motion-scale-follows-pace FAIL "$(q "['motionSample'], d['fadeSample']")"
settings '{"reduceMotion": true, "winSpeed": 1}'
waitfor "d['motionSample'] == 0 and d['fadeSample'] == 140" 5 \
    && result motion-reduce-keeps-fades PASS || result motion-reduce-keeps-fades FAIL "$(q "['motionSample'], d['fadeSample']")"
settings '{}'; sleep 0.5
# the launcher's results come in one section after another as it opens -
# and every section ends fully there (a cascade left halfway is a blank list)
ipc closeAll; sleep 0.3
s0=$(q "['launcherStaggered']")
ipc toggleLauncher
waitfor "d['launcher'] and d['launcherStaggered'] >= $s0 + 2" 3 && result motion-launcher-cascade PASS "$(( $(q "['launcherStaggered']") - s0 )) sections" \
    || result motion-launcher-cascade FAIL "$(q "['launcherStaggered']") (was $s0)"
sleep 0.6; shot motion-launcher-after-cascade 0
ipc closeAll; sleep 0.3
