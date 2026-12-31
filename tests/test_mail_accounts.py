"""bridge/mail.py: several accounts, finding an address's servers, and signing in."""

import imaplib
import importlib.util
import json
import smtplib
import ssl
import stat
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent

# secret-tool with its real rule: a lookup matches items that have every attribute asked for
KEYRING = '''#!/usr/bin/env python3
import json, os, sys
f = os.environ["FAKE_KEYRING"]
items = json.load(open(f)) if os.path.exists(f) else []
verb, args = sys.argv[1], sys.argv[2:]
if args[0] == "--label": args = args[2:]
want = dict(zip(args[::2], args[1::2]))
hit = [i for i in items if want.items() <= i["a"].items()]
if verb == "lookup":
    if not hit: sys.exit(1)
    print(hit[0]["v"], end="")
elif verb == "clear": items = [i for i in items if i not in hit]
elif verb == "store": items = [i for i in items if i["a"] != want] + [{"a": want, "v": sys.stdin.read()}]
json.dump(items, open(f, "w"))
'''


@pytest.fixture
def m(tmp_path, monkeypatch):
    tool = tmp_path / "secret-tool"
    tool.write_text(KEYRING)
    tool.chmod(tool.stat().st_mode | stat.S_IXUSR)
    monkeypatch.setenv("SHANI_SECRET_TOOL", str(tool))
    monkeypatch.setenv("FAKE_KEYRING", str(tmp_path / "ring.json"))
    monkeypatch.delenv("SHANI_MAIL_PASSWORD", raising=False)
    spec = importlib.util.spec_from_file_location("mail_accounts", ROOT / "bridge/mail.py")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    mod.CONF = tmp_path / "mail.json"
    monkeypatch.setattr(mod, "try_out", lambda c, pw: "" if pw != "wrong" else "password")
    return mod


def form(n, pw="pw"):
    return {"name": "Asha", "email": f"{n}@example.org", "password": pw + n,
            "imap": {"host": "imap.example.org", "port": 993}, "smtp": {"host": "smtp.example.org", "port": 587}}


def test_each_account_has_its_own_password(m):
    a, b = m.cmd_add(form("one"))["id"], m.cmd_add(form("two"))["id"]
    assert m.conf()["account"]["email"] == "two@example.org" and m.password() == "pwtwo"
    m.ACCOUNT = a
    assert m.conf()["account"]["email"] == "one@example.org" and m.password() == "pwone"
    m.ACCOUNT = ""
    assert m.cmd_use(a)["ok"] and m.password() == "pwone"
    assert m.cmd_remove(a)["ok"] and m.conf_all()["current"] == b and m.password() == "pwtwo"
    assert m.cmd_remove(b)["ok"] and m.accounts(m.conf_all()) == [] and m.password() == ""
    assert "pw" not in m.CONF.read_text()


def test_the_account_from_before_keeps_its_password(m):
    m.CONF.write_text(json.dumps({"kind": "imap", "imap": {"host": "old", "user": "o"}, "smtp": {}, "account": {"email": "old@example.org"}, "remoteImages": True}))
    m.secret("store", value="oldpw", label=("--label", "Mail"))
    assert m.password() == "oldpw"
    new = m.cmd_add(form("new"))["id"]
    assert m.password() == "pwnew" and m.conf()["remoteImages"] is True
    m.cmd_use("main")
    assert m.conf()["imap"]["host"] == "old" and m.password() == "oldpw"
    m.cmd_remove("main")
    assert m.conf_all()["current"] == new and m.password() == "pwnew"


def test_a_removed_account_never_answers_with_another(m):
    m.cmd_add(form("one"))
    m.ACCOUNT = "a9"
    assert m.conf()["imap"] == {} and m.password() == ""


def test_nothing_is_kept_when_the_sign_in_fails(m):
    got = m.cmd_add({**form("one"), "password": "wrong"})
    assert got["error"] == "password" and not m.CONF.exists()
    m.cmd_add(form("one"))
    assert m.cmd_add(form("one"))["error"] == "twice"


def test_known_providers(m):
    assert m.guess("a@googlemail.com")["imap"] == {"host": "imap.gmail.com", "port": 993}
    assert m.guess("a@hotmail.com")["note"] == "no-password"
    assert m.guess("a@icloud.com")["smtp"]["port"] == 587
    assert m.guess("a@b")["error"] == "settings" and m.guess("a@../x.org")["error"] == "settings"


XML = """<clientConfig><emailProvider id="x"><incomingServer type="pop3"><hostname>pop</hostname></incomingServer>
<incomingServer type="imap"><hostname>plain.example</hostname><port>143</port><socketType>plain</socketType></incomingServer>
<incomingServer type="imap"><hostname>mx.%EMAILDOMAIN%</hostname><port>993</port><socketType>SSL</socketType><username>%EMAILLOCALPART%</username></incomingServer>
<outgoingServer type="smtp"><hostname>{smtp}</hostname><port>465</port><socketType>SSL</socketType></outgoingServer></emailProvider></clientConfig>"""


def test_autoconfig_takes_only_encrypted_servers(m):
    got = m.autoconfig(XML.format(smtp="out.example"), "asha@uni.example")
    assert got == {"imap": {"host": "mx.uni.example", "port": 993}, "smtp": {"host": "out.example", "port": 465}, "user": "asha"}
    assert m.autoconfig(XML.format(smtp="bad host/x"), "asha@uni.example") is None


@pytest.mark.parametrize("raised,at,word", [
    (imaplib.IMAP4.error("no"), "imap", "password"), (ssl.SSLCertVerificationError("x"), "imap", "certificate"),
    (ValueError("clear"), "imap", "unsafe"), (TimeoutError(), "imap", "server"),
    (smtplib.SMTPAuthenticationError(535, b"no"), "smtp", "smtp-password"), (OSError(), "smtp", "smtp"),
    (smtplib.SMTPServerDisconnected(), "smtp", "smtp")])
def test_what_went_wrong_is_named(monkeypatch, raised, at, word):
    spec = importlib.util.spec_from_file_location("mail_try", ROOT / "bridge/mail.py")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    monkeypatch.setenv("SHANI_MAIL_PASSWORD", "")

    class Box:
        def logout(self): pass

    def fail(_c): raise raised
    monkeypatch.setattr(mod, "imap_connect", fail if at == "imap" else lambda c: Box())
    monkeypatch.setattr(mod, "smtp_connect", fail)
    assert mod.try_out({}, "pw") == word
