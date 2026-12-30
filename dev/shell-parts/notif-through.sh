# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=notif-through)
# ---- an "Always pop up" rule (Settings > Notifications > Rules): a code or
#      a person's name comes through a focus mode that holds the rest back ----
ipc dismissAll 2>/dev/null; ipc closeAll
RULES="$HOME/.config/shani-shell/notif-rules.json"
cp "$RULES" /tmp/notif-rules.saved 2>/dev/null
printf '{"rules": [{"pattern": "verification code", "action": "through"}]}' > "$RULES"
ipc focus Work
waitfor "d['focus'] != ''" 3 >/dev/null; sleep 0.5
notify-send -a Chatty "Lunch plans" "anyone up for lunch?"
notify-send -a Bank "Your verification code" "482913 - valid for 5 minutes"
waitfor "'Your verification code' in d['popupSummaries']" 5 \
    && ! q "['popupSummaries']" | grep -q "Lunch plans" \
    && result notif-rule-through-focus PASS "$(q "['popupSummaries']"), through $(q "['rulesThrough']")" \
    || result notif-rule-through-focus FAIL "focus '$(q "['focus']")', pop-ups $(q "['popupSummaries']"), through $(q "['rulesThrough']")"
ipc focus ""
if [ -f /tmp/notif-rules.saved ]; then mv /tmp/notif-rules.saved "$RULES"; else printf '{"rules": []}' > "$RULES"; fi
ipc dismissAll 2>/dev/null
