import importlib.util
import json
import subprocess
import sys
from pathlib import Path

PATH = Path(__file__).parent.parent / "bridge" / "appfilter.py"
spec = importlib.util.spec_from_file_location("appfilter", PATH)
af = importlib.util.module_from_spec(spec)
spec.loader.exec_module(af)


class App:
    def __init__(self, i): self.i = i
    def get_id(self): return self.i


class Filter:
    def __init__(self, blocked): self.blocked = blocked
    def is_appinfo_allowed(self, a): return a.get_id() not in self.blocked


def test_blocked_ids_are_desktop_ids_without_suffix():
    apps = [App("foot.desktop"), App("foot-server.desktop"), App("org.gnome.Nautilus.desktop")]
    assert af.blocked_ids(Filter({"foot.desktop", "foot-server.desktop"}), apps) == ["foot", "foot-server"]


def test_without_malcontent_says_so():
    # the dev machine has no Malcontent typelib (or no system bus): never blocks anything
    out = subprocess.run([sys.executable, str(PATH)], capture_output=True, text=True, timeout=20).stdout
    d = json.loads(out.splitlines()[0])
    assert d["blocked"] == [] and "available" in d


# ---- what Settings lists and stores ------------------------------------------------


class Entry(App):
    def __init__(self, i, exe, cmd="", flatpak=None, show=True):
        super().__init__(i)
        self.exe, self.cmd, self.flatpak, self.show = exe, cmd or exe, flatpak, show

    def get_commandline(self): return self.cmd
    def get_executable(self): return self.exe
    def get_string(self, _key): return self.flatpak
    def get_display_name(self): return self.i.split(".")[-2].title()
    def get_icon(self): return None
    def should_show(self): return self.show


ENTRIES = [
    Entry("writer.desktop", "libreoffice", "libreoffice --writer"),
    Entry("calc.desktop", "libreoffice", "libreoffice --calc"),
    Entry("dev.shani.Files.desktop", "shani", "shani app files"),
    Entry("org.x.Game.desktop", "/usr/bin/flatpak", "/usr/bin/flatpak run --branch=beta --arch=aarch64 org.x.Game", "org.x.Game"),
    Entry("hidden.desktop", "foot", show=False),
    Entry("gone.desktop", "gone"),
]


def rows():
    return af.listed(ENTRIES, lambda p: None if p == "gone" else "/usr/bin/" + p)


def test_only_apps_that_can_be_blocked_alone_or_with_their_twins_are_listed():
    got = {r["id"]: r for r in rows()}
    assert set(got) == {"writer", "calc", "org.x.Game"}
    assert got["org.x.Game"]["key"] == "app/org.x.Game/aarch64/beta"
    assert got["writer"]["with"] == ["Calc"] and got["org.x.Game"]["with"] == []


def test_what_the_list_does_not_name_is_kept():
    old = ["/usr/bin/removed-app", "/usr/bin/libreoffice", "x-scheme-handler/http"]
    assert af.new_blocklist(old, rows(), {"org.x.Game"}) == [
        "/usr/bin/removed-app", "app/org.x.Game/aarch64/beta", "x-scheme-handler/http"]
