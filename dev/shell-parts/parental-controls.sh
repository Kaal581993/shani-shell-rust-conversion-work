# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=parental-controls)
# ---- Settings > Users: what a standard account may open and install ----
A11Y=${A11Y:-/testbed/lib/a11y_client.py}
rm -f /tmp/appfilter-set /tmp/appfilter-refuse
id meera >/dev/null 2>&1 || useradd -m -u 1500 -c "Meera" -s /bin/bash meera
ipc settingsAt users ""; sleep 1.5
press() { timeout 20 python3 "$A11Y" press "$1" >/dev/null 2>&1; sleep "${2:-0.4}"; }
press "list item:^Meera" 0.8; press "list item:^Parental controls$" 1
shot parental-controls 0.2
press "check box:^Letters$"; press "check box:^May install apps$"
touch /tmp/appfilter-refuse; press "button:^Save$" 1; shot parental-refused 0.1
[ ! -e /tmp/appfilter-set ] && result parental-refused-keeps-the-form PASS || result parental-refused-keeps-the-form FAIL
rm -f /tmp/appfilter-refuse; press "button:^Save$" 1
grep -q '"blocked":\["writer","calc"\],"installs":false' /tmp/appfilter-set 2>/dev/null \
    && result parental-saves PASS "$(cat /tmp/appfilter-set)" || result parental-saves FAIL "$(cat /tmp/appfilter-set /tmp/appfilter-got 2>&1)"
ipc closeAll; userdel -r meera 2>/dev/null || true
