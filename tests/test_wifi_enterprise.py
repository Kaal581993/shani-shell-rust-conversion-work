"""Work and university Wi-Fi: what NetworkManager is given, and .eap-config files."""

import base64
import importlib.util
import json
import os
import shutil
import subprocess
import sys
import textwrap
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location("we", ROOT / "bridge/wifi_enterprise.py")
we = importlib.util.module_from_spec(spec)
spec.loader.exec_module(we)

ASHA = {
    "ssid": "eduroam",
    "username": "asha@uni.example",
    "password": "s3cret",
    "domain": "radius.uni.example",
}


def flat(o):
    return {k: {n: v.unpack() for n, v in s.items()} for k, s in we.settings_for(o).items()}


def test_the_usual_sign_in_checks_the_server_by_name():
    s = flat(ASHA)
    assert s["802-11-wireless-security"] == {"key-mgmt": "wpa-eap"}
    assert bytes(s["802-11-wireless"]["ssid"]) == b"eduroam"
    x = s["802-1x"]
    assert x["eap"] == ["peap"] and x["phase2-auth"] == "mschapv2"
    assert x["identity"] == "asha@uni.example" and x["password"] == "s3cret"
    assert x["system-ca-certs"] is True and x["domain-suffix-match"] == "radius.uni.example"


@pytest.mark.parametrize(
    "change, reason",
    [
        ({"domain": ""}, "domain"),  # any site's certificate would do
        ({"domain": "a b"}, "domain"),
        ({"username": " "}, "username"),
        ({"password": ""}, "password"),
        ({"ssid": ""}, "ssid"),
        ({"ssid": "x" * 33}, "ssid"),
        ({"method": "leap"}, "method"),
        ({"inner": "pap"}, "inner"),  # PEAP carries no plain password
        ({"check": "file", "ca": "/nonexistent.pem"}, "ca"),
        ({"check": "whatever"}, "check"),
        ({"method": "tls", "clientCert": "/nonexistent.p12"}, "client-cert"),
    ],
)
def test_what_is_missing_is_named(change, reason):
    with pytest.raises(we.Refused) as e:
        we.settings_for({**ASHA, **change})
    assert e.value.reason == reason


def test_one_p12_is_certificate_and_key(tmp_path):
    p = tmp_path / "asha.p12"
    p.write_bytes(b"x")
    x = flat({**ASHA, "method": "tls", "clientCert": str(p), "keyPassword": "k"})["802-1x"]
    assert bytes(x["client-cert"]) == bytes(x["private-key"]) == f"file://{p}".encode() + b"\0"
    assert "password" not in x and "phase2-auth" not in x


def test_no_check_says_nothing_about_a_server():
    x = flat({**ASHA, "check": "none"})["802-1x"]
    assert not {"ca-cert", "system-ca-certs", "domain-suffix-match"} & set(x)


PROFILE = """<?xml version="1.0" encoding="utf-8"?>
<EAPIdentityProviderList xmlns="urn:ietf:params:xml:ns:yang:ietf-eap-metadata">
<EAPIdentityProvider ID="uni.example" namespace="urn:RFC4282:realm">
<AuthenticationMethods>
 <AuthenticationMethod><EAPMethod><Type>43</Type></EAPMethod></AuthenticationMethod>
 <AuthenticationMethod><EAPMethod><Type>21</Type></EAPMethod>
  <ServerSideCredential><CA format="X.509" encoding="base64">%s</CA>
   <ServerID>radius1.uni.example</ServerID><ServerID>radius2.uni.example</ServerID></ServerSideCredential>
  <ClientSideCredential><OuterIdentity>anonymous@uni.example</OuterIdentity>
   <InnerIdentitySuffix>uni.example</InnerIdentitySuffix></ClientSideCredential>
  <InnerAuthenticationMethod><NonEAPAuthMethod><Type>1</Type></NonEAPAuthMethod></InnerAuthenticationMethod>
 </AuthenticationMethod></AuthenticationMethods>
<CredentialApplicability><IEEE80211><SSID>eduroam</SSID></IEEE80211></CredentialApplicability>
</EAPIdentityProvider></EAPIdentityProviderList>"""


def test_a_profile_file_fills_the_sign_in(tmp_path, monkeypatch):
    monkeypatch.setenv("XDG_DATA_HOME", str(tmp_path / "data"))
    f = tmp_path / "eduroam.eap-config"
    f.write_text(PROFILE % base64.b64encode(b"certificate" * 20).decode())
    got = we.read_profile(str(f))
    assert (got["ssid"], got["method"], got["inner"]) == ("eduroam", "ttls", "pap")
    assert got["username"] == "@uni.example" and got["anonymous"] == "anonymous@uni.example"
    assert got["domain"] == "radius1.uni.example;radius2.uni.example"
    pem = Path(got["ca"]).read_text()
    assert pem.startswith("-----BEGIN CERTIFICATE-----\n") and max(map(len, pem.splitlines())) <= 64
    # and what it filled is a sign-in NetworkManager takes
    we.settings_for({**got, "username": "asha@uni.example", "password": "x"})


