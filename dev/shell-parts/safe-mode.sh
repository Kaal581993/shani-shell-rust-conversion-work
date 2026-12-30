# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=safe-mode)
# ---- Safe Mode: the shell kept crashing, so it starts without effects and
#      desktop widgets, says so in Settings, and offers a normal restart.
#      (bridge/shell-run.py's counting is tests/test_shell_run.py's) ----
desk() { niri msg -j layers | python3 -c "import json,sys; print(sum(1 for l in json.load(sys.stdin) if l['namespace'].startswith('shani-desk')))"; }
waitfor "d['safeMode'] == False" 3
n0=$(desk)
[ "$n0" -ge 1 ] && result safe-mode-off-has-widgets PASS "$n0 desktop widgets" || result safe-mode-off-has-widgets FAIL "no desktop widget to compare with"
stopshell "$(pgrep -o -x qs)"
SHANI_SAFE_MODE=1 QT_QUICK_BACKEND=software QS_ICON_THEME=$QS_ICON_THEME QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1 qs -p /work/shani >>/work/out/logs/qs.log 2>&1 &
waitfor "d['safeMode'] == True" 20 && result safe-mode-starts PASS || result safe-mode-starts FAIL "$(q "['safeMode']")"
sleep 2
[ "$(desk)" = 0 ] && result safe-mode-no-desktop-widgets PASS || result safe-mode-no-desktop-widgets FAIL "$(desk) shani-desk layers"
# Settings says why, with the way back
ipc settingsAt power ""; waitfor "d['settingsOpen']" 4
sleep 1
if [ -f /testbed/lib/a11y_client.py ]; then
    timeout 20 python3 /testbed/lib/a11y_client.py find "button:^Restart normally$" >/dev/null 2>&1 \
        && result safe-mode-settings-offers-normal PASS || result safe-mode-settings-offers-normal FAIL "no Restart normally button"
fi
shot safe-mode-settings 0.3
ipc closeAll; sleep 0.3
# back to a normal shell for whatever comes next
stopshell "$(pgrep -o -x qs)"
QS_ICON_THEME=$QS_ICON_THEME QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1 QT_LOGGING_RULES="qt.scenegraph.time.renderloop=true" qs -p /work/shani >>/work/out/logs/qs.log 2>&1 &
waitfor "d['safeMode'] == False" 20 >/dev/null
