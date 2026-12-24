# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=quick-settings)
# ---- Quick Settings: whatever you open is what you see -----------------------------
# The power button opened its choices in the header while the panel scrolled to
# the (empty) details pane further down and moved the keyboard there; the sound
# devices did the same. Every section is opened here by its own control - the
# power button, the sliders' "More", each tile's details - from the far end of
# the panel and from its top, and it must then be on screen (Ui.quickView:
# shown, or its top at the panel's top when it is taller than the panel) with
# the keyboard inside it.
A11Y=${A11Y:-/testbed/lib/a11y_client.py}
VP="python3 /work/dev/vpointer.py"
if [ ! -f "$A11Y" ]; then
    result quick-settings SKIP "no a11y client mounted"
else
settings '{}'
sw=$(niri msg -j outputs | python3 -c "import json,sys; print(next(iter(json.load(sys.stdin).values()))['logical']['width'])")
sh_=$(niri msg -j outputs | python3 -c "import json,sys; print(next(iter(json.load(sys.stdin).values()))['logical']['height'])")
open_cc() { ipc closeAll; sleep 0.4; ipc toggleControlCenter; waitfor "d.get('controlCenter') or True" 1; sleep 1.0; }
# the panel to one end: the wheel over its middle (the sidebar's window is the screen)
to_end() { $VP move $((sw - 200)) $((sh_ / 2)) wheel "$1"; sleep 0.8; }
check() {  # NAME QUERY FROM
    open_cc
    [ "$3" = bottom ] && to_end 40
    timeout 20 python3 "$A11Y" press "$2" >/dev/null 2>&1 || { result "qs-open-$1-$3" FAIL "no control $2"; return; }
    if waitfor "d['quickView'].get('expanded') and (d['quickView'].get('shown') or d['quickView'].get('topShown')) and d['quickView'].get('focusIn')" 4; then
        result "qs-open-$1-$3" PASS "$(q "['quickView']")"
    else
        result "qs-open-$1-$3" FAIL "$(q "['quickView']")"
        shot "qs-$1-$3" 0.2
    fi
}
for from in bottom top; do
    check power "button:^Log out, restart or shut down$" $from
    check sound "button:^More: " $from
done
# every tile with details, as the panel lists them
open_cc
timeout 20 python3 "$A11Y" find "button: details$" 2>/dev/null | sed -n "s/.*'\(.*\) details'.*/\1/p" | sort -u > /tmp/qs-tiles
[ -s /tmp/qs-tiles ] && result qs-tiles-have-named-details PASS "$(tr '\n' ',' < /tmp/qs-tiles)" || result qs-tiles-have-named-details FAIL "$(timeout 20 python3 "$A11Y" find "button:details" 2>&1 | head -3 | tr '\n' ';')"
# some tiles' details are an app, not a section: the panel steps aside for it
elsewhere() {  # NAME QUERY STATE-EXPR
    open_cc; to_end 40
    timeout 20 python3 "$A11Y" press "$2" >/dev/null 2>&1
    waitfor "not d['controlCenter'] and $3" 5 && result "qs-open-$1" PASS || result "qs-open-$1" FAIL "cc $(q "['controlCenter']") $(q "['quickView']")"
    ipc closeAll; sleep 0.5
}
while IFS= read -r t; do
    k=$(echo "$t" | tr 'A-Z ' 'a-z-' | tr -cd 'a-z-')
    case "$t" in
        "Focus timer") elsewhere "tile-$k-opens-clocks" "button:^$t details$" "d['clocksShown'] and d['clocksTab'] == 'timer'" ;;
        Photo) elsewhere "tile-$k-opens-camera" "button:^$t details$" "d['cameraShown']" ;;
        # the input method's own settings app (fcitx5-configtool): the panel steps aside
        "Input method"|Keyboard) elsewhere "tile-$k-opens-its-settings" "button:^$t details$" "True" ;;
        *) check "tile-$k" "button:^$t details$" bottom ;;
    esac
done < /tmp/qs-tiles
ipc closeAll
fi
