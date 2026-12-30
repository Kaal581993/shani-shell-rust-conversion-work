"""A count says its word in the singular for one: Tr.p(n, "%1 file", "%1 files").

"%1 files" through Tr.t showed "1 files, 0 folders" in a folder's Properties,
"1 results" in Feeds and "1 mentions" in IRC. Each language picks its own
form (French and Hindi say 0 in the singular too), so the choice lives in Tr.p.
"""
import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import i18n  # noqa: E402

CALL = re.compile(r'Tr\.t\("((?:[^"\\]|\\.)*)"')
COUNTED = re.compile(r'%\d[ ]+(?:new |more |open |unread |selected |hidden )?[a-z]+s\b')
NOT_A_COUNT = re.compile(r'%\d[ ]+(?:is|was|has|wants|runs|as|details|codes|moves|reports|settings|files here)\b')
# a %N that is not a number of things: a label, a speed, a fixed 25, a total
# that is never one (copies of a duplicate, the health checks)
AS_IS = {
    "%1 codes", "%1 details", "%1 settings saved.", "No %1 files here",
    "Playback speed %1 times", "%1 copies of %2",
    "%1 of %2 checks passed", "System health: %1 of %2 checks passed",
    "Showing the first %1 events; the rest are in the audit log",
    "%1 needs its password — open it in Network settings",   # %1 names the connection
}


# the code already shows one another way: `n === 1 ? name : "%1 files"`, `n > 1 ? ...`
GUARDED = re.compile(r"(===|==|>)\s*-?1\b(?!\d)")


def test_every_count_has_its_singular():
    bad = []
    for p in sorted((ROOT / "shani").rglob("*.qml")):
        lines = p.read_text(encoding="utf-8").split("\n")
        for n, line in enumerate(lines, 1):
            for m in CALL.finditer(line):
                lit = m.group(1)
                if lit in AS_IS or not COUNTED.search(lit) or NOT_A_COUNT.search(lit) and not COUNTED.search(NOT_A_COUNT.sub("", lit)):
                    continue
                if GUARDED.search("\n".join(lines[max(0, n - 3):n])):
                    continue
                bad.append(f"{p.relative_to(ROOT)}:{n}: {lit}")
    assert bad == [], "Tr.p(n, one, other):\n" + "\n".join(bad)


def test_the_catalog_has_both_forms():
    template = json.loads((ROOT / "shani/i18n/template.json").read_text())
    pairs = [pair for p in (ROOT / "shani").rglob("*.qml") for pair in i18n.plural_forms(p.read_text())]
    assert len(pairs) > 80
    missing = sorted({lit for pair in pairs for lit in pair if json.loads('"' + lit + '"') not in template})
    assert missing == []


def test_a_translated_plural_has_its_singular():
    pairs = {(json.loads('"' + a + '"'), json.loads('"' + b + '"'))
             for p in (ROOT / "shani").rglob("*.qml") for a, b in i18n.plural_forms(p.read_text())}
    for lang in ("de", "es", "fr", "hi", "mr"):
        cat = json.loads((ROOT / f"shani/i18n/{lang}.json").read_text())
        assert [o for o, m in sorted(pairs) if m in cat and o not in cat] == [], lang


def test_the_rule_per_language():
    """Tr.p's own code, run: one in en/de/es/mr only for 1; fr/hi for 0 and 1"""
    tr = (ROOT / "shani/Common/Tr.qml").read_text()
    body = re.search(r"    function p\(count, one, other, \.\.\.args\) \{\n(.*?)\n    \}\n", tr, re.S).group(1)
    js = ("const out = [];\nfor (const lang of ['en', 'de', 'mr', 'fr', 'hi']) {\n"
          "  const root = { lang };\n  const t = (s, ...a) => a.reduce((o, x, i) => o.replace('%' + (i + 1), String(x)), s);\n"
          "  const p = (count, one, other, ...args) => {\n" + body + "\n  };\n"
          "  out.push(lang + ' ' + [0, 1, 2, '1', 21].map(n => p(n, '%1 file', '%1 files')).join('|') + ' ' + p(1, '%1 of %2 step', '%1 of %2 steps', 5, 1));\n}\n"
          "console.log(out.join('\\n'));")
    got = subprocess.run(["node", "-e", js], capture_output=True, text=True, check=True).stdout.split("\n")
    assert got[:5] == [
        "en 0 files|1 file|2 files|1 file|21 files 5 of 1 step",
        "de 0 files|1 file|2 files|1 file|21 files 5 of 1 step",
        "mr 0 files|1 file|2 files|1 file|21 files 5 of 1 step",
        "fr 0 file|1 file|2 files|1 file|21 files 5 of 1 step",
        "hi 0 file|1 file|2 files|1 file|21 files 5 of 1 step",
    ]
