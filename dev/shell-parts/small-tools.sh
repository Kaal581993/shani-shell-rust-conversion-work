# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=small-tools)
# ---- the display switch, the sleep timer, codes from the camera, tables in Quick
#      Look and the hardware list. The session has one screen, so two are pretended ----
A11Y=${A11Y:-/testbed/lib/a11y_client.py}
ipc closeAll
ipc displaySwitch; waitfor "d['displaySwitch']" 4; sleep 0.5; shot display-switch-one 0.2
ipc closeAll
two='{"outputs":[{"name":"eDP-1","label":"Built-in","on":true,"x":0,"y":0,"width":1600,"height":1000,"scale":1,"modes":[],"mode":""},{"name":"DP-2","label":"TV","on":true,"x":1600,"y":0,"width":1920,"height":1080,"scale":1,"modes":[],"mode":""}]}'
ipc displaysPretend "$two"
wtype -M logo -k p -m logo; waitfor "d['displaySwitch'] and d['displayArranged'] == 'extend'" 4 \
    && result display-switch-key PASS || result display-switch-key FAIL "$(q "['displaySwitch'], d['displayArranged']")"
sleep 0.5; shot display-switch 0.2
# → goes to "second screen only"; Return uses it, and the shell asks to keep it
wtype -k Right; sleep 0.2; wtype -k Return
waitfor "not d['displaySwitch'] and 'eDP-1:off' in d['displayWants']" 4 && result display-switch-second-only PASS "$(q "['displayWants']")" || result display-switch-second-only FAIL "$(q "['displaySwitch'], d['displayWants']")"
ipc displayRevert; waitfor "'eDP-1:off' not in d['displayWants']" 3 && result display-switch-goes-back PASS || result display-switch-goes-back FAIL "$(q "['displayWants']")"
ipc displaysPretend ""; ipc closeAll

# ---- sleep timer: the end reaches the session's stand-in, a stopped one does not ----
ipc clocksOpen sleep; sleep 0.8
python3 "$A11Y" press "radio button:^30 min$" >/dev/null 2>&1
waitfor "d['sleepTimerLeft'] > 1700" 3 && result sleep-timer-starts PASS "$(q "['sleepTimerLeft']") s, then $(q "['sleepTimerThen']")" || result sleep-timer-starts FAIL "$(q "['sleepTimerLeft']")"
shot sleep-timer 0.3
python3 "$A11Y" press "button:^Turn off the sleep timer$" >/dev/null 2>&1
waitfor "d['sleepTimerLeft'] == 0" 3 && result sleep-timer-stops PASS || result sleep-timer-stops FAIL "$(q "['sleepTimerLeft']")"
ipc sleepTimer suspend 58; waitfor "any('sleep in a minute' in s for s in d['notificationSummaries'])" 5 \
    && result sleep-timer-warns PASS || result sleep-timer-warns FAIL "$(q "['notificationSummaries']")"
ipc sleepTimer suspend 0; waitfor "not any('sleep in a minute' in s for s in d['notificationSummaries'])" 4 && result sleep-timer-takes-its-question-back PASS || result sleep-timer-takes-its-question-back FAIL "$(q "['notificationSummaries']")"
ipc sleepTimer music 2; waitfor "d['sleepTimerLeft'] == 0" 6 && result sleep-timer-ends PASS || result sleep-timer-ends FAIL "$(q "['sleepTimerLeft']")"
ipc closeAll; ipc clocksClose 2>/dev/null

# ---- codes: the stand-in camera shows a Wi-Fi code, and an ordinary scene ----
waitfor "d['cameras'] == 1" 8
export QR_TEXT='WIFI:S:Test Cafe;T:WPA;P:not-a-real-one;;'
qrencode -s 8 -m 4 -o /tmp/shani-cam-code.png "$QR_TEXT"
ipc cameraOpen; ipc cameraMode code; sleep 0.6; ipc cameraShutter
waitfor "len(d['cameraCodes']) == 1 and d['cameraPhase'] == 'idle'" 20 \
    && result camera-reads-a-code PASS || result camera-reads-a-code FAIL "$(q "['cameraPhase'], d['cameraCodes']")"
[ "$(q "['cameraCodes'][0]['name']")" = "Test Cafe" ] && result camera-code-is-wifi PASS || result camera-code-is-wifi FAIL "$(q "['cameraCodes']")"
sleep 0.4; shot camera-code 0.2
rm -f /tmp/shani-cam-code.png
sleep 0.5; [ -e "${XDG_RUNTIME_DIR:-/tmp}/shani-code" ] && result camera-code-picture-gone FAIL || result camera-code-picture-gone PASS
# a scanned number is filled in to call, and a place opens on the map
code_opens() { # text, the row's button, what the state must say, result name
    qrencode -s 8 -m 4 -o /tmp/shani-cam-code.png "$1"
    ipc cameraOpen; ipc cameraMode code; sleep 0.5; ipc cameraShutter
    waitfor "len(d['cameraCodes']) == 1 and d['cameraPhase'] == 'idle'" 15
    timeout 20 python3 "$A11Y" press "$2" >/dev/null 2>&1
    waitfor "$3" 5 && result "$4" PASS || result "$4" FAIL "$(q "['callsPad'], d['cameraPlace'], d['cameraCodes']")"
    rm -f /tmp/shani-cam-code.png; ipc closeAll
}
code_opens 'tel:+912212345678' 'list item:12345678' "d['callsPad'] == '+912212345678'" camera-code-number-is-filled-in
code_opens 'geo:18.5204,73.8567;u=35' 'list item:18.5204' "d['cameraPlace'].startswith('18.5204,73.8567')" camera-code-place-opens-the-map
ipc cameraMode photo; ipc cameraClose

# ---- a CSV file as a table ----
printf 'Item,Price,Note\n"Tea, green",120,"a ""good"" one"\nCoffee,85,\nMilk,30,fresh\n' > /tmp/prices.csv
SHANI_QS_CONFIG=/work/shani python3 /work/bin/shani quick-look open /tmp/prices.csv >/dev/null 2>&1
waitfor "d['quickLookTable'] == [4, 3]" 6 && result quicklook-table PASS || result quicklook-table FAIL "$(q "['quickLookTable'], d['quickLookKind']")"
sleep 0.5; shot quicklook-table 0.2
ipc quickLookClose; rm -f /tmp/prices.csv

# ---- the hardware list ----
ipc settingsCategory graphics
waitfor "d.get('systemState',{}).get('hardware',{}).get('count',0) > 3 and d['systemState']['hardware']['missing'] == ['Topaz XT [Radeon R7 M260]']" 10 && result hardware-list PASS "$(q "['systemState']['hardware']")" || result hardware-list FAIL "$(q "['systemState']")"
sleep 0.4; shot hardware-list 0.2
ipc closeAll
