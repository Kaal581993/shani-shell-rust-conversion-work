# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=shortcuts-sheet)
# ---- Super+Shift+/: every shortcut in one sheet - the desktop's (niri's
#      binds) and the app in front's own (its menus' accelerators) ----
GDK_BACKEND=wayland python3 /work/dev/menubar-app.py >/dev/null 2>&1 & SPID=$!
i=0; until niri msg -j focused-window 2>/dev/null | grep -q "Menu bar test" || [ $i -ge 40 ]; do sleep 0.25; i=$((i+1)); done
sleep 0.5
ipc shortcuts
waitfor "d['shortcutsSheet'] and d['shortcutsDesktop'] >= 10 and d['shortcutsApp'] >= 1" 10 \
    && result shortcuts-sheet-desktop-and-app PASS "$(q "['shortcutsDesktop']") desktop, $(q "['shortcutsApp']") in the app" \
    || result shortcuts-sheet-desktop-and-app FAIL "open $(q "['shortcutsSheet']"), desktop $(q "['shortcutsDesktop']"), app $(q "['shortcutsApp']")"
shot shortcuts-sheet 0.4
wtype -k Escape; waitfor "not d['shortcutsSheet']" 3 && result shortcuts-sheet-escape-closes PASS || result shortcuts-sheet-escape-closes FAIL
ipc closeAll
kill $SPID 2>/dev/null
