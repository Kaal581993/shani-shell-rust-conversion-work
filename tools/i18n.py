#!/usr/bin/env python3
"""The shell's translations (Common/Tr.qml reads shani/i18n/<lang>.json).

  tools/i18n.py wrap      put the plain English literals of the shown properties
                          (text, title, label, hint, placeholder, subtitle, tip,
                          Accessible.name) through Tr.t(); idempotent
  tools/i18n.py extract   every Tr.t("...") string -> shani/i18n/template.json
  tools/i18n.py literals  shown prose that never reaches Tr.t: a choice
                          (c ? "A" : "B"), a join ("Calling " + n), a state
                          (message = "…"), a key built by joining; exit 1
  tools/i18n.py check     per catalog: how many are translated, missing, stale
                          (exit 1 if a catalog has a key no QML uses any more)

A catalog maps English -> translation; a missing key shows the English.
Strings built by concatenation are not wrapped by `wrap`; write Tr.t("…%1…", x)
for those by hand.
"""

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1] / "shani"
I18N = ROOT / "i18n"
PROPS = r"(?:text|title|label|hint|placeholder|placeholderText|subtitle|tip|Accessible\.name|Accessible\.description|ToolTip\.text)"
LITERAL = re.compile(r"(\b" + PROPS + r'\s*:\s*)"((?:[^"\\]|\\.){2,}?)"(?=\s*[,;}\n])')
# Tr.t("…") translates; Tr.n("…") only marks text kept as a value and translated
# where it is shown (a status line: Tr.t(root.info))
CALL = re.compile(r'Tr\.[tn]\("((?:[^"\\]|\\.)*)"')


def qml_files():
    # the login screen and first setup share the catalog (their Common is a link here)
    own = [p for p in ROOT.rglob("*.qml") if p.name != "Tr.qml"]
    for d in ("greeter", "setup"):
        own += [p for p in (ROOT.parent / d).glob("*.qml")]
    return sorted(own)


# names: the same in every language (and a machine translation mangles them)
NAMES = {"Chronoa", "Opus", "Satty", "Swappy", "Shani", "Shani OS", "Deutsch",
         "Français", "Español", "Dvorak", "Flatpak", "Snap", "Niri", "Steam"}


def is_prose(text: str) -> bool:
    """Words for a person, not a value: a sentence, or one capitalised word.
    Not `sin`/`log` (calculator keys), `NOPASSWD`, `Asia/Kolkata`,
    `action:dark`, `*.pdf`, `PNG` - a translation of those breaks something,
    or there is nothing to translate."""
    if text in NAMES or text.startswith(("file:", "/", "http")) or re.search(r"[/=_*|\\]|:(?=\S)|\.\w", text):
        return False
    words = re.findall(r"[A-Za-z]+", text)
    if not words:
        return False
    if " " in text.strip():
        return any(len(w) > 1 and not w.isupper() for w in words)
    w = text.strip()
    return bool(re.fullmatch(r"[A-Z][a-z]{2,}[a-z…]*[.!?…]?", w))


def compared_literals() -> set:
    """A literal also compared somewhere (`x === "Ping"`) is a value: wrapped,
    the comparison would see the translation."""
    out = set()
    for p in qml_files():
        for m in re.finditer(r'(?:[!=]==?)\s*"((?:[^"\\]|\\.)*)"|"((?:[^"\\]|\\.)*)"\s*(?:[!=]==?)|case\s+"((?:[^"\\]|\\.)*)"', p.read_text()):
            out.add(next(g for g in m.groups() if g is not None))
    return out


SHOWN = r"(?:text|title|label|hint|placeholder|placeholderText|subtitle|tip|summary|status|error|note|message|detail|Accessible\.name|Accessible\.description|ToolTip\.text)"
STR = r'"((?:[^"\\]|\\.)*)"'


def _strings(expr):
    """(start, end, text) of each double-quoted literal outside Tr.t()/Tr.n()."""
    out, i = [], 0
    while i < len(expr):
        c = expr[i]
        if c in "'`":
            j = expr.find(c, i + 1)
            i = len(expr) if j < 0 else j + 1
            continue
        if expr.startswith("//", i):
            break
        if c == '"':
            m = re.match(STR, expr[i:])
            if not m:
                break
            before = expr[:i].rstrip()
            if not re.search(r"Tr\.[tn]\($|\.arg\($|qsTr\($", before):
                out.append((i, i + m.end(), m.group(1)))
            i += m.end()
            continue
        i += 1
    return out


