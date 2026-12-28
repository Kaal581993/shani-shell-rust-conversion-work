# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=sleep-mode)
# ---- Settings > Power > How it sleeps: deep or light sleep (MemorySleepMode=) ----
# A stand-in kernel offers "[s2idle] deep". The row says which one is in use,
# offers only what the kernel has, and a click asks shani-admin.py sleep-set
# (dev/fake-admin.sh records it). The drop-in's choice is shown as picked.
# Then the lid with another screen connected, and how long sleep-then-hibernate
# sleeps: logind is a stand-in busctl (this part only) that has a lid, can
# sleep-then-hibernate, and keeps the docked lid as "ignore".
A11Y=${A11Y:-/testbed/lib/a11y_client.py}
sm=/tmp/shani-sleep-mode
rm -rf "$sm"; mkdir -p "$sm"
echo "[s2idle] deep" > "$sm/mem_sleep"
mkdir -p "$sm/bin"
real_busctl=$(command -v busctl)
cat > "$sm/bin/busctl" <<EOF
#!/bin/sh
# logind's answers for this part; everything else goes to the real busctl
case "\$*" in
    *login1*CanSuspendThenHibernate*|*login1*CanHibernate*) echo 's "yes"' ;;
    *login1*CanHybridSleep*) echo 's "no"' ;;
    *login1*HandleLidSwitchDocked*) echo 's "ignore"' ;;
    *login1*HandleLidSwitchExternalPower*) echo 's "lock"' ;;
    *login1*HandleLidSwitch*) echo 's "suspend-then-hibernate"' ;;
    *login1*HandlePowerKey*) echo 's "poweroff"' ;;
    *) exec $real_busctl "\$@" ;;
