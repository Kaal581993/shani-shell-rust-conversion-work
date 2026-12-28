# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=mail-imap)
# ---- Mail against a real IMAP server (Dovecot), not a stand-in --------------
# The account is set up the way a real one looks after a while: a message was
# deleted earlier, so a message's UID is no longer its position in the folder.
# The bridge once named messages by position: searching for one message and
# pressing Delete erased the next one, for good (2026-12-28). Here:
#   - Delete on a searched message moves that message, and only it, to the Trash
#   - Undo brings it back
#   - in the Trash, "Delete for good" asks twice and erases only that message:
#     another client's message marked deleted there is left alone
# Every check reads the server itself (imaplib), not the shell's idea of it.
A11Y=${A11Y:-/testbed/lib/a11y_client.py}
IMAP_PORT=${SHANI_MAIL_IMAP_PORT:-10143}
CONF=/root/.config/shani-shell/mail.json

if ! command -v dovecot >/dev/null; then
    result mail-imap SKIP "dovecot is not in this shani-shell-dev image (sh dev/check.sh --build shell=mail-imap)"
else
id tester >/dev/null 2>&1 || useradd -m tester
echo 'tester:imap-pw' | chpasswd
rm -rf /home/tester/Maildir
cat > /etc/dovecot/dovecot.conf <<CONFEOF
dovecot_config_version = 2.4.0
dovecot_storage_version = 2.4.0
protocols = imap
listen = 127.0.0.1
auth_allow_cleartext = yes
ssl = no
mail_driver = maildir
mail_path = ~/Maildir
log_path = /tmp/dovecot.log
service imap-login {
  inet_listener imap {
    port = $IMAP_PORT
  }
}
namespace inbox {
  inbox = yes
  mailbox Trash {
    special_use = \\Trash
    auto = create
  }
}
userdb passwd {
}
passdb pam {
}
CONFEOF
doveadm stop >/dev/null 2>&1; dovecot
i=0; until python3 -c "import socket; socket.create_connection(('127.0.0.1', $IMAP_PORT), 1)" 2>/dev/null || [ $i -ge 20 ]; do sleep 0.25; i=$((i+1)); done

# what the server holds, asked directly: "INBOX: a,b | Trash: c"
imap() { python3 - "$IMAP_PORT" "$@" <<'PY'
import imaplib, sys
port, what = int(sys.argv[1]), sys.argv[2]
b = imaplib.IMAP4("127.0.0.1", port); b.login("tester", "imap-pw")
def subjects(folder, deleted_too=False):
    b.select('"%s"' % folder)
    typ, d = b.uid("SEARCH", None, "ALL" if deleted_too else "UNDELETED")
    uids = (d[0] or b"").split()
    if not uids:
        return []
    typ, d = b.uid("FETCH", b",".join(uids).decode(), "(BODY.PEEK[HEADER.FIELDS (SUBJECT)])")
    return sorted(x[1].decode().strip().split(": ", 1)[1] for x in d if isinstance(x, tuple))
if what == "seed":
    b.select("INBOX")
    for s in "ABCDE":
        b.append("INBOX", None, None, ("From: Sender %s <s%s@example.com>\r\nSubject: msg-%s\r\nMessage-ID: <%s@test>\r\n\r\nbody of %s\r\n" % (s, s, s, s, s)).encode())
    b.select("INBOX"); b.store(b"1", "+FLAGS", "\\Deleted"); b.expunge()   # msg-A, deleted long ago
elif what == "other-client-marks":
    # another mail client marked msg-X in the Trash deleted and did not purge it
    b.append("Trash", None, None, b"From: x@example.com\r\nSubject: msg-X\r\n\r\nkept\r\n")
    b.select("Trash"); typ, d = b.uid("SEARCH", None, "HEADER", "Subject", "msg-X")
    b.uid("STORE", d[0].split()[-1].decode(), "+FLAGS", "(\\Deleted)")
elif what == "show":
    print("INBOX: %s | Trash: %s" % (",".join(subjects("INBOX")), ",".join(subjects("Trash", True))))
b.logout()
PY
}
press() { timeout 20 python3 "$A11Y" press "$1" >/dev/null 2>&1; }

