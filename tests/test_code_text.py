"""What a scanned code says (shani/Common/CodeText.js), run in node."""
import json
import shutil
import subprocess
from pathlib import Path

import pytest

JS = Path(__file__).resolve().parent.parent / "shani/Common/CodeText.js"
pytestmark = pytest.mark.skipif(shutil.which("node") is None, reason="node is not installed")


def run(fn, arg):
    src = JS.read_text().replace(".pragma library", "")
    return json.loads(subprocess.run(["node", "-e", f"{src}\nprocess.stdout.write(JSON.stringify({fn}({json.dumps(arg)})))"],
                                     capture_output=True, text=True, check=True).stdout)


def test_a_contact_over_several_lines_is_one_code():
    out = "QR-Code:BEGIN:VCARD\nFN:Asha Rao\nEND:VCARD\nEAN-13:4006381333931\nEAN-13:4006381333931\n"
    assert run("split", out) == ["BEGIN:VCARD\nFN:Asha Rao\nEND:VCARD", "4006381333931"]


def test_wifi_with_escapes():
    w = run("read", r"WIFI:T:WPA;S:Cafe\; Pune;P:a\:b\\c;H:true;;")
    assert (w["name"], w["password"], w["hidden"], w["work"]) == ("Cafe; Pune", r"a:b\c", True, False)
    assert run("read", "WIFI:T:WPA2-EAP;S:uni;E:PEAP;;")["work"]


@pytest.mark.parametrize("text,kind,name", [
    ("https://docs.shani.dev/x", "web", "https://docs.shani.dev/x"),
    ("mailto:a@example.org?subject=x", "mail", "a@example.org"),
    ("tel:+911234", "phone", "+911234"),
    ("BEGIN:VCARD\nN:Rao;Asha;;;\nEND:VCARD", "contact", "Rao Asha"),
    ("MECARD:N:Rao,Asha;TEL:1;;", "contact", "Rao,Asha"),
    ("geo:18.5,73.8", "place", "18.5,73.8"),
    ("javascript:alert(1)", "text", "javascript:alert(1)"),
    ("https://a.example b", "text", "https://a.example b"),
    ("WIFI:nothing", "text", "WIFI:nothing"),
])
def test_kinds(text, kind, name):
    got = run("read", text)
    assert (got["kind"], got["name"]) == (kind, name)


def test_a_sign_in_secret_is_not_shown():
    got = run("read", "otpauth://totp/Mail:asha%40example.org?secret=JBSWY3DP")
    assert got == {"kind": "signin", "name": "Mail:asha@example.org"}
