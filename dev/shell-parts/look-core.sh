# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=look-core)
# ---- the surfaces people look at most, photographed in a lived-in state: the
#      launcher over a window, the Overview with two workspaces, and Settings
#      (a category, the sound page, About). For looking, not judging: the
#      results only say each surface opened; the pictures are out/shots/look-*.
foot --app-id=look-one sh -c 'sleep 300' >/dev/null 2>&1 &
sleep 1.5
niri msg action focus-workspace-down >/dev/null 2>&1
foot --app-id=look-two sh -c 'sleep 300' >/dev/null 2>&1 &
sleep 1.5
niri msg action focus-workspace-up >/dev/null 2>&1; sleep 0.5

ipc closeAll; ipc launcher ""
waitfor "d['launcher']" 5 && result look-launcher PASS || result look-launcher FAIL "$(q "['launcher']")"
shot look-launcher 1.0
ipc closeAll; sleep 0.4

niri msg action open-overview; sleep 1.2
waitfor "d['overview']" 5 && result look-overview PASS || result look-overview FAIL "$(q "['overview']")"
shot look-overview 0.5
# the search, tools and hints stay above the half-size workspaces
waitfor "d['overviewSearchHeight'] > 0 and d['overviewSearchHeight'] <= d['overviewRoomAbove']" 3 \
    && result look-overview-clears-workspaces PASS "$(q "['overviewSearchHeight'], d['overviewRoomAbove']")" \
    || result look-overview-clears-workspaces FAIL "$(q "['overviewSearchHeight'], d['overviewRoomAbove']")"
niri msg action close-overview; sleep 0.6

for cat in "" sound about; do
    ipc settingsCategory "$cat"; sleep 1.5
    waitfor "d['settingsOpen']" 5 && result look-settings-${cat:-home} PASS || result look-settings-${cat:-home} FAIL
    shot look-settings-${cat:-home} 0.5
done
ipc closeAll
pkill -f 'app-id=look-' 2>/dev/null || true
