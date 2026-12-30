# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=dock-cells)
# ---- the dock keeps its cells: focus moving between windows, or a title
#      changing, must not make every icon again (it reloaded them, dropped a
#      hover and replayed what each cell animates on arrival) ----
ipc closeAll; sleep 0.3
foot --app-id=dockcell-a sh -c 'sleep 120' >/dev/null 2>&1 &
foot --app-id=dockcell-b sh -c 'sleep 120' >/dev/null 2>&1 &
_n=0; until [ "$(niri msg -j windows | grep -c dockcell)" -ge 2 ] || [ $_n -ge 40 ]; do sleep 0.25; _n=$((_n+1)); done
sleep 1
ids=$(niri msg -j windows | python3 -c "import json,sys; print(' '.join(str(w['id']) for w in json.load(sys.stdin) if w['app_id'].startswith('dockcell')))")
c0=$(q "['dockCellsBuilt']")
for i in 1 2 3; do for id in $ids; do niri msg action focus-window --id "$id"; sleep 0.4; done; done
sleep 0.5
c1=$(q "['dockCellsBuilt']")
[ "$c1" = "$c0" ] && result dock-keeps-cells-on-focus PASS || result dock-keeps-cells-on-focus FAIL "6 focus changes made $((c1 - c0)) cells"
for id in $ids; do niri msg action close-window --id "$id"; done; sleep 0.5
