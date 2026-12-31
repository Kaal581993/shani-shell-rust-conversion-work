#!/usr/bin/env python3
"""Mail for the shell's reader.

Two backends behind one set of commands:

  imap    a real account over IMAP (imaplib) and SMTP (smtplib)
  mailhog a developer mail server (MailHog/Mailpit): reading through its HTTP
          API, sending to its SMTP on localhost:1025 — no account, no password,
          so the whole reader can be driven by the test suite

Settings in ~/.config/shani-shell/mail.json: one account as below, or several,
{"accounts": [{"id": "a1", ...the same keys...}], "current": "a1"}. `--account ID`
before a command picks one; else it is the current one.
  {"kind": "imap"|"mailhog", "mailhog": {"url": "http://127.0.0.1:8025"},
   "imap": {"host": "", "port": 993, "user": "", "ssl": true},
   "smtp": {"host": "", "port": 587, "user": "", "ssl": true},
   "account": {"name": "", "email": ""}}

The IMAP/SMTP password comes from $SHANI_MAIL_PASSWORD, else from the secret
service (`secret-tool lookup service shani-mail account ID`; an account from
before there were several has no account attribute), never from this file.

Commands, one JSON answer on stdout:
  state                 {"kind", "account": {"name","email"}, "accounts", "current"}
  guess <email>         {"imap", "smtp", "user", "note"}: the provider's servers;
                        note: app-password | no-password (it wants a web sign-in)
  add                   {"name","email","password","user","imap","smtp"} on stdin:
                        signs in to both servers first, saves only when both let it
                        {"ok", "id"} or {"error": settings | password | server |
                        certificate | unsafe | smtp | smtp-password | keyring | twice}
  use <id>              the current account from now on
  remove <id>           forget the account and its password; the mail stays there
  folders               [{"name", "unread", "total"}]
  list <folder>         [{"uid", "from", "subject", "date", "snippet", "unread"}]
  read <uid>            {"from", "to", "subject", "date", "text", "html", "attachments", "starred"}
  markread <uid>        {"ok": true}
  markunread <uid>      {"ok": true}
  flag <uid> <flag> <on> [folder]   e.g. \\Flagged for a star
  move <uid> <folder>   move to another folder (Archive)
  source <uid>          {"source": "..."}  the message as it arrived
  save <uid> <index> <dest> [folder]  decode one MIME part to a file
  setremote <0|1>       opt in to remote images in HTML mail
  delete <uid>          {"ok": true}
  send <to> <subject> <body> [cc] [bcc]
"""

import base64
import email
import email.policy
import html
from html.parser import HTMLParser
import imaplib
import json
import os
import re
import shlex
import smtplib
import socket
import ssl
import subprocess
import sys
import urllib.parse
import urllib.request
from email.header import decode_header, make_header
from email.utils import formataddr, formatdate, parsedate_to_datetime
from pathlib import Path
from xml.etree import ElementTree

CONF = Path(os.path.expanduser("~")) / ".config/shani-shell/mail.json"
TIMEOUT = 20
SECRET = shlex.split(os.environ.get("SHANI_SECRET_TOOL", "secret-tool"))
HOST = re.compile(r"^(?=.{1,253}$)[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$")


ACCOUNT = ""  # --account


def conf_all():
    try:
        with open(CONF, encoding="utf-8") as fh:
            return json.load(fh)
    except Exception:
        return {"kind": "imap", "imap": {}, "smtp": {}, "account": {}}


def accounts(d):
    """Every account; the single one of an older file is "main"."""
    if "accounts" in d:
        return d["accounts"]
    if (d.get("imap") or {}).get("host"):
        return [{"id": "main", **{k: d.get(k) or {} for k in ("imap", "smtp", "account")}}]
    return []


def conf():
    """The settings with the chosen account's own in place."""
    d = conf_all()
    if "accounts" not in d:
        return d
    want = ACCOUNT or d.get("current", "")
    mine = d["accounts"]
    one = next((a for a in mine if a["id"] == want), None)
    if one is None:
        # never another account's mail in place of one that is gone
        one = {} if ACCOUNT or not mine else mine[0]
    return {"kind": "imap", "imap": {}, "smtp": {}, "account": {}, "remoteImages": d.get("remoteImages"), **one}


def save_conf(data):
    CONF.parent.mkdir(parents=True, exist_ok=True)
    tmp = CONF.with_suffix(".tmp")
    with open(tmp, "w", encoding="utf-8") as fh:
        json.dump(data, fh, ensure_ascii=False, indent=1)
    os.replace(tmp, CONF)


def cmd_setremote(on):
    """Opt in to remote images in HTML mail; scripts stay stripped either way."""
    d = conf_all()
    d["remoteImages"] = bool(on)
    save_conf(d)
    return {"ok": True, "remote": bool(on)}


def password():
    pw = os.environ.get("SHANI_MAIL_PASSWORD", "")
    if pw:
        return pw
    d = conf_all()
    one = ACCOUNT or d.get("current") or next((a["id"] for a in accounts(d)), "main")
    try:
        # a lookup matches on the attributes it names: "service" alone could answer
        # with another account's password, so only a lone old account uses it
        return secret("lookup", "account", one) or (secret("lookup") if one == "main" and len(accounts(d)) < 2 else "")
    except (OSError, subprocess.TimeoutExpired):
        return ""


def secret(verb, *which, value=None, label=()):
    r = subprocess.run([*SECRET, verb, *label, "service", "shani-mail", *which],
                       input=value, capture_output=True, text=True, timeout=5 if verb == "lookup" else 60)
    return r.returncode == 0 if verb == "store" else r.stdout.strip()


# ---- setting an account up ----------------------------------------------------------
G = "app-password"
KNOWN = {
    "gmail.com": ("imap.gmail.com", "smtp.gmail.com", G),
    "yahoo.com": ("imap.mail.yahoo.com", "smtp.mail.yahoo.com", G),
    "aol.com": ("imap.aol.com", "smtp.aol.com", G),
    "icloud.com": ("imap.mail.me.com", "smtp.mail.me.com", G),
    "fastmail.com": ("imap.fastmail.com", "smtp.fastmail.com", G),
    "zoho.com": ("imap.zoho.com", "smtp.zoho.com", ""),
    "zoho.in": ("imap.zoho.in", "smtp.zoho.in", ""),
    "gmx.com": ("imap.gmx.com", "mail.gmx.com", ""),
    "gmx.net": ("imap.gmx.net", "mail.gmx.net", ""),
    "outlook.com": ("outlook.office365.com", "smtp-mail.outlook.com", "no-password"),
}
SAME = {
    "googlemail.com": "gmail.com", "ymail.com": "yahoo.com", "yahoo.in": "yahoo.com",
    "yahoo.co.in": "yahoo.com", "yahoo.co.uk": "yahoo.com", "me.com": "icloud.com",
    "mac.com": "icloud.com", "fastmail.fm": "fastmail.com", "hotmail.com": "outlook.com",
    "live.com": "outlook.com", "msn.com": "outlook.com",
}


