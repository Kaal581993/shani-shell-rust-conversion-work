#!/usr/bin/env python3
"""wifi_enterprise — Wi-Fi that asks who you are (WPA Enterprise, 802.1X): an
office's, a university's, eduroam.

    wifi_enterprise.py connect        the sign-in as one JSON object on stdin
        {ssid, hidden, method, inner, username, password, anonymous,
         check: system|file|none, ca, domain, clientCert, key, keyPassword}
        -> {ok, saved, reason, error}
    wifi_enterprise.py read FILE      an .eap-config profile (what eduroam's
        installer page and many IT departments hand out)
        -> {ok, ssid, method, inner, username, anonymous, check, ca, domain, error}

The sign-in arrives on stdin and goes to NetworkManager over D-Bus: a password on
a command line can be read by every account. A sign-in that is refused leaves no
saved network behind; one whose network is out of range is saved for later.
"""

from __future__ import annotations

import base64
import binascii
import json
import os
import re
import sys
import textwrap
import uuid
import xml.etree.ElementTree as ET
from pathlib import Path

import gi

gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib  # noqa: E402

NM = "org.freedesktop.NetworkManager"
ROOT = "/org/freedesktop/NetworkManager"
METHODS = {"peap", "ttls", "tls"}
INNER = {"mschapv2", "pap", "gtc", "md5"}
MAX_PROFILE = 1024 * 1024
WAIT = 45  # seconds: a slow RADIUS server, then an address


class Refused(Exception):
    """Something the person can put right; `reason` picks the shell's words."""

    def __init__(self, reason: str, detail: str = ""):
        super().__init__(detail or reason)
        self.reason = reason


def _path(p: str, reason: str) -> GLib.Variant:
    p = os.path.abspath(os.path.expanduser(p or ""))
    if not os.path.isfile(p):
        raise Refused(reason, p)
    return GLib.Variant("ay", f"file://{p}".encode() + b"\0")


def settings_for(o: dict) -> dict:
    """The connection as NetworkManager takes it (a{sa{sv}})."""
    ssid = str(o.get("ssid") or "")
    if not 1 <= len(ssid.encode()) <= 32:
        raise Refused("ssid")
    method = o.get("method") or "peap"
    if method not in METHODS:
        raise Refused("method", str(method))
    username = str(o.get("username") or "").strip()
    if not username:
        raise Refused("username")
    x = {"eap": GLib.Variant("as", [method]), "identity": GLib.Variant("s", username)}
    if method == "tls":
        # one .p12 holds both the certificate and its key
        x["client-cert"] = _path(o.get("clientCert"), "client-cert")
        x["private-key"] = _path(o.get("key") or o.get("clientCert"), "private-key")
        x["private-key-password"] = GLib.Variant("s", str(o.get("keyPassword") or ""))
    else:
        inner = o.get("inner") or "mschapv2"
        if inner not in INNER or (method == "peap" and inner == "pap"):
            raise Refused("inner", str(inner))
        if not o.get("password"):
            raise Refused("password")
        x["phase2-auth"] = GLib.Variant("s", inner)
        x["password"] = GLib.Variant("s", str(o["password"]))
    if str(o.get("anonymous") or "").strip():
        x["anonymous-identity"] = GLib.Variant("s", str(o["anonymous"]).strip())
    check = o.get("check") or "system"
    domain = str(o.get("domain") or "").strip()
    if check == "file":
        x["ca-cert"] = _path(o.get("ca"), "ca")
    elif check == "system":
        # any site can hold a certificate those trust: without the name, someone
        # else's access point would pass for this one
        if not domain:
            raise Refused("domain")
        x["system-ca-certs"] = GLib.Variant("b", True)
    elif check != "none":
        raise Refused("check", str(check))
    if domain and check != "none":
        if not re.fullmatch(r"[A-Za-z0-9.;-]{1,253}", domain):
            raise Refused("domain", domain)
        x["domain-suffix-match"] = GLib.Variant("s", domain)
    wifi = {
        "ssid": GLib.Variant("ay", ssid.encode()),
        "mode": GLib.Variant("s", "infrastructure"),
    }
    if o.get("hidden"):
        wifi["hidden"] = GLib.Variant("b", True)
    return {
        "connection": {
            "id": GLib.Variant("s", ssid),
            "uuid": GLib.Variant("s", str(uuid.uuid4())),
            "type": GLib.Variant("s", "802-11-wireless"),
        },
        "802-11-wireless": wifi,
        "802-11-wireless-security": {"key-mgmt": GLib.Variant("s", "wpa-eap")},
        "802-1x": x,
    }


