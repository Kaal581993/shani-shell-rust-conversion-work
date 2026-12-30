"""bridge/shell-run.py: when the shell starts in Safe Mode, and when it stops.

Run for real against a temporary state directory (time passed in, no sleeps).
"""
import importlib.util
import os
import pathlib

import pytest

ROOT = pathlib.Path(__file__).resolve().parents[1]


@pytest.fixture
def run(tmp_path, monkeypatch):
    spec = importlib.util.spec_from_file_location("shell_run", ROOT / "bridge/shell-run.py")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    shell = tmp_path / "shell"
    shell.mkdir()
    (shell / "shell.qml").write_text("// v1")
    os.utime(shell / "shell.qml", (1000, 1000))
    monkeypatch.setenv("XDG_STATE_HOME", str(tmp_path / "state"))
    monkeypatch.setenv("SHANI_SHELL_DIR", str(shell))
    mod._shell = shell
    return mod


def test_a_clean_stop_is_not_a_crash(run):
    for t in (1, 2, 3, 4):
        run.stopped("success", 1000 + t)
    assert not run.safe_mode(1010)


def test_three_crashes_in_five_minutes_mean_safe_mode(run):
    run.stopped("exit-code", 1000)
    run.stopped("signal", 1010)
    assert not run.safe_mode(1020)            # two: try again normally
    run.stopped("core-dump", 1030)
    assert run.safe_mode(1040)
    # and it stays, even with no new crash
    assert run.safe_mode(5000)


def test_old_crashes_do_not_count(run):
    run.stopped("signal", 1000)
    run.stopped("signal", 1100)
    run.stopped("signal", 1400)               # the first is 400 s old by now
    assert not run.safe_mode(1401)


def test_restart_normally_clears_it(run):
    for t in (0, 1, 2):
        run.stopped("signal", 1000 + t)
    assert run.safe_mode(1003)
    run.normal()
    assert not run.safe_mode(1004)


def test_an_update_ends_safe_mode(run):
    for t in (0, 1, 2):
        run.stopped("signal", 1000 + t)
    assert run.safe_mode(1003)
    os.utime(run._shell / "shell.qml", (2000, 2000))   # a new shell installed
    assert not run.safe_mode(1004)


def test_the_unit_runs_it():
    unit = (ROOT / "data/systemd/shani-shell.service").read_text()
    assert "shell-run.py run" in unit and "ExecStopPost=" in unit and "shell-run.py stopped" in unit
    assert "StartLimitBurst=" in unit
