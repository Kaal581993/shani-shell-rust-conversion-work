#!/usr/bin/env python3
"""printauth - save a printer's sign-in for this person's print jobs.

    printauth.py set <queue> <user>    password on stdin; {"ok": true}

CUPS sends a queue's `auth-info` option from ~/.cups/lpoptions with every job
(measured: a job queued after it carries the credentials, one before does
not). `lpoptions -o auth-info=...` would put the password on a command line,
where every account on the machine reads it in /proc, and writes the file
world-readable; this writes that one option itself, mode 0600, whole or not
at all. auth-info is a list in the order of auth-info-required
(username,password): a comma separates the two.
"""

from __future__ import annotations

import json
import os
import sys

import atomicfile  # replace whole or not at all (bridge/atomicfile.py)


def _path() -> str:
    return os.path.join(os.path.expanduser("~"), ".cups", "lpoptions")


def _tokens(line: str) -> list[str]:
    """Split as cupsParseOptions does: spaces between, backslash escapes and
    quotes kept verbatim so an untouched option is written back as it was."""
    out, cur, quote, i = [], "", "", 0
    while i < len(line):
        c = line[i]
        if c == "\\" and i + 1 < len(line):
            cur += line[i : i + 2]
            i += 2
            continue
        if quote:
            if c == quote:
                quote = ""
            cur += c
        elif c in "'\"":
            quote = c
            cur += c
        elif c in " \t":
            if cur:
                out.append(cur)
            cur = ""
        else:
            cur += c
        i += 1
    if cur:
        out.append(cur)
    return out


def _escape(value: str) -> str:
    """As CUPS reads it back into the job's request. Measured with a backend
    that prints what it is given, one raw lpoptions line at a time: a space,
    quote or apostrophe takes one backslash; a comma (which would start a
    third value, and then nothing is sent) takes three; a backslash never
    arrives however it is written, so set_auth refuses one."""
    return "".join("\\\\\\," if c == "," else "\\" + c if c in " \t'\"" else c for c in value)


def set_auth(queue: str, user: str, password: str) -> dict:
    if not queue or not user or not password:
        return {"error": "a queue, a user name and a password are needed"}
    if any(c in queue for c in " \t\n/\\#"):
        return {"error": "not a queue name"}
    if "\n" in user or "\n" in password:
        return {"error": "a line break cannot be sent to a printer"}
    if "\\" in user or "\\" in password:
        # CUPS drops a backslash on the way to the printer: saving it would
        # mean a sign-in that fails with no word why
        return {"error": "CUPS cannot send a backslash (\\) in a printer sign-in"}
    p = _path()
    try:
        with open(p, encoding="utf-8") as fh:
            lines = fh.read().splitlines()
    except FileNotFoundError:  # only a missing file is empty
        lines = []
    value = "auth-info=" + _escape(user) + "," + _escape(password)
    found = False
    for n, line in enumerate(lines):
        t = _tokens(line)
        if len(t) >= 2 and t[0] in ("Dest", "Default") and t[1] == queue:
            t = [x for x in t if not x.startswith("auth-info=")] + [value]
            lines[n] = " ".join(t)
            found = True
    if not found:
        lines.append("Dest " + queue + " " + value)
    os.makedirs(os.path.dirname(p), mode=0o700, exist_ok=True)
    atomicfile.write_text(p, "\n".join(lines) + "\n", mode=0o600)
    return {"ok": True}


def main(argv: list[str]) -> int:
    if len(argv) == 4 and argv[1] == "set":
        # the password comes on stdin, never as an argument
        password = sys.stdin.readline().rstrip("\n")
        try:
            r = set_auth(argv[2], argv[3], password)
        except OSError as e:
            r = {"error": str(e)}
        print(json.dumps(r))
        return 0 if r.get("ok") else 1
    print((__doc__ or "").strip().split("\n\n")[1], file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
