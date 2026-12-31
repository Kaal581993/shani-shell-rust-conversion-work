"""The words people already have for things (Common/Synonyms.js).

The launcher and Settings' search ask one list what "task manager" or "wifi not
working" means here. A list like that rots silently: an app is renamed, a guide
page moves, and the row leads nowhere. So every name it offers is checked against
the real apps, launcher actions, settings and Settings pages, every guide page
and heading against shani-docs (when it is checked out beside this repository),
and the words people type first are searched for and must find something.
"""
import importlib.machinery
import importlib.util
import json
import re
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
NODE = shutil.which("node") or shutil.which("nodejs")
DOCS = next((d for d in (ROOT.parent / "shani-docs/docs",) if d.is_dir()), None)
pytestmark = pytest.mark.skipif(NODE is None, reason="node is not installed")


def script(path):
    return "\n".join(l for l in (ROOT / path).read_text(encoding="utf-8").splitlines()
                     if not l.startswith((".pragma", ".import")))


def node(code):
    out = subprocess.run([NODE, "-e", code], capture_output=True, text=True, timeout=60)
    assert out.returncode == 0, out.stderr
    return json.loads(out.stdout)


SYNONYMS = script("shani/Common/Synonyms.js")
# the two files share helper names, so each stays in its own scope as in QML
BOTH = ("var Synonyms = (function () {" + SYNONYMS + "\nreturn { list: list, find: find }; })();\n"
        "var Tools = { list: [] };\n" + script("shani/Modules/Settings/SettingsIndex.js"))


def find(queries):
    return node(BOTH + f"\nconsole.log(JSON.stringify({json.dumps(queries)}.map(Synonyms.find)));")


@pytest.fixture(scope="module")
def entries():
    return node(BOTH + "\nconsole.log(JSON.stringify(Synonyms.list));")


@pytest.fixture(scope="module")
def names():
    loader = importlib.machinery.SourceFileLoader("shani_cli", str(ROOT / "bin/shani"))
    mod = importlib.util.module_from_spec(importlib.util.spec_from_loader("shani_cli", loader))
    loader.exec_module(mod)
    actions = (ROOT / "shani/Modules/Launcher/LauncherActions.qml").read_text()
    links = (ROOT / "shani/Services/LauncherEntries.qml").read_text()
    tools = (ROOT / "shani/Common/Tools.js").read_text()
    page = (ROOT / "shani/Modules/Settings/SettingsPage.qml").read_text()
    launcher = ({v[1] for v in mod.APPS.values()} | set(re.findall(r'title: Tr\.t\("([^"]+)"\)', actions))
                | set(re.findall(r'label: Tr\.n\("([^"]+)"\)', links)) | set(re.findall(r'\{ label: "([^"]+)"', tools)))
    settings = (set(node(BOTH + "\nconsole.log(JSON.stringify(entries.map(e => e.label)));"))
                | set(re.findall(r'\{ id: "\w+", words: "[^"]*", label: Tr\.t\("([^"]+)"\)', page)))
    assert len(launcher) > 100 and len(settings) > 100      # the patterns still read the files
    return launcher, settings


def test_every_name_is_a_real_app_action_or_setting(entries, names):
    launcher, settings = names
    lost = [(e["say"][0], g) for e in entries for g in e["go"] if g not in launcher and g not in settings]
    assert not lost
    # the launcher is where these are typed: every entry offers it something
    assert [e["say"][0] for e in entries if not (set(e["go"]) & launcher or e.get("read"))] == []


def test_no_saying_is_taught_twice(entries):
    said = [s for e in entries for s in e["say"]]
    assert sorted({s for s in said if said.count(s) > 1}) == []


@pytest.mark.skipif(DOCS is None, reason="shani-docs is not checked out beside this repository")
def test_every_guide_page_and_heading_exists(entries):
    def anchor(t):      # Help.anchor
        return re.sub(r"-+", "-", re.sub(r"[\s_]+", "-", re.sub(r"[^\w\s-]", "", t.lower()).strip()))
    lost = []
    for e in entries:
        for page, heading, _title in e.get("read", []):
            f = DOCS / f"{page}.md"
            if not f.is_file():
                lost.append(page)
            elif heading and anchor(heading) not in {anchor(h) for h in re.findall(r"^#+ (.+)$", f.read_text(), re.M)}:
                lost.append(f"{page}#{heading}")
    assert not lost


@pytest.mark.parametrize("typed,name", [
    ("task manager", "System Monitor"), ("task man", "System Monitor"), ("Time Machine", "Earlier versions of my files"),
    ("BitLocker", "Encryption and boot"), ("how do I uninstall an app", "Software"), ("undo update", "Boot & Recovery"),
    ("my wifi is not working", "Network settings"), ("wi-fi won't connect", "Network settings"),
    ("bluetooth not connecting", "Devices"), ("no sound", "Sound effects"), ("disk full", "Disk Usage"),
    ("forgot my password", "Your account"), ("printer not working", "Printers"), ("snip", "Screenshot"),
])
def test_what_people_type_finds_what_we_call_it(typed, name):
    assert name in find([typed])[0]["go"]


def test_an_everyday_word_is_a_problem_only_when_something_is_wrong():
    calm, wrong = find(["bluetooth", "bluetooth not working"])
    assert calm["go"] == [] and calm["read"] == []
    assert wrong["read"][0]["page"] == "troubleshooting" and wrong["words"] == "bluetooth"


def test_unrelated_words_teach_nothing():
    asked = ["firefox", "open firefox", "report.pdf", "ab", "", "budget 2027", "how", "12*12", "resume"]
    for typed, got in zip(asked, find(asked)):
        assert got["go"] == [] and got["read"] == [], typed


def test_settings_search_understands_them_below_its_own_words():
    code = BOTH + "\nconsole.log(JSON.stringify(['bitlocker', 'dock', 'how do i change the wallpaper', 'zzzzqq'].map(q => matches(q).map(e => e.label))));"
    bitlocker, dock, sentence, nothing = node(code)
    assert bitlocker[0] == "Encryption and boot"
    assert dock[0] == "Dock icon size"                      # an exact label still wins
    assert nothing == []
    assert any("allpaper" in l for l in sentence)


def test_both_searches_ask_the_one_list():
    for f in ("shani/Modules/Launcher/Launcher.qml", "shani/Modules/Settings/SettingsPage.qml"):
        assert "Synonyms.find(" in (ROOT / f).read_text(), f
