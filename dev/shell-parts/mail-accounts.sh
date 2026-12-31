# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=mail-accounts)
# ---- Mail: two accounts added in its window, against a real Dovecot and the
#      stand-in SMTP server: a wrong password keeps nothing, each account shows its
#      own mail, one is taken off and the other stays ----
A11Y=${A11Y:-/testbed/lib/a11y_client.py}
CONF=/root/.config/shani-shell/mail.json
PORT=10144
press() { timeout 20 python3 "$A11Y" press "$1" >/dev/null 2>&1; sleep "${2:-0.4}"; }
if ! command -v dovecot >/dev/null; then
    result mail-accounts SKIP "dovecot is not in this image (sh dev/check.sh --build shell=mail-accounts)"
else
rm -f "$CONF"; secret-tool clear service shani-mail 2>/dev/null
for u in asha meera; do
    id $u >/dev/null 2>&1 || useradd -m $u
    echo "$u:pw-$u" | chpasswd; rm -rf /home/$u/Maildir
done
cat > /tmp/dovecot-accounts.conf <<CONFEOF
dovecot_config_version = 2.4.0
dovecot_storage_version = 2.4.0
protocols = imap
listen = 127.0.0.1
auth_allow_cleartext = yes
ssl = no
base_dir = /run/dovecot-accounts
mail_driver = maildir
mail_path = ~/Maildir
log_path = /tmp/dovecot-accounts.log
service imap-login {
  inet_listener imap {
    port = $PORT
  }
}
userdb passwd {
}
passdb pam {
}
CONFEOF
dovecot -c /tmp/dovecot-accounts.conf
python3 /work/dev/fake-mailhog.py 8026 >/dev/null 2>&1 & MH_PID=$!
i=0; until python3 -c "import socket; socket.create_connection(('127.0.0.1', $PORT), 1)" 2>/dev/null || [ $i -ge 20 ]; do sleep 0.25; i=$((i+1)); done
for u in asha meera; do python3 - $u <<PY
import imaplib, sys
u = sys.argv[1]; b = imaplib.IMAP4("127.0.0.1", $PORT); b.login(u, "pw-" + u)
b.append("INBOX", None, None, f"From: Friend <f@example.org>\r\nSubject: for {u}\r\n\r\nhello {u}\r\n".encode()); b.logout()
PY
done
SMTP=$(python3 -c "import re; print((re.findall(r'\b1025\b', open('/work/dev/fake-mailhog.py').read()) or ['1025'])[0])")
# the form, filled in from the keyboard: Tab goes field to field
fill() { # user password
    press "button:^Set the servers$" 0.5
    for v in Test "$1@mail.test" "$2" 127.0.0.1 "$PORT" 127.0.0.1 "$SMTP" "$1"; do
        wtype -M ctrl a -m ctrl; wtype "$v"; sleep 0.1; wtype -k Tab; sleep 0.1
        [ "$v" = "$2" ] && { wtype -k Tab; sleep 0.1; }     # past the show-password eye
    done
}
note=$(q "['mailNote']")      # an earlier part may have left one
ipc mailOpen; sleep 1.2; shot mail-no-account 0.1
if grep -aq 'Mail/.*\(is not\|unavailable\|Error\)' /work/out/logs/qs.log; then
    result mail-window-loads FAIL "$(grep -a 'Mail/' /work/out/logs/qs.log | tail -2)"     # every wait below would only time out
else
result mail-window-loads PASS
[ "$(q "['mailNote']")" = "$note" ] && result mail-no-account-is-no-error PASS || result mail-no-account-is-no-error FAIL "$(q "['mailNote']")"
press "button:^Add a mail account$" 0.6
fill asha nonsense; press "button:^Add account$" 0.5
waitfor "d['mailAddError'] == 'password'" 12 && [ ! -e "$CONF" ] && result mail-wrong-password-keeps-nothing PASS || result mail-wrong-password-keeps-nothing FAIL "$(q "['mailAddError']") $(cat $CONF 2>/dev/null)"
shot mail-account-form 0.2
press "button:^Cancel$"; press "button:^Add a mail account$" 0.6
fill asha pw-asha; press "button:^Add account$" 0.5
waitfor "d['mailAccounts'] == ['asha@mail.test'] and d['mailSubject'] == 'for asha'" 15 && result mail-account-added PASS || result mail-account-added FAIL "$(q "['mailAddError'], d['mailAccounts'], d['mailSubject']") $(tail -2 /tmp/dovecot-accounts.log)"
press "button:^Add a mail account$" 0.6
fill meera pw-meera; press "button:^Add account$" 0.5
waitfor "len(d['mailAccounts']) == 2 and d['mailSubject'] == 'for meera'" 15 && result mail-second-account PASS || result mail-second-account FAIL "$(q "['mailAddError'], d['mailAccounts'], d['mailSubject']")"
shot mail-two-accounts 0.2
press "list item:^asha@mail.test" 0.5
waitfor "d['mailSubject'] == 'for asha'" 12 && result mail-switches-account PASS || result mail-switches-account FAIL "$(q "['mailCurrent'], d['mailSubject']")"
grep -q "pw-" "$CONF" && result mail-password-not-in-the-file FAIL || result mail-password-not-in-the-file PASS
python3 /work/bridge/mail.py remove a1 >/dev/null; ipc mailOpen
waitfor "d['mailAccounts'] == ['meera@mail.test'] and d['mailSubject'] == 'for meera'" 12 && result mail-account-taken-off PASS || result mail-account-taken-off FAIL "$(q "['mailAccounts'], d['mailSubject']")"
fi
ipc mailClose
kill $MH_PID 2>/dev/null; doveadm -c /tmp/dovecot-accounts.conf stop >/dev/null 2>&1
rm -f "$CONF"; secret-tool clear service shani-mail 2>/dev/null
fi
