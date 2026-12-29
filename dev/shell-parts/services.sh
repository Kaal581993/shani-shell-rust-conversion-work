# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=services)
# ---- the Services app (Ui.servicesApp): user units, timers and the person's
#      cron, with writes. No root or assistant tool is involved: systemctl
#      --user and crontab. The cron entry is added and removed through the app's
#      own IPC and read back from the real crontab, so a "Saved" that wrote
#      nothing cannot pass.
ipc servicesOpen; sleep 1.5
waitfor "d['servicesShown'] == True" 6 && result services-app-opens PASS || result services-app-opens FAIL "$(q "['servicesShown']")"
# the nested container has no user systemd bus, so an empty list is a valid
# answer - what is checked is that the bridge answers JSON, not a traceback
python3 "$SHANI_SERVICES_TOOL" services 2>/dev/null | python3 -c 'import json,sys; assert isinstance(json.load(sys.stdin), list)' \
    && result services-lists-units PASS || result services-lists-units FAIL "the bridge did not answer"
shot services-app 0.4

# the C and D of CRUD, read back from crontab itself
LINE="0 9 * * 1-5 /bin/true"
SHANI_CRONTAB=/work/dev/fake-crontab.sh SHANI_CRONTAB_FILE=/tmp/fake-crontab sh /work/dev/fake-crontab.sh -r
# the person's own crontab: a comment and a setting the app must leave alone
# (adding or removing a job once rewrote the file with the job lines only)
printf '# nightly backup - do not remove\nMAILTO=me@example.com\n' > /tmp/fake-crontab
ipc servicesCronAdd "0 9 * * 1-5" "/bin/true"; sleep 1.5
waitfor "d['cronCount'] == 1" 8 && result services-cron-added PASS "$(q "['cronCount']")" || result services-cron-added FAIL "$(q "['cronCount']")"
SHANI_CRONTAB=/work/dev/fake-crontab.sh SHANI_CRONTAB_FILE=/tmp/fake-crontab sh /work/dev/fake-crontab.sh -l | grep -qF "$LINE" && result services-cron-wrote-the-entry PASS || result services-cron-wrote-the-entry FAIL "$(SHANI_CRONTAB_FILE=/tmp/fake-crontab sh /work/dev/fake-crontab.sh -l 2>&1 | head -c 120)"
# the list says the schedule in words (Common/CronText), the command under it
A11Y=${A11Y:-/testbed/lib/a11y_client.py}
ipc servicesOpen; sleep 1
timeout 20 python3 "$A11Y" press "Scheduled jobs" >/dev/null 2>&1; sleep 1
found=$(timeout 20 python3 "$A11Y" find "Weekdays at 09:00" 2>/dev/null | head -1)
[ -n "$found" ] && result services-cron-said-in-words PASS "$found" || result services-cron-said-in-words FAIL "no 'Weekdays at 09:00' in the list"

# the Remove button itself, twice (it asks): the job is named by its text
# (escaped: the a11y query is a regex, and a schedule is full of "*")
RX=$(python3 -c 'import re, sys; print(re.escape(sys.argv[1]))' "$LINE")
timeout 20 python3 "$A11Y" press "button:^Remove $RX" >/dev/null 2>&1; sleep 0.5
timeout 20 python3 "$A11Y" press "button:^Remove $RX" >/dev/null 2>&1; sleep 1.5
waitfor "d['cronCount'] == 0" 8 && result services-cron-removed PASS || result services-cron-removed FAIL "$(q "['cronCount']")"
SHANI_CRONTAB=/work/dev/fake-crontab.sh SHANI_CRONTAB_FILE=/tmp/fake-crontab sh /work/dev/fake-crontab.sh -l | grep -qF "$LINE" && result services-cron-removed-the-entry FAIL "still in crontab" || result services-cron-removed-the-entry PASS

left=$(cat /tmp/fake-crontab 2>/dev/null | tr '\n' ';')
[ "$left" = "# nightly backup - do not remove;MAILTO=me@example.com;" ] \
    && result services-cron-keeps-the-persons-lines PASS || result services-cron-keeps-the-persons-lines FAIL "$left"

ipc servicesClose
rm -f /tmp/fake-crontab
