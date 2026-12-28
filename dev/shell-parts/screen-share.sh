# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=screen-share)
# ---- Settings > Sharing > Share this screen (Services/ScreenShare, wayvnc) ----
# 1. wayvnc really serves this niri session: a viewer (dev/vnc-client.py) gets
#    the picture and its click reaches the shell. A harness server without a
#    password on its own port, since the client speaks no RSA-AES.
# 2. The shell's own share: off until switched on; always a password (a viewer
#    without one is refused); config and key readable by this account only;
#    View only, the network choice (firewall port opened and closed again) and
#    a new password each restart it; an administrator's lock stops it; off ends it.
A11Y=${A11Y:-/testbed/lib/a11y_client.py}
VNC="python3 /work/dev/vnc-client.py"
ssd="${XDG_CONFIG_HOME:-$HOME/.config}/shani-shell/screen-share"
pol=/tmp/shani-share-policy; rm -rf "$pol" "$ssd"; mkdir -p "$pol"
echo '{}' > "$pol/policy.json"; chmod 644 "$pol/policy.json"
share_shell() {
    stopshell "$(pgrep -o -x qs)"
    SHANI_SHELL_POLICY="$pol/policy.json" QS_ICON_THEME=$QS_ICON_THEME QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1 qs -p /work/shani >>/work/out/logs/qs.log 2>&1 &
    i=0; until st >/dev/null 2>&1 || [ $i -ge 300 ]; do sleep 0.05; i=$((i+1)); done
}
share_shell
: > /tmp/firewall-log

# ---- 1. the picture and a click, through VNC ----
wayvnc 127.0.0.1 5911 > /tmp/wayvnc-harness.log 2>&1 &
hw=$!
sleep 2
ipc settingsAt power ""; sleep 1.5
$VNC grab 127.0.0.1 5911 /tmp/vnc.ppm --seconds 3 >/dev/null 2>&1
magick /tmp/vnc.ppm /work/out/shots/screen-share-viewer.png 2>/dev/null
colours=$(magick /tmp/vnc.ppm -format %k info: 2>/dev/null || echo 0)
[ "${colours:-0}" -gt 5000 ] && result screen-share-viewer-sees-the-session PASS \
    || result screen-share-viewer-sees-the-session FAIL "colours=$colours $(tail -2 /tmp/wayvnc-harness.log | tr '\n' ';')"
# the Settings window's close button, clicked by the viewer
waitfor "d['settingsOpen']" 3 >/dev/null
$VNC click 127.0.0.1 5911 1486 149 >/dev/null 2>&1
waitfor "not d['settingsOpen']" 4 && result screen-share-viewer-click-reaches-the-shell PASS \
    || result screen-share-viewer-click-reaches-the-shell FAIL "settingsOpen=$(q "['settingsOpen']")"
kill $hw 2>/dev/null; wait $hw 2>/dev/null

# ---- 2. the shell's own share ----
pgrep -x wayvnc >/dev/null && result screen-share-off-by-default FAIL "wayvnc already running" \
    || { q "['screenShareWanted']" | grep -q False && result screen-share-off-by-default PASS || result screen-share-off-by-default FAIL "$(q "['screenShareWanted']")"; }
