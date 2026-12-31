# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=window-front)
# ---- an app opened from a floating one comes up in front of it (Niri.inFront) ----
# niri keeps floating windows over tiled ones, focused or not: the Text Editor
# opened from Settings was behind it.
win() { niri msg -j windows | python3 -c "import json,sys
w=[w for w in json.load(sys.stdin) if '$1' in w['title']]
print(w and ('floating' if w[0]['is_floating'] else 'tiled')+(' focused' if w[0]['is_focused'] else '') or 'none')"; }
until_win() { i=0; until [ "$(win "$1")" = "$2" ] || [ $i -ge 20 ]; do sleep 0.2; i=$((i+1)); done; [ "$(win "$1")" = "$2" ]; }
echo one > /tmp/front-a.txt; echo two > /tmp/front-b.txt
# on a phone every window is tiled over the whole screen: in front is having the focus
front="floating focused"; [ "${SHANI_WIDTH:-1920}" -lt 600 ] && front="tiled focused"
ipc closeAll; sleep 0.5
ipc textEditorOpen /tmp/front-a.txt
until_win front-a "tiled focused" && result front-alone-it-tiles PASS || result front-alone-it-tiles FAIL "$(win front-a)"
# asked for again from Settings, already open and tiled
ipc settingsAt privacy "Lock screen"; until_win Settings "$front"; sleep 0.5
ipc textEditorOpen /tmp/front-b.txt
until_win front-b "$front" && result front-open-one-comes-forward PASS || result front-open-one-comes-forward FAIL "$(win front-b)"
ipc closeAll; until_win front none; sleep 0.5
# opened new from Settings
ipc settingsAt privacy "Lock screen"; until_win Settings "$front"; sleep 0.5
ipc textEditorOpen /tmp/front-a.txt
until_win front-a "$front" && result front-new-one-is-over-settings PASS || result front-new-one-is-over-settings FAIL "$(win front-a)"
shot window-front 0.6
ipc closeAll; until_win Settings none; sleep 0.5
# a Settings button for an app that is open already: it comes forward too
ipc logsOpen; until_win Logs "$front"
ipc settingsAt journal "Read the log"; until_win Settings "$front"; sleep 1.5
timeout 20 python3 /testbed/lib/a11y_client.py press "list item:^Open Logs" >/dev/null 2>&1
until_win Logs "$front" && result front-settings-button-raises PASS || result front-settings-button-raises FAIL "Logs: $(win Logs), Settings: $(win Settings)"
ipc closeAll; until_win Settings none; sleep 0.5
# somebody else's app is placed by niri, as ever
ipc settingsAt privacy "Lock screen"; until_win Settings "$front"; sleep 0.5
foot -T front-other sh -c 'sleep 60' >/dev/null 2>&1 &
until_win front-other "tiled focused" && result front-other-apps-left-alone PASS || result front-other-apps-left-alone FAIL "$(win front-other)"
pkill -f front-other; ipc closeAll; sleep 0.3
