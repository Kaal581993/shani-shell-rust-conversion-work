"""Colours come from Theme: a raw "#rrggbb" or Qt.rgba(numbers) in a module
is a colour the light/dark styles and the accent never reach.

What is left is listed with its reason - white type over a video or photo
(right on any theme), colours a person picks from (pens, folder tints,
controller lights), a map's own blue, the layout switcher's miniature of a
screen. A file may lose raw colours, never gain them; a new module has none.
The code-highlighting palette lived twice (editor, Quick Look) and is
Theme.syntax now; the detail sheets' dims are Theme.scrim.
"""
import re
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RAW = re.compile(r'"#[0-9a-fA-F]{6,8}"|Qt\.rgba\(\s*[0-9.]')

# file -> the most raw colours it may keep, and why
KEPT = {
    "Annotate/Annotate.qml": (5, "pen colours to pick from"),
    "Background/DesktopIcons.qml": (1, "label shadow over any wallpaper"),
    "Captions/CaptionBar.qml": (1, "captions' black band, as on TV"),
    "Games/SolitaireTable.qml": (4, "a playing card's white face and red and black suits, in any theme"),
    "DiskUsage/DiskUsagePanel.qml": (2, "labels over the coloured treemap"),
    "Files/FilesPanel.qml": (5, "folder tints to pick from"),
    "Island/Island.qml": (2, "the glass highlight"),
    "LayoutSwitcher/LayoutSwitcher.qml": (13, "a miniature screen; its own dim"),
    "Maps/MapsPanel.qml": (4, "the map's location blue and route stroke"),
    "MediaPlayer/MediaPlayerWindow.qml": (7, "type and controls over video"),
    "MediaPlayer/MusicLibraryView.qml": (1, "shade over album art"),
    "Paint/PaintWindow.qml": (2, "paint colours"),
    "Passwords/PasswordsWindow.qml": (1, "the locked cover hides the secrets"),
    "PdfReader/PdfReader.qml": (6, "pen colours to pick from"),
    "Photos/PhotosWindow.qml": (5, "the photo viewer's black and grey, the rating star"),
    "Ruler/RulerPanel.qml": (11, "readable over any screen it measures"),
    "ScreenSaver/Cover.qml": (3, "over the wallpaper, any theme"),
    "Settings/SettingsControllers.qml": (9, "controller light colours to pick from"),
    "TextEditor/TextEditorPanel.qml": (1, "the find highlight"),
    "Tour/Tour.qml": (1, "the tour's stronger dim"),
    "Viewer/Viewer.qml": (4, "the image viewer's black"),
    "Whiteboard/Whiteboard.qml": (8, "ink colours to pick from"),
}


def counts():
    c = Counter()
    for p in sorted((ROOT / "shani/Modules").rglob("*.qml")):
        for line in p.read_text(encoding="utf-8").split("\n"):
            if not line.strip().startswith("//"):
                c[str(p.relative_to(ROOT / "shani/Modules"))] += len(RAW.findall(line))
    return {k: v for k, v in c.items() if v}


def test_no_module_gains_a_raw_colour():
    over = {f: (n, KEPT.get(f, (0, ""))[0]) for f, n in counts().items() if n > KEPT.get(f, (0, ""))[0]}
    assert over == {}, "take the colour from Theme (or list it in KEPT with its reason): %s" % over


def test_the_syntax_palette_lives_once():
    for f in ("TextEditor/TextEditorPanel.qml", "QuickLook/QuickLookSheet.qml"):
        assert "readonly property var tints: Theme.syntax" in (ROOT / "shani/Modules" / f).read_text()
    assert "readonly property var syntax: dark" in (ROOT / "shani/Common/Theme.qml").read_text()
