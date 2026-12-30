#!/usr/bin/env python3
"""Starts the shell, and starts it in Safe Mode after it keeps crashing.

shani-shell.service runs it:
    ExecStart     shell-run.py run       (execs qs -c shani)
    ExecStopPost  shell-run.py stopped   (systemd's $SERVICE_RESULT says how it ended)

Three crashes within five minutes and the next start is Safe Mode
(SHANI_SAFE_MODE=1: no effects, no desktop widgets, Qt's software renderer -
the parts a broken driver or a bad widget takes down). It stays Safe Mode
until the person picks "Restart normally" in Settings (shell-run.py normal)
or the shell is updated (an update may be the fix). systemd's restart and
start limit do the rest; nothing here runs while the shell does.
"""
from __future__ import annotations

import json
import os
import sys
import time

WINDOW = 300          # seconds a crash counts for
CRASHES = 3           # crashes in that window that mean Safe Mode


def _state_dir() -> str:
    base = os.environ.get("XDG_STATE_HOME") or os.path.join(os.path.expanduser("~"), ".local/state")
    return os.path.join(base, "shani-shell")


def _path(name: str) -> str:
    return os.path.join(_state_dir(), name)


def _build() -> str:
    """Which shell this is: the installed shell.qml's mtime changes with an update."""
    shell = os.path.join(os.environ.get("SHANI_SHELL_DIR") or "/etc/xdg/quickshell/shani", "shell.qml")
    try:
        return str(int(os.stat(shell).st_mtime))
    except OSError:
        return ""


def _read(name: str, default):
    try:
        with open(_path(name)) as f:
            return json.load(f)
    except (OSError, ValueError):
        return default


def _write(name: str, value) -> None:
    os.makedirs(_state_dir(), exist_ok=True)
    tmp = _path(name) + ".tmp"
    with open(tmp, "w") as f:
        json.dump(value, f)
    os.replace(tmp, _path(name))


def recent_crashes(now: float) -> list[float]:
    got = _read("crashes.json", [])
    return [t for t in got if isinstance(t, (int, float)) and now - t < WINDOW]


def safe_mode(now: float) -> bool:
    """Decide (and remember) whether this start is Safe Mode."""
    build = _build()
    marker = _read("safe-mode.json", None)
    if isinstance(marker, dict):
        if marker.get("build") == build:
            return True
        # updated since: try the new shell normally
        try:
            os.remove(_path("safe-mode.json"))
        except OSError:
            pass
    if len(recent_crashes(now)) >= CRASHES:
        _write("safe-mode.json", {"build": build, "since": now})
        _write("crashes.json", [])
        return True
    return False


def stopped(result: str, now: float) -> None:
    # "success" is a clean exit or a stop asked for; anything else is a crash
    if result and result != "success":
        _write("crashes.json", recent_crashes(now) + [now])


def normal() -> None:
    for name in ("safe-mode.json", "crashes.json"):
        try:
            os.remove(_path(name))
        except OSError:
            pass


def main(argv: list[str]) -> int:
    cmd = argv[1] if len(argv) > 1 else "run"
    now = time.time()
    if cmd == "stopped":
        stopped(os.environ.get("SERVICE_RESULT", ""), now)
        return 0
    if cmd == "normal":
        normal()
        return 0
    if cmd == "status":
        print(json.dumps({"safeMode": isinstance(_read("safe-mode.json", None), dict),
                          "crashes": len(recent_crashes(now))}))
        return 0
    if cmd == "decide":                    # the tests: what would the next start be
        print("safe" if safe_mode(now) else "normal")
        return 0
    if cmd != "run":
        print("usage: shell-run.py run|stopped|normal|status", file=sys.stderr)
        return 2
    env = dict(os.environ)
    if safe_mode(now):
        env["SHANI_SAFE_MODE"] = "1"
        env["QT_QUICK_BACKEND"] = "software"
    else:
        env.pop("SHANI_SAFE_MODE", None)
    qs = os.environ.get("SHANI_QS") or "/usr/bin/qs"
    os.execve(qs, [qs, "-c", "shani"], env)


if __name__ == "__main__":
    sys.exit(main(sys.argv))
