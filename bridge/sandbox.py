#!/usr/bin/env python3
"""sandbox - the bubblewrap command for a workspace profile (Services/WorkspaceProfiles).

    sandbox.py argv PROFILE SPACE NET -- COMMAND...   prints the JSON argv

  throwaway  everything as usual, but the home folder is an overlay whose
             writes go to a tmpfs and vanish when the app exits; Downloads is
             bound through, so a file saved there stays.
  sandboxed  the system read-only (/usr, /etc, /opt), a home folder of its own
             (~/.local/share/shani-sandbox/SPACE, kept between runs), a private
             /tmp, /proc, /dev and process view; only the Wayland and PipeWire
             sockets of the runtime directory; the network when NET is "on".

The command is run by launch-app.py; this file only builds the argv, so the
tests can read it. SHANI_BWRAP overrides the bwrap binary.
"""
from __future__ import annotations

import json
import os
import re
import sys

BWRAP = os.environ.get("SHANI_BWRAP", "bwrap")


def _home() -> str:
    return os.environ.get("HOME") or os.path.expanduser("~")


def downloads(home: str) -> str:
    """The Downloads folder, as xdg-user-dirs names it."""
    try:
        with open(os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.join(home, ".config"), "user-dirs.dirs"), encoding="utf-8") as f:
            for line in f:
                m = re.match(r'XDG_DOWNLOAD_DIR="(.*)"', line.strip())
                if m:
                    return m.group(1).replace("$HOME", home)
    except OSError:
        pass
    return os.path.join(home, "Downloads")


def argv(profile: str, space: str, net: bool, command: list[str]) -> list[str]:
    if not command:
        raise ValueError("no command")
    home = _home()
    if profile == "throwaway":
        out = [BWRAP, "--dev-bind", "/", "/", "--overlay-src", home, "--tmp-overlay", home]
        dl = downloads(home)
        if os.path.isdir(dl):
            out += ["--bind", dl, dl]
        return out + ["--die-with-parent", "--"] + command
    if profile != "sandboxed":
        raise ValueError("no such profile: %s" % profile)
    if not re.fullmatch(r"[A-Za-z0-9._-]{1,64}", space or "") or space in (".", ".."):
        raise ValueError("bad space name")
    rt = os.environ.get("XDG_RUNTIME_DIR", "/run/user/%d" % os.getuid())
    own = os.path.join(home, ".local/share/shani-sandbox", space)
    os.makedirs(own, exist_ok=True)
    out = [BWRAP, "--ro-bind", "/usr", "/usr", "--ro-bind", "/etc", "/etc"]
    for link in ("bin", "sbin", "lib", "lib64"):
        out += ["--symlink", "usr/" + link, "/" + link]
    if os.path.isdir("/opt"):
        out += ["--ro-bind", "/opt", "/opt"]
    out += ["--proc", "/proc", "--dev", "/dev", "--tmpfs", "/tmp", "--tmpfs", "/run",
            "--dir", rt, "--bind", own, home, "--setenv", "HOME", home]
    for sock in (os.environ.get("WAYLAND_DISPLAY", "wayland-0"), "pipewire-0"):
        path = sock if sock.startswith("/") else os.path.join(rt, sock)
        if os.path.exists(path):
            out += ["--bind", path, path]
    if os.path.isdir("/dev/dri"):
        out += ["--dev-bind", "/dev/dri", "/dev/dri"]
    if os.path.isdir("/sys"):
        out += ["--ro-bind", "/sys/dev", "/sys/dev", "--ro-bind", "/sys/devices", "/sys/devices"]
    out += ["--unshare-all"] + (["--share-net", "--ro-bind-try", "/run/systemd/resolve", "/run/systemd/resolve"] if net else [])
    out += ["--unsetenv", "DBUS_SESSION_BUS_ADDRESS", "--die-with-parent", "--new-session", "--"]
    return out + command


def main(args: list[str]) -> int:
    if len(args) < 6 or args[1] != "argv" or args[5] != "--":
        print(__doc__, file=sys.stderr)
        return 2
    try:
        print(json.dumps(argv(args[2], args[3], args[4] == "on", args[6:])))
    except ValueError as e:
        print(json.dumps({"error": str(e)}))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
