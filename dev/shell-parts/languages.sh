# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=languages)
# ---- the desktop in a started language: the bar, Quick Settings and the lock ----
# German (shani/i18n/de.json) as setup offers it: the words people meet all day
# come from the catalog, read through AT-SPI as a screen reader would, and each
# surface is photographed. The shell is started again in its own language after.
lang_shell() {
    stopshell "$(pgrep -o -x qs)"
    SHANI_SHELL_LANG="$1" QS_ICON_THEME=$QS_ICON_THEME QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1 qs -p /work/shani >>/work/out/logs/qs.log 2>&1 &
    i=0; until st >/dev/null 2>&1 || [ $i -ge 300 ]; do sleep 0.05; i=$((i+1)); done
}
lang_shell de
waitfor "d['language'] == 'de' and d['sampleWord'] == 'Benachrichtigungen'" 15 && result lang-german-catalog PASS \
    || result lang-german-catalog FAIL "$(q "['language']") / $(q "['sampleWord']")"
# a count in the catalog's singular and plural (Tr.p)
waitfor "d['samplePlural'] == '1 Benachrichtigung|3 Benachrichtigungen'" 5 && result lang-german-plural PASS \
    || result lang-german-plural FAIL "$(q "['samplePlural']")"
sleep 2
if [ -f /testbed/lib/a11y_client.py ]; then
    timeout 20 python3 /testbed/lib/a11y_client.py find "button:^Schnelleinstellungen" >/dev/null 2>&1 \
        && result lang-german-bar PASS || result lang-german-bar FAIL "$(timeout 20 python3 /testbed/lib/a11y_client.py observe 2>&1 | head -8 | tr '\n' ';')"
fi
shot lang-de-desktop 0.3
ipc toggleControlCenter; sleep 1.5
if [ -f /testbed/lib/a11y_client.py ]; then
    timeout 20 python3 /testbed/lib/a11y_client.py find "button:^Abmelden, neu starten oder ausschalten$" >/dev/null 2>&1 \
        && result lang-german-quick-settings PASS || result lang-german-quick-settings FAIL "$(timeout 20 python3 /testbed/lib/a11y_client.py observe 2>&1 | head -8 | tr '\n' ';')"
fi
shot lang-de-quick-settings 0.3
ipc closeAll
lang_shell ""
waitfor "d['language'] == 'en'" 15 && result lang-back-to-english PASS || result lang-back-to-english FAIL "$(q "['language']")"
unlock 2>/dev/null || true
