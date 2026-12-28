"""bridge/screen_share.py: what wayvnc is started with (Settings > Sharing >
Share this screen). Real ssh-keygen, real files in a temporary home."""
import importlib.util
import json
import pathlib
import shutil
import stat

import pytest

BRIDGE = pathlib.Path(__file__).resolve().parents[1] / "bridge" / "screen_share.py"


@pytest.fixture
def ss(tmp_path, monkeypatch):
    if not shutil.which("ssh-keygen"):
        pytest.skip("ssh-keygen (OpenSSH) is not installed")
    monkeypatch.setenv("XDG_CONFIG_HOME", str(tmp_path))
    monkeypatch.setenv("USER", "asha")
    spec = importlib.util.spec_from_file_location("screen_share", BRIDGE)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def _mode(p):
    return stat.S_IMODE(p.stat().st_mode)


def test_local_share_is_private_and_needs_a_password(ss, tmp_path):
    out = ss.prepare("local", 5900, False)
    d = tmp_path / "shani-shell" / "screen-share"
    cfg = (d / "config").read_text().splitlines()
    assert "address=127.0.0.1" in cfg and "enable_auth=true" in cfg
    assert "relax_encryption=false" in cfg and "username=asha" in cfg
    assert f"password={out['password']}" in cfg and len(out["password"]) == 12
    assert f"rsa_private_key_file={d / 'rsa_key.pem'}" in cfg
    assert "BEGIN RSA PRIVATE KEY" in (d / "rsa_key.pem").read_text()
    assert _mode(d) == 0o700
    for f in ("config", "rsa_key.pem", "password"):
        assert _mode(d / f) == 0o600, f
    assert not (d / "rsa_key.pem.pub").exists()


def test_the_password_stays_until_a_new_one_is_asked_for(ss, tmp_path):
    first = ss.prepare("local", 5900, False)["password"]
    key = (tmp_path / "shani-shell" / "screen-share" / "rsa_key.pem").read_text()
    assert ss.prepare("lan", 5900, False)["password"] == first
    fresh = ss.prepare("lan", 5900, True)
    assert fresh["password"] != first and fresh["address"] == "0.0.0.0"
    # the key is kept: a viewer that trusted it once is not asked again
    assert (tmp_path / "shani-shell" / "screen-share" / "rsa_key.pem").read_text() == key


def test_the_command_line_answers_json_and_refuses_a_low_port(ss, capsys):
    assert ss.main(["screen_share.py", "prepare", "--scope", "local", "--port", "80"]) == 1
    assert json.loads(capsys.readouterr().out)["ok"] is False
    assert ss.main(["screen_share.py", "prepare", "--port", "5901"]) == 0
    r = json.loads(capsys.readouterr().out)
    assert r["ok"] and r["port"] == 5901 and r["address"] == "127.0.0.1"
