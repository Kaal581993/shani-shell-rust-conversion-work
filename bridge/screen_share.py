#!/usr/bin/env python3
"""Share this screen (Settings > Sharing): what wayvnc needs, made once.

    screen_share.py prepare --scope local|lan [--port 5900] [--new-password]

prints one JSON object: {config, username, password, address, port}. The
folder is $XDG_CONFIG_HOME/shani-shell/screen-share (mode 700): an RSA key for
RSA-AES (the password never crosses the network in the clear, with no
certificate to make or trust), a generated password, and wayvnc's config,
all readable by this account only. Services/ScreenShare.qml runs
`wayvnc --config <config>` with it.

`local` listens on 127.0.0.1 only: reached through an SSH tunnel
(`ssh -L 5900:localhost:5900 you@this-computer`).
`lan` listens on every address; the firewall port is the service's to open.
"""
import argparse
import json
import os
import secrets
import string
import subprocess
import sys
from pathlib import Path

ALPHABET = string.ascii_letters + string.digits
PASSWORD_LENGTH = 12


def folder() -> Path:
    base = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config")
    return base / "shani-shell" / "screen-share"


def _write_private(path: Path, text: str) -> None:
    tmp = path.with_name("." + path.name + ".tmp")
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as f:
        f.write(text)
    os.replace(tmp, path)


def prepare(scope: str, port: int, new_password: bool) -> dict:
    d = folder()
    d.mkdir(parents=True, exist_ok=True)
    os.chmod(d, 0o700)
    key = d / "rsa_key.pem"
    if not key.exists():
        # wayvnc's RSA-AES wants a PEM RSA key; ssh-keygen ships with OpenSSH
        r = subprocess.run(["ssh-keygen", "-q", "-m", "pem", "-t", "rsa", "-b", "3072",
                            "-N", "", "-f", str(key)], capture_output=True, text=True, timeout=60)
        if r.returncode != 0:
            raise RuntimeError("could not make the key: " + (r.stderr.strip() or "ssh-keygen failed"))
        (d / "rsa_key.pem.pub").unlink(missing_ok=True)
    os.chmod(key, 0o600)
    pw_file = d / "password"
    password = "" if new_password else (pw_file.read_text().strip() if pw_file.exists() else "")
    if len(password) < 8:
        password = "".join(secrets.choice(ALPHABET) for _ in range(PASSWORD_LENGTH))
        _write_private(pw_file, password + "\n")
    username = os.environ.get("USER") or os.getlogin()
    address = "127.0.0.1" if scope == "local" else "0.0.0.0"
    config = d / "config"
    _write_private(config, "\n".join([
        "# shani-shell: Settings > Sharing > Share this screen (rewritten each start)",
        f"address={address}",
        f"port={port}",
        "enable_auth=true",
        f"username={username}",
        f"password={password}",
        f"rsa_private_key_file={key}",
        "relax_encryption=false",
        "",
    ]))
    return {"config": str(config), "username": username, "password": password,
            "address": address, "port": port}


def main(argv) -> int:
    ap = argparse.ArgumentParser(prog="screen_share.py")
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("prepare")
    p.add_argument("--scope", choices=("local", "lan"), default="local")
    p.add_argument("--port", type=int, default=5900)
    p.add_argument("--new-password", action="store_true")
    args = ap.parse_args(argv[1:])
    if not 1024 <= args.port <= 65535:
        print(json.dumps({"ok": False, "error": "a port between 1024 and 65535"}))
        return 1
    try:
        out = prepare(args.scope, args.port, args.new_password)
    except (OSError, RuntimeError, subprocess.SubprocessError) as exc:
        print(json.dumps({"ok": False, "error": str(exc)}))
        return 1
    print(json.dumps({"ok": True, **out}))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
