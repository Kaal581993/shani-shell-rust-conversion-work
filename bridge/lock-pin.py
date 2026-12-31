#!/usr/bin/env python3
"""lock-pin — a PIN for the lock screen only, beside the account's password.

    lock-pin.py status      {"set": bool, "length": n, "left": tries}
    lock-pin.py set         the PIN on stdin; {"set": true, ...} or {"error": why}
    lock-pin.py check       the PIN on stdin; {"ok": bool, "left": tries}
    lock-pin.py reset       the password was used: all tries back
    lock-pin.py clear       no PIN any more

It opens a locked screen and nothing else: not sign-in, not sudo, not the
keyring. Kept as a salted scrypt hash, readable by its owner only. A PIN is
short, so guessing is what matters: five wrong tries and it is off until the
password is used, counted on disk before the PIN is even looked at, so that
restarting the shell gives nobody a sixth.
"""
from __future__ import annotations

import fcntl
import hashlib
import hmac
import json
import os
import sys

TRIES = 5
SHORTEST, LONGEST = 4, 12


def folder() -> str:
    base = os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state")
    return os.path.join(base, "shani-shell")


def path() -> str:
    return os.path.join(folder(), "lock-pin.json")


def digest(pin: str, salt: bytes) -> str:
    return hashlib.scrypt(pin.encode(), salt=salt, n=2 ** 15, r=8, p=1, maxmem=2 ** 26).hex()


def load() -> dict | None:
    """What is kept, or None. A file that cannot be read is no PIN, never an open door."""
    try:
        with open(path(), encoding="utf-8") as f:
            d = json.load(f)
        bytes.fromhex(d["salt"]), bytes.fromhex(d["hash"])
        return {"salt": d["salt"], "hash": d["hash"], "length": int(d["length"]), "wrong": max(0, int(d["wrong"]))}
    except (OSError, ValueError, KeyError, TypeError):
        return None


def save(d: dict) -> None:
    tmp = path() + ".new"
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(d, f)
        f.flush()
        os.fsync(f.fileno())
    os.replace(tmp, path())


def status(d: dict | None) -> dict:
    return {"set": d is not None, "length": d["length"] if d else 0, "left": max(0, TRIES - d["wrong"]) if d else 0}


def weak(pin: str) -> str:
    """Why this PIN will not do, or ''."""
    if not (pin.isascii() and pin.isdigit()):
        return "digits"
    if not SHORTEST <= len(pin) <= LONGEST:
        return "length"
    steps = {(int(b) - int(a)) for a, b in zip(pin, pin[1:])}
    return "easy" if len(steps) == 1 and steps <= {0, 1, -1} else ""       # 1111, 1234, 4321


def main(argv: list[str]) -> dict:
    what = argv[1] if len(argv) == 2 else ""
    os.makedirs(folder(), mode=0o700, exist_ok=True)
    with open(path() + ".lock", "w") as guard:
        fcntl.flock(guard, fcntl.LOCK_EX)           # two checks at once are two tries
        d = load()
        if what == "status":
            return status(d)
        if what == "clear":
            if os.path.lexists(path()):
                os.unlink(path())
            return status(None)
        if what == "reset":
            if d and d["wrong"]:
                save({**d, "wrong": 0})
            return status(load())
        if what not in ("set", "check"):
            sys.exit(__doc__)
        pin = sys.stdin.readline().rstrip("\n")
        if what == "set":
            why = weak(pin)
            if why:
                return {"error": why, **status(d)}
            salt = os.urandom(16)
            save({"salt": salt.hex(), "hash": digest(pin, salt), "length": len(pin), "wrong": 0})
            return status(load())
        if d is None or d["wrong"] >= TRIES:
            return {"ok": False, **status(d)}
        save({**d, "wrong": d["wrong"] + 1})          # spent before it is looked at
        if hmac.compare_digest(digest(pin, bytes.fromhex(d["salt"])), d["hash"]):
            save({**d, "wrong": 0})
            return {"ok": True, **status(load())}
        return {"ok": False, **status(load())}


if __name__ == "__main__":
    print(json.dumps(main(sys.argv)))
