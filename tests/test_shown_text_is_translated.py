"""Shown words go through Tr.t - including the forms `tools/i18n.py wrap`
cannot rewrite: a choice (`c ? "Connected" : "Connecting…"`), a join
(`"Calling " + n`), a state a screen shows (`message = "Authentication
error"`), and a key built by joining (`Tr.t("Active: " + x)`, never in a
catalog). Before this check, 229 such strings were English in every language,
41 on the bar, Quick Settings, the lock screen and the island.
"""
import importlib.util
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def _i18n():
    spec = importlib.util.spec_from_file_location("i18n_tool", ROOT / "tools/i18n.py")
    assert spec and spec.loader
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def test_every_shown_string_reaches_tr():
    r = subprocess.run([sys.executable, str(ROOT / "tools/i18n.py"), "literals"],
                       capture_output=True, text=True, cwd=ROOT)
    assert r.returncode == 0, "shown text that is never translated " \
        "(Tr.t(\"…%1…\", x) for a join; `// i18n: as is` for a value):\n" + r.stdout


def test_prose_is_told_from_values():
    m = _i18n()
    for word in ("Find in files", "Notes", "Searching…", "Enter this PIN on it:",
                 "This calendar is read-only."):
        assert m.is_prose(word), word
    # a translation of these breaks something, or has nothing to translate
    for value in ("sin", "log", "nCr", "NOPASSWD", "Asia/Kolkata", "action:dark",
                  "*.pdf", "PNG", "airtelgprs.com", "1.pool.ntp.org", "Chronoa",
                  "no | yes | opportunistic"):
        assert not m.is_prose(value), value


def test_the_finder_sees_each_form(tmp_path, monkeypatch):
    m = _i18n()
    shani = tmp_path / "shani"
    shani.mkdir()
    (shani / "A.qml").write_text(
        'Item {\n'
        '    Text { text: on ? "Connected" : "Connecting…" }\n'
        '    Text { text: "Calling " + number }\n'
        '    function f() { root.message = "Authentication error"; }\n'
        '    Text { text: Tr.t("Active: " + scheme) }\n'
        '    Text { text: on ? Tr.t("Fine") : "" }\n'
        '    Text { text: "The quick brown fox" }   // i18n: as is\n'
        '    Item { property string mode: on ? "Dark mode" : "Light mode" }\n'
        '    Text { text: x === "Paused" ? Tr.t("Paused") : Tr.t("Playing") }\n'
        '}\n')
    monkeypatch.setattr(m, "ROOT", shani)
    monkeypatch.setattr(m, "qml_files", lambda: [shani / "A.qml"])
    found = sorted((k, t) for _, _, k, t, _ in list(m.shown_literals()) + list(m.dynamic_keys()))
    assert found == [
        ("assign", "Authentication error"),
        ("choice", "Connected"),
        ("choice", "Connecting…"),
        ("dynamic key", 'Text { text: Tr.t("Active: " + scheme) }'),
        ("join", "Calling "),
    ]


def test_an_argument_is_put_in_as_it_is():
    """String.replace with a string reads `$&` in the replacement: a name
    "x$&y" put into "A%1B" came out as "Ax%1yB" (measured with node)."""
    tr = (ROOT / "shani/Common/Tr.qml").read_text()
    assert 'out.replace("%" + (i + 1), () => String(a))' in tr
