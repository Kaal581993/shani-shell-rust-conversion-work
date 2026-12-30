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
