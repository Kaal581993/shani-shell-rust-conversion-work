# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=leaving)
# ---- logging out does not throw work away (Services/Leaving) ----
# An app with unsaved work (dev/unsaved-app.py) holds the log out until it is
# saved; "Stay signed in" keeps the session; with nothing open it goes at once.
# The end itself is dev/fake-leave.sh: it writes what was asked.
L=/tmp/unsaved.log; A=/tmp/unsaved-answer; LEFT=/tmp/shani-left
AC="${A11Y:-/testbed/lib/a11y_client.py}"
rm -f $L $A $LEFT; ipc closeAll
editor() { rm -f $A; python3 /work/dev/unsaved-app.py $L >/dev/null 2>&1 & i=0
    until niri msg -j windows | grep -q "Letter" || [ $i -ge 40 ]; do sleep 0.25; i=$((i+1)); done; }
editor; foot --app-id=plain sh -c 'sleep 120' >/dev/null 2>&1 & sleep 2
ipc logout
waitfor "len(d['leavingFor']) == 1" 6 && result leaving-says-who-it-waits-for PASS "$(q "['leavingFor']")" || result leaving-says-who-it-waits-for FAIL "$(q "['leaving'], d['leavingFor']")"
grep -q asked $L 2>/dev/null && result leaving-asks-the-app PASS || result leaving-asks-the-app FAIL
[ ! -e $LEFT ] && result leaving-waits-for-unsaved-work PASS || result leaving-waits-for-unsaved-work FAIL "$(cat $LEFT)"
niri msg -j windows | grep -q '"plain"' && result leaving-closes-the-others FAIL || result leaving-closes-the-others PASS
shot leaving 0.4
timeout 20 python3 "$AC" press "button:^Stay signed in$" >/dev/null 2>&1
waitfor "d['leaving'] == ''" 3; sleep 1
niri msg -j windows | grep -q Letter && [ ! -e $LEFT ] && result leaving-can-be-called-off PASS || result leaving-can-be-called-off FAIL
ipc logout; waitfor "len(d['leavingFor']) == 1" 6; touch $A
i=0; until [ -e $LEFT ] || [ $i -ge 30 ]; do sleep 0.2; i=$((i+1)); done
[ "$(cat $LEFT 2>/dev/null)" = logout ] && result leaving-goes-on-once-saved PASS || result leaving-goes-on-once-saved FAIL "$(cat $LEFT 2>&1)"
rm -f $LEFT; editor; ipc logout; waitfor "len(d['leavingFor']) == 1" 6
timeout 20 python3 "$AC" press "button:^Log out anyway$" >/dev/null 2>&1; sleep 1
[ "$(cat $LEFT 2>/dev/null)" = logout ] && result leaving-anyway PASS || result leaving-anyway FAIL
touch $A; sleep 1; rm -f $LEFT
ipc logout; i=0; until [ -e $LEFT ] || [ $i -ge 15 ]; do sleep 0.2; i=$((i+1)); done
[ -e $LEFT ] && result leaving-is-quick-with-nothing-open PASS "$((i * 200)) ms" || result leaving-is-quick-with-nothing-open FAIL
rm -f $LEFT