esac
EOF
chmod +x "$sm/bin/busctl"
sleep_shell() {
    stopshell "$(pgrep -o -x qs)"
    PATH="$sm/bin:$PATH" SHANI_MEM_SLEEP="$sm/mem_sleep" SHANI_SLEEP_DROPIN="$sm/sleep.conf" \
        QS_ICON_THEME=$QS_ICON_THEME QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1 qs -p /work/shani >>/work/out/logs/qs.log 2>&1 &
    i=0; until st >/dev/null 2>&1 || [ $i -ge 300 ]; do sleep 0.05; i=$((i+1)); done
}
sleep_shell
: > /tmp/admin-log
if [ -f "$A11Y" ]; then
    ipc settingsAt power ""; sleep 1.5; ipc settingsAt power sleepMode; sleep 1
    retry 6 sh -c "timeout 20 python3 '$A11Y' find 'radio button:^This computer.s own choice \\(now: Light sleep\\)' >/dev/null 2>&1" \
        && result sleep-mode-says-current PASS \
        || result sleep-mode-says-current FAIL "$(timeout 20 python3 "$A11Y" observe 2>&1 | grep -i -m4 'sleep' | tr '\n' ';')"
    timeout 20 python3 "$A11Y" find "radio button:^Standby" >/dev/null 2>&1 \
        && result sleep-mode-only-offered FAIL "Standby is shown but this kernel has no shallow sleep" \
        || result sleep-mode-only-offered PASS
    shot sleep-mode 0.3
    timeout 20 python3 "$A11Y" press "radio button:^Deep sleep" >/dev/null 2>&1
    retry 6 grep -q 'sleep-set {"settings":{"MemorySleepMode":"deep"}}' /tmp/admin-log \
        && result sleep-mode-deep-asked PASS || result sleep-mode-deep-asked FAIL "$(cat /tmp/admin-log)"
    # what the real helper would have written: the page shows it as the choice
    printf '[Sleep]\nMemorySleepMode=deep\n' > "$sm/sleep.conf"
    ipc closeAll; sleep 0.5; ipc settingsAt power ""; sleep 1.5; ipc settingsAt power sleepMode; sleep 1
    retry 6 sh -c "timeout 20 python3 '$A11Y' find 'radio button:^Deep sleep' 2>/dev/null | grep -q checked" \
        && result sleep-mode-shows-chosen PASS \
        || result sleep-mode-shows-chosen FAIL "$(timeout 20 python3 "$A11Y" find 'radio button:^Deep sleep' 2>&1 | head -2 | tr '\n' ';')"
    : > /tmp/admin-log
    timeout 20 python3 "$A11Y" press "radio button:^This computer.s own choice" >/dev/null 2>&1
    retry 6 grep -q 'sleep-set {"settings":{"MemorySleepMode":""}}' /tmp/admin-log \
        && result sleep-mode-back-to-system PASS || result sleep-mode-back-to-system FAIL "$(cat /tmp/admin-log)"
    # the lid with another screen connected: logind's value shown, a click sends
    # it with the other lid choices (power-keys keeps the file's other keys).
    # Every lid row offers "Lock" and "Nothing": the row is the chips' group (Picks).
    docked_chip() {  # the tree line of the chip called $1 inside the docked row's group
        timeout 20 python3 "$A11Y" tree 2>/dev/null | awk -v want="'$1'" '
            /panel .Closing the lid with another screen connected/ { match($0, /^ */); ind = RLENGTH; inside = 1; next }
            inside { match($0, /^ */); if (RLENGTH <= ind) inside = 0 }
            inside && index($0, "radio button " want) { print; exit }'
    }
    ipc closeAll; sleep 0.5; ipc settingsAt power ""; sleep 1.5; ipc settingsAt power lidDocked; sleep 1
    docked_chip Nothing | grep -q checked \
        && result power-docked-lid-shown PASS \
        || result power-docked-lid-shown FAIL "$(timeout 20 python3 "$A11Y" tree 2>&1 | grep -A3 'panel .Closing the lid with another' | tr '\n' ';')"
    : > /tmp/admin-log
    xy=$(docked_chip Lock | sed -n 's/.*@\([0-9-]*\),\([0-9-]*\) \([0-9]*\)x\([0-9]*\).*/\1 \2 \3 \4/p')
    nth=$(timeout 20 python3 "$A11Y" find 'radio button:^Lock$' 2>/dev/null | grep -n "@$(echo "$xy" | awk '{print $1","$2}') " | cut -d: -f1)
    timeout 20 python3 "$A11Y" press 'radio button:^Lock$' "${nth:-0}" >/dev/null 2>&1
    retry 6 grep -q '"lidDocked":"lock"' /tmp/admin-log \
        && grep -q '"lidOnPower":"lock"' /tmp/admin-log && grep -q '"lid":"suspend-then-hibernate"' /tmp/admin-log \
        && result power-docked-lid-asked PASS || result power-docked-lid-asked FAIL "nth=$nth xy=$xy $(cat /tmp/admin-log)"
    # sleep-then-hibernate: how long before it hibernates
    ipc closeAll; sleep 0.5; ipc setting sleepStyle suspend-then-hibernate; ipc settingsAt power ""; sleep 1.5; ipc settingsAt power hibernateDelay; sleep 1
    : > /tmp/admin-log
    timeout 20 python3 "$A11Y" press "radio button:^2 hours" >/dev/null 2>&1
    retry 6 grep -q 'sleep-set {"settings":{"HibernateDelaySec":"7200"}}' /tmp/admin-log \
        && result power-hibernate-delay-asked PASS \
        || result power-hibernate-delay-asked FAIL "$(cat /tmp/admin-log) $(timeout 20 python3 "$A11Y" observe 2>&1 | grep -i -m3 'hibernate' | tr '\n' ';')"
    printf '[Sleep]\nHibernateDelaySec=3600\n' > "$sm/sleep.conf"
    ipc closeAll; sleep 0.5; ipc settingsAt power ""; sleep 1.5; ipc settingsAt power hibernateDelay; sleep 1
    retry 6 sh -c "timeout 20 python3 '$A11Y' find 'radio button:^1 hour' 2>/dev/null | grep -q checked" \
        && result power-hibernate-delay-shown PASS \
        || result power-hibernate-delay-shown FAIL "$(timeout 20 python3 "$A11Y" find 'radio button:^1 hour' 2>&1 | head -2 | tr '\n' ';')"
    shot power-hibernate-delay 0.3
fi
ipc closeAll
stopshell "$(pgrep -o -x qs)"
QS_ICON_THEME=$QS_ICON_THEME QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1 qs -p /work/shani >>/work/out/logs/qs.log 2>&1 &
i=0; until st >/dev/null 2>&1 || [ $i -ge 300 ]; do sleep 0.05; i=$((i+1)); done
rm -rf "$sm"