def autoconfig(xml, address):
    """The servers in a provider's config-v1.1.xml; only encrypted ones."""
    local, _, domain = address.partition("@")
    out = {}
    for kind, tag in (("imap", "incomingServer"), ("smtp", "outgoingServer")):
        for s in ElementTree.fromstring(xml).iter(tag):
            if s.get("type") != kind or s.findtext("socketType") not in ("SSL", "STARTTLS"):
                continue
            host = (s.findtext("hostname") or "").replace("%EMAILDOMAIN%", domain).strip()
            if not HOST.match(host):
                continue
            out[kind] = {"host": host, "port": int(s.findtext("port") or 0)}
            if kind == "imap":
                user = s.findtext("username") or "%EMAILADDRESS%"
                out["user"] = (user.replace("%EMAILADDRESS%", address)
                               .replace("%EMAILLOCALPART%", local).replace("%EMAILDOMAIN%", domain))
            break
    return out if "imap" in out and "smtp" in out else None


def _answers(host, port):
    try:
        socket.create_connection((host, port), 4).close()
        return True
    except OSError:
        return False


def guess(address):
    """The servers of an address. Only its domain is ever sent anywhere."""
    domain = address.rpartition("@")[2].lower().strip()
    known = KNOWN.get(SAME.get(domain, domain))
    if known:
        return {"imap": {"host": known[0], "port": 993}, "smtp": {"host": known[1], "port": 465 if known[2] != "no-password" and "me.com" not in known[1] else 587},
                "user": address, "note": known[2]}
    if not HOST.match(domain) or "." not in domain:
        return {"error": "settings"}
    for url in (f"https://autoconfig.{domain}/mail/config-v1.1.xml",
                f"https://autoconfig.thunderbird.net/v1.1/{domain}"):
        try:
            with urllib.request.urlopen(url, timeout=6) as r:
                found = autoconfig(r.read(65536), address) if r.url.startswith("https://") else None
            if found:
                return {**found, "note": ""}
        except (OSError, ValueError, ElementTree.ParseError):
            continue
    for host in (f"imap.{domain}", f"mail.{domain}"):
        if _answers(host, 993):
            smtp = next((h for h in (f"smtp.{domain}", host) if _answers(h, 465)), "")
            return {"imap": {"host": host, "port": 993}, "user": address, "note": "",
                    "smtp": {"host": smtp or f"smtp.{domain}", "port": 465 if smtp else 587}}
    return {"error": "settings"}


def try_out(c, pw):
    """Sign in to both servers; "" when both let us in, else what went wrong."""
    os.environ["SHANI_MAIL_PASSWORD"] = pw  # this process only
    try:
        imap_connect(c).logout()
    except imaplib.IMAP4.error:
        return "password"
    except ssl.SSLCertVerificationError:
        return "certificate"
    except ValueError:
        return "unsafe"
    except OSError:
        return "server"
    try:
        with smtp_connect(c) as s:
            s.noop()
    except smtplib.SMTPAuthenticationError:
        return "smtp-password"
    except ValueError:
        return "unsafe"
    except (OSError, smtplib.SMTPException):
        return "smtp"
    return ""


def cmd_add(want):
    address = (want.get("email") or "").strip()
    pw = want.get("password") or ""
    servers = want if (want.get("imap") or {}).get("host") else guess(address)
    if servers.get("error"):
        return servers
    user = want.get("user") or servers.get("user") or address
    one = {
        "imap": {"host": servers["imap"]["host"], "port": int(servers["imap"].get("port") or 993), "user": user},
        "smtp": {"host": servers["smtp"]["host"], "port": int(servers["smtp"].get("port") or 587), "user": user},
        "account": {"name": (want.get("name") or "").strip(), "email": address},
    }
    d = conf_all()
    mine = accounts(d)
    if any((a["account"].get("email"), a["imap"].get("host")) == (address, one["imap"]["host"]) for a in mine):
        return {"error": "twice"}
    wrong = try_out(one, pw)
    if wrong:
        return {"error": wrong, "note": servers.get("note", ""), "imap": one["imap"], "smtp": one["smtp"]}
    ids = {a["id"] for a in mine}
    one["id"] = next(f"a{n}" for n in range(1, 1000) if f"a{n}" not in ids)
    try:
        if [a["id"] for a in mine] == ["main"] and not secret("lookup", "account", "main"):
            # the account from before there were several: its password gets its name
            old = secret("lookup")
            secret("clear")
            if old and not secret("store", "account", "main", value=old, label=("--label", "Mail")):
                return {"error": "keyring"}
        if not secret("store", "account", one["id"], value=pw, label=("--label", f"Mail: {address}")):
            return {"error": "keyring"}
    except (OSError, subprocess.TimeoutExpired):
        return {"error": "keyring"}
    save_conf({"accounts": [*mine, one], "current": one["id"], "remoteImages": bool(d.get("remoteImages"))})
    return {"ok": True, "id": one["id"]}


def cmd_use(one):
    d = conf_all()
    if not any(a["id"] == one for a in accounts(d)):
        return {"error": "no such account"}
    save_conf({"accounts": accounts(d), "current": one, "remoteImages": bool(d.get("remoteImages"))})
    return {"ok": True}


def cmd_remove(one):
    d = conf_all()
    left = [a for a in accounts(d) if a["id"] != one]
    if len(left) == len(accounts(d)):
        return {"error": "no such account"}
    try:
        secret("clear", *(["account", one] if left else []))  # the last one takes all
    except (OSError, subprocess.TimeoutExpired):
        pass
    current = d.get("current", "")
    if current == one or not any(a["id"] == current for a in left):
        current = left[0]["id"] if left else ""
    save_conf({"accounts": left, "current": current, "remoteImages": bool(d.get("remoteImages"))})
    return {"ok": True}


