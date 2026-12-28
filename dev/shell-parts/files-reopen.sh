# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=files-reopen)
# ---- Files reopens where you left it, after a restart ----
# The last local folder is remembered; a folder that has gone opens home
# instead; a place under /run (a phone, a share, an open vault) is not kept.
reopen_shell() {
    stopshell "$(pgrep -o -x qs)"
    QS_ICON_THEME=$QS_ICON_THEME QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1 qs -p /work/shani >>/work/out/logs/qs.log 2>&1 &
    i=0; until st >/dev/null 2>&1 || [ $i -ge 300 ]; do sleep 0.05; i=$((i+1)); done
    sleep 1
}
rm -rf /tmp/reopen-here; mkdir -p /tmp/reopen-here/inside; echo x > /tmp/reopen-here/inside/a.txt
ipc filesOpen /tmp/reopen-here/inside
waitfor "d['filesPath'] == '/tmp/reopen-here/inside'" 6
ipc closeAll; sleep 1     # the setting is saved after a short pause
reopen_shell
ipc filesOpen ""
waitfor "d['filesShown'] and d['filesPath'] == '/tmp/reopen-here/inside'" 6 \
    && result files-reopens-last-folder PASS || result files-reopens-last-folder FAIL "$(q "['filesPath']")"
ipc closeAll; sleep 1
rm -rf /tmp/reopen-here
reopen_shell
ipc filesOpen ""
waitfor "d['filesShown'] and d['filesPath'] == '$HOME'" 6 \
    && result files-gone-folder-opens-home PASS || result files-gone-folder-opens-home FAIL "$(q "['filesPath']")"
mkdir -p /run/reopen-test
ipc filesOpen /run/reopen-test
waitfor "d['filesPath'] == '/run/reopen-test'" 6
ipc closeAll; sleep 1
grep -q '"filesLastFolder": *"/run' "$SHANI_SHELL_SETTINGS" \
    && result files-run-not-remembered FAIL "$(grep -o '"filesLastFolder": *"[^"]*"' "$SHANI_SHELL_SETTINGS")" \
    || result files-run-not-remembered PASS
rmdir /run/reopen-test 2>/dev/null || true
