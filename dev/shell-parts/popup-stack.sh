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
ipc clearNotifications 2>/dev/null; ipc closeAll; sleep 0.3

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
ipc clearNotifications 2>/dev/null; ipc closeAll; sleep 0.3