def decoded(value):
    """A header with RFC 2047 words -> text."""
    if not value:
        return ""
    try:
        return str(make_header(decode_header(value)))
    except Exception:
        return str(value)


def strip_html(s):
    s = re.sub(r"<(script|style)\b.*?</\1>", " ", s or "", flags=re.S | re.I)
    s = re.sub(r"<br\s*/?>|</p>", "\n", s, flags=re.I)
    s = re.sub(r"<[^>]+>", "", s)
    s = html.unescape(s)
    return re.sub(r"\n{3,}", "\n\n", s).strip()


def part_text(part):
    """EmailMessage has get_content(); a compat32 Message does not."""
    try:
        return part.get_content()
    except AttributeError:
        payload = part.get_payload(decode=True)
        if payload is None:
            return part.get_payload() or ""
        return payload.decode(part.get_content_charset() or "utf-8", "replace")


# What a mail body may keep: the tags and attributes Qt's rich text draws that
# reach nothing outside the message. Everything else is dropped - an allow-list,
# not a list of known tricks: the old block-list removed <img> but kept
# background="http://..." and style="background-image:url(...)", and Qt fetched
# all five (measured with a server recording requests).
_KEEP = {
    "a", "b", "strong", "i", "em", "u", "s", "strike", "del", "ins", "p", "br",
    "hr", "div", "span", "h1", "h2", "h3", "h4", "h5", "h6", "ul", "ol", "li",
    "dl", "dt", "dd", "blockquote", "pre", "code", "tt", "kbd", "samp", "small",
    "big", "sub", "sup", "center", "font", "table", "thead", "tbody", "tfoot",
    "tr", "td", "th", "caption", "cite", "q", "abbr", "address",
}
# dropped with everything inside them
_DROP = {"script", "style", "head", "title", "noscript", "template", "iframe",
         "object", "embed", "svg", "math", "frameset", "frame"}
_VOID = {"br", "hr", "img"}
_ATTRS = {
    "a": {"href"},
    "font": {"color", "size", "face"},
    "table": {"border", "cellpadding", "cellspacing", "width", "align", "bgcolor"},
    "td": {"colspan", "rowspan", "align", "valign", "width", "bgcolor"},
    "th": {"colspan", "rowspan", "align", "valign", "width", "bgcolor"},
    "tr": {"align", "valign", "bgcolor"},
    "p": {"align"}, "div": {"align"}, "h1": {"align"}, "h2": {"align"},
    "h3": {"align"}, "h4": {"align"}, "h5": {"align"}, "h6": {"align"},
    "ol": {"type", "start"}, "li": {"value"},
    "img": {"src", "alt", "width", "height"},
}
_LINK = re.compile(r"^\s*(https?:|mailto:|#)", re.I)
_WEB = re.compile(r"^\s*https?://", re.I)


class _Cleaner(HTMLParser):
    def __init__(self, allow_remote):
        super().__init__(convert_charrefs=True)
        self.allow_remote = allow_remote
        self.out = []
        self.dropping = 0      # inside a _DROP element
        self.open = []

    def handle_starttag(self, tag, attrs):
        if tag in _DROP:
            if tag not in _VOID:
                self.dropping += 1
            return
        if self.dropping:
            return
        if tag == "img":
            src = dict(attrs).get("src") or ""
            if not (self.allow_remote and _WEB.match(src)):
                self.out.append(" [image] ")
                return
        if tag not in _KEEP and tag != "img":
            return
        kept = []
        for name, value in attrs:
            value = value or ""
            if name not in _ATTRS.get(tag, ()):
                continue
            if name == "href" and not _LINK.match(value):
                continue
            if name == "src" and not _WEB.match(value):
                continue
            if "url(" in value.lower() or "expression(" in value.lower():
                continue
            kept.append(f' {name}="{html.escape(value, quote=True)}"')
        self.out.append(f"<{tag}{''.join(kept)}>")
        if tag not in _VOID:
            self.open.append(tag)

    def handle_startendtag(self, tag, attrs):
        self.handle_starttag(tag, attrs)
        if tag not in _VOID and self.open and self.open[-1] == tag:
            self.handle_endtag(tag)

    def handle_endtag(self, tag):
        if tag in _DROP:
            self.dropping = max(0, self.dropping - 1)
            return
        if self.dropping or tag not in self.open:
            return
        while self.open:  # close what was left open inside it
            t = self.open.pop()
            self.out.append(f"</{t}>")
            if t == tag:
                break

    def handle_data(self, data):
        if not self.dropping:
            self.out.append(html.escape(data, quote=False))


def safe_html(markup, allow_remote=False):
    """An HTML mail body, made safe to hand to a text renderer.

    Qt's TextDocument renders a subset of HTML - no JavaScript, no plugins -
    but it fetches images: an <img src>, a background= attribute, a CSS url().
    That is how a sender learns the message was opened. Only the tags and
    attributes in _KEEP/_ATTRS survive, text is re-escaped, and a remote image
    stays only when the person opted in (replaced by a word otherwise, so the
    layout does not pretend). Links keep http, https, mailto and #.
    """
    c = _Cleaner(allow_remote)
    c.feed(markup or "")
    c.close()
    return "".join(c.out) + "".join(f"</{t}>" for t in reversed(c.open))


def bodies_of(message):
    """(text, html) - both as they came. A message with an HTML part and a text
    part has both; one with only HTML gets the HTML shown as text as well, so a
    reader that cannot render it still has something to say."""
    text, html_part = "", ""
    if message.is_multipart():
        for part in message.walk():
            if part.get_content_type() == "text/plain":
                text += part_text(part)
            elif part.get_content_type() == "text/html":
                html_part += part_text(part)
    elif message.get_content_type() == "text/html":
        html_part = part_text(message)
    else:
        text = part_text(message)
    return (text.strip(), html_part.strip())


def body_of(message):
    """The readable body: text/plain first, else the HTML stripped."""
    text, html_part = bodies_of(message)
    return (text or strip_html(html_part)).strip()


def attachment_parts(message):
    """The MIME parts with a filename, in the order the reader lists them."""
    return [
        p
        for p in message.walk()
        if p.get_content_maintype() != "multipart" and p.get_filename()
    ]


def attachment_data(message, index):
    """(name, bytes) for one listed attachment, or None if it is not there."""
    parts = attachment_parts(message)
    if index < 0 or index >= len(parts):
        return None
    part = parts[index]
    return decoded(part.get_filename() or ""), part.get_payload(decode=True) or b""


