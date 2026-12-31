#!/usr/bin/env python3
"""kaal_shani — optional, low-latency bridge for KAAL-SHANI-Security.

Usage:
    kaal_shani.py status
    kaal_shani.py scan-skills [DIR ...]
    kaal_shani.py netguard-scan PATH
    kaal_shani.py shield {on,off,all}

Zero startup cost and graceful degradation (KC_GAP): when `kaal-shani` is not
installed, every command returns structured JSON describing the gap and exits 0
without spawning ClamAV or failing shell startup.
"""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys

DEFAULT_SKILL_DIRS = (
    "~/.claude",
    "~/.codex",
    "~/.cursor",
    "~/.config/Code/User",
)
# the daemon's unit, as the tool's own package installs it: a system unit
# (/usr/lib/systemd/system, WantedBy=multi-user.target), not a user one, so
# starting or stopping it goes through polkit
SYSTEMD_UNIT = "kaalclamav.service"


def _outcome(rc: int) -> dict:
    """kaal-shani exits 1 when a scan found alerts and 2 on bad usage: an
    alert is a finished scan, not a failure."""
    return {"ok": rc in (0, 1), "alerts": rc == 1, "exit_code": rc}


def _find_binary() -> str | None:
    override = os.environ.get("SHANI_KAAL_SHANI_BIN", "").strip()
    if override:
        return override if os.path.isfile(override) and os.access(override, os.X_OK) else None
    return shutil.which("kaal-shani")


def _socket_candidates() -> list[str]:
    paths: list[str] = []
    env_sock = os.environ.get("KAAL_SOCKET", "").strip()
    if env_sock:
        paths.append(env_sock)
    xdg = os.environ.get("XDG_RUNTIME_DIR", "").strip()
    if xdg:
        paths.append(os.path.join(xdg, "kaalclamav", "daemon.sock"))
    paths.append("/run/kaalclamav/daemon.sock")
    return paths


def _gap(note: str = "KC_GAP: kaal-shani not installed") -> dict:
    return {
        "available": False,
        "installed": False,
        "daemon_running": False,
        "binary": None,
        "gap": note,
        "shields": {
            "skill_guard": False,
            "mcp_proxy": False,
            "hwshield": False,
            "netguard": False,
        },
        "tbw_impact": None,
    }


def _parse_json_output(text: str) -> dict | list | None:
    text = text.strip()
    if not text:
        return None
    try:
        return json.loads(text)
    except ValueError:
        pass
    for line in reversed(text.splitlines()):
        line = line.strip()
        if line.startswith("{") or line.startswith("["):
            try:
                return json.loads(line)
            except ValueError:
                continue
    return None


def _run_cmd(argv: list[str], timeout: float = 15.0) -> tuple[int, str, str]:
    try:
        proc = subprocess.run(argv, capture_output=True, text=True, timeout=timeout)
        return proc.returncode, proc.stdout, proc.stderr
    except subprocess.TimeoutExpired:
        return 124, "", f"timed out after {timeout:.0f}s"
    except OSError as exc:
        return 127, "", str(exc)


def cmd_status() -> dict:
    binary = _find_binary()
    if not binary:
        return _gap()
    sock = next((p for p in _socket_candidates() if os.path.exists(p)), None)
    daemon_running = False
    ipc: dict | list | None = None
    note = ""
    if sock is not None:
        rc, out, err = _run_cmd([binary, "--ipc-status"], timeout=3.0)
        parsed = _parse_json_output(out)
        if rc == 0 and isinstance(parsed, dict):
            daemon_running = bool(parsed.get("ok", True))
            ipc = parsed
        else:
            note = (err or out).strip().splitlines()[0][:160] if (err or out).strip() else "daemon unreachable"
    else:
        note = "daemon socket not active"
    tbw = None
    if isinstance(ipc, dict):
        result = ipc.get("result")
        if isinstance(result, dict):
            tbw = result.get("tbw_consumed")
    return {
        "available": True,
        "installed": True,
        "binary": binary,
        "socket": sock,
        "daemon_running": daemon_running,
        "ipc": ipc,
        "note": note,
        "shields": {
            "skill_guard": True,
            "mcp_proxy": True,
            "hwshield": True,
            "netguard": True,
        },
        "tbw_impact": tbw,
    }


