# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=emergency)
# ---- Emergency: the country's numbers, the person's contacts and medical
#      notes - in Calls, and on the lock screen without the password ----
ipc closeAll
settings '{"emergencyCountry": "IN", "emergencyContacts": [{"name": "Asha", "number": "+919800000001"}], "medicalInfo": "Allergic to penicillin"}'
ipc emergency
waitfor "d['emergencyShown']" 4 >/dev/null
A=/testbed/lib/a11y_client.py
timeout 20 python3 $A find "button:^108  ·  Ambulance$" >/dev/null 2>&1 \
    && result emergency-numbers-for-the-country PASS || result emergency-numbers-for-the-country FAIL "no 108 Ambulance button"
shot emergency 0.4
# unlocked, a number fills the dial pad; nothing is dialled until Call
timeout 20 python3 $A press "button:^112  ·  Emergency$" >/dev/null 2>&1
waitfor "d['emergencyCalled'] == '112' and not d['emergencyShown']" 4 \
    && result emergency-number-opens-the-dial-pad PASS || result emergency-number-opens-the-dial-pad FAIL "called '$(q "['emergencyCalled']")', still open $(q "['emergencyShown']")"
ipc closeAll
# on the lock screen: the card without the password (no modem here: it says to use a phone)
echo 'root:shani-test' | chpasswd     # the main script sets it; a solo run of this part has none
ipc lock; waitfor "d['locked']" 4 >/dev/null; sleep 1
timeout 20 python3 $A press "button:^Emergency$" >/dev/null 2>&1; sleep 0.8
timeout 20 python3 $A find "button:^Back$" >/dev/null 2>&1 && timeout 10 python3 $A find "list item:^Asha" >/dev/null 2>&1 \
    && result emergency-on-the-lock-screen PASS || result emergency-on-the-lock-screen FAIL "no emergency card on the lock screen"
shot emergency-lock 0.4
# Escape (or starting to type the password) puts the password back
wtype -k Escape; sleep 0.5
timeout 10 python3 $A find "button:^Back$" >/dev/null 2>&1 && result emergency-escape-back-to-password FAIL "the card is still up" \
    || result emergency-escape-back-to-password PASS
unlock
settings '{}'