def attachments_of(message):
    """What came with it: [{name, type, size}] - nothing is fetched here, the
    reader names what it could save."""
    out = []
    for part in attachment_parts(message):
        payload = part.get_payload(decode=True) or b""
        out.append(
            {
                "name": decoded(part.get_filename()),
                "type": part.get_content_type(),
                "size": len(payload),
            }
        )
    return out


def address(value):
    """getaddresses returns (name, address): the address is what we want, and
    a bare address has an empty name."""
    addrs = email.utils.getaddresses([value or ""])
    if not addrs:
        return (value or "").strip()
    name, addr = addrs[0]
    return (addr or name).strip()


def sender(value):
    """Who it is from, as a person reads it: the name the sender gave, or the
    bare address when there is none."""
    addrs = email.utils.getaddresses([value or ""])
    if not addrs:
        return decoded(value)
    name, addr = addrs[0]
    return (decoded(name) or addr or "").strip()


def search_rank(row, q):
    """Relevance of a hit: subject outranks sender, which outranks the body."""
    return (
        (3 if q in (row.get("subject") or "").lower() else 0)
        + (2 if q in (row.get("from") or "").lower() else 0)
        + (1 if q in (row.get("snippet") or "").lower() else 0)
    )


def date_rank(row):
    """Sortable timestamp from a Date header; an unreadable date sorts oldest."""
    try:
        return parsedate_to_datetime(row.get("date") or "").timestamp()
    except Exception:
        return 0


# ---- mailhog ---------------------------------------------------------------


def mh_get(url, path):
    req = urllib.request.Request(url.rstrip("/") + path)
    with urllib.request.urlopen(req, timeout=TIMEOUT) as resp:
        return json.loads(resp.read() or b"{}")


def mh_messages(url, folder):
    if folder not in ("INBOX", "All", ""):
        return []
    data = mh_get(url, "/api/v2/messages?limit=100")
    out = []
    # MailHog 1.x calls the array "items", Mailpit "messages"
    for m in data.get("messages") or data.get("items") or []:
        content = m.get("Content") or {}
        headers = content.get("Headers") or {}
        # the list view has Body but not always Text
        snippet = strip_html(
            content.get("Text") or content.get("Body") or content.get("HTML") or ""
        )
        out.append(
            {
                "uid": str(m.get("ID")),
                "from": sender((headers.get("From") or [""])[0]),
                "subject": decoded((headers.get("Subject") or [""])[0]),
                "date": (headers.get("Date") or [""])[0],
                "snippet": snippet[:200],
                "unread": False,
                "starred": False,
            }
        )
    return out


def mh_search(url, query):
    """MailHog has no search of its own, and its API hands over the messages
    anyway: look through sender, subject and the body here."""
    q = (query or "").strip().lower()
    if not q:
        return mh_messages(url, "INBOX")
    hits = [
        m
        for m in mh_messages(url, "INBOX")
        if q in m["from"].lower()
        or q in m["subject"].lower()
        or q in (m.get("snippet") or "").lower()
    ]
    hits.sort(key=lambda m: (search_rank(m, q), date_rank(m)), reverse=True)
    return hits


def mh_read(url, uid, cfg=None):
    """MailHog's list already carries the content, and its single-message path
    does not accept every ID (a Message-ID with '=' and '@' 404s), so find the
    message in the list instead."""
    for m in mh_messages(url, "INBOX"):
        if m["uid"] != uid:
            continue
        # mh_messages keeps only a snippet; read the full content again
        data = mh_get(url, "/api/v2/messages?limit=100")
        for raw in data.get("messages") or data.get("items") or []:
            if str(raw.get("ID")) != uid:
                continue
            content = raw.get("Content") or {}
            headers = content.get("Headers") or {}
            text = content.get("Text") or ""
            html = content.get("HTML") or ""
            if not text and html:
                text = strip_html(html)
            atts = []
            for name in content.get("Attachments") or []:
                meta = name if isinstance(name, dict) else {}
                atts.append(
                    {
                        "name": decoded(meta.get("Name") or meta.get("Filename") or ""),
                        "type": meta.get("Content-Type") or "",
                        "size": int(meta.get("Size") or 0),
                    }
                )
            return {
                "from": sender((headers.get("From") or [""])[0]),
                "to": ", ".join(address(x) for x in headers.get("To") or []),
                "subject": decoded((headers.get("Subject") or [""])[0]),
                "date": (headers.get("Date") or [""])[0],
                "text": text,
                "html": safe_html(html, bool((cfg or {}).get("remoteImages"))),
                "attachments": atts,
                "starred": False,
            }
    return {"error": "no such message"}


def mh_message(content):
    """The body MailHog keeps, put back into a MIME message.

    The API stores the headers and the body apart (Content.Headers,
    Content.Body); joining them is what the email module can walk, and it is
    where the parts live when Content.Attachments carries no bytes.
    """
    lines = []
    for key, values in (content.get("Headers") or {}).items():
        for value in values or []:
            lines.append("%s: %s" % (key, decoded(value)))
    body = content.get("Body") or ""
    raw = "\r\n".join(lines) + "\r\n\r\n" + body
    return email.message_from_string(raw, policy=email.policy.default)


def mh_attachment_data(url, uid, index):
    """(name, bytes) of one MailHog attachment.

    The API's Content.Attachments carries the bytes base64 in its "Content"
    (MailHog's own MIME field is base64 too); a server that lists only
    {Name, Content-Type, Size} still has the part in Content.Body, so that is
    parsed as MIME when the list has no bytes for this index.
    """
    data = mh_get(url, "/api/v2/messages?limit=100")
    for raw in data.get("messages") or data.get("items") or []:
        if str(raw.get("ID")) != uid:
            continue
        content = raw.get("Content") or {}
        atts = content.get("Attachments") or []
        if 0 <= index < len(atts):
            meta = atts[index] if isinstance(atts[index], dict) else {}
            payload = meta.get("Content")
            if isinstance(payload, str):
                try:
                    payload = base64.b64decode(payload)
                except Exception:
                    payload = payload.encode("utf-8", "replace")
            if payload is not None:
                name = decoded(meta.get("Name") or meta.get("Filename") or "attachment")
                return name, payload
        return attachment_data(mh_message(content), index)
    return None