def cmd_scan_skills(args: list[str]) -> dict:
    binary = _find_binary()
    if not binary:
        return _gap()
    targets = [os.path.abspath(os.path.expanduser(a)) for a in args] if args else [
        os.path.abspath(os.path.expanduser(d))
        for d in DEFAULT_SKILL_DIRS
        if os.path.isdir(os.path.expanduser(d))
    ]
    if not targets:
        return {
            "available": True,
            "installed": True,
            "scanned": [],
            "findings": [],
            "note": "no AI agent directories found to scan",
        }
    rc, out, err = _run_cmd([binary, "--scan-skills", *targets], timeout=60.0)
    parsed = _parse_json_output(out)
    return {
        "available": True,
        "installed": True,
        **_outcome(rc),
        "targets": targets,
        "result": parsed if parsed is not None else out.strip()[:4000],
        "error": err.strip()[:1000] if err.strip() else "",
    }


def cmd_netguard_scan(args: list[str]) -> dict:
    binary = _find_binary()
    if not binary:
        return _gap()
    if len(args) != 1:
        return {"error": "usage: kaal_shani.py netguard-scan <path>"}
    target = os.path.abspath(os.path.expanduser(args[0]))
    rc, out, err = _run_cmd([binary, "--netguard-scan", target], timeout=60.0)
    parsed = _parse_json_output(out)
    return {
        "available": True,
        "installed": True,
        **_outcome(rc),
        "target": target,
        "result": parsed if parsed is not None else out.strip()[:4000],
        "error": err.strip()[:1000] if err.strip() else "",
    }


def cmd_shield(args: list[str]) -> dict:
    binary = _find_binary()
    if not binary:
        return _gap()
    action = args[0] if args else "all"
    if action == "all":
        rc, out, err = _run_cmd([binary, "--shield", "all"], timeout=15.0)
        parsed = _parse_json_output(out)
        return {
            "available": True,
            "installed": True,
            "action": "all",
            **_outcome(rc),
            "result": parsed if parsed is not None else out.strip()[:4000],
            "error": err.strip()[:1000] if err.strip() else "",
        }
    if action in ("on", "off"):
        systemctl = shutil.which("systemctl")
        if not systemctl:
            return {
                "available": True,
                "installed": True,
                "action": action,
                "ok": False,
                "gap": "KC_GAP: systemctl not available to manage the daemon",
            }
        verb = "start" if action == "on" else "stop"
        # polkit asks for the administrator's password: give it time
        rc, out, err = _run_cmd([systemctl, verb, SYSTEMD_UNIT], timeout=120.0)
        return {
            "available": True,
            "installed": True,
            "action": action,
            "ok": rc == 0,
            "exit_code": rc,
            "unit": SYSTEMD_UNIT,
            "note": (out or err).strip()[:400],
        }
    return {"error": "usage: kaal_shani.py shield {on,off,all}"}


def main(argv: list[str] | None = None) -> int:
    args = list(sys.argv[1:] if argv is None else argv)
    cmd = args[0] if args else "status"
    rest = args[1:]
    if cmd == "status":
        data = cmd_status()
    elif cmd == "scan-skills":
        data = cmd_scan_skills(rest)
    elif cmd == "netguard-scan":
        data = cmd_netguard_scan(rest)
        if "error" in data and "available" not in data:
            print(json.dumps(data))
            return 2
    elif cmd == "shield":
        data = cmd_shield(rest)
        if "error" in data and "available" not in data:
            print(json.dumps(data))
            return 2
    else:
        print(json.dumps({"error": "usage: kaal_shani.py {status|scan-skills|netguard-scan|shield}"}))
        return 2
    print(json.dumps(data))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