def _own_value(expr):
    """The property's own expression: up to the next `, name:` / `; name:` /
    `}` at its own depth (object literals keep several on one line)."""
    depth, i, q = 0, 0, ""
    while i < len(expr):
        c = expr[i]
        if q:
            if c == "\\":
                i += 2
                continue
            if c == q:
                q = ""
        elif c in "\"'`":
            q = c
        elif c in "([{":
            depth += 1
        elif c in ")]}":
            if depth == 0:
                return expr[:i]
            depth -= 1
        elif c in ",;" and depth == 0:
            return expr[:i]
        i += 1
    return expr


def shown_literals():
    """Prose in a shown value that never reaches Tr.t: as a choice
    (`c ? "A" : "B"`), a join (`"Calling " + n`) or an assignment
    (`message = "..."`). Yields (path, line_no, kind, text, line)."""
    compared = compared_literals()
    prop = re.compile(r"(?:^\s*|[{;,]\s*|property\s+\w+\s+)(" + SHOWN + r")\s*:\s*(.*)")
    assign = re.compile(r"\b(?:root\.|\w+\.)?(" + SHOWN + r")\s*=(?!=)\s*(.*)")
    # a value a person reads on an item; one in a service's state property
    # (status, error...) may be compared later, so a compared string stays
    looks = {"text", "title", "label", "hint", "placeholder", "placeholderText",
             "subtitle", "tip", "Accessible.name", "Accessible.description", "ToolTip.text"}
    for p in qml_files():
        for n, line in enumerate(p.read_text().split("\n"), 1):
            st = line.strip()
            if st.startswith("//") or "console." in st or "i18n: as is" in line:
                continue
            for rx, kind in ((prop, "prop"), (assign, "assign")):
                for m in rx.finditer(line):
                    head = line[:m.start()]
                    if head.count("'") % 2 or head.count('"') % 2:
                        continue        # inside a string (code kept in QML)
                    name, expr = m.group(1), _own_value(m.group(2))
                    for a, b, text in _strings(expr):
                        if not is_prose(text) or (text in compared and (kind == "assign" or name not in looks)):
                            continue
                        pre = expr[:a].rstrip()
                        post = expr[b:].lstrip()
                        if pre.endswith("+") or post.startswith("+"):
                            k = "join"
                        elif kind == "assign" and not pre:
                            k = "assign"
                        elif pre.endswith(("?", ":", "(", "||", "&&")) or not pre:
                            k = "choice" if pre else "plain"
                        else:
                            continue
                        yield p, n, k, text, line


def dynamic_keys():
    """Tr.t("Active: " + x): the key is built from a value, so it is never in a
    catalog (and each value goes to the machine translator). Tr.t("…%1", x)."""
    rx = re.compile(r'Tr\.t\(\s*"(?:[^"\\]|\\.)*"\s*\+')
    for p in qml_files():
        for n, line in enumerate(p.read_text().split("\n"), 1):
            if rx.search(line):
                yield p, n, "dynamic key", line.strip()[:80], line


def literals() -> int:
    """tools/i18n.py literals: shown prose that never reaches Tr.t, and keys
    built by joining (a line meant to stay English says `// i18n: as is`)."""
    rows = list(shown_literals()) + list(dynamic_keys())
    for p, n, k, text, _ in rows:
        print(f"{p.relative_to(ROOT.parent)}:{n}: {k}: {text}")
    print(f"{len(rows)} shown strings never reach Tr.t", file=sys.stderr)
    return 1 if rows else 0


def wrap() -> int:
    compared = compared_literals()
    changed = 0
    for p in qml_files():
        s = p.read_text()

        def sub(m):
            text = m.group(2)
            if not is_prose(text) or text in compared:
                return m.group(0)
            return f'{m.group(1)}Tr.t("{text}")'

        new = LITERAL.sub(sub, s)
        if new != s:
            if "qs.Common" not in new and p.parent.name != "Common":
                new = re.sub(
                    r"(^import QtQuick\n)",
                    r"\1import qs.Common\n",
                    new,
                    count=1,
                    flags=re.M,
                )
            p.write_text(new)
            changed += 1
    print(f"wrapped strings in {changed} files")
    return 0


LIT = r'"((?:[^"\\]|\\.)*)"'
PLURAL = re.compile(r"Tr\.p\(")


