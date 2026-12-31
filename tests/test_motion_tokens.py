"""Motion comes from Theme: one scale of durations, a curve on everything.

26 different ad-hoc durations had grown (60, 80, 90, 110, 120 ... 520 ms), and
44 animations had no easing - QML's default is Linear, the mechanical
constant speed. Now a transition takes one of Theme.dur's steps (micro 90,
small 140, medium 220, large 320, page 380, scene 600 - the scale Sinty's
toolkit names), every one-line Behavior has a curve, and a fade goes through
Theme.fade so reduce motion keeps it short instead of popping.
Loops (a spinner, a breathing pulse) keep their own lengths: 700 ms and up.
"""
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
QML = sorted((ROOT / "shani").rglob("*.qml"))

# scripted pulses whose own rhythm is the point
PULSES = {"Modules/Chronoa/ChronoaPanel.qml": {520}}


def rel(p):
    return str(p.relative_to(ROOT / "shani"))


def test_theme_has_the_scale():
    t = (ROOT / "shani/Common/Theme.qml").read_text()
    assert "dur: ({ micro: 90, small: 140, medium: 220, large: 320, page: 380, scene: 600 })" in t
    for name in ("durMicro", "durSmall", "durMedium", "durLarge", "durPage", "durScene", "function fade(", "function exit("):
        assert name in t


def test_transitions_take_a_step_of_the_scale():
    bad = []
    for p in QML:
        # an animation's duration (a Timer's interval is not motion)
        for n in re.findall(r"duration: Theme\.mot\((\d+)\)", p.read_text()):
            n = int(n)
            if 0 < n < 700 and n not in PULSES.get(rel(p), set()):
                bad.append("%s: Theme.mot(%d)" % (rel(p), n))
    assert bad == [], "use Theme.dur* (or Theme.mot(Theme.dur.x)): %s" % bad


def test_no_raw_millisecond_durations():
    bad = []
    for p in QML:
        for line in p.read_text().split("\n"):
            m = re.search(r"\bduration: (\d+)\b", line)
            if m and 0 < int(m.group(1)) < 700 and "Animation" in line:
                bad.append("%s: %s" % (rel(p), line.strip()[:90]))
    assert bad == [], bad


def test_every_one_line_behavior_has_a_curve():
    bad = []
    for p in QML:
        for m in re.finditer(r"Behavior on \w+ \{ (?:enabled: [^;{}]+; )?NumberAnimation \{ [^{}]*\} \}", p.read_text()):
            if "easing" not in m.group(0):
                bad.append("%s: %s" % (rel(p), m.group(0)[:90]))
    assert bad == [], "Linear by default - give it a curve: %s" % bad


def test_fades_go_through_theme_fade():
    bad = []
    for p in QML:
        for m in re.finditer(r"Behavior on opacity \{ (?:enabled: [^;{}]+; )?NumberAnimation \{ duration: ([^;{}]+)", p.read_text()):
            if "Theme.fade" not in m.group(1):
                bad.append("%s: %s" % (rel(p), m.group(1)))
    assert bad == [], "a fade stays (short) with reduce motion: Theme.fade(...): %s" % bad


def test_springs_are_the_shared_one():
    raw = [rel(p) for p in QML if p.name not in ("Springy.qml", "Grow.qml") and "SpringAnimation {" in p.read_text()]
    assert raw == [], "use Common/Springy (settle, bounce): %s" % raw


def test_menus_grow_out_of_what_opened_them():
    for f, card in (("Modules/WindowMenu/WindowMenu.qml", "card"), ("Modules/WindowMenu/WindowMenu.qml", "menuCard"),
                    ("Modules/Dock/Dock.qml", "menuBox"), ("Modules/Background/Wallpaper.qml", "deskMenu"),
                    ("Modules/Files/FilesPanel.qml", "menuBox"), ("Modules/Notifications/NotificationCard.qml", "contextMenu"),
                    ("Modules/Bar/Bar.qml", "appMenuCard"), ("Modules/Bar/Bar.qml", "trayCard")):
        t = (ROOT / "shani" / f).read_text()
        head = t[t.index("id: %s\n" % card):][:700]
        assert "transform: Grow {" in head and re.search(r"opacity: \w+\.shade", head), "%s in %s" % (card, f)
