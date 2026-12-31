"""Hover previews: window capture on dock hover, file peek on path hover."""

from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
peek = (ROOT / "shani/Common/HoverPeek.qml").read_text()
wp = (ROOT / "shani/Services/WindowPreview.qml").read_text()
dock = (ROOT / "shani/Modules/Dock/Dock.qml").read_text()
files = (ROOT / "shani/Modules/Files/FilesPanel.qml").read_text()


def test_window_preview_captures_the_window_itself():
    # by its toplevel identifier (niri: the window's id), never a piece of the
    # screen, which showed whatever lay on top
    assert 'grim -T "$2"' in wp and 'grim -T "$1"' in wp
    assert "grim -g" not in wp


def test_switcher_pictures_are_dropped_when_it_closes():
    sw = (ROOT / "shani/Modules/Switcher/Switcher.qml").read_text()
    assert "WindowPreview.shoot(win.list)" in sw and "WindowPreview.dropThumbs()" in sw
    assert '"rm", "-f", "--"' in wp


def test_dock_preview_uses_the_hovered_windows_output():
    # a dock on monitor B must capture a window on monitor A from A's geometry
    assert "Niri.workspaces.find" in dock
    assert "output: previewOutput()" in dock
    assert "output: Niri.focusedOutput" not in dock


def test_hover_peek_is_nonfocusing_popup():
    assert "PopupWindow" in peek
    assert "anchor.item" in peek
    assert "Timer" in peek and "interval: root.delay" in peek
    assert "HoverHandler" in peek
    assert "WindowPreview.capture" in peek
    assert "head -c 4096" in peek


def test_dock_and_files_wired():
    assert dock.count("HoverPeek") >= 1
    assert "onEntered: hoverPeek.forceActive()" in dock
    assert "onExited: hoverPeek.cancel()" in dock
    assert files.count("HoverPeek") >= 2
    assert files.count("onEntered: hoverPeek.forceActive()") >= 2


def test_launcher_already_has_selected_preview():
    q = (ROOT / "shani/Modules/Launcher/Launcher.qml").read_text()
    assert "lookPath" in q and "lookPdfImage" in q