@pytest.mark.parametrize("text", ["", "<a/>", "<!DOCTYPE a [<!ENTITY b 'c'>]><a>&b;</a>", PROFILE % "not base64!"])
def test_a_file_that_is_no_profile(tmp_path, monkeypatch, text):
    monkeypatch.setenv("XDG_DATA_HOME", str(tmp_path / "data"))
    f = tmp_path / "x.eap-config"
    f.write_text(text)
    with pytest.raises(we.Refused):
        we.read_profile(str(f))


# ---- NetworkManager's answers, from a stand-in on a bus of its own ----------------
FAKE = textwrap.dedent("""
    import sys, gi
    gi.require_version("Gio", "2.0")
    from gi.repository import Gio, GLib
    outcome = sys.argv[1]
    NM, ROOT = "org.freedesktop.NetworkManager", "/org/freedesktop/NetworkManager"
    X = '''<node>
    <interface name="org.freedesktop.NetworkManager"><method name="GetDevices"><arg type="ao" direction="out"/></method>
     <method name="ActivateConnection"><arg type="o" direction="in"/><arg type="o" direction="in"/><arg type="o" direction="in"/><arg type="o" direction="out"/></method></interface>
    <interface name="org.freedesktop.NetworkManager.Settings"><method name="AddConnection"><arg type="a{sa{sv}}" direction="in"/><arg type="o" direction="out"/></method></interface>
    <interface name="org.freedesktop.NetworkManager.Settings.Connection"><method name="Delete"/></interface>
    <interface name="org.freedesktop.NetworkManager.Device"><property name="DeviceType" type="u" access="read"/></interface>
    </node>'''
    n = Gio.DBusNodeInfo.new_for_xml(X).interfaces
    bus = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
    def send():
        if outcome == "joined":
            bus.emit_signal(None, ROOT + "/ActiveConnection/1", NM + ".Connection.Active", "StateChanged", GLib.Variant("(uu)", (2, 0)))
        else:
            bus.emit_signal(None, ROOT + "/Devices/1", NM + ".Device", "StateChanged", GLib.Variant("(uuu)", (120, 50, int(outcome))))
        return False
    def call(c, s, p, i, m, a, inv):
        print(m, flush=True)
        if m == "GetDevices":
            inv.return_value(GLib.Variant("(ao)", ([ROOT + "/Devices/1"],)))
        elif m == "AddConnection":
            assert bytes(a.unpack()[0]["802-1x"]["password"].encode()) == b"s3cret"
            inv.return_value(GLib.Variant("(o)", (ROOT + "/Settings/7",)))
        elif m == "ActivateConnection":
            if outcome == "away":
                inv.return_dbus_error(NM + ".UnknownConnection", "not there")
            else:
                inv.return_value(GLib.Variant("(o)", (ROOT + "/ActiveConnection/1",)))
                GLib.timeout_add(100, send)
        else:
            inv.return_value(None)
    bus.register_object(ROOT, n[0], call, None, None)
    bus.register_object(ROOT + "/Settings", n[1], call, None, None)
    bus.register_object(ROOT + "/Settings/7", n[2], call, None, None)
    bus.register_object(ROOT + "/Devices/1", n[3], None, lambda *a: GLib.Variant("u", 2), None)
    Gio.bus_own_name_on_connection(bus, NM, 0, lambda *a: print("up", flush=True), None)
    GLib.MainLoop().run()
""")


@pytest.mark.skipif(not shutil.which("dbus-daemon"), reason="no dbus-daemon")
@pytest.mark.parametrize(
    "outcome, ok, reason, deleted",
    [("joined", True, "", False), ("8", False, "sign-in", True), ("17", False, "address", True), ("away", True, "range", False)],
)
def test_a_refused_sign_in_leaves_nothing_behind(tmp_path, outcome, ok, reason, deleted):
    bus = subprocess.Popen(["dbus-daemon", "--session", "--nofork", "--print-address"], stdout=subprocess.PIPE, text=True)
    fake = None
    try:
        env = {**os.environ, "DBUS_SYSTEM_BUS_ADDRESS": bus.stdout.readline().strip()}
        fake = subprocess.Popen([sys.executable, "-c", FAKE, outcome], env=env, stdout=subprocess.PIPE, text=True)
        assert fake.stdout.readline() == "up\n"
        r = subprocess.run([sys.executable, str(ROOT / "bridge/wifi_enterprise.py"), "connect"],
                           input=json.dumps(ASHA), env=env, capture_output=True, text=True, timeout=20)
        got = json.loads(r.stdout)
        assert (got["ok"], got["saved"], got["reason"]) == (ok, ok, reason), r.stdout + r.stderr
        fake.terminate()
        assert ("Delete" in fake.stdout.read()) is deleted
        assert "s3cret" not in r.stdout + r.stderr
    finally:
        for p in (fake, bus):
            if p:
                p.kill()
                p.wait()
