"""A switch that could not move says why.

Airplane mode, the hotspot, VPNs, mobile data and the camera read their state
back, so a refused change only sprang back: nothing said that the Wi-Fi card
cannot host a hotspot or that the VPN wants its password. Their commands now
run where the exit and the error are seen, and the reason goes out as a
notification (dev/shell-parts/switch-failures.sh drives it for real).
"""
import json
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
NET = (ROOT / "shani/Services/Net.qml").read_text()
PRIVACY = (ROOT / "shani/Services/Privacy.qml").read_text()


def body(src, name):
    m = re.search(r"    function " + name + r"\([^)]*\) \{\n", src)
    depth, i = 1, m.end()
    while depth:
        depth += {"{": 1, "}": -1}.get(src[i], 0)
        i += 1
    return src[m.start():i]


def test_no_switch_command_is_fired_blind():
    for name in ("setAirplane", "setHotspot", "setVpn", "setMobile"):
        assert "execDetached" not in body(NET, name), name
    assert "execDetached" not in body(PRIVACY, "toggleCamera")


def test_each_failure_has_its_plain_reason():
    js = ("const Tr = { t: (s, ...a) => a.reduce((o, x, i) => o.replace('%' + (i + 1), x), s) };\n"
          + body(NET, "actionFailure").replace("function actionFailure", "function f", 1) + "\n"
          + body(PRIVACY, "cameraFailure").replace("function cameraFailure", "function c", 1) + "\n"
          + "console.log(JSON.stringify(["
          + "f('hotspot-on', \"Error: Device 'wlan0' does not support AP mode.\"),"
          + "f('hotspot-on', 'Error: No suitable device found for this connection'),"
          + "f('vpn-on', 'Error: Connection activation failed: Secrets were required, but not provided.', 'Work'),"
          + "f('vpn-on', 'Error: Timeout expired', 'Work'),"
          + "f('airplane-on', 'rfkill: cannot open /dev/rfkill: Operation not permitted'),"
          + "c(126, ''), c(127, ''), c(1, 'modprobe: FATAL: Module uvcvideo is in use.')]))")
    got = json.loads(subprocess.run(["node", "-e", js], capture_output=True, text=True, check=True).stdout)
    assert got == [
        "This Wi-Fi card can't share a connection",
        "No Wi-Fi card is free to share a connection from",
        "Work needs its password — open it in Network settings",
        "Work didn't answer — try again later",
        "Airplane mode isn't allowed to switch the radios here",
        "Camera left as it was — the password prompt was closed",
        "Camera left as it was — this account isn't allowed to change it",
        "An app is using the camera — close it first",
    ]
