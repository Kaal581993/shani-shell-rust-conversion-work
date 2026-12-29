"""What a stray tap cannot take back asks first (a second tap within 4 s).

These six acted on the first tap: a saved Wi-Fi network and its password, a
Bluetooth pairing, every enrolled fingerprint, a playlist, a feed, and what
the keyboard learned. Each call is now only reachable from a ConfirmButton's
onConfirmed, or (a menu row) from the second tap of an armed row.
"""

from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent

SITES = [
    ("shani/Modules/ControlCenter/SidebarDetails.qml", "netRow.modelData.forget()"),
    ("shani/Modules/ControlCenter/SidebarDetails.qml", "btRow.modelData.forget()"),
    ("shani/Modules/Settings/SettingsAccount.qml", 'page.forgetFinger("")'),
    ("shani/Modules/MediaPlayer/MusicLibraryView.qml", "PlayQueue.deletePlaylist("),
    ("shani/Modules/Feeds/FeedsWindow.qml", "Feeds.remove(Feeds.current)"),
    ("shani/Modules/Osk/Keyboard.qml", "Osk.forgetLearned()"),
]


@pytest.mark.parametrize("rel,call", SITES)
def test_the_destructive_call_needs_a_second_tap(rel, call):
    lines = (ROOT / rel).read_text().splitlines()
    hits = [i for i, l in enumerate(lines) if call in l and not l.strip().startswith("//")]
    assert hits, call
    for i in hits:
        line = lines[i]
        armed_row = any("if (!armed)" in lines[j] for j in range(max(0, i - 3), i))
        assert "onConfirmed" in line or armed_row, f"{rel}:{i + 1} acts on the first tap: {line.strip()}"


def test_sidebar_forget_names_are_translated():
    text = (ROOT / "shani/Modules/ControlCenter/SidebarDetails.qml").read_text()
    assert 'Accessible.name: "Forget "' not in text
    assert text.count('Accessible.name: Tr.t("Forget %1"') == 2