imap seed
mkdir -p "$(dirname "$CONF")"
cat > "$CONF" <<JSON
{"kind": "imap", "imap": {"host": "127.0.0.1", "port": $IMAP_PORT, "ssl": false, "user": "tester"},
 "account": {"name": "Shani Tester", "email": "tester@example.com"}}
JSON
printf 'imap-pw' | secret-tool store --label="Mail" service shani-mail 2>/dev/null

ipc mailOpen
waitfor "d['mailKind'] == 'imap' and d['mailCount'] == 4" 12 \
    && result mail-imap-lists-the-account PASS "$(q "['mailSubjects']")" || result mail-imap-lists-the-account FAIL "kind $(q "['mailKind']") $(q "['mailSubjects']") $(tail -3 /tmp/dovecot.log)"

# ---- search, then Delete: the message found is the one that goes ------------
ipc mailSearch "msg-D"
waitfor "d['mailQuery'] == 'msg-D' and d['mailSubject'] == 'msg-D'" 10 || true
press "button:^Delete$"
waitfor "d['mailNote'] == 'Moved to Trash'" 10 || true
got=$(imap show)
[ "$got" = "INBOX: msg-B,msg-C,msg-E | Trash: msg-D" ] \
    && result mail-imap-delete-takes-the-picked-message PASS "$got" || result mail-imap-delete-takes-the-picked-message FAIL "$got (note: $(q "['mailNote']"))"
[ "$(q "['mailUndoable']")" = 1 ] && result mail-imap-delete-offers-undo PASS || result mail-imap-delete-offers-undo FAIL "$(q "['mailUndoable']")"

# ---- Undo: it comes back -----------------------------------------------------
press "button:^Undo$"
i=0; until [ "$(imap show)" = "INBOX: msg-B,msg-C,msg-D,msg-E | Trash: " ] || [ $i -ge 20 ]; do sleep 0.5; i=$((i+1)); done
got=$(imap show)
[ "$got" = "INBOX: msg-B,msg-C,msg-D,msg-E | Trash: " ] \
    && result mail-imap-undo-brings-it-back PASS "$got" || result mail-imap-undo-brings-it-back FAIL "$got"

# ---- in the Trash: asked twice, then only that message is erased -----------
ipc mailSearch "msg-D"
waitfor "d['mailSubject'] == 'msg-D'" 10 || true
press "button:^Delete$"
waitfor "d['mailNote'] == 'Moved to Trash'" 10 || true
imap other-client-marks
ipc mailSearch ""
ipc mailFolder Trash
waitfor "d['mailInTrash'] == True and d['mailSubject'] == 'msg-D'" 10 \
    && result mail-imap-knows-the-trash PASS || result mail-imap-knows-the-trash FAIL "folder $(q "['mailFolder']") inTrash $(q "['mailInTrash']") $(q "['mailSubjects']")"
press "button:^Delete for good"
sleep 1
[ "$(imap show)" = "INBOX: msg-B,msg-C,msg-E | Trash: msg-D,msg-X" ] \
    && result mail-imap-trash-asks-first PASS || result mail-imap-trash-asks-first FAIL "$(imap show)"
press "button:^Delete for good"
i=0; until [ "$(imap show)" = "INBOX: msg-B,msg-C,msg-E | Trash: msg-X" ] || [ $i -ge 20 ]; do sleep 0.5; i=$((i+1)); done
got=$(imap show)
[ "$got" = "INBOX: msg-B,msg-C,msg-E | Trash: msg-X" ] \
    && result mail-imap-trash-erases-only-that-message PASS "$got" || result mail-imap-trash-erases-only-that-message FAIL "$got"

ipc mailClose
rm -f "$CONF"
secret-tool clear service shani-mail 2>/dev/null
doveadm stop >/dev/null 2>&1
fi
