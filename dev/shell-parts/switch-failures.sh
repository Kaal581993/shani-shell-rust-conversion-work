# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=switch-failures)
# ---- a switch that could not move says why: the hotspot on a Wi-Fi card that
#      cannot host one, a VPN that wants its password, the camera switch whose
#      password prompt was closed. The state was read back and the switch only
#      sprang back - now the reason comes as a notification.
ln -sf /work/dev/fake-nmcli.sh /usr/local/bin/nmcli; rm -f /tmp/nm-log
ipc dismissAll; ipc closeAll
ipc hotspotSet true
waitfor "d['netFailure'] == \"This Wi-Fi card can't share a connection\" and \"This Wi-Fi card can't share a connection\" in d['notificationSummaries']" 8 \
    && result switch-hotspot-says-why PASS || result switch-hotspot-says-why FAIL "$(q "['netFailure'], d['notificationSummaries']")"
shot switch-failure-notice 0.6
ipc vpnSet "Work VPN" true
waitfor "d['netFailure'] == 'Work VPN needs its password — open it in Network settings' and d['netFailure'] in d['notificationSummaries']" 8 \
    && result switch-vpn-says-why PASS || result switch-vpn-says-why FAIL "$(q "['netFailure'], d['notificationSummaries']")"
rm -f /usr/local/bin/nmcli
# pkexec's own code when its prompt is dismissed: 126 (the session's fakes
# come first on PATH: /tmp/fake-bin's pkexec steps aside and comes back after)
P=$(command -v pkexec); cp "$P" /tmp/pkexec.was
rm -f "$P"; printf '#!/bin/sh\necho "Error executing command as another user: Request dismissed" >&2\nexit 126\n' > "$P"; chmod +x "$P"
ipc cameraSwitch
waitfor "d['privacyFailure'] == 'Camera left as it was — the password prompt was closed'" 8 \
    && result switch-camera-says-why PASS || result switch-camera-says-why FAIL "$(q "['privacyFailure']")"
rm -f "$P"; cp /tmp/pkexec.was "$P"; chmod +x "$P"
ipc dismissAll
