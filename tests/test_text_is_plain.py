"""Every Text, Label and TextEdit says how to read its text.

Qt's default, AutoText, renders anything that looks like HTML - and fetches an
<img src="http://...">. A web page sets its own window title: titled
`Page <img src=...>`, the bar and the window switcher showed "Page" and asked
that server for the image (dev/shell-parts/outside-text.sh). Plain text unless
a Text asks for more; `python3 tools/plaintext.py --write` adds the line.
"""

import importlib.util
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location("plaintext", ROOT / "tools/plaintext.py")


def _tool():
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m


def test_every_text_chooses_its_format():
    tool = _tool()
    left = []
    for root in tool.ROOTS:
        for p in sorted((ROOT / root).rglob("*.qml")):
            t = p.read_text(encoding="utf-8")
            for kind, ob, _cb, has in tool.blocks(t):
                if not has:
                    left.append(f"{p.relative_to(ROOT)}:{t.count(chr(10), 0, ob) + 1}: {kind}")
    assert not left, "AutoText renders HTML (python3 tools/plaintext.py --write):\n" + "\n".join(left[:20])


def test_the_tool_finds_the_shapes_it_must():
    tool = _tool()
    src = """Item {
    Text { text: title }
    Text {
        text: name
        Text { textFormat: Text.RichText; text: "<b>x</b>" }
    }
    Label { textFormat: Text.PlainText; text: a }
    // Text { text: commented }
    TextEdit {
        text: body
    }
}"""
    got = [(k, has) for k, _o, _c, has in tool.blocks(src)]
    # the outer Text's child chooses RichText: the parent still has none of its own
    assert got == [("Text", False), ("Text", False), ("Text", True), ("Label", True), ("TextEdit", False)]


def test_the_line_goes_last_and_after_a_child_object_without_a_semicolon(tmp_path):
    tool = _tool()
    f = tmp_path / "a.qml"
    f.write_text('Item {\n    Text { text: a; MouseArea { anchors.fill: parent } }\n    Text { text: b }\n'
                 '    Text {\n        text: c\n    }\n}\n')
    tool.fix(f, True)
    # `};` is a parse error in QML (qmlformat); the line goes last so the text
    # right after `Text {` stays as it was
    assert f.read_text() == ('Item {\n    Text { text: a; MouseArea { anchors.fill: parent } textFormat: Text.PlainText }\n'
                             '    Text { text: b; textFormat: Text.PlainText }\n'
                             '    Text {\n        text: c\n        textFormat: Text.PlainText\n    }\n}\n')
