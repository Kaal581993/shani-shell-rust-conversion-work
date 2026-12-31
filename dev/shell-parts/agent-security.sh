# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=agent-security)
# ---- Settings > Security > AI agent security: the optional KAAL-SHANI-Security
#      helper (bridge/kaal_shani.py). Absent, the page has no such section;
#      present (a fake kaal-shani on PATH that logs its arguments), it says the
#      daemon is running, and a scan's findings are shown, counted ----
A11Y=/testbed/lib/a11y_client.py
ipc closeAll
# scrolled to the page's end (its last button, Save login defaults, shows):
# no agent section under it
ipc settingsAt security login-defaults; waitfor "d['settingsOpen']" 10; sleep 2
ipc settingsAt security login-defaults; sleep 1
if ! timeout 20 python3 $A11Y find "^Save login defaults$" >/dev/null 2>&1; then
    result agent-security-hidden-when-absent FAIL "the page did not scroll to the section's place"
elif timeout 20 python3 $A11Y find "^AI agent security$" >/dev/null 2>&1; then
    result agent-security-hidden-when-absent FAIL "the section shows with no kaal-shani installed"
else
    result agent-security-hidden-when-absent PASS
fi
ipc closeAll

# the helper installed: exit 1 is "alerts found", as kaal-shani itself does
: > /tmp/kaal-log
cat > /usr/local/bin/kaal-shani <<'EOF'
#!/usr/bin/env python3
import json, sys
a = sys.argv[1:]
open("/tmp/kaal-log", "a").write(" ".join(a) + "\n")
if a == ["--ipc-status"]:
    print(json.dumps({"ok": True, "result": {"tbw_consumed": 0.0}}))
elif a[:1] == ["--scan-skills"]:
    print(json.dumps({"files_scanned": 3, "finding_count": 2, "findings": [{"rule": "hidden-unicode"}, {"rule": "secret"}]}))
    sys.exit(1)
elif a == ["--shield", "all"]:
    print(json.dumps({"shield": "all", "video_nodes": 1, "mic_capture_nodes": 1, "findings": []}))
else:
    sys.exit(2)
EOF
chmod +x /usr/local/bin/kaal-shani
mkdir -p /run/kaalclamav "$HOME/.claude/skills"; : > /run/kaalclamav/daemon.sock
ipc settingsAt security agent-security; sleep 2.5
ipc settingsAt security agent-security; sleep 1
timeout 20 python3 $A11Y find "daemon active" >/dev/null 2>&1 \
    && result agent-security-says-daemon-running PASS \
    || result agent-security-says-daemon-running FAIL "$(timeout 20 python3 $A11Y find "agent|Agent" 2>&1 | head -4)"
timeout 20 python3 $A11Y press "button:^Scan agent skills$" >/dev/null 2>&1
i=0; until grep -q -- '--scan-skills' /tmp/kaal-log || [ $i -ge 20 ]; do sleep 0.25; i=$((i+1)); done
grep -q -- '--scan-skills' /tmp/kaal-log && result agent-security-scan-runs PASS || result agent-security-scan-runs FAIL "log: $(cat /tmp/kaal-log)"
# the result line grows the section: scroll to it again before looking
i=0; until timeout 20 python3 $A11Y find "2 findings · 3 files scanned" >/dev/null 2>&1 || [ $i -ge 8 ]; do ipc settingsAt security agent-security; sleep 0.8; i=$((i+1)); done
timeout 20 python3 $A11Y find "2 findings · 3 files scanned" >/dev/null 2>&1 \
    && result agent-security-scan-shows-findings PASS \
    || result agent-security-scan-shows-findings FAIL "$(timeout 20 python3 $A11Y find "finding|Finding|scan" 2>&1 | head -4)"
shot agent-security 0.3
ipc closeAll
rm -f /usr/local/bin/kaal-shani /tmp/kaal-log; rm -rf /run/kaalclamav
