"""Mail gaps: Cc/Bcc, saved attachments, flags and archive, view source and
opt-in remote images.

The command dispatcher is driven with a private config and fake IMAP/SMTP
objects, so each assertion follows the same path the service takes.
"""

import contextlib
import email
import email.policy
import importlib.machinery
import importlib.util
import io
import json
import sys
from email.message import EmailMessage
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BRIDGE = ROOT / "bridge/mail.py"
SERVICE = ROOT / "shani/Services/Mail.qml"
WINDOW = ROOT / "shani/Modules/Mail/MailWindow.qml"


def load(tmp=None):
    loader = importlib.machinery.SourceFileLoader("mail_gap_under_test", str(BRIDGE))
    spec = importlib.util.spec_from_loader("mail_gap_under_test", loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    if tmp is not None:
        mod.CONF = tmp / "mail.json"
    return mod


def run(mod, *args):
    buf = io.StringIO()
    old = sys.argv
    sys.argv = ["mail.py"] + list(args)
    try:
        with contextlib.redirect_stdout(buf):
            rc = mod.main()
    finally:
        sys.argv = old
    return rc, json.loads(buf.getvalue() or "null")


def raw_mail():
    m = EmailMessage()
    m["From"] = "a@b.c"
    m["To"] = "d@e.f"
    m["Subject"] = "Hi"
    m.set_content("hello body")
    m.add_attachment(
        b"ATTACH-BYTES",
        maintype="application",
        subtype="octet-stream",
        filename="note.bin",
    )
    return m.as_bytes()


def raw_html_mail():
    m = EmailMessage()
    m["From"] = "a@b.c"
    m["To"] = "d@e.f"
    m["Subject"] = "Html"
    m.set_content("plain")
    m.add_alternative('<p>Hi</p><img src="http://tracker/x.png">', subtype="html")
    return m.as_bytes()


class FakeBox:
    """An IMAP account as imaplib answers for it. Its one message has UID 7 but
    sequence number 1 - as on any real account once something was deleted - so
    a command that names the message by position finds nothing, as it would
    against a server (the bridge once deleted the wrong message that way)."""

    UID = "7"

    def __init__(self, raw=b"", flags=b"\\Seen", caps=("IMAP4REV1", "UIDPLUS", "MOVE"), folder_list=None):
        self.raw, self.flags, self.calls = raw, flags, []
        self.capabilities = caps
        self.untagged_responses = {}
        self.folder_list = folder_list or [
            b'(\\HasNoChildren) "." INBOX',
            b'(\\HasNoChildren \\Trash) "." Trash',
            b'(\\HasNoChildren) "." Archive',
        ]

    def select(self, *a, **k):
        self.calls.append(("select",) + a)
        return ("OK", [b"1"])

    def list(self):
        return ("OK", list(self.folder_list))

    def status(self, name, what):
        return ("OK", [name.encode() + b" (MESSAGES 1 UNSEEN 0)"])

    def create(self, *a):
        self.calls.append(("create",) + a)
        return ("OK", [b"Created"])

    def subscribe(self, *a):
        return ("OK", [b"Subscribed"])

    def uid(self, cmd, *args):
        self.calls.append(("uid", cmd) + args)
        if cmd == "SEARCH":
            return ("OK", [self.UID.encode()])
        if cmd == "FETCH":
            if self.UID not in str(args[0]).split(","):
                return ("OK", [None])
            meta = b"1 (UID 7 FLAGS (" + self.flags + b") BODY[] {%d}" % len(self.raw)
            return ("OK", [(meta, self.raw), b")"])
        if cmd == "MOVE":
            self.untagged_responses["COPYUID"] = [b"1 7 12"]
        return ("OK", [b"Done"])

    # the commands that name messages by sequence number: never to be used
    def fetch(self, *a):
        raise AssertionError("FETCH by sequence number: %r" % (a,))

    def store(self, *a):
        raise AssertionError("STORE by sequence number: %r" % (a,))

    def copy(self, *a):
        raise AssertionError("COPY by sequence number: %r" % (a,))

    def expunge(self):
        raise AssertionError("a bare EXPUNGE also erases what other clients marked deleted")

    def logout(self):
        pass


class FakeSMTP:
    last = None

    def __init__(self, *a, **k):
        pass

    def __enter__(self):
        return self

    def __exit__(self, *a):
        pass

    def login(self, *a):
        pass

    def ehlo(self):
        pass

    def has_extn(self, name):
        return False

    def starttls(self, *a):
        pass

    def send_message(self, msg, to_addrs=None):
        FakeSMTP.last = (msg, to_addrs)


def test_attachment_data_decodes_only_the_listed_parts():
    m = load()
    msg = email.message_from_bytes(raw_mail(), policy=email.policy.default)
    assert [a["name"] for a in m.attachments_of(msg)] == ["note.bin"]
    name, payload = m.attachment_data(msg, 0)
    assert name == "note.bin" and payload == b"ATTACH-BYTES"
    assert m.attachment_data(msg, 4) is None


def test_save_attachment_command_writes_the_decoded_bytes(tmp_path, monkeypatch):
    m = load(tmp_path)
    monkeypatch.setattr(m, "imap_connect", lambda c: FakeBox(raw=raw_mail()))
    out = tmp_path / "saved.bin"
    rc, answer = run(m, "saveattachment", "7", "0", str(out))
    assert rc == 0 and answer["ok"] is True
    assert out.read_bytes() == b"ATTACH-BYTES"
    assert answer["name"] == "note.bin" and answer["size"] == len(b"ATTACH-BYTES")


def test_send_accepts_cc_and_bcc_without_leaking_the_bcc(monkeypatch):
    m = load()
    # Port 587 now correctly uses STARTTLS (plain SMTP), not implicit SSL.
    monkeypatch.setattr(m.smtplib, "SMTP_SSL", FakeSMTP)
    monkeypatch.setattr(m.smtplib, "SMTP", FakeSMTP)
    monkeypatch.setattr(m, "password", lambda: "")
    FakeSMTP.last = None
    rc, answer = run(m, "send", "to@x", "Subject", "Body", "cc@x", "bcc@x")
    assert rc == 0 and answer["ok"]
    msg, recipients = FakeSMTP.last
    assert msg["To"] == "to@x" and msg["Cc"] == "cc@x"
    assert "Bcc" not in msg
    assert recipients == ["to@x", "cc@x", "bcc@x"]


def test_flag_mark_unread_and_archive_reach_imap(monkeypatch):
    m = load()
    box = FakeBox()
    monkeypatch.setattr(m, "imap_connect", lambda c: box)
    rc, answer = run(m, "flag", "7", "\\Flagged", "1")
    assert rc == 0 and answer["ok"]
    assert ("uid", "STORE", "7", "+FLAGS", "(\\Flagged)") in box.calls
    run(m, "markunread", "7")
    assert ("uid", "STORE", "7", "-FLAGS", "(\\Seen)") in box.calls
    run(m, "move", "7", "Archive")
    assert ("uid", "MOVE", "7", '"Archive"') in box.calls


def test_list_and_read_report_the_starred_flag(monkeypatch):
    m = load()
    monkeypatch.setattr(
        m, "imap_connect", lambda c: FakeBox(raw=raw_mail(), flags=b"\\Flagged")
    )
    rc, rows = run(m, "list", "INBOX")
    assert rc == 0 and rows[0]["starred"] is True and rows[0]["uid"] == "7"
    rc, message = run(m, "read", "7")
    assert rc == 0 and message["starred"] is True


def test_source_returns_the_message_as_it_arrived(monkeypatch):
    m = load()
    monkeypatch.setattr(m, "imap_connect", lambda c: FakeBox(raw=raw_mail()))
    rc, answer = run(m, "source", "7")
    assert rc == 0 and "Subject: Hi" in answer["source"]


def test_remote_images_are_opt_in_and_scripts_stay_stripped(tmp_path, monkeypatch):
    m = load(tmp_path)
    html = '<p>Hi</p><img src="http://tracker/x.png"><script>alert(1)</script>'
    assert "[image]" in m.safe_html(html)
    assert "tracker" not in m.safe_html(html)
    assert "tracker" in m.safe_html(html, True)
    assert "alert" not in m.safe_html(html, True)
    rc, answer = run(m, "setremote", "1")
    assert rc == 0 and answer["remote"] is True and m.conf()["remoteImages"] is True
    monkeypatch.setattr(m, "imap_connect", lambda c: FakeBox(raw=raw_html_mail()))
    rc, message = run(m, "read", "7")
    assert rc == 0 and "tracker" in message["html"]


def test_mailhog_accepts_source_save_attachment_and_flags(tmp_path, monkeypatch):
    m = load(tmp_path)
    m.save_conf(
        {"kind": "mailhog", "mailhog": {"url": "http://127.0.0.1:8025"}, "account": {}}
    )
    payload = {
        "messages": [
            {
                "ID": "1",
                "Raw": "Subject: Hi\n\nbody",
                "Content": {
                    "Headers": {"From": ["a@b.c"], "Subject": ["Hi"]},
                    "Body": "body",
                    "Attachments": [
                        {
                            "Name": "x.txt",
                            "Content-Type": "text/plain",
                            "Size": 5,
                            "Content": "aGVsbG8=",
                        }
                    ],
                },
            }
        ]
    }
    monkeypatch.setattr(m, "mh_get", lambda url, path: payload)
    rc, answer = run(m, "source", "1")
    assert rc == 0 and "Subject: Hi" in answer["source"]
    out = tmp_path / "x.txt"
    rc, answer = run(m, "saveattachment", "1", "0", str(out))
    assert rc == 0 and out.read_bytes() == b"hello"
    rc, answer = run(m, "flag", "1", "\\Flagged", "1")
    assert rc == 0 and answer["ok"]


def test_ui_wires_the_new_mail_commands():
    service = SERVICE.read_text()
    window = WINDOW.read_text()
    for cmd in ("markunread", "flag", "move", "source", "saveattachment", "setremote"):
        assert '"%s"' % cmd in service
    assert "ccBox" in window and "bccBox" in window
    assert "Save attachment" in window and "View source" in window
    assert "Load images" in window and "Archive" in window


# ---- delete goes to the Trash; only the Trash erases, and only that message --


def test_delete_moves_to_the_trash_and_says_where(monkeypatch):
    m = load()
    box = FakeBox(raw=b"Message-ID: <a@b>\r\nSubject: x\r\n\r\nbody")
    monkeypatch.setattr(m, "imap_connect", lambda c: box)
    rc, answer = run(m, "delete", "7", "INBOX")
    assert rc == 0 and answer["ok"] and answer["trash"] == "Trash"
    assert answer["uid"] == "12" and answer["messageId"] == "<a@b>"
    assert ("uid", "MOVE", "7", '"Trash"') in box.calls
    assert not any(c[:2] == ("uid", "STORE") for c in box.calls), "a delete outside the Trash erases nothing"


def test_deleting_in_the_trash_erases_only_that_message(monkeypatch):
    m = load()
    box = FakeBox()
    monkeypatch.setattr(m, "imap_connect", lambda c: box)
    rc, answer = run(m, "delete", "7", "Trash")
    assert rc == 0 and answer["permanent"] is True
    assert ("uid", "STORE", "7", "+FLAGS.SILENT", "(\\Deleted)") in box.calls
    assert ("uid", "EXPUNGE", "7") in box.calls


def test_without_uidplus_nothing_else_is_expunged(monkeypatch):
    m = load()
    box = FakeBox(caps=("IMAP4REV1",))
    monkeypatch.setattr(m, "imap_connect", lambda c: box)
    rc, answer = run(m, "delete", "7", "INBOX")
    assert rc == 0 and answer["trash"] == "Trash"
    assert ("uid", "COPY", "7", '"Trash"') in box.calls
    assert ("uid", "STORE", "7", "+FLAGS.SILENT", "(\\Deleted)") in box.calls
    assert not any(c[:2] == ("uid", "EXPUNGE") for c in box.calls)


def test_no_trash_folder_makes_one(monkeypatch):
    m = load()
    box = FakeBox(folder_list=[b'(\\HasNoChildren) "/" "INBOX"'])
    monkeypatch.setattr(m, "imap_connect", lambda c: box)
    rc, answer = run(m, "delete", "7", "INBOX")
    assert rc == 0 and answer["trash"] == "Trash"
    assert ("create", '"Trash"') in box.calls


def test_restore_moves_it_back(monkeypatch):
    m = load()
    box = FakeBox()
    monkeypatch.setattr(m, "imap_connect", lambda c: box)
    rc, answer = run(m, "restore", "Trash", "INBOX", "7", "<a@b>")
    assert rc == 0 and answer["ok"]
    assert ("select", '"Trash"') in box.calls
    assert ("uid", "MOVE", "7", '"INBOX"') in box.calls


def test_a_message_id_that_is_not_a_number_is_refused(monkeypatch):
    import pytest

    m = load()
    monkeypatch.setattr(m, "imap_connect", lambda c: FakeBox())
    with pytest.raises(ValueError):
        m.imap_delete({}, "1:*", "INBOX")


def test_folders_mark_the_trash_whatever_the_separator(monkeypatch):
    m = load()
    monkeypatch.setattr(m, "imap_connect", lambda c: FakeBox())
    rc, rows = run(m, "folders")
    assert rc == 0 and [r["name"] for r in rows] == ["INBOX", "Trash", "Archive"]
    assert [r.get("trash", False) for r in rows] == [False, True, False]


def test_starttls_uses_the_imap_capabilities_not_smtp_ehlo(monkeypatch):
    """IMAP has no EHLO: the port-143 path crashed before it could log in."""
    m = load()
    seen = []

    class Plain:
        capabilities = ("IMAP4REV1", "STARTTLS")

        def __init__(self, host, port, timeout=None):
            seen.append(("connect", host, port))

        def starttls(self, ssl_context=None):
            seen.append(("starttls",))

        def login(self, user, pw):
            seen.append(("login", user))

    monkeypatch.setattr(m.imaplib, "IMAP4", Plain)
    monkeypatch.setattr(m, "password", lambda: "pw")
    m.imap_connect({"imap": {"host": "mail.example.com", "port": 143, "ssl": False, "user": "me"}})
    assert seen == [("connect", "mail.example.com", 143), ("starttls",), ("login", "me")]


def test_the_window_offers_undo_and_confirms_in_the_trash():
    w = WINDOW.read_text()
    q = SERVICE.read_text()
    assert "function restoreDeleted()" in q and 'run("restore", [d.trash, d.folder' in q
    assert "readonly property bool inTrash:" in q
    assert 'onClicked: { Mail.restoreDeleted(); Mail.note = ""; }' in w
    assert w.count('text: Tr.t("Delete for good")') == 2 and "visible: Mail.inTrash" in w


def test_nothing_in_a_mail_reaches_outside_it(tmp_path):
    """An allow-list: the block-list removed <img> but kept background= and
    CSS url(), and Qt fetched all five (each case below was a request to a
    recording server, rendered by a real Qt Text)."""
    m = load(tmp_path)
    U = "http://tracker.example/"
    for trick in (
        f'<table background="{U}a.png"><tr><td>Hi</td></tr></table>',
        f'<table><tr><td background="{U}b.png">Hi</td></tr></table>',
        f'<body background="{U}c.png"><p>Hi</p></body>',
        f'<p style="background-image: url({U}d.png)">Hi</p>',
        f'<IMG SRC="{U}e.png"><TD BACKGROUND="{U}f.png">x</TD>',
        f'<img src={U}g.png>',
        f'<p>a<img src="{U}h.png"',
        f'<script>document.write("<img src={U}i.png>")</script>',
        f'<font color="red" style="background:url({U}j.png)">Hi</font>',
        '<a href="javascript:alert(1)">x</a><a href="data:text/html,x">y</a>',
    ):
        out = m.safe_html(trick)
        assert "tracker" not in out and "javascript" not in out and "data:" not in out, out


def test_the_cleaner_keeps_the_message(tmp_path):
    m = load(tmp_path)
    assert m.safe_html("<p>Tom &amp; Jerry &lt;3</p>") == "<p>Tom &amp; Jerry &lt;3</p>"
    assert m.safe_html('<a href="https://ex.org/x?a=1&amp;b=2">link</a>') == '<a href="https://ex.org/x?a=1&amp;b=2">link</a>'
    assert m.safe_html('<table border="1"><tr><td colspan="2"><b>x</b></td></tr></table>') \
        == '<table border="1"><tr><td colspan="2"><b>x</b></td></tr></table>'
    assert m.safe_html("<div><p>unclosed") == "<div><p>unclosed</p></div>"
    assert m.safe_html('<img src="https://ex.org/p.png" onerror="x()">', True) == '<img src="https://ex.org/p.png">'