# ---- an .eap-config file ----------------------------------------------------------
EAP_TYPES = {"13": "tls", "21": "ttls", "25": "peap"}
INNER_EAP = {"26": "mschapv2", "6": "gtc", "4": "md5"}
INNER_PLAIN = {"1": "pap", "3": "mschapv2"}


def cert_dir() -> Path:
    base = os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share")
    return Path(base) / "shani-shell" / "wifi-certificates"


def _strip(root):
    for el in root.iter():
        el.tag = el.tag.rsplit("}", 1)[-1]
    return root


def _text(el, path: str) -> str:
    return (el.findtext(path) or "").strip() if el is not None else ""


def read_profile(path: str) -> dict:
    p = Path(path)
    if not p.is_file() or p.stat().st_size > MAX_PROFILE:
        raise Refused("profile", path)
    raw = p.read_bytes()
    if b"<!DOCTYPE" in raw or b"<!ENTITY" in raw:
        raise Refused("profile", "a document type is not part of these files")
    try:
        root = _strip(ET.fromstring(raw))
    except ET.ParseError as e:
        raise Refused("profile", str(e)) from e
    provider = root if root.tag == "EAPIdentityProvider" else root.find(".//EAPIdentityProvider")
    if provider is None:
        raise Refused("profile")
    # methods stand in the order the organisation prefers; the first this does
    for m in provider.iterfind(".//AuthenticationMethod"):
        method = EAP_TYPES.get(_text(m, "EAPMethod/Type"))
        if not method:
            continue
        server = m.find("ServerSideCredential")
        client = m.find("ClientSideCredential")
        inner = INNER_EAP.get(_text(m, "InnerAuthenticationMethod/EAPMethod/Type")) or INNER_PLAIN.get(
            _text(m, "InnerAuthenticationMethod/NonEAPAuthMethod/Type"), "mschapv2"
        )
        certs = [c.text or "" for c in server.iterfind("CA")] if server is not None else []
        names = [(n.text or "").strip() for n in server.iterfind("ServerID")] if server is not None else []
        ssids = [(s.text or "").strip() for s in provider.iterfind(".//CredentialApplicability//SSID")]
        suffix = _text(client, "InnerIdentitySuffix")
        return {
            "ok": True,
            "ssid": next((s for s in ssids if s), ""),
            "method": method,
            "inner": inner if method != "tls" else "",
            "username": _text(client, "UserName") or (f"@{suffix}" if suffix else ""),
            "anonymous": _text(client, "OuterIdentity"),
            "check": "file" if certs else "system",
            "ca": save_certs(certs) if certs else "",
            "domain": ";".join(n for n in names if n),
        }
    raise Refused("profile-method")


def save_certs(certs: list[str]) -> str:
    pem = ""
    for c in certs:
        try:
            der = base64.b64decode("".join(c.split()), validate=True)
        except (binascii.Error, ValueError) as e:
            raise Refused("profile", str(e)) from e
        body = "\n".join(textwrap.wrap(base64.b64encode(der).decode(), 64))
        pem += f"-----BEGIN CERTIFICATE-----\n{body}\n-----END CERTIFICATE-----\n"
    d = cert_dir()
    d.mkdir(parents=True, exist_ok=True)
    # named by content: the same organisation's again is the same file
    out = d / (uuid.uuid5(uuid.NAMESPACE_OID, pem).hex + ".pem")
    out.write_text(pem)
    return str(out)


