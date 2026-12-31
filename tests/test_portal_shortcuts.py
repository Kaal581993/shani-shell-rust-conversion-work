"""Apps' global shortcuts: the keys an app suggests, and what is remembered."""

import importlib.util
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location(
    "portal_shortcuts", ROOT / "bridge/portal_shortcuts.py"
)
ps = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ps)


@pytest.mark.parametrize(
    "asked, key",
    [
        ("CTRL+SHIFT+a", "Ctrl+Shift+A"),
        ("SHIFT+LOGO+F9", "Super+Shift+F9"),
        ("F13", "F13"),
        ("Mod+Alt+Page_Up", "Super+Alt+Page_Up"),
        ("XF86AudioMicMute", "XF86AudioMicMute"),
        # these would take a key away from typing everywhere, or are no key at all
        ("a", ""),
        ("SHIFT+a", ""),
        ("space", ""),
        ("CTRL+", ""),
        ("CTRL+ALT", ""),
        ("HYPER+a", ""),
        ('CTRL+a"; spawn "x', ""),
        ("", ""),
        (None, ""),
    ],
)
def test_the_keys_an_app_suggests(asked, key):
    assert ps.key_for_niri(asked) == key


def test_what_was_allowed_is_kept_per_app(tmp_path):
    store = ps.Store(tmp_path / "sub" / "app-shortcuts.json")
    assert store.app("org.example.Talk") == {}
    store.keep("org.example.Talk", {"talk": {"description": "Talk", "key": "Ctrl+F9"}})
    store.keep("org.example.Talk", {"mute": {"description": "Mute", "key": ""}})
    store.keep("", {"x": {"description": "nobody's", "key": "Ctrl+F1"}})
    assert set(store.app("org.example.Talk")) == {"talk", "mute"}
    assert list(store.read()) == ["org.example.Talk"]
    assert [p.name for p in store.path.parent.iterdir()] == ["app-shortcuts.json"]


def test_a_broken_file_is_no_grant(tmp_path):
    p = tmp_path / "a.json"
    for text in ("{", "[]", '{"a": 3}', '{"a": {"b": 1}}'):
        p.write_text(text)
        assert ps.Store(p).app("a") == {}


def test_only_shortcuts_with_a_key_are_told_to_the_app():
    told = ps.Shortcuts.described(
        {
            "talk": {"description": "Talk", "key": "Ctrl+Page_Up"},
            "mute": {"description": "Mute", "key": ""},
        }
    )
    assert [sid for sid, _ in told] == ["talk"]
    assert told[0][1]["trigger_description"].unpack() == "Ctrl + Page Up"
