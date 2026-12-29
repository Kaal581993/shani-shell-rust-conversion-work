# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=outside-text)
# ---- text from outside is text: a stranger's <img src> is never fetched ----
# A Qt Text with no textFormat is AutoText: anything that looks like HTML is
# rendered, and an <img src="http://..."> is fetched (measured). A web page sets
# its own window title; anyone sends a notification. A local server records
# every request; nothing may reach it.
rm -f /tmp/markup-probe.log
( cd /tmp && exec python3 -m http.server 8099 --bind 127.0.0.1 ) > /tmp/markup-probe.log 2>&1 &
MP_HTTP=$!
sleep 1
img() { printf '<img src="http://127.0.0.1:8099/%s.png">' "$1"; }
foot -a markup-probe -T "Page $(img window-title)" sleep 120 >/dev/null 2>&1 &
waitfor "d['windows'] >= 1" 8 || true
i=0; until id_=$(niri msg -j windows | python3 -c "import json,sys; print(next(w['id'] for w in json.load(sys.stdin) if w['app_id']=='markup-probe'))" 2>/dev/null) || [ $i -ge 20 ]; do sleep 0.2; i=$((i+1)); done
niri msg action focus-window --id "$id_" >/dev/null 2>&1
sleep 1.5; shot markup-bar 0.2
ipc switcher; sleep 1.5; shot markup-switcher 0.2; ipc closeAll
ipc launcher "Page"; sleep 1.5; shot markup-launcher 0.2; ipc closeAll
notify-send -a "Messages" "Asha $(img notification-summary)" "Lunch? $(img notification-body)"
sleep 2; shot markup-popup 0.2
# a notification names its own icon and picture: a URL is not drawn (an Image
# fetches it), a path or a theme name is
# (one each: with both, the picture is drawn and the icon is not)
notify-send -a "Relay" -i "http://127.0.0.1:8099/notification-icon.png" "Message from Ravi" "hi"
sleep 2; shot markup-popup-icon 0.2
notify-send -a "Relay" -h "string:image-path:http://127.0.0.1:8099/notification-picture.png" "Photo from Ravi" "look"
sleep 2; shot markup-popup-picture 0.2
# the server is up and recording: a request it must see (else nothing fetched
# would pass by default)
python3 -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8099/control.png', timeout=3)" 2>/dev/null
sleep 1
kill $MP_HTTP 2>/dev/null
GOT=$(grep -oE 'GET /[a-z-]+\.png' /tmp/markup-probe.log | sed 's|GET /||; s|\.png||' | grep -vx control | sort -u | tr '\n' ' ')
echo "  fetched: ${GOT:-nothing}"
if ! grep -q 'GET /control.png' /tmp/markup-probe.log; then
    result outside-text-never-fetches FAIL "the recording server saw nothing, not even the control"
else
    [ -z "$GOT" ] && result outside-text-never-fetches PASS || result outside-text-never-fetches FAIL "fetched: $GOT"
fi
pkill -f "markup-probe" 2>/dev/null
# leave no popups behind: the next part counts and presses its own
ipc dismissAll 2>/dev/null; ipc closeAll
