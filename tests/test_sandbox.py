"""bridge/sandbox.py: the bubblewrap command for a workspace profile. Run for
real where bwrap works (user namespaces): a throwaway workspace's changes to
home vanish, Downloads stays; a sandboxed one sees its own home, not yours,
and the network only when allowed."""
import json
import os
import pathlib
import shutil
import subprocess
import sys

import pytest

BRIDGE = pathlib.Path(__file__).resolve().parents[1] / "bridge"
sys.path.insert(0, str(BRIDGE))
import sandbox  # noqa: E402


def bwrap_works():
    if not shutil.which("bwrap"):
        return False
    return subprocess.run(["bwrap", "--dev-bind", "/", "/", "true"], capture_output=True, timeout=10).returncode == 0


real = pytest.mark.skipif(not bwrap_works(), reason="bwrap cannot make namespaces here")


@pytest.fixture
def home(tmp_path, monkeypatch):
    h = tmp_path / "home"
    (h / "Downloads").mkdir(parents=True)
    (h / "secret.txt").write_text("mine")
    monkeypatch.setenv("HOME", str(h))
    monkeypatch.setenv("XDG_CONFIG_HOME", str(h / ".config"))
    return h


def test_refuses_what_it_does_not_know(home):
    with pytest.raises(ValueError):
        sandbox.argv("open-house", "x", True, ["true"])
    for bad in ("", "..", "a/b", "x" * 65):
        with pytest.raises(ValueError):
            sandbox.argv("sandboxed", bad, True, ["true"])
    with pytest.raises(ValueError):
        sandbox.argv("throwaway", "x", True, [])


def test_network_is_shared_only_when_allowed(home):
    on = sandbox.argv("sandboxed", "w", True, ["true"])
    off = sandbox.argv("sandboxed", "w", False, ["true"])
    assert "--unshare-all" in on and "--share-net" in on and "--share-net" not in off


@real
def test_throwaway_forgets_home_but_keeps_downloads(home):
    cmd = ["sh", "-c", f"echo x > {home}/new; echo y > {home}/Downloads/kept; rm {home}/secret.txt; cat {home}/new"]
    r = subprocess.run(sandbox.argv("throwaway", "w", True, cmd), capture_output=True, text=True, timeout=30)
    assert r.returncode == 0 and r.stdout.strip() == "x", r.stderr
    assert not (home / "new").exists() and (home / "secret.txt").read_text() == "mine"
    assert (home / "Downloads/kept").read_text().strip() == "y"


@real
def test_sandboxed_has_its_own_home_and_no_network_when_off(home):
    cmd = ["sh", "-c", "ls -A \"$HOME\"; echo note > \"$HOME/n\"; cat " + str(home) + "/secret.txt 2>/dev/null || echo cannot-read; "
           "python3 -c \"import socket; s=socket.socket(); s.settimeout(3); s.connect(('1.1.1.1', 53))\" 2>/dev/null && echo online || echo offline"]
    r = subprocess.run(sandbox.argv("sandboxed", "w1", False, cmd), capture_output=True, text=True, timeout=30)
    assert r.returncode == 0, r.stderr
    assert r.stdout.split() == ["cannot-read", "offline"]
    assert (home / ".local/share/shani-sandbox/w1/n").read_text().strip() == "note" and not (home / "n").exists()


def test_cli_prints_the_argv(home):
    out = subprocess.run([sys.executable, str(BRIDGE / "sandbox.py"), "argv", "throwaway", "w", "on", "--", "true"],
                         capture_output=True, text=True, timeout=30, env=dict(os.environ))
    a = json.loads(out.stdout)
    assert a[0].endswith("bwrap") and a[-1] == "true" and "--tmp-overlay" in a