# ---- NetworkManager ------------------------------------------------------------------
# NMDeviceStateReason: what a failed activation says about the sign-in
SIGN_IN = {7, 8, 9, 10, 11}  # no secrets, supplicant gone / misconfigured / failed / timed out
ADDRESS = {5, 15, 16, 17}  # no address, DHCP start / error / fail


class Bus:
    def __init__(self):
        self.bus = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)

    def call(self, path, iface, method, args=None, reply=None):
        got = self.bus.call_sync(
            NM, path, iface, method, args, GLib.VariantType(reply) if reply else None, 0, 20000, None
        )
        return got.unpack() if reply else None

    def get(self, path, iface, name):
        return self.call(
            path, "org.freedesktop.DBus.Properties", "Get", GLib.Variant("(ss)", (iface, name)), "(v)"
        )[0]

    def wifi_device(self) -> str:
        for path in self.call(ROOT, NM, "GetDevices", None, "(ao)")[0]:
            if self.get(path, NM + ".Device", "DeviceType") == 2:
                return path
        return ""


def connect(o: dict) -> dict:
    settings = settings_for(o)
    bus = Bus()
    device = bus.wifi_device()
    added = bus.call(
        ROOT + "/Settings",
        NM + ".Settings",
        "AddConnection",
        GLib.Variant("(a{sa{sv}})", (settings,)),
        "(o)",
    )[0]
    if not device:
        return {"ok": True, "saved": True, "reason": "no-wifi"}
    loop, result = GLib.MainLoop(), {}

    def end(**how):
        result.update(how)
        loop.quit()

    active = {"path": ""}

    def changed(_conn, _sender, _path, _iface, signal, params):
        state, *rest = params.unpack()
        if signal == "StateChanged" and _path == active["path"] and state == 2:
            end(ok=True, saved=True, reason="")
        elif signal == "StateChanged" and _path == device and state == 120:
            why = rest[-1]
            end(
                ok=False,
                saved=False,
                reason="sign-in" if why in SIGN_IN else "address" if why in ADDRESS else "range" if why == 53 else "failed",
                error=f"NetworkManager reason {why}",
            )

    for iface in (NM + ".Connection.Active", NM + ".Device"):
        bus.bus.signal_subscribe(NM, iface, "StateChanged", None, None, 0, changed)
    try:
        active["path"] = bus.call(
            ROOT, NM, "ActivateConnection", GLib.Variant("(ooo)", (added, device, "/")), "(o)"
        )[0]
    except GLib.Error:
        # not in range now: it is saved, and joined when it is
        return {"ok": True, "saved": True, "reason": "range"}
    GLib.timeout_add_seconds(WAIT, lambda: end(ok=False, saved=False, reason="sign-in", error="timeout"))
    loop.run()
    if not result.get("ok"):
        try:
            bus.call(added, NM + ".Settings.Connection", "Delete")
        except GLib.Error:
            pass
    return result


def main(argv: list[str]) -> int:
    try:
        if argv[:1] == ["connect"]:
            o = json.loads(sys.stdin.read())
            if not isinstance(o, dict):
                raise ValueError("not an object")
            out = connect(o)
        elif argv[:1] == ["read"] and len(argv) == 2:
            out = read_profile(argv[1])
        else:
            print(__doc__, file=sys.stderr)
            return 2
    except Refused as e:
        out = {"ok": False, "saved": False, "reason": e.reason, "error": str(e)}
    except GLib.Error as e:
        out = {"ok": False, "saved": False, "reason": "failed", "error": e.message}
    except (ValueError, OSError) as e:
        out = {"ok": False, "saved": False, "reason": "failed", "error": str(e)}
    print(json.dumps(out, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
