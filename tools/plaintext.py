"""tools/plaintext.py - give every Text / Label / TextEdit that does not choose a
format its own `textFormat: ...PlainText`. Prints what it would change; --write
writes. tests/test_text_is_plain.py fails while any is left."""
import re
import sys
from pathlib import Path

ROOTS = ["shani", "greeter", "setup"]
START = re.compile(r"(?<![\w.])(Text|Label|TextEdit)\s*\{")


def blocks(t):
    """(type, open_brace_index, close_brace_index, has_own_textFormat)."""
    for m in START.finditer(t):
        # skip matches inside a comment or a string on that line (rough but safe)
        line_start = t.rfind("\n", 0, m.start()) + 1
        before = t[line_start:m.start()]
        if "//" in before or before.count('"') % 2 or before.count("'") % 2:
            continue
        i = m.end()
        depth, own = 1, []
        seg_start = i
        while i < len(t) and depth:
            c = t[i]
            if c in "\"'`":
                q = c
                i += 1
                while i < len(t) and t[i] != q:
                    i += 2 if t[i] == "\\" else 1
            elif t.startswith("//", i):
                i = t.find("\n", i)
                if i < 0:
                    i = len(t)
                continue
            elif t.startswith("/*", i):
                i = t.find("*/", i) + 1
            elif c == "{":
                if depth == 1:
                    own.append(t[seg_start:i])
                depth += 1
            elif c == "}":
                depth -= 1
                if depth == 1:
                    seg_start = i + 1
                if depth == 0:
                    own.append(t[seg_start:i])
            i += 1
        own_text = "".join(own)
        yield m.group(1), m.end() - 1, i - 1, bool(re.search(r"(^|[\s;{])textFormat\s*:", own_text))


def fix(path, write):
    t = path.read_text(encoding="utf-8")
    edits = []
    for kind, ob, cb, has in blocks(t):
        if has:
            continue
        val = "TextEdit.PlainText" if kind == "TextEdit" else "Text.PlainText"
        nl = t.find("\n", ob)
        if 0 <= nl < cb:
            # multi-line: the last property, on a line of its own before the
            # closing brace, indented as the line above it (last, so the text
            # right after `Text {` - what tests and readers look for - is kept)
            line_start = t.rfind("\n", 0, cb) + 1
            prev_end = t.rfind("\n", 0, line_start - 1) + 1
            prev = t[prev_end:line_start - 1]
            ind = re.match(r"[ \t]*", prev).group(0) if prev.strip() else re.match(r"[ \t]*", t[t.rfind("\n", 0, ob) + 1:]).group(0) + "    "
            if t[line_start:cb].strip():
                # the closing brace shares a line with code: `    x: 1 }`
                j = cb
                while t[j - 1] in " \t":
                    j -= 1
                sep = "" if t[j - 1] in "{;}" else ";"
                edits.append((j, f"{sep} textFormat: {val}"))
            else:
                edits.append((line_start, f"{ind}textFormat: {val}\n"))
        else:
            # one line: `Text { text: x }` -> `Text { text: x; textFormat: ... }`
            j = cb
            while t[j - 1] in " \t":
                j -= 1
            # after a property a `;`; after a child object (`MouseArea { }`)
            # nothing - QML refuses `};` there (qmlformat: a parse error)
            sep = "" if t[j - 1] in "{;}" else ";"
            edits.append((j, f"{sep} textFormat: {val}"))
    if write and edits:
        for pos, ins in sorted(edits, reverse=True):
            t = t[:pos] + ins + t[pos:]
        path.write_text(t, encoding="utf-8")
    return len(edits)


def main(argv) -> int:
    write = "--write" in argv
    total = files = 0
    for root in ROOTS:
        for p in sorted(Path(root).rglob("*.qml")):
            n = fix(p, write)
            if n:
                total += n
                files += 1
    print(f"{'wrote' if write else 'would add'} {total} in {files} files")
    return 1 if total and not write else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