def plural_forms(text: str) -> list:
    """the (one, other) literals of every Tr.p(count, "one", "other", ...)
    - the count can hold commas and quotes of its own, so walk to the first
    comma at the call's own depth"""
    out = []
    for m in PLURAL.finditer(text):
        i, depth, q = m.end(), 0, ""
        while i < len(text):
            c = text[i]
            if q:
                if c == "\\":
                    i += 1
                elif c == q:
                    q = ""
            elif c in "\"'`":
                q = c
            elif c in "([{":
                depth += 1
            elif c in ")]}":
                if depth == 0:
                    break
                depth -= 1
            elif c == "," and depth == 0:
                pair = re.match(r"\s*" + LIT + r"\s*,\s*" + LIT, text[i + 1:])
                if pair:
                    out.append((pair.group(1), pair.group(2)))
                break
            i += 1
    return out


def strings() -> list:
    out = set()
    for p in qml_files():
        # the literal as QML reads it: its escapes (\" \n \\) undone, its
        # Unicode left alone (unicode_escape would re-read UTF-8 as Latin-1:
        # "·" became "Â·" and no such key ever matched)
        out.update(
            json.loads('"' + m.group(1) + '"') for m in CALL.finditer(p.read_text())
        )
    # Tr.p(count, "one", "other", ...): both forms
    for p in qml_files():
        out.update(json.loads('"' + lit + '"') for pair in plural_forms(p.read_text()) for lit in pair)
    # Tools.list labels reach Tr.t() dynamically (Tr.t(t.label)) in four
    # surfaces; the literals live in the JS catalog, not in a QML call.
    tools = ROOT / "Common/Tools.js"
    if tools.is_file():
        out.update(
            json.loads('"' + m.group(1) + '"')
            for m in re.finditer(r'\blabel:\s*"((?:[^"\\]|\\.)*)"', tools.read_text())
        )
    # CronText.js says schedules in words (Services > Scheduled): its phrases are
    # Tr.t()'d by the window from the catalog - every capitalised string in it
    cron = ROOT / "Common/CronText.js"
    if cron.is_file():
        out.update(m.group(1) for m in re.finditer(r'"([A-Z][^"\\]*)"', cron.read_text()))
    # EmergencyNumbers.js: what each number is for, Tr.t()'d by the card
    nums = ROOT / "Common/EmergencyNumbers.js"
    if nums.is_file():
        out.update(m.group(1) for m in re.finditer(r'\bwhat:\s*"([^"\\]*)"', nums.read_text()))
    # Synonyms.js: the title of each guide page a search offers, Tr.t()'d by the launcher
    said = ROOT / "Common/Synonyms.js"
    if said.is_file():
        for block in re.findall(r"read: \[(\[.*?\])\]", said.read_text()):
            out.update(row[2] for row in json.loads("[" + block + "]"))
    # Tips.js: the desktop's tip of the day, Tr.t()'d by the widget from the catalog
    tips = ROOT / "Common/Tips.js"
    if tips.is_file():
        out.update(
            json.loads('"' + m.group(1) + '"')
            for m in re.finditer(r'\btext:\s*"((?:[^"\\]|\\.)*)"', tips.read_text())
        )
    return sorted(out)


def extract() -> int:
    I18N.mkdir(exist_ok=True)
    keys = strings()
    (I18N / "template.json").write_text(
        json.dumps({k: "" for k in keys}, ensure_ascii=False, indent=1) + "\n"
    )
    print(f"{len(keys)} strings -> {I18N / 'template.json'}")
    return 0


def check() -> int:
    keys = set(strings())
    bad = 0
    for p in sorted(I18N.glob("*.json")):
        if p.name == "template.json":
            continue
        cat = json.loads(p.read_text())
        done = {k for k, v in cat.items() if v and k in keys}
        stale = sorted(k for k in cat if k not in keys)
        print(
            f"{p.stem}: {len(done)}/{len(keys)} translated, {len(keys) - len(done)} missing, {len(stale)} stale"
        )
        for k in stale[:10]:
            print(f"   stale: {k!r}")
        bad += bool(stale)
    return 1 if bad else 0


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else "check"
    sys.exit(
        {"wrap": wrap, "extract": extract, "check": check, "literals": literals}.get(
            cmd, lambda: print(__doc__) or 2
        )()
    )
