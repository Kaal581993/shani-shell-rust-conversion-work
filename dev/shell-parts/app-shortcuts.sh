# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=app-shortcuts)
# ---- an app's shortcuts for the whole desktop (bridge/portal_shortcuts.py and
#      Modules/Portal): the person is asked, niri watches the keys, the app hears
#      each press and release while another window is in front; allowed once is
#      allowed the next time, and Settings takes it back at once ----
A11Y=${A11Y:-/testbed/lib/a11y_client.py}
D=/tmp/app-shortcuts; rm -rf $D; mkdir -p $D
export SHANI_APP_SHORTCUTS="$HOME/.config/shani-shell/app-shortcuts.json"; rm -f "$SHANI_APP_SHORTCUTS"
SHANI_QS_CONFIG=/work/shani python3 /work/bridge/portal.py >/work/out/logs/portal-shortcuts.log 2>&1 & ppid=$!
sleep 1
CALL="python3 /work/dev/portal-shortcuts-call.py"
line() { k=0; until grep -q "$2" "$1" 2>/dev/null || [ $k -ge 30 ]; do sleep 0.2; k=$((k+1)); done; grep -q "$2" "$1"; }
ipc closeAll
foot -a shortcut-front sleep 120 >/dev/null 2>&1 &
# push to talk suggests free keys, mute suggests the overview's (Super+O)
$CALL org.example.Talk 40 push-to-talk=CTRL+ALT+F9 mute=LOGO+o > $D/a.out 2>&1 & apid=$!
waitfor "d['shortcutsAsked'] == 'org.example.Talk'" 8 && result app-shortcuts-asks PASS || result app-shortcuts-asks FAIL "$(cat $D/a.out; tail -3 /work/out/logs/portal-shortcuts.log)"
sleep 0.6; shot app-shortcuts-ask 0.4
# the clash is named and Allow waits for it: Enter (on Allow) answers nothing yet
wtype -k Return; sleep 0.6
[ "$(q "['shortcutsAsked']")" = "org.example.Talk" ] && [ ! -s $D/a.out ] && result app-shortcuts-clash-waits PASS || result app-shortcuts-clash-waits FAIL "$(cat $D/a.out)"
# press others for Mute, with keys the desktop has for itself: they are read, not run
timeout 20 python3 $A11Y press "button:^Keys for Mute" >/dev/null 2>&1; sleep 0.5
wtype -M ctrl -M shift -k F8 -m shift -m ctrl; sleep 0.6; shot app-shortcuts-chosen 0.3
timeout 20 python3 $A11Y press "button:^Allow$" >/dev/null 2>&1
line $D/a.out '^bound' ; [ "$(grep ^bound $D/a.out)" = "bound 0 push-to-talk=Ctrl + Alt + F9; mute=Ctrl + Shift + F8" ] \
    && result app-shortcuts-bound PASS || result app-shortcuts-bound FAIL "$(cat $D/a.out)"
wtype -M ctrl -M alt -P F9 -s 150 -p F9 -m alt -m ctrl
line $D/a.out '^deactivated push-to-talk' && grep -q '^activated push-to-talk' $D/a.out && result app-shortcuts-press-and-release PASS || result app-shortcuts-press-and-release FAIL "$(cat $D/a.out)"
# Settings lists it; taken back there, the keys are the desktop's again at once
waitfor "[a['app'] for a in d['shortcutApps']] == ['org.example.Talk']" 5 && result app-shortcuts-listed PASS || result app-shortcuts-listed FAIL "$(q "['shortcutApps']")"
# the same app again: remembered, nobody is asked
$CALL org.example.Talk 3 push-to-talk=CTRL+ALT+F9 mute=LOGO+o > $D/b.out 2>&1
grep -q '^bound 0 push-to-talk=Ctrl + Alt + F9; mute' $D/b.out && [ "$(q "['shortcutsAsked']")" = "" ] && result app-shortcuts-remembered PASS || result app-shortcuts-remembered FAIL "$(cat $D/b.out)"
ipc settingsCategory input; sleep 2; shot app-shortcuts-settings 0.4; ipc closeAll
ipc portalForgetShortcuts org.example.Talk
line $D/a.out '^changed 0' && result app-shortcuts-taken-back PASS || result app-shortcuts-taken-back FAIL "$(cat $D/a.out)"
n=$(grep -c '^activated' $D/a.out); wtype -M ctrl -M alt -k F9 -m alt -m ctrl; sleep 0.8
[ "$(grep -c '^activated' $D/a.out)" = "$n" ] && result app-shortcuts-silent-after PASS || result app-shortcuts-silent-after FAIL "$(cat $D/a.out)"
kill $apid 2>/dev/null
# refused: nothing is bound, and it is not asked again
$CALL org.example.Spy 1 log=CTRL+ALT+F7 > $D/c.out 2>&1 &
waitfor "d['shortcutsAsked'] == 'org.example.Spy'" 8; sleep 0.5
timeout 20 python3 $A11Y press "button:^Don't allow$" >/dev/null 2>&1; line $D/c.out '^bound'
grep -q '^bound 0 $' $D/c.out && result app-shortcuts-refused PASS || result app-shortcuts-refused FAIL "$(cat $D/c.out)"
kill $ppid 2>/dev/null; pkill -f "foot -a shortcut-front" 2>/dev/null; ipc closeAll
