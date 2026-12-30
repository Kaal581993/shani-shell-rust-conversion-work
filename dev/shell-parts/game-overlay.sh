# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=game-overlay)
# ---- Super+G over a fullscreen window: the time, what plays, the volume and
#      the notifications fullscreen held back; drawn above the fullscreen app ----
ipc dismissAll 2>/dev/null; ipc closeAll
settings '{"quietWhileFullscreen": true}'
foot -a overlay-game -T "Overlay game" sleep 60 >/dev/null 2>&1 & GPID=$!
i=0; until niri msg -j focused-window 2>/dev/null | grep -q "Overlay game" || [ $i -ge 40 ]; do sleep 0.25; i=$((i+1)); done
niri msg action fullscreen-window; sleep 0.8
notify-send -a Chat "While you played" "a message that waited"
waitfor "'While you played' in d['quietHeld']" 5 >/dev/null
# Super+G's bind calls the same IPC (dev/niri/session.kdl); the harness calls it directly
ipc gameOverlay
waitfor "d['gameOverlay']" 4 \
    && result game-overlay-opens-over-fullscreen PASS || result game-overlay-opens-over-fullscreen FAIL "open $(q "['gameOverlay']")"
waitfor "'While you played' in d['gameOverlayListed']" 3 \
    && result game-overlay-shows-what-waited PASS "$(q "['quietHeld']")" \
    || result game-overlay-shows-what-waited FAIL "held $(q "['quietHeld']")"
shot game-overlay 0.4
# the overlay holds the keyboard, so niri names no focused window: the game is still there
niri msg -j windows | grep -q '"Overlay game"' \
    && result game-overlay-game-keeps-its-window PASS || result game-overlay-game-keeps-its-window FAIL "$(niri msg -j windows | head -c 200)"
wtype -k Escape; waitfor "not d['gameOverlay']" 3 && result game-overlay-escape-closes PASS || result game-overlay-escape-closes FAIL
kill $GPID 2>/dev/null; settings '{}'
