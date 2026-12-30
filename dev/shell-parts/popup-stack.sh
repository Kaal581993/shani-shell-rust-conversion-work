# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=popup-stack)
# ---- the popup stack: one leaving, the rest stay put and close the gap ----
# Three apps' popups; one is closed (CloseNotification, as its app would).
# The other two cards must be the same cards - not rebuilt, which replays
# their slide-in from the edge as if they had just arrived.
ipc closeAll; sleep 0.3
b0=$(q "['popupCardsBuilt']")
id1=$(notify-send -p -a "Alpha" "First" "one")
notify-send -a "Beta" "Second" "two"
notify-send -a "Gamma" "Third" "three"
waitfor "d['popups'] >= 3" 5 || result popup-stack-shown FAIL "$(q "['popups']")"
sleep 0.8
b1=$(q "['popupCardsBuilt']")
gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications \
    --method org.freedesktop.Notifications.CloseNotification "$id1" >/dev/null
waitfor "d['popups'] == 2" 5 || result popup-stack-closed FAIL "$(q "['popups']")"
sleep 0.15; shot popup-stack-after-close 0
sleep 0.6
b2=$(q "['popupCardsBuilt']")
[ "$b2" = "$b1" ] && result popup-stack-keeps-cards PASS "built $((b1 - b0)), none again" \
    || result popup-stack-keeps-cards FAIL "built $((b1 - b0)) cards, then $((b2 - b1)) more when one closed"
ipc dismissAll; sleep 0.3

# ---- the control centre's list keeps its cards too: one arriving must not
#      make the others again (an open card's half-typed reply went with them) ----
ipc closeAll; sleep 0.3
notify-send -a "Alpha" "Held" "first"
notify-send -a "Beta" "Held too" "second"
sleep 0.5
ipc toggleControlCenter; sleep 1.2
c0=$(q "['centreCardsBuilt']")
notify-send -a "Gamma" "New" "third"
sleep 1.0
c1=$(q "['centreCardsBuilt']")
[ "$((c1 - c0))" = 1 ] && result centre-keeps-cards PASS || result centre-keeps-cards FAIL "one arrival made $((c1 - c0)) cards"
ipc dismissAll; sleep 0.3

# ---- a popup a finger drags a little and lets go settles back on a spring
#      (it jumped home in one frame); one dragged far goes ----
ipc closeAll; sleep 0.3
if python3 /work/dev/vtouch.py wait 0 >/dev/null 2>&1; then
    ipc dismissAll; waitfor "d['popups'] == 0" 3      # one card, alone: the finger lands on it
    notify-send -a "Swipe" "Drag me" "a short drag"
    waitfor "d['popups'] == 1" 5
    sleep 0.8
    sw=$(niri msg -j outputs | python3 -c "import json,sys; print(next(iter(json.load(sys.stdin).values()))['logical']['width'])")
    cx=$((sw - 220)); cy=120
    r0=$(q "['swipeReturns']")
    python3 /work/dev/vtouch.py swipe $cx $cy $((cx + 80)) $cy 200
    waitfor "d['swipeReturns'] > $r0" 3 && result popup-swipe-springs-back PASS || result popup-swipe-springs-back FAIL "no spring back after a short swipe"
    waitfor "d['popups'] >= 1" 2 && result popup-swipe-short-keeps-it PASS || result popup-swipe-short-keeps-it FAIL "a short swipe dismissed it"
    python3 /work/dev/vtouch.py swipe $cx $cy $((cx + 300)) $cy 200
    waitfor "d['popups'] == 0" 3 && result popup-swipe-far-dismisses PASS || result popup-swipe-far-dismisses FAIL "$(q "['popups']") left"
fi
ipc dismissAll; sleep 0.3
