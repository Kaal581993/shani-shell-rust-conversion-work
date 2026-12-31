"""A phone's screen belongs to the app: no gap, no doubled margin, no button
running past its card (docs/FORM-FACTORS.md). The live side is
dev/shell-parts/apps-phone.sh, which measures every app's window."""

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1] / "shani"


def read(path):
    return (ROOT / path).read_text(encoding="utf-8")


def test_apps_open_to_the_edges_on_a_phone():
    rule = read("Services/WindowRules.qml")
    rule = rule[rule.index("readonly property string phoneRule"):]
    assert "open-maximized-to-edges true" in rule[: rule.index("readonly property string kdl")]


def test_detection_is_given_the_panels_own_mode():
    src = read("Services/FormFactor.qml")
    assert "native: m ? [Number(m[1]), Number(m[2])] : null, scale: o.scale" in src
    assert src.count("root.facts(o)") == 2


def test_header_buttons_wrap_in_every_card_and_page():
    for name in ("Common/Card.qml", "Common/AppPage.qml"):
        assert re.search(r"ActionGrid \{\s*id: actionRow\s*room: \w+\.compact \? ", read(name)), name


def test_an_apps_outer_margin_shrinks_on_a_phone():
    assert 'function edge(n) { return formFactor === "phone" ? Math.min(n, px(8)) : n; }' in read("Common/Theme.qml")
    # a window's first container, filling it, with a fixed margin of its own
    # over 8 takes that from a phone twice (the window has one already)
    loose = []
    for path in sorted((ROOT / "Modules").rglob("*.qml")):
        text = path.read_text(encoding="utf-8")
        if not re.search(r"^AppWindow \{", text, re.M):
            continue
        for m in re.finditer(r"^    \w+ \{\n(?:        .*\n){0,4}?        anchors\.fill: parent\n        anchors\.margins: (.*)$", text, re.M):
            n = re.fullmatch(r"Theme\.(px|space)\((\d+)\)", m.group(1).strip())
            if n and int(n.group(2)) * (4 if n.group(1) == "space" else 1) > 8:
                loose.append(f"{path.relative_to(ROOT)}: {m.group(1)}")
    assert loose == []


def test_an_empty_state_takes_the_room_it_is_given():
    src = read("Common/EmptyState.qml")
    # spacers above and below: a layout is never taller than its children can be
    assert src.count("Item { visible: root.Layout.fillHeight; Layout.fillHeight: true }") == 2
    assert src.count("Layout.preferredWidth: root.fitted(implicitWidth)") == 2


def test_a_page_too_tall_for_a_phone_on_its_side_scrolls():
    app = (ROOT / "Common/AppWindow.qml").read_text()
    assert "contentHeight: win.low ? Math.max(height, win.lowHeight) : height" in app
    for name in ("Contacts/ContactsWindow", "Fonts/FontsPanel", "Mail/MailWindow", "Files/FilesPanel", "Games/GamesWindow"):
        assert re.search(r"^    lowHeight: Theme\.px\(", (ROOT / f"Modules/{name}.qml").read_text(), re.M), name