def mh_source(url, uid):
    """The raw message MailHog keeps, or a reconstruction from its headers."""
    data = mh_get(url, "/api/v2/messages?limit=100")
    for raw in data.get("messages") or data.get("items") or []:
        if str(raw.get("ID")) != uid:
            continue
        if raw.get("Raw"):
            return {"source": raw["Raw"]}
        content = raw.get("Content") or {}
        lines = []
        for key, values in (content.get("Headers") or {}).items():
            for value in values or []:
                lines.append("%s: %s" % (key, decoded(value)))
        lines += ["", content.get("Body") or content.get("Text") or ""]
        return {"source": "\n".join(lines)}
    return {"error": "no such message"}


# ---- imap ------------------------------------------------------------------


def imap_connect(c):
    imap = c.get("imap") or {}
    host, port = imap.get("host", ""), int(imap.get("port", 993))
    local = host in ("localhost", "127.0.0.1", "::1") or host.startswith("127.")
    # Implicit TLS on 993; port 143 must explicitly upgrade with STARTTLS before
    # any credentials are sent. Never LOGIN in the clear to a remote server.
    implicit = imap.get("ssl", port == 993)
    if implicit:
        box = imaplib.IMAP4_SSL(
            host, port, ssl_context=ssl.create_default_context(), timeout=TIMEOUT
        )
    else:
        box = imaplib.IMAP4(host, port, timeout=TIMEOUT)
        if not local:
            # IMAP has no EHLO (that is SMTP): the greeting's capabilities say
            # whether the server can upgrade, and starttls() asks again after
            if "STARTTLS" in box.capabilities:
                box.starttls(ssl_context=ssl.create_default_context())
            else:
                box.logout()
                raise ValueError(
                    "The mail server does not offer STARTTLS — refusing to send the password in the clear"
                )
    user = imap.get("user", "")
    pw = password()
    if user and pw:
        box.login(user, pw)
    return box


# ---- IMAP: messages are named by UID, never by sequence number --------------
# A sequence number is a message's position in the folder now: it shifts the
# moment anything before it is expunged, by this reader or any other client,
# and a search answers in UIDs. Every command here takes and gives UIDs (UID
# SEARCH / FETCH / STORE / MOVE), so the message the person picked is the one
# acted on - a delete once erased the next message instead (2026-12-28,
# against a real Dovecot: dev/shell-parts/mail-imap.sh).

_LIST_LINE = re.compile(rb'^\((?P<flags>[^)]*)\) (?P<delim>"(?:[^"\\]|\\.)*"|NIL) (?P<name>.*)$')


def _quote(folder):
    """A mailbox name as an IMAP quoted string (spaces, dots, quotes)."""
    name = folder or "INBOX"
    return '"%s"' % name.replace("\\", "\\\\").replace('"', '\\"')


def _select(box, folder, readonly=False):
    typ, data = box.select(_quote(folder), readonly=readonly)
    if typ != "OK":
        raise ValueError("no such folder: %s" % (folder or "INBOX"))


def _uid(uid):
    uid = str(uid or "").strip()
    if not uid.isdigit():
        raise ValueError("not a message id: %r" % uid)
    return uid


def _list_folders(box):
    """[(name, flags)] from LIST, whatever the server's hierarchy separator."""
    typ, rows = box.list()
    out = []
    items = list(rows or [])
    i = 0
    while i < len(items):
        row = items[i]
        literal = None
        if isinstance(row, tuple):  # a name sent as a literal: ({n} line, name)
            row, literal = row[0], row[1]
        i += 1
        if not isinstance(row, bytes):
            continue
        m = _LIST_LINE.match(row.strip())
        if not m:
            continue
        flags = m.group("flags").decode(errors="replace")
        if literal is not None:
            name = literal.decode("utf-8", "replace")
        else:
            raw = m.group("name").strip()
            if raw.startswith(b'"') and raw.endswith(b'"'):
                raw = re.sub(rb"\\(.)", rb"\1", raw[1:-1])
            name = raw.decode("utf-8", "replace")
        if name and "\\Noselect" not in flags and "\\NonExistent" not in flags:
            out.append((name, flags))
    return out


_TRASH_NAMES = ("Trash", "Deleted Items", "Deleted Messages", "Bin", "[Gmail]/Trash", "INBOX.Trash")


def _trash_of(folders):
    """The server's Trash: the special-use \\Trash flag, else a usual name."""
    for name, flags in folders:
        if "\\Trash" in flags:
            return name
    names = {n.lower(): n for n, _ in folders}
    for n in _TRASH_NAMES:
        if n.lower() in names:
            return names[n.lower()]
    return ""


def _fetched(data):
    """UID FETCH's answer -> [(uid, flags, body bytes)], whichever order the
    server put FLAGS and the literal in."""
    out = []
    cur = None
    for part in data or []:
        if isinstance(part, tuple):
            if cur:
                out.append(cur)
            meta, body = part[0], part[1]
            cur = [meta, body]
        elif isinstance(part, bytes) and cur is not None:
            cur[0] += b" " + part  # the rest of the line after the literal
    if cur:
        out.append(cur)
    rows = []
    for meta, body in out:
        m = re.search(rb"UID (\d+)", meta)
        if not m:
            continue
        rows.append((m.group(1).decode(), b" ".join(imaplib.ParseFlags(meta) or ()), body or b""))
    return rows


def _fetch_one(box, uid, what):
    typ, data = box.uid("FETCH", _uid(uid), what)
    rows = _fetched(data)
    if not rows:
        raise ValueError("that message is no longer in this folder")
    return rows[0]


def _gone(box, uid):
    """Erase exactly this message: \\Deleted, then UID EXPUNGE (UIDPLUS). A bare
    EXPUNGE would also erase whatever another client had marked deleted, so
    without UIDPLUS the flag stays and that client - or the next purge - removes it."""
    box.uid("STORE", uid, "+FLAGS.SILENT", "(\\Deleted)")
    if "UIDPLUS" in box.capabilities:
        box.uid("EXPUNGE", uid)