if [ -f "$A11Y" ]; then
    ipc settingsAt sharing ""; sleep 1.5; ipc settingsAt sharing screenShare; sleep 1
    timeout 20 python3 "$A11Y" press "check box:^Let another computer see and control this screen" >/dev/null 2>&1
    waitfor "d['screenShareRunning']" 15 && result screen-share-starts PASS \
        || result screen-share-starts FAIL "$(q "['screenShareError']")"
    sleep 1
    out=$($VNC grab 127.0.0.1 5900 /tmp/no.ppm --seconds 1 2>&1)
    echo "$out" | grep -q 'wants a password' && result screen-share-needs-a-password PASS \
        || result screen-share-needs-a-password FAIL "$out"
    [ "$(stat -c %a "$ssd")" = 700 ] && [ "$(stat -c %a "$ssd/config")" = 600 ] && [ "$(stat -c %a "$ssd/rsa_key.pem")" = 600 ] \
        && grep -qx 'address=127.0.0.1' "$ssd/config" && grep -qx 'enable_auth=true' "$ssd/config" \
        && result screen-share-private-and-local PASS \
        || result screen-share-private-and-local FAIL "$(ls -la "$ssd" | tr '\n' ';') $(grep -v password "$ssd/config" | tr '\n' ';')"
    shot screen-share-on 0.3
    pw1=$(q "['screenSharePassword']")
    timeout 20 python3 "$A11Y" press "button:^Make a new screen sharing password" >/dev/null 2>&1
    waitfor "d['screenSharePassword'] not in ('', '$pw1') and d['screenShareRunning']" 10 \
        && grep -q "password=$(q "['screenSharePassword']" | tr -d "'\"")" "$ssd/config" \
        && result screen-share-new-password PASS || result screen-share-new-password FAIL "$(q "['screenSharePassword']") running=$(q "['screenShareRunning']")"
    timeout 20 python3 "$A11Y" press "check box:^View only" >/dev/null 2>&1
    retry 10 sh -c 'tr "\0" " " < /proc/$(pgrep -x wayvnc)/cmdline | grep -q -- " -d"' \
        && result screen-share-view-only-restarts PASS || result screen-share-view-only-restarts FAIL "$(pgrep -a wayvnc)"
    timeout 20 python3 "$A11Y" press "check box:^View only" >/dev/null 2>&1
    timeout 20 python3 "$A11Y" press "radio button:^Any computer on this network" >/dev/null 2>&1
    retry 10 grep -qx 'address=0.0.0.0' "$ssd/config" && retry 6 grep -q 'add-port=5900/tcp' /tmp/firewall-log \
        && waitfor "d['screenShareRunning']" 8 && result screen-share-network-opens-port PASS \
        || result screen-share-network-opens-port FAIL "$(grep address "$ssd/config") $(cat /tmp/firewall-log | tr '\n' ';')"
    timeout 20 python3 "$A11Y" press "radio button:^Only through this computer" >/dev/null 2>&1
    retry 10 grep -q 'remove-port=5900/tcp' /tmp/firewall-log && retry 10 grep -qx 'address=127.0.0.1' "$ssd/config" \
        && result screen-share-local-closes-port PASS || result screen-share-local-closes-port FAIL "$(cat /tmp/firewall-log | tr '\n' ';')"
    # an administrator forbids it while it runs: it stops, and the switch says why
    printf '{ "locked": { "screenShareAllowed": false }, "reason": "Not on this computer, says IT." }\n' > "$pol/policy.json"
    waitfor "not d['screenShareRunning'] and not d['screenShareWanted']" 8 && ! pgrep -x wayvnc >/dev/null \
        && result screen-share-policy-stops-it PASS || result screen-share-policy-stops-it FAIL "$(q "['screenShareRunning']") $(pgrep -a wayvnc)"
    timeout 20 python3 "$A11Y" find "check box:^Let another computer see" 2>/dev/null | grep -q 'Not on this computer, says IT' \
        && result screen-share-policy-says-why PASS \
        || result screen-share-policy-says-why FAIL "$(timeout 20 python3 "$A11Y" find "check box:^Let another computer see" 2>&1 | head -2 | tr '\n' ';')"
    echo '{}' > "$pol/policy.json"
    sleep 1.5
    timeout 20 python3 "$A11Y" press "check box:^Let another computer see and control this screen" >/dev/null 2>&1
    waitfor "d['screenShareRunning']" 15 >/dev/null
    timeout 20 python3 "$A11Y" press "check box:^Let another computer see and control this screen" >/dev/null 2>&1
    waitfor "not d['screenShareRunning']" 8 && retry 8 sh -c '! pgrep -x wayvnc >/dev/null' \
        && result screen-share-off-ends-it PASS || result screen-share-off-ends-it FAIL "$(pgrep -a wayvnc)"
fi
ipc closeAll
stopshell "$(pgrep -o -x qs)"
pkill -x wayvnc 2>/dev/null
QS_ICON_THEME=$QS_ICON_THEME QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1 qs -p /work/shani >>/work/out/logs/qs.log 2>&1 &
i=0; until st >/dev/null 2>&1 || [ $i -ge 300 ]; do sleep 0.05; i=$((i+1)); done
rm -rf "$pol" "$ssd"
