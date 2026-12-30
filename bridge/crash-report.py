#!/usr/bin/env python3
"""crash-report - what a crash details window shows, from systemd-coredump's
journal entry (JSON on stdin). Nothing is sent anywhere: this only reads.

    crash-report.py [DESKTOP_ID] < entry.json
    -> {"app", "exe", "signal", "when", "package", "version", "bugtracker", "trace", "report"}

The stack trace is systemd-coredump's own (it writes one into the entry when
elfutils is installed): no debugger is run. The package and version come from
the entry's package note (COREDUMP_PACKAGE_JSON) or pacman; the place to report
it from the app's metainfo (<url type="bugtracker">).
"""
from __future__ import annotations

import json
import os
import re
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

METAINFO_DIRS = [
    os.path.join(d, sub)
    for d in (os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":")
    for sub in ("metainfo", "appdata")
]


def package_of(entry: dict) -> tuple[str, str]:
    try:
        meta = json.loads(entry.get("COREDUMP_PACKAGE_JSON") or "{}")
        if meta.get("name"):
            return meta["name"], meta.get("version", "")
    except ValueError:
        pass
    exe = entry.get("COREDUMP_EXE") or ""
    if exe.startswith("/"):
        try:
            out = subprocess.run(["pacman", "-Qo", "-q", exe], capture_output=True, text=True, timeout=5).stdout.strip()
        except (OSError, subprocess.TimeoutExpired):
            out = ""
        if out:
            name = out.split()[0]
            try:
                ver = subprocess.run(["pacman", "-Q", name], capture_output=True, text=True, timeout=5).stdout.split()
            except (OSError, subprocess.TimeoutExpired):
                ver = []
            return name, ver[1] if len(ver) > 1 else ""
    return "", ""


def bugtracker_of(desktop_id: str) -> str:
    if not desktop_id:
        return ""
    stem = desktop_id[:-8] if desktop_id.endswith(".desktop") else desktop_id
    for d in METAINFO_DIRS:
        for name in (stem + ".metainfo.xml", stem + ".appdata.xml", desktop_id + ".metainfo.xml"):
            path = os.path.join(d, name)
            if not os.path.isfile(path):
                continue
            try:
                root = ET.parse(path).getroot()
            except ET.ParseError:
                continue
            for url in root.iter("url"):
                link = (url.text or "").strip()
                if url.get("type") == "bugtracker" and link.startswith(("https://", "http://")):
                    return link
    return ""


def trace_of(entry: dict) -> str:
    msg = entry.get("MESSAGE") or ""
    if isinstance(msg, list):           # journal JSON gives bytes as a list of ints
        msg = bytes(msg).decode("utf-8", "replace")
    i = msg.find("Stack trace of thread")
    return msg[i:].strip() if i >= 0 else ""


def build(entry: dict, desktop_id: str = "") -> dict:
    exe = entry.get("COREDUMP_EXE") or ""
    app = entry.get("COREDUMP_COMM") or os.path.basename(exe)
    try:
        when = int(entry.get("COREDUMP_TIMESTAMP") or 0) / 1e6
    except ValueError:
        when = 0
    package, version = package_of(entry)
    trace = trace_of(entry)
    stamp = time.strftime("%Y-%m-%d %H:%M:%S", time.localtime(when)) if when else ""
    lines = [
        "Program: " + (exe or app),
        "Package: " + (package + " " + version).strip() if package else "Package: unknown",
        "Signal: " + (entry.get("COREDUMP_SIGNAL_NAME") or entry.get("COREDUMP_SIGNAL") or "unknown"),
        "When: " + stamp,
    ]
    report = "\n".join(lines) + ("\n\n" + trace if trace else "\n\n(no stack trace was recorded)")
    return {
        "app": app, "exe": exe, "signal": entry.get("COREDUMP_SIGNAL_NAME") or "",
        "when": when, "package": package, "version": version,
        "bugtracker": bugtracker_of(desktop_id), "trace": trace, "report": report,
    }


def main(argv: list[str]) -> int:
    try:
        entry = json.load(sys.stdin)
    except ValueError:
        print(json.dumps({"error": "no crash entry"}))
        return 1
    if not isinstance(entry, dict):
        print(json.dumps({"error": "no crash entry"}))
        return 1
    desktop_id = argv[1] if len(argv) > 1 and re.fullmatch(r"[\w.\-]+", argv[1]) else ""
    print(json.dumps(build(entry, desktop_id)))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