def _move(box, uid, target):
    """Move one message; the UID it got in the target, when the server says."""
    box.untagged_responses.pop("COPYUID", None)
    if "MOVE" in box.capabilities:
        typ, data = box.uid("MOVE", uid, _quote(target))
    else:
        typ, data = box.uid("COPY", uid, _quote(target))
        if typ == "OK":
            _gone(box, uid)
    if typ != "OK":
        raise ValueError("could not move the message to %s" % target)
    # COPYUID <validity> <old uids> <new uids> (UIDPLUS): untagged for MOVE,
    # in the tagged answer for COPY
    codes = [d for d in box.untagged_responses.pop("COPYUID", []) if isinstance(d, bytes)]
    for d in data or []:
        if isinstance(d, bytes):
            m = re.search(rb"\[COPYUID ([^\]]+)\]", d)
            if m:
                codes.append(m.group(1))
    for code in codes:
        parts = code.split()
        if len(parts) == 3 and parts[2].isdigit():
            return parts[2].decode()
    return ""



def imap_folders(c):
    box = imap_connect(c)
    try:
        folders = _list_folders(box)
        trash = _trash_of(folders)
        out = []
        for name, flags in folders:
            try:
                typ, data = box.status(_quote(name), "(MESSAGES UNSEEN)")
                line = (data[0] or b"").decode(errors="replace") if data else ""
                total = int((re.search(r"MESSAGES (\d+)", line) or [0, 0])[1])
                unread = int((re.search(r"UNSEEN (\d+)", line) or [0, 0])[1])
            except Exception:
                unread = total = 0
            row = {"name": name, "unread": unread, "total": total}
            if name == trash:
                row["trash"] = True
            out.append(row)
        return out
    finally:
        try:
            box.logout()
        except Exception:
            pass


def imap_list(c, folder):
    box = imap_connect(c)
    try:
        _select(box, folder, readonly=True)
        typ, data = box.uid("SEARCH", None, "UNDELETED")
        uids = (data[0] or b"").split() if data else []
        uids = uids[-100:]
        if not uids:
            return []
        # one round trip for all of them, and only the start of each message:
        # enough for the headers and the first lines a snippet needs, not every
        # attachment of the newest hundred messages
        typ, data = box.uid("FETCH", b",".join(uids).decode(), "(UID FLAGS BODY.PEEK[]<0.32768>)")
        by_uid = {u: (f, b) for u, f, b in _fetched(data)}
        out = []
        for uid in reversed([u.decode() for u in uids]):
            if uid not in by_uid:
                continue
            flags, raw = by_uid[uid]
            m = email.message_from_bytes(raw, policy=email.policy.default)
            try:
                snippet = body_of(m)[:200].replace("\n", " ")
            except Exception:
                snippet = ""
            out.append(
                {
                    "uid": uid,
                    "from": sender(m.get("From", "")),
                    "subject": decoded(m.get("Subject", "")) or "(no subject)",
                    "date": m.get("Date", ""),
                    "snippet": snippet,
                    "unread": b"\\Seen" not in flags,
                    "starred": b"\\Flagged" in flags,
                }
            )
        return out
    finally:
        try:
            box.logout()
        except Exception:
            pass


def imap_search(c, query, folder="INBOX"):
    """IMAP's own SEARCH (TEXT), so the server does the looking - the reader is
    not asked to fetch a whole mailbox to find one word."""
    q = (query or "").strip()
    if not q:
        return imap_list(c, folder)
    box = imap_connect(c)
    try:
        _select(box, folder, readonly=True)
        typ, data = box.uid("SEARCH", "CHARSET", "UTF-8", "UNDELETED", "TEXT", q)
        uids = (data[0] or b"").split() if data else []
        out = []
        for uid in uids[-100:]:
            typ, msg = box.uid(
                "FETCH", uid, "(BODY.PEEK[HEADER.FIELDS (FROM SUBJECT DATE)])"
            )
            raw = msg[0][1] if msg and isinstance(msg[0], tuple) else b""
            m = email.message_from_bytes(raw)
            out.append(
                {
                    "uid": uid.decode(),
                    "from": sender(m.get("From", "")),
                    "subject": decoded(m.get("Subject", "")) or "(no subject)",
                    "date": m.get("Date", ""),
                    "snippet": q,
                    "unread": False,
                }
            )
        ql = q.lower()
        out.sort(key=lambda m: (search_rank(m, ql), date_rank(m)), reverse=True)
        return out
    finally:
        try:
            box.logout()
        except Exception:
            pass


def imap_read(c, uid, folder="INBOX"):
    box = imap_connect(c)
    try:
        _select(box, folder, readonly=True)
        _, flags, raw = _fetch_one(box, uid, "(UID FLAGS BODY.PEEK[])")
        m = email.message_from_bytes(raw, policy=email.policy.default)
        text, html = bodies_of(m)
        return {
            "from": sender(m.get("From", "")),
            "to": address(decoded(m.get("To", ""))),
            "subject": decoded(m.get("Subject", "")),
            "date": m.get("Date", ""),
            "text": text or strip_html(html),
            "html": safe_html(html, bool(c.get("remoteImages"))),
            "attachments": attachments_of(m),
            "starred": b"\\Flagged" in flags,
        }
    finally:
        try:
            box.logout()
        except Exception:
            pass


def imap_flag(c, uid, flag, on, folder="INBOX"):
    box = imap_connect(c)
    try:
        _select(box, folder)
        box.uid("STORE", _uid(uid), "+FLAGS" if on else "-FLAGS", "(%s)" % flag)
        return {"ok": True}
    finally:
        try:
            box.logout()
        except Exception:
            pass


def imap_move(c, uid, target, folder="INBOX"):
    """Move one message to another folder (an archive)."""
    box = imap_connect(c)
    try:
        _select(box, folder)
        _move(box, _uid(uid), target)
        return {"ok": True}
    finally:
        try:
            box.logout()
        except Exception:
            pass


def imap_source(c, uid, folder="INBOX"):
    box = imap_connect(c)
    try:
        _select(box, folder, readonly=True)
        _, _, raw = _fetch_one(box, uid, "(UID BODY.PEEK[])")
        return {"source": raw.decode("utf-8", "replace")}
    finally:
        try:
            box.logout()
        except Exception:
            pass


def imap_attachment_data(c, uid, index, folder="INBOX"):
    box = imap_connect(c)
    try:
        _select(box, folder, readonly=True)
        _, _, raw = _fetch_one(box, uid, "(UID BODY.PEEK[])")
        return attachment_data(
            email.message_from_bytes(raw, policy=email.policy.default), index
        )
    finally:
        try:
            box.logout()
        except Exception:
            pass


