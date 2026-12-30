"""Every QML object that tells a screen reader it is a button also says what
pressing it does (Accessible.onPressAction). Without it Orca reads "button"
and its press does nothing: Minesweeper's cells and Solitaire's cards, the
PDF reader's page buttons and the calendar's days were all like that.
Each object is found by matching braces; only its own lines count, not a child's."""
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parents[1]
ROLE = re.compile(r"\bAccessible\.role:\s*Accessible\.Button\b")


def strip(text):
    """Comments and strings blanked out (same length), so braces in them do not count."""
    out, i, n = [], 0, len(text)
    while i < n:
        c = text[i]
        if text.startswith("//", i):
            j = text.find("\n", i); j = n if j < 0 else j
            out.append(" " * (j - i)); i = j
        elif text.startswith("/*", i):
            j = text.find("*/", i + 2); j = n if j < 0 else j + 2
            out.append(re.sub(r"[^\n]", " ", text[i:j])); i = j
        elif c in "\"'`":
            j = i + 1
            while j < n and text[j] != c:
                j += 2 if text[j] == "\\" else 1
            out.append(c + re.sub(r"[^\n]", " ", text[i + 1:j]) + c); i = j + 1
        else:
            out.append(c); i += 1
    return "".join(out)


def own_text(s, start, end):
    """The text of the object between braces start..end, its children's bodies removed."""
    parts, depth, last = [], 0, start + 1
    for k in range(start + 1, end):
        if s[k] == "{":
            if depth == 0:
                parts.append(s[last:k])
            depth += 1
        elif s[k] == "}":
            depth -= 1
            if depth == 0:
                last = k + 1
    parts.append(s[last:end])
    return "".join(parts)


def missing(path):
    s = strip(path.read_text())
    stack, bad = [], []
    for k, c in enumerate(s):
        if c == "{":
            stack.append(k)
        elif c == "}" and stack:
            a = stack.pop()
            own = own_text(s, a, k)
            if ROLE.search(own) and "Accessible.onPressAction" not in own:
                bad.append("%s:%d" % (path.relative_to(ROOT), s.count("\n", 0, a) + 1))
    return bad


def test_every_accessible_button_can_be_pressed():
    bad = [b for d in ("shani", "greeter", "setup") for f in sorted((ROOT / d).rglob("*.qml")) for b in missing(f)]
    assert not bad, "a screen reader's press does nothing on:\n  " + "\n  ".join(bad)


def test_the_check_sees_a_child_apart():
    import tempfile
    with tempfile.TemporaryDirectory() as t:
        f = pathlib.Path(t) / "x.qml"
        f.write_text('Item {\n Rectangle {\n  Accessible.role: Accessible.Button  // "{"\n  MouseArea { Accessible.onPressAction: x() }\n }\n}\n')
        global ROOT
        old, ROOT = ROOT, pathlib.Path(t)
        try:
            assert missing(f) == ["x.qml:2"]
            f.write_text('Rectangle {\n Accessible.role: Accessible.Button\n Accessible.onPressAction: x()\n MouseArea {}\n}\n')
            assert missing(f) == []
        finally:
            ROOT = old
