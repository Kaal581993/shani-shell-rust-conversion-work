import json
import os
import stat
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BRIDGE = ROOT / "bridge" / "kaal_shani.py"
CLI = ROOT / "bin" / "shani"


def _make_fake_bin(tmp_path: Path) -> Path:
    bin_path = tmp_path / "kaal-shani"
    bin_path.write_text(
        "#!/usr/bin/env python3\n"
        "import json, sys\n"
        "args = sys.argv[1:]\n"
        "if args == ['--ipc-status']:\n"
        "    print(json.dumps({'ok': True, 'result': {'tbw_consumed': 0.0}}))\n"
        "elif args and args[0] == '--scan-skills':\n"
        "    print(json.dumps({'argv': args, 'findings': []}))\n"
        "elif args and args[0] == '--netguard-scan':\n"
        "    print(json.dumps({'argv': args, 'verdict': 'clean'}))\n"
        "elif args == ['--shield', 'all']:\n"
        "    print(json.dumps({'webcam': [], 'mic_capture_nodes': 0}))\n"
        "else:\n"
        "    print(json.dumps({'unexpected': args}), file=sys.stderr)\n"
        "    raise SystemExit(2)\n",
        encoding="utf-8",
    )
    bin_path.chmod(bin_path.stat().st_mode | stat.S_IEXEC)
    return bin_path


def test_missing_binary_graceful_gap(tmp_path: Path):
    env = os.environ.copy()
    env["PATH"] = str(tmp_path)  # empty dir: no kaal-shani installed
    env.pop("SHANI_KAAL_SHANI_BIN", None)
    for args in (["status"], ["scan-skills"], ["netguard-scan", "/tmp/a.bin"], ["shield", "all"]):
        r = subprocess.run([sys.executable, str(BRIDGE), *args], env=env, capture_output=True, text=True)
        assert r.returncode == 0
        d = json.loads(r.stdout)
        assert d["available"] is False
        assert d["installed"] is False
        assert "KC_GAP" in d["gap"]


def test_present_binary_and_paths_with_spaces(tmp_path: Path):
    fake = _make_fake_bin(tmp_path)
    sock = tmp_path / "daemon.sock"
    sock.write_text("", encoding="utf-8")
    skill_dir = tmp_path / "my agent skills"
    skill_dir.mkdir()
    sample = tmp_path / "my download file.bin"
    sample.write_bytes(b"safe")

    env = os.environ.copy()
    env["SHANI_KAAL_SHANI_BIN"] = str(fake)
    env["KAAL_SOCKET"] = str(sock)

    r = subprocess.run([sys.executable, str(BRIDGE), "status"], env=env, capture_output=True, text=True)
    assert r.returncode == 0
    d = json.loads(r.stdout)
    assert d["available"] is True
    assert d["daemon_running"] is True
    assert d["tbw_impact"] == 0.0

    r = subprocess.run(
        [sys.executable, str(BRIDGE), "scan-skills", str(skill_dir)],
        env=env, capture_output=True, text=True,
    )
    assert r.returncode == 0
    d = json.loads(r.stdout)
    assert d["ok"] is True
    assert d["result"]["argv"] == ["--scan-skills", str(skill_dir)]

    r = subprocess.run(
        [sys.executable, str(BRIDGE), "netguard-scan", str(sample)],
        env=env, capture_output=True, text=True,
    )
    assert r.returncode == 0
    d = json.loads(r.stdout)
    assert d["ok"] is True
    assert d["result"]["argv"] == ["--netguard-scan", str(sample)]

    r = subprocess.run(
        [sys.executable, str(BRIDGE), "shield", "all"],
        env=env, capture_output=True, text=True,
    )
    assert r.returncode == 0
    d = json.loads(r.stdout)
    assert d["ok"] is True
    assert d["result"]["webcam"] == []


def test_cli_security_subcommand_missing_binary(tmp_path: Path):
    env = os.environ.copy()
    env["PATH"] = str(tmp_path)
    env.pop("SHANI_KAAL_SHANI_BIN", None)
    r = subprocess.run([sys.executable, str(CLI), "security", "status"], env=env, capture_output=True, text=True)
    assert r.returncode == 0
    d = json.loads(r.stdout)
    assert d["available"] is False
    assert "KC_GAP" in d["gap"]
