# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=desk-extras)
# ---- two desktop widgets: Problems today (the journal's errors since boot,
#      repeats folded with a count) and a Tip (one a day, its keys shown) ----
ipc closeAll
now=$(date +%s)000000
python3 - "$now" > /tmp/fake-journal-errors.jsonl <<'PY'
import json, sys
t = int(sys.argv[1])
for i, (who, msg) in enumerate([("bluetoothd", "Failed to set mode: Blocked through rfkill"), ("kernel", "ACPI Error: AE_NOT_FOUND"),
                                ("bluetoothd", "Failed to set mode: Blocked through rfkill"), ("bluetoothd", "Failed to set mode: Blocked through rfkill")]):
    print(json.dumps({"SYSLOG_IDENTIFIER": who, "MESSAGE": msg, "PRIORITY": "3", "__REALTIME_TIMESTAMP": str(t + i * 1000000)}))
PY
settings '{"desktopWidgets": ["clock", "problems", "tip"]}'
sleep 1; ipc problemsRefresh
waitfor "d['problemsRead'] and d['problemsTotal'] == 4" 6 \
    && qq "d['problemsRows']" | grep -q "bluetoothd: Failed to set mode: Blocked through rfkill x3" \
    && result desk-problems-folds-repeats PASS "$(q "['problemsRows']")" \
    || result desk-problems-folds-repeats FAIL "total $(q "['problemsTotal']"), rows $(q "['problemsRows']")"
n=$(niri msg -j layers | python3 -c "import json,sys; print(sorted(l['namespace'] for l in json.load(sys.stdin) if l['namespace'] in ('shani-desk-problems', 'shani-desk-tip')))")
[ "$n" = "['shani-desk-problems', 'shani-desk-tip']" ] && result desk-problems-and-tip-on-the-desktop PASS || result desk-problems-and-tip-on-the-desktop FAIL "layers $n"
# clear of the left rail (it once lay over the card's first letters)
rail=$(niri msg -j layers | python3 -c "import json,sys; print(sum(1 for l in json.load(sys.stdin) if l['namespace'] == 'shani-left-rail'))")
cx=$(timeout 20 python3 /testbed/lib/a11y_client.py find "button:problems? today, opens Logs" 2>/dev/null | grep -o '@[0-9]*' | head -1 | tr -d @)
[ "$rail" -ge 1 ] && [ "${cx:-0}" -ge 60 ] && result desk-cards-clear-of-the-rail PASS "card at x=$cx" \
    || result desk-cards-clear-of-the-rail FAIL "rail layers $rail, card at x=${cx:-none}"
shot desk-extras 0.5
settings '{}'
