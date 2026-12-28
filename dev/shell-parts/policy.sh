# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=policy)
# ---- the administrator's policy: locked settings, editable defaults (Common/Policy) ----
# A policy file locks Reduce motion and sets a default for week numbers. The lock
# holds against a hand edit of settings.json and shows on its row with the
# administrator's reason; the default is the person's to change; a file anyone
# could write is ignored; and taking the lock away gives the setting back.
pol=/tmp/shani-policy
rm -rf "$pol"; mkdir -p "$pol/policy.d"
cp "$SHANI_SHELL_SETTINGS" "$pol/settings.before"
cat > "$pol/policy.json" <<'JSON'
{ "locked":   { "reduceMotion": true },
  "defaults": { "weekNumbers": true },
  "reasons":  { "reduceMotion": "Required on this shared screen." } }
JSON
chmod 644 "$pol/policy.json"
# writable by anyone: must not count, even though it would unlock everything
printf '{ "locked": { "reduceMotion": false, "dnd": true } }\n' > "$pol/policy.d/loose.json"
chmod 666 "$pol/policy.d/loose.json"
# the person has not chosen either value: both at the shell's own defaults
python3 - "$SHANI_SHELL_SETTINGS" <<'PY'
import json, sys
p = sys.argv[1]
try: d = json.load(open(p))
except Exception: d = {}
d["reduceMotion"] = False; d["weekNumbers"] = False; d["dnd"] = False
json.dump(d, open(p, "w"), indent=2)
PY
policy_shell() {
    stopshell "$(pgrep -o -x qs)"
    SHANI_SHELL_POLICY="$1" QS_ICON_THEME=$QS_ICON_THEME QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1 qs -p /work/shani >>/work/out/logs/qs.log 2>&1 &
    i=0; until st >/dev/null 2>&1 || [ $i -ge 300 ]; do sleep 0.05; i=$((i+1)); done
}
policy_shell "$pol/policy.json"

waitfor "d['policyLocked'] == 1 and d['policyValues'].get('reduceMotion') is True" 15 \
    && result policy-lock-applied PASS || result policy-lock-applied FAIL "$(q "['policyLocked']") $(q "['policyValues']")"
waitfor "d['policyValues'].get('weekNumbers') is True" 5 \
    && result policy-default-applied PASS || result policy-default-applied FAIL "$(q "['policyValues']")"
waitfor "any('loose.json' in x and 'writable by others' in x for x in d['policyIgnored']) and d['policySources'] == 1" 5 \
    && result policy-loose-file-ignored PASS || result policy-loose-file-ignored FAIL "$(q "['policyIgnored']") sources=$(q "['policySources']")"

# a hand edit tries both: the lock puts its value back, the default stays changed
python3 - "$SHANI_SHELL_SETTINGS" <<'PY'
import json, sys
p = sys.argv[1]; d = json.load(open(p))
d["reduceMotion"] = False; d["weekNumbers"] = False
json.dump(d, open(p, "w"), indent=2)
PY
sleep 2
waitfor "d['policyValues'].get('reduceMotion') is True and d['policyValues'].get('weekNumbers') is False" 6 \
    && result policy-lock-holds-default-yields PASS || result policy-lock-holds-default-yields FAIL "$(q "['policyValues']")"

# the row: says why, and the switch does not answer
ipc settingsAt access ""; sleep 2
if [ -f /testbed/lib/a11y_client.py ]; then
    # the reason is the switch's description - what a screen reader says after its name
    timeout 20 python3 /testbed/lib/a11y_client.py find "check box:^Reduce motion$" 2>/dev/null | grep -q "Required on this shared screen" \
        && result policy-row-says-why PASS || result policy-row-says-why FAIL "$(timeout 20 python3 /testbed/lib/a11y_client.py observe 2>&1 | grep -i -m3 'motion' | tr '\n' ';')"
    timeout 20 python3 /testbed/lib/a11y_client.py press "check box:^Reduce motion$" >/dev/null 2>&1; sleep 1
    waitfor "d['policyValues'].get('reduceMotion') is True" 3 \
        && result policy-switch-refuses PASS || result policy-switch-refuses FAIL "$(q "['policyValues']")"
fi
shot policy-locked-row 0.3
ipc closeAll

# the administrator takes the lock away: the setting is the person's again
printf '{ "defaults": { "weekNumbers": true } }\n' > "$pol/policy.json"
waitfor "d['policyLocked'] == 0" 8 && result policy-unlock-noticed PASS || result policy-unlock-noticed FAIL "$(q "['policyLocked']")"
python3 - "$SHANI_SHELL_SETTINGS" <<'PY'
import json, sys
p = sys.argv[1]; d = json.load(open(p)); d["reduceMotion"] = False
json.dump(d, open(p, "w"), indent=2)
PY
sleep 2
python3 -c "import json,sys; sys.exit(0 if json.load(open('$SHANI_SHELL_SETTINGS')).get('reduceMotion') is False else 1)" \
    && result policy-unlock-gives-back PASS || result policy-unlock-gives-back FAIL "$(grep -o '"reduceMotion": *[a-z]*' "$SHANI_SHELL_SETTINGS")"

# the fleet agent's way: a finished file renamed into policy.d, never a touch
# of policy.json. Added, replaced in place (same name, new contents) and
# removed - each must apply live.
drop() {  # drop JSON: what the agent does - write aside, then rename over
    printf '%s\n' "$1" > "$pol/policy.d/.50-fleet.json.tmp"
    chmod 644 "$pol/policy.d/.50-fleet.json.tmp"
    mv -f "$pol/policy.d/.50-fleet.json.tmp" "$pol/policy.d/50-fleet.json"
}
rm -f "$pol/policy.d/loose.json"
drop '{ "locked": { "weekNumbers": false }, "reason": "Set by the fleet." }'
waitfor "d['policyLocked'] == 1 and d['policyValues'].get('weekNumbers') is False" 6 \
    && result policy-dropin-added-live PASS || result policy-dropin-added-live FAIL "$(q "['policyLocked']") $(q "['policyValues']")"
drop '{ "locked": { "weekNumbers": true, "reduceMotion": true } }'
waitfor "d['policyLocked'] == 2 and d['policyValues'].get('weekNumbers') is True" 6 \
    && result policy-dropin-replaced-live PASS || result policy-dropin-replaced-live FAIL "$(q "['policyLocked']") $(q "['policyValues']")"
rm -f "$pol/policy.d/50-fleet.json"
waitfor "d['policyLocked'] == 0" 6 \
    && result policy-dropin-removed-live PASS || result policy-dropin-removed-live FAIL "$(q "['policyLocked']")"

cp "$pol/settings.before" "$SHANI_SHELL_SETTINGS"
policy_shell ""
waitfor "d['policyLocked'] == 0" 15 && result policy-off-again PASS || result policy-off-again FAIL "$(q "['policyLocked']")"
unlock 2>/dev/null || true
