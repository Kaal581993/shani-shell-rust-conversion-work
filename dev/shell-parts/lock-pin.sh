# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=lock-pin)
# ---- a PIN on the lock screen (Services/LockPin), and the message under it ----
P=/work/bridge/lock-pin.py; echo 'root:shani-test' | chpasswd
export XDG_STATE_HOME="${XDG_STATE_HOME:-/root/.local/state}"
settings '{"lockScreenMessage": "If found, please call 555 0100"}'
# set as a person does, in Settings, with the password first
ipc settingsAt privacy "Lock screen"; sleep 1.5
AC="${A11Y:-/testbed/lib/a11y_client.py}"
press() { timeout 20 python3 "$AC" press "$1" >/dev/null 2>&1; }
press "button:^Set a PIN$"; sleep 0.6
wtype "wrong" -k Return; sleep 0.2; wtype "2580" -k Return; sleep 0.2; wtype "2580" -k Return; sleep 4
[ "$(q "['lockPinSet']")" = False ] && result pin-needs-the-password PASS || result pin-needs-the-password FAIL
shot lock-pin-settings 0.2
press "button:^Cancel$"; sleep 0.4; press "button:^Set a PIN$"; sleep 0.6
wtype "shani-test" -k Return; sleep 0.2; wtype "2580" -k Return; sleep 0.2; wtype "2580" -k Return
waitfor "d['lockPinSet']" 6 && result pin-set-in-settings PASS || result pin-set-in-settings FAIL
ipc closeAll; sleep 0.5
f=$(find "$XDG_STATE_HOME" -name lock-pin.json | head -1)
# (not a search for "2580": four digits turn up in random hex now and then)
kept() { python3 -c "import json,sys; d=json.load(open(sys.argv[1])); sys.exit(not (sorted(d) == ['hash','length','salt','wrong'] and len(d['hash']) == 128 and d['length'] == 4 and d['wrong'] == 0))" "$f"; }
[ "$(stat -c %a "$f")" = 600 ] && kept && result pin-kept-private PASS || result pin-kept-private FAIL "$(stat -c %a "$f")"
locks() { ipc lock; waitfor "d['locked'] and d['lockSecure']" 6; sleep 1; }
locks; shot lock-pin 0.3
wtype 2580; waitfor "not d['locked']" 5 && result pin-unlocks PASS || result pin-unlocks FAIL "$(q "['lockMessage']")"
# a password still works in the same field
locks; wtype "shani-test" -k Return; waitfor "not d['locked']" 6 && result pin-password-still-works PASS || result pin-password-still-works FAIL "$(q "['lockMessage']")"
# five wrong ones: off, the right one too, until the password
locks; for i in 1 2 3 4 5; do wtype 9753; sleep 1; done
[ "$(q "['lockPinLeft']")" = 0 ] && [ "$(q "['locked']")" = True ] && result pin-five-wrong-turns-it-off PASS || result pin-five-wrong-turns-it-off FAIL "$(q "['lockPinLeft']")"
shot lock-pin-off 0.2
wtype 2580 -k Return; sleep 4; [ "$(q "['locked']")" = True ] && result pin-right-one-too-late PASS || result pin-right-one-too-late FAIL
unlock; waitfor "d['lockPinLeft'] == 5" 4 && result pin-back-after-the-password PASS || result pin-back-after-the-password FAIL "$(q "['lockPinLeft']")"
# the pad, on a phone
settings '{"lockScreenMessage": "If found, please call 555 0100", "formFactors": {"winit": "phone"}}'; waitfor "d['formFactor'] == 'phone'" 5
locks; shot lock-pin-pad 0.4
for k in 2 5 8 0; do press "button:^$k$"; done
waitfor "not d['locked']" 5 && result pin-pad-unlocks PASS || { result pin-pad-unlocks FAIL "$(q "['lockMessage']")"; unlock; }
python3 $P clear >/dev/null; settings '{}'