def save_attachment(c, uid, index, path, folder="INBOX"):
    """Decode one MIME part straight to a path the person picked in a dialog."""
    try:
        index = int(index)
    except Exception:
        return {"error": "attachment number must be a whole number"}
    kind = (c.get("kind") or "imap").lower()
    if kind == "mailhog":
        url = (c.get("mailhog") or {}).get("url", "http://127.0.0.1:8025")
        got = mh_attachment_data(url, uid, index)
    else:
        got = imap_attachment_data(c, uid, index, folder)
    if not got:
        return {"error": "no such attachment"}
    name, payload = got
    # the reader picks the path, not the attachment: a name with a separator or
    # a parent hop is refused rather than quietly written where it points
    if "/" in name or ".." in name:
        return {"error": "attachment name is not safe to save"}
    target = Path(path).expanduser() if path else None
    if target is None or str(target) in ("", "."):
        return {"error": "no path to save to"}
    try:
        target.parent.mkdir(parents=True, exist_ok=True)
        with open(target, "wb") as fh:
            fh.write(payload)
    except OSError as exc:
        return {"error": str(exc) or "could not write the attachment"}
    return {"ok": True, "name": name, "path": str(target), "size": len(payload)}


def imap_delete(c, uid, folder="INBOX"):
    """Delete = move to the Trash, as every mail client does; Undo moves it back
    (restore). Only a message already in the Trash is erased for good, and then
    only that one (UID EXPUNGE). No Trash on the server: one is made."""
    box = imap_connect(c)
    try:
        uid = _uid(uid)
        folders = _list_folders(box)
        trash = _trash_of(folders)
        _select(box, folder)
        if trash and (folder or "INBOX") == trash:
            _gone(box, uid)
            return {"ok": True, "permanent": True}
        if not trash:
            trash = "Trash"
            box.create(_quote(trash))
            box.subscribe(_quote(trash))
        mid = ""
        try:
            _, _, head = _fetch_one(box, uid, "(UID BODY.PEEK[HEADER.FIELDS (MESSAGE-ID)])")
            mid = (email.message_from_bytes(head).get("Message-ID") or "").strip()
        except Exception:
            pass
        new_uid = _move(box, uid, trash)
        return {"ok": True, "trash": trash, "folder": folder or "INBOX", "uid": new_uid, "messageId": mid}
    finally:
        try:
            box.logout()
        except Exception:
            pass


def imap_restore(c, trash, folder, uid="", message_id=""):
    """Undo a delete: the message back from the Trash to where it was. Found by
    the UID the move reported, else by its Message-ID."""
    box = imap_connect(c)
    try:
        _select(box, trash)
        found = []
        if uid and uid.isdigit():
            typ, data = box.uid("SEARCH", None, "UID", uid)
            found = (data[0] or b"").split() if data else []
        if not found and message_id:
            typ, data = box.uid("SEARCH", None, "HEADER", "Message-ID", '"%s"' % message_id.replace('"', ""))
            found = (data[0] or b"").split() if data else []
        if not found:
            return {"error": "that message is no longer in the Trash"}
        _move(box, found[-1].decode(), folder or "INBOX")
        return {"ok": True}
    finally:
        try:
            box.logout()
        except Exception:
            pass


# ---- sending ---------------------------------------------------------------


def _recipients(*fields):
    """Split address fields into one flat, trimmed recipient list."""
    out = []
    for field in fields:
        for addr in (field or "").split(","):
            addr = addr.strip()
            if addr and addr not in out:
                out.append(addr)
    return out


def smtp_connect(c):
    """The account's own SMTP server, signed in where it asks for that."""
    smtp = c.get("smtp") or {}
    host, port = smtp.get("host", ""), int(smtp.get("port", 587))
    user, pw = smtp.get("user", ""), password()
    local = host in ("localhost", "127.0.0.1", "::1") or host.startswith("127.")
    # Implicit TLS (SMTP_SSL) belongs on 465. Port 587/25 use STARTTLS. An
    # explicit `ssl:true` for 465 still works; otherwise derive it from the port
    # so a fresh config on 587 cannot silently wrap the wrong protocol.
    if smtp.get("ssl", port == 465):
        s = smtplib.SMTP_SSL(host, port, timeout=TIMEOUT, context=ssl.create_default_context())
    else:
        s = smtplib.SMTP(host, port, timeout=TIMEOUT)
    try:
        s.ehlo()
        # MailHog and a local relay often have no STARTTLS at all; a remote
        # provider must offer it, otherwise do not send credentials in clear.
        if not isinstance(s, smtplib.SMTP_SSL):
            if s.has_extn("starttls"):
                s.starttls(context=ssl.create_default_context())
                s.ehlo()
            elif not local and user and pw:
                raise ValueError(
                    "The mail server does not offer STARTTLS — refusing to send the password in the clear"
                )
        if user and pw and (s.has_extn("auth") or not local):
            s.login(user, pw)
    except BaseException:
        s.close()
        raise
    return s


def send(c, to, subject, body, cc="", bcc=""):
    msg = email.message.EmailMessage()
    me = c.get("account") or {}
    msg["From"] = formataddr((me.get("name") or "", me["email"])) if me.get("email") else (c.get("smtp") or {}).get("user", "")
    msg["To"] = to
    if cc:
        msg["Cc"] = cc
    msg["Subject"] = subject
    msg["Date"] = formatdate(localtime=True)
    msg.set_content(body)
    # Bcc must reach the server but never appear in the headers recipients see.
    # Passing an explicit envelope sidesteps send_message's header-derived list.
    recipients = _recipients(to, cc, bcc)
    try:
        with smtp_connect(c) as s:
            s.send_message(msg, to_addrs=recipients)
    except ValueError as e:
        return {"error": str(e)}
    return {"ok": True}


