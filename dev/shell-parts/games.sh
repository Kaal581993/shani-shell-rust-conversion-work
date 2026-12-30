# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=games)
# ---- Games: Minesweeper's first click opens an area; Solitaire deals and a
#      click on the stock turns a card; both drawn by the shell ----
ipc closeAll
ipc gamesPick mines; ipc gamesOpen
waitfor "d['gamesShown']" 5 >/dev/null
A=/testbed/lib/a11y_client.py
timeout 20 python3 $A press "button:^closed$" >/dev/null 2>&1; sleep 0.6
waitfor "d['gamesState'] in ('playing', 'won')" 4 \
    && result games-mines-first-click-opens PASS "$(q "['gamesState']")" \
    || result games-mines-first-click-opens FAIL "state '$(q "['gamesState']")'"
# what the cells say, not only the game's state: they once stayed "closed" on screen after a move
timeout 20 python3 $A find "button:^(empty|[1-8])$" >/dev/null 2>&1 \
    && result games-mines-cells-show-opened PASS || result games-mines-cells-show-opened FAIL "no cell reads as opened"
shot games 0.3
ipc gamesPick solitaire; sleep 1
timeout 20 python3 $A find "button:^Stock, 24 cards" >/dev/null 2>&1 \
    && result games-solitaire-deals PASS || result games-solitaire-deals FAIL "no full stock"
timeout 20 python3 $A press "button:^Stock, 24 cards" >/dev/null 2>&1; sleep 0.5
timeout 20 python3 $A find "button:^Stock, 23 cards" >/dev/null 2>&1 && timeout 10 python3 $A find "button:^Waste: " >/dev/null 2>&1 \
    && result games-solitaire-turns-a-card PASS || result games-solitaire-turns-a-card FAIL "the stock did not turn"
shot games-solitaire 0.3
ipc closeAll
