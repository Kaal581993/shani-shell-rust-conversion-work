# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=fans)
# ---- Settings > Power > Fans: a fan the chip lets software set gets a curve
#      by click; the picks (not a file) go to shani-admin fan-config-set ----
rm -f /tmp/fake-fancontrol; H=/tmp/fake-hwmon/hwmon2; rm -rf /tmp/fake-hwmon; mkdir -p $H /tmp/fake-hwmon-dev; ln -s /tmp/fake-hwmon-dev $H/device
printf 'nct6798\n' > $H/name; printf '120\n' > $H/pwm1; printf '5\n' > $H/pwm1_enable; printf '812\n' > $H/fan1_input
printf '41000\n' > $H/temp1_input; printf 'CPU Package\n' > $H/temp1_label
: > /tmp/admin-log
ipc closeAll; ipc settingsCategory power
waitfor "d['fansListed'] == 1" 8 \
    && result fans-listed PASS || result fans-listed FAIL "listed $(q "['fansListed']")"
timeout 20 python3 /testbed/lib/a11y_client.py press "radio button:^Quiet$" >/dev/null 2>&1
waitfor "d['fansSaved'] != ''" 6 >/dev/null
grep -q 'fan-config-set {"fans":\[{"pwm":"hwmon2/pwm1","temp":"hwmon2/temp1_input","preset":"quiet"}\]}' /tmp/admin-log \
    && result fans-curve-by-click PASS || result fans-curve-by-click FAIL "admin log: $(tail -c 300 /tmp/admin-log)"
# what was written reads back as the pick: the page shows Quiet, not the computer's own
ipc settingsAt power fans; sleep 1.5
timeout 20 python3 /testbed/lib/a11y_client.py find "radio button:^Quiet$" 2>/dev/null | grep -q checked \
    && result fans-pick-reads-back PASS || result fans-pick-reads-back FAIL "$(timeout 20 python3 /testbed/lib/a11y_client.py find "radio button:^Quiet$" 2>&1 | head -2)"
shot fans 0.3
ipc closeAll