def main():
    if len(sys.argv) < 2:
        print(json.dumps({"error": "usage: mail.py <command> [args]"}))
        return 2
    global ACCOUNT
    argv = sys.argv[1:]
    if argv[0] == "--account" and len(argv) > 2:
        ACCOUNT, argv = argv[1], argv[2:]
    cmd, args = argv[0], argv[1:]
    setup = {"guess": guess, "use": cmd_use, "remove": cmd_remove}
    if cmd == "add" or (cmd in setup and args):
        out = cmd_add(json.load(sys.stdin)) if cmd == "add" else setup[cmd](args[0])
        print(json.dumps(out, ensure_ascii=False))
        return 0
    c = conf()
    kind = (c.get("kind") or "imap").lower()
    # mailhog's SMTP is local and unauthenticated; a real account uses its own
    if kind == "mailhog":
        url = (c.get("mailhog") or {}).get("url", "http://127.0.0.1:8025")
        if cmd == "state":
            print(
                json.dumps(
                    {
                        "kind": "mailhog",
                        "account": c.get("account") or {},
                        "remoteImages": bool(c.get("remoteImages")),
                    }
                )
            )
            return 0
        if cmd == "folders":
            msgs = mh_messages(url, "INBOX")
            print(json.dumps([{"name": "INBOX", "unread": 0, "total": len(msgs)}]))
            return 0
        if cmd == "list":
            print(
                json.dumps(
                    mh_messages(url, args[0] if args else "INBOX"), ensure_ascii=False
                )
            )
            return 0
        if cmd == "read":
            print(json.dumps(mh_read(url, args[0], c), ensure_ascii=False))
            return 0
        if cmd == "search":
            print(
                json.dumps(mh_search(url, args[0] if args else ""), ensure_ascii=False)
            )
            return 0
        if cmd in ("markread", "markunread", "flag", "move", "delete", "restore"):
            # MailHog is a development sink: it has no flags or folders.
            print(json.dumps({"ok": True}))
            return 0
        if cmd == "source":
            print(json.dumps(mh_source(url, args[0]), ensure_ascii=False))
            return 0
        if cmd in ("save", "saveattachment"):
            if len(args) < 3:
                print(json.dumps({"error": "saveattachment needs uid, index and path"}))
                return 2
            print(
                json.dumps(
                    save_attachment(c, args[0], args[1], args[2]), ensure_ascii=False
                )
            )
            return 0
        if cmd == "setremote":
            print(json.dumps(cmd_setremote(args[0] == "1" if args else False)))
            return 0
        if cmd == "send":
            if len(args) < 3:
                print(json.dumps({"error": "send needs to, subject and body"}))
                return 2
            # MailHog's SMTP is on 1025 on the same host as its API
            host = urllib.parse.urlparse(url).hostname or "127.0.0.1"
            print(
                json.dumps(
                    send(
                        {
                            "smtp": {"host": host, "port": 1025, "ssl": False},
                            "account": c.get("account") or {},
                        },
                        args[0],
                        args[1],
                        args[2],
                        args[3] if len(args) > 3 else "",
                        args[4] if len(args) > 4 else "",
                    )
                )
            )
            return 0
        print(json.dumps({"error": "unknown command: " + cmd}))
        return 2

    if cmd == "state":
        print(
            json.dumps(
                {
                    "kind": "imap",
                    "account": c.get("account") or {},
                    "accounts": [{"id": a["id"], "name": a["account"].get("name", ""), "email": a["account"].get("email") or a["imap"].get("user", "")}
                                 for a in accounts(conf_all())],
                    "current": conf_all().get("current") or ("main" if accounts(conf_all()) else ""),
                    "remoteImages": bool(c.get("remoteImages")),
                }
            )
        )
        return 0
    if cmd == "folders":
        print(json.dumps(imap_folders(c), ensure_ascii=False))
        return 0
    if cmd == "list":
        print(
            json.dumps(imap_list(c, args[0] if args else "INBOX"), ensure_ascii=False)
        )
        return 0
    if cmd == "read":
        print(
            json.dumps(
                imap_read(c, args[0], args[1] if len(args) > 1 else "INBOX"),
                ensure_ascii=False,
            )
        )
        return 0
    if cmd == "search":
        print(
            json.dumps(
                imap_search(c, args[0], args[1] if len(args) > 1 else "INBOX"),
                ensure_ascii=False,
            )
        )
        return 0
    if cmd == "markread":
        print(
            json.dumps(
                imap_flag(
                    c, args[0], "\\Seen", True, args[1] if len(args) > 1 else "INBOX"
                )
            )
        )
        return 0
    if cmd == "markunread":
        print(
            json.dumps(
                imap_flag(
                    c, args[0], "\\Seen", False, args[1] if len(args) > 1 else "INBOX"
                )
            )
        )
        return 0
    if cmd == "flag":
        if len(args) < 3:
            print(json.dumps({"error": "flag needs uid, flag and on/off"}))
            return 2
        print(
            json.dumps(
                imap_flag(
                    c,
                    args[0],
                    args[1],
                    args[2] == "1",
                    args[3] if len(args) > 3 else "INBOX",
                )
            )
        )
        return 0
    if cmd == "move":
        if len(args) < 2:
            print(json.dumps({"error": "move needs a uid and a folder"}))
            return 2
        print(
            json.dumps(
                imap_move(c, args[0], args[1], args[2] if len(args) > 2 else "INBOX")
            )
        )
        return 0
    if cmd == "source":
        print(
            json.dumps(
                imap_source(c, args[0], args[1] if len(args) > 1 else "INBOX"),
                ensure_ascii=False,
            )
        )
        return 0
    if cmd in ("save", "saveattachment"):
        if len(args) < 3:
            print(json.dumps({"error": "saveattachment needs uid, index and path"}))
            return 2
        print(
            json.dumps(
                save_attachment(
                    c, args[0], args[1], args[2], args[3] if len(args) > 3 else "INBOX"
                ),
                ensure_ascii=False,
            )
        )
        return 0
    if cmd == "setremote":
        print(json.dumps(cmd_setremote(args[0] == "1" if args else False)))
        return 0
    if cmd == "delete":
        print(
            json.dumps(imap_delete(c, args[0], args[1] if len(args) > 1 else "INBOX"))
        )
        return 0
    if cmd == "restore":
        if len(args) < 2:
            print(json.dumps({"error": "restore needs the trash and the folder"}))
            return 2
        print(
            json.dumps(
                imap_restore(
                    c,
                    args[0],
                    args[1],
                    args[2] if len(args) > 2 else "",
                    args[3] if len(args) > 3 else "",
                )
            )
        )
        return 0
    if cmd == "send":
        if len(args) < 3:
            print(json.dumps({"error": "send needs to, subject and body"}))
            return 2
        print(
            json.dumps(
                send(
                    c,
                    args[0],
                    args[1],
                    args[2],
                    args[3] if len(args) > 3 else "",
                    args[4] if len(args) > 4 else "",
                )
            )
        )
        return 0
    print(json.dumps({"error": "unknown command: " + cmd}))
    return 2


if __name__ == "__main__":
    sys.exit(main())
