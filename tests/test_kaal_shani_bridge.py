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


def test_alerts_are_a_finished_scan_not_a_failure(tmp_path: Path):
    # kaal-shani exits 1 when a scan found alerts (2 is bad usage): the bridge
    # reports ok with alerts, so the page shows the findings, not an error
    fake = tmp_path / "kaal-shani"
    fake.write_text(
        "#!/usr/bin/env python3\n"
        "import json, sys\n"
        "print(json.dumps({'files_scanned': 3, 'findings': [{'rule': 'secret'}]}))\n"
        "raise SystemExit(1 if sys.argv[1] == '--scan-skills' else 2)\n",
        encoding="utf-8",
    )
    fake.chmod(0o755)
    env = os.environ.copy()
    env["SHANI_KAAL_SHANI_BIN"] = str(fake)
    r = subprocess.run([sys.executable, str(BRIDGE), "scan-skills", str(tmp_path)], env=env, capture_output=True, text=True)
    d = json.loads(r.stdout)
    assert (d["ok"], d["alerts"], d["exit_code"]) == (True, True, 1)
    r = subprocess.run([sys.executable, str(BRIDGE), "netguard-scan", str(fake)], env=env, capture_output=True, text=True)
    d = json.loads(r.stdout)
    assert (d["ok"], d["alerts"], d["exit_code"]) == (False, False, 2)


def test_shield_on_off_drive_the_system_unit(tmp_path: Path):
    # the tool's package installs kaalclamav.service as a system unit: a
    # --user start would never find it
    fake = _make_fake_bin(tmp_path)
    log = tmp_path / "systemctl.log"
    ctl = tmp_path / "systemctl"
    ctl.write_text(f"#!/bin/sh\necho \"$@\" >> '{log}'\n", encoding="utf-8")
    ctl.chmod(0o755)
    env = os.environ.copy()
    env["SHANI_KAAL_SHANI_BIN"] = str(fake)
    env["PATH"] = str(tmp_path)
    for action in ("on", "off"):
        r = subprocess.run([sys.executable, str(BRIDGE), "shield", action], env=env, capture_output=True, text=True)
        assert json.loads(r.stdout)["ok"] is True
    assert log.read_text(encoding="utf-8").split("\n")[:2] == ["start kaalclamav.service", "stop kaalclamav.service"]
