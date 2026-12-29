"""Saves replace a file whole or not at all (bridge/atomicfile.py).

open(path, "w") empties the file first: on a full disk the rest never comes.
On btrfs a 27 KB note was left cut short that way. These bridges now write a
temp file and rename it over the old one, keeping its permissions.
"""

import errno
import importlib.util
import os
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
BRIDGE = ROOT / "bridge"
sys.path.insert(0, str(BRIDGE))
import atomicfile  # noqa: E402


def test_replaces_and_keeps_the_mode(tmp_path):
    f = tmp_path / "authorized_keys"
    f.write_text("old\n")
    f.chmod(0o600)
    atomicfile.write_text(f, "new\n")
    assert f.read_text() == "new\n" and (f.stat().st_mode & 0o777) == 0o600
    assert [p.name for p in tmp_path.iterdir()] == ["authorized_keys"]


def test_a_full_disk_leaves_the_old_file_whole(tmp_path, monkeypatch):
    f = tmp_path / "note.md"
    f.write_text("months of work\n")
    real_fsync = os.fsync

    def full(fd):
        raise OSError(errno.ENOSPC, "No space left on device")

    monkeypatch.setattr(atomicfile.os, "fsync", full)
    with pytest.raises(OSError):
        atomicfile.write_text(f, "months of work, and a bit more\n")
    monkeypatch.setattr(atomicfile.os, "fsync", real_fsync)
    assert f.read_text() == "months of work\n"
    assert [p.name for p in tmp_path.iterdir()] == ["note.md"]  # no temp left behind


def test_ssh_key_removal_survives_a_failed_write(tmp_path):
    """Through the real bridge: a write that fails leaves every key in place."""
    ssh = tmp_path / ".ssh"
    ssh.mkdir()
    keys = []
    for name in ("a", "b"):
        subprocess.run(["ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-C", name, "-f", str(tmp_path / name)], check=True)
        keys.append((tmp_path / (name + ".pub")).read_text())
    ak = ssh / "authorized_keys"
    ak.write_text("".join(keys))
    ak.chmod(0o600)
    blob = keys[0].split()[1]
    # a sitecustomize that makes every fsync fail, as a full disk would
    hook = tmp_path / "hook"
    hook.mkdir()
    (hook / "sitecustomize.py").write_text(
        "import errno, os\n"
        "def _full(fd):\n    raise OSError(errno.ENOSPC, 'No space left on device')\n"
        "os.fsync = _full\n")
    env = dict(os.environ, HOME=str(tmp_path), PYTHONPATH=str(hook))
    r = subprocess.run([sys.executable, str(BRIDGE / "sshkeys.py"), "remove", "--blob", blob],
                       capture_output=True, text=True, env=env)
    assert r.returncode != 0 or '"ok": true' not in r.stdout
    assert ak.read_text() == "".join(keys)
    env.pop("PYTHONPATH")
    r = subprocess.run([sys.executable, str(BRIDGE / "sshkeys.py"), "remove", "--blob", blob],
                       capture_output=True, text=True, env=env)
    assert '"ok": true' in r.stdout and ak.read_text() == keys[1]
    assert (ak.stat().st_mode & 0o777) == 0o600


IN_PLACE = ["sshkeys", "tasks", "playlist", "files", "autostart", "tidy", "containers_compose", "health"]


@pytest.mark.parametrize("name", IN_PLACE)
def test_the_bridges_save_through_atomicfile(name):
    text = (BRIDGE / (name + ".py")).read_text()
    assert "atomicfile.write_text(" in text


def test_the_shells_own_saves_rename_a_temp_file():
    for rel, marker in (("shani/Services/QuickNotes.qml", "pinnedWrite.command"),
                        ("shani/Modules/Settings/SettingsNetwork.qml", "capsWrite.command"),
                        ("shani/Services/Launch.qml", "niri-xdg-terminals.list")):
        line = next(l for l in (ROOT / rel).read_text().splitlines() if marker in l and "printf" in l)
        assert ".tmp" in line and "mv -f" in line, rel


@pytest.mark.skipif(shutil.which("node") is None, reason="needs node")
def test_tomorrow_is_the_next_calendar_day_across_a_clock_change():
    qml = (ROOT / "shani/Common/DatePicker.qml").read_text()
    fn = next(l for l in qml.splitlines() if "function tomorrow()" in l).strip()
    assert "86400000" not in qml
    js = fn.replace("function tomorrow()", "function tomorrow(t)").replace("const t = new Date(); ", "")
    # 23:30 before Berlin springs forward (2027-03-28): now + 24 h is the 29th
    script = js + "\nconst t = new Date(2027, 2, 27, 23, 30);" \
        "\nconst d = tomorrow(t), old = new Date(t.getTime() + 86400000);" \
        "\nconsole.log(d.getDate(), old.getDate());"
    out = subprocess.run(["node", "-e", script], capture_output=True, text=True,
                         env=dict(os.environ, TZ="Europe/Berlin")).stdout.split()
    assert out == ["28", "29"], out
