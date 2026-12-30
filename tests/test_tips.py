"""Common/Tips.js: the desktop's tip of the day. Every tip's shortcut must be a
bind the shipped niri config really has, and its text must name that key."""
import json
import pathlib
import re
import shutil
import subprocess

import pytest

ROOT = pathlib.Path(__file__).resolve().parents[1]
TIPS = ROOT / "shani/Common/Tips.js"
SHIPPED = ROOT.parent / "shani-pkgbuilds/shani-desktop-niri/etc/niri/config.kdl"


def tips():
    return [json.loads('"' + t + '"') for t in re.findall(r'\{ text: "((?:[^"\\]|\\.)*)", keys: "[^"]*" \}', TIPS.read_text())], \
        re.findall(r'keys: "([^"]*)"', TIPS.read_text())


def test_every_tip_has_text_and_a_key():
    texts, keys = tips()
    assert len(texts) == len(keys) >= 10


@pytest.mark.skipif(not SHIPPED.is_file(), reason="shani-pkgbuilds is not checked out beside this repo")
def test_every_key_is_a_shipped_bind():
    binds = set(re.findall(r"^\s+([A-Za-z0-9+_]+)(?=[\s{])", SHIPPED.read_text().split("binds {", 1)[1], re.M))
    _, keys = tips()
    missing = [k for k in keys if k not in binds]
    assert not missing, f"tips name shortcuts the shipped config does not bind: {missing}"


def test_the_text_says_the_key():
    texts, keys = tips()
    for text, key in zip(texts, keys):
        said = key.replace("Mod", "Super")
        assert said in text, (text, key)


@pytest.mark.skipif(shutil.which("node") is None, reason="node is not installed")
def test_one_tip_a_day_and_all_of_them_come_round():
    js = TIPS.read_text().replace(".pragma library", "")
    script = js + """
const seen = new Set();
for (let i = 0; i < 400; i++) seen.add(forDay(new Date(2027, 0, 1 + i)).keys);
const a = forDay(new Date(2027, 4, 3, 0, 5)).keys, b = forDay(new Date(2027, 4, 3, 23, 55)).keys;
console.log(JSON.stringify({seen: seen.size, sameDay: a === b, label: keyLabel("Mod+Shift+Slash")}));
"""
    out = json.loads(subprocess.run(["node", "-e", script], capture_output=True, text=True, timeout=30, check=True).stdout)
    assert out["seen"] == len(tips()[1]) and out["sameDay"] and out["label"] == "Super + Shift + /"
