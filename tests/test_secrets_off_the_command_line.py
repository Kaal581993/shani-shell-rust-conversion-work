"""Passwords never go on a command line.

Every account on the machine reads every program's arguments in
/proc/<pid>/cmdline (ShaniOS does not mount /proc with hidepid, and has a
guest account). Measured: a second account read the archive password while the
Archives app tested an archive. Each password now goes in on stdin; the
bridges below take it there, and these run them for real.
"""

import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
BRIDGE = ROOT / "bridge"
sys.path.insert(0, str(BRIDGE))

SECRET = re.compile(r"\b(?:root\.)?(pass|passphrase|password|psk|pw|secret)\b")


def _command_lists(text):
    """Each `command: [...]` / `.command = [...]` / `X.command = [..]
    .concat(...)` argument list, joined across lines."""
    for m in re.finditer(r"\bcommand\s*[:=]\s*\[", text):
        depth, i = 0, m.end() - 1
        while i < len(text):
            c = text[i]
            if c == "[":
                depth += 1
            elif c == "]":
                depth -= 1
                if depth == 0:
                    break
            elif c in "'\"":  # skip a string
                q, i = c, i + 1
                while i < len(text) and text[i] != q:
                    i += 2 if text[i] == "\\" else 1
            i += 1
        yield text[m.start():i + 1], text.count("\n", 0, m.start()) + 1


def _strip_strings(code):
    return re.sub(r"'(?:\\.|[^'\\])*'|\"(?:\\.|[^\"\\])*\"", "''", code)


def test_no_command_carries_a_password():
    bad = []
    for f in sorted((ROOT / "shani").rglob("*.qml")):
        for cmd, line in _command_lists(f.read_text(encoding="utf-8")):
            m = SECRET.search(_strip_strings(cmd))
            if m:
                bad.append(f"{f.relative_to(ROOT)}:{line}: {m.group(0)}")
    assert not bad, "a password on a command line:\n" + "\n".join(bad)


def test_the_guard_catches_the_old_shapes():
    old = '''lister.command = ["bsdtar", "--passphrase", root.pass, "-tvf", root.file];
    hidden.command = ["sh", "-c", 'printf "%s\\n" "$2" | nmcli', "sh", ssid, psk];
    protectProc.command = ["sh", "-c",
        'pdftk "$1" output "$2" encrypt "$3" "$3"',
        "sh", file, protectOut, password];'''
    hits = [SECRET.search(_strip_strings(c)) for c, _ in _command_lists(old)]
    assert all(hits) and len(hits) == 3


# ---- the bridges, run --------------------------------------------------------


def _zc(*args, pw):
    return subprocess.run([sys.executable, str(BRIDGE / "zipcrypt.py"), *args],
                          input=pw + "\n", capture_output=True, text=True, timeout=60)


def test_zipcrypt_makes_lists_and_tests_with_the_password_on_stdin(tmp_path):
    src = tmp_path / "in"
    (src / "sub").mkdir(parents=True)
    (src / "a.txt").write_text("hello\n")
    (src / "sub" / "b.txt").write_text("deep\n")
    out = tmp_path / "x.zip"
    r = _zc("make", str(out), str(src), pw="pw 1,2\"3")
    assert json.loads(r.stdout) == {"saved": str(out)}
    lines = _zc("list", str(out), pw="pw 1,2\"3").stdout.splitlines()
    # the Archives app's own parser for `bsdtar -tv` lines
    rx = re.compile(r"^(\S+)\s+\S+\s+\S+\s+\S+\s+(\d+)\s+\S+\s+\S+\s+\S+\s(.*)$")
    got = sorted((m.group(1)[0], m.group(3), int(m.group(2))) for m in map(rx.match, lines))
    assert got == [("-", "in/a.txt", 6), ("-", "in/sub/b.txt", 5), ("d", "in/", 0), ("d", "in/sub/", 0)]
    assert _zc("test", str(out), pw="pw 1,2\"3").returncode == 0
    wrong = _zc("test", str(out), pw="nope")
    # the app asks again on these words (askPassword)
    assert wrong.returncode == 1 and re.search(r"passphrase|encrypt", wrong.stderr, re.I)
    if shutil.which("bsdtar"):  # encrypted for real: bsdtar needs the password too
        plain = subprocess.run(["bsdtar", "-xOf", str(out), "in/a.txt"], capture_output=True)
        assert plain.returncode != 0


def test_zipcrypt_make_wants_a_password(tmp_path):
    (tmp_path / "a").write_text("x")
    r = _zc("make", str(tmp_path / "x.zip"), str(tmp_path / "a"), pw="")
    assert r.returncode == 1 and not (tmp_path / "x.zip").exists()


def test_only_a_zip_takes_a_password_in_archives():
    t = (ROOT / "shani/Services/Archive.qml").read_text()
    assert 'if (pw && ext !== "zip")' in t
    assert 'passVisible: Archive.format === "zip"\n' in (ROOT / "shani/Modules/Archives/ArchivesWindow.qml").read_text()


def test_protect_pdf_writes_an_encrypted_copy(tmp_path):
    # PyMuPDF in a process of its own: other tests leave stand-ins in sys.modules
    py = [sys.executable, "-W", "ignore", "-c"]
    if subprocess.run(py + ["import pymupdf"], capture_output=True).returncode:
        pytest.skip("needs PyMuPDF")
    src = tmp_path / "a.pdf"
    subprocess.run(py + ["import pymupdf,sys; d=pymupdf.open(); d.new_page().insert_text((72,72),'contract'); d.save(sys.argv[1])", str(src)], check=True)
    out = tmp_path / "a - protected.pdf"
    r = subprocess.run([sys.executable, str(BRIDGE / "lock.py"), "protect-pdf", str(src), str(out)],
                       input="s3 cret\n", capture_output=True, text=True, timeout=60)
    assert json.loads(r.stdout) == {"saved": str(out)}
    check = subprocess.run(py + ["import pymupdf,sys; d=pymupdf.open(sys.argv[1]); "
                                 "print(bool(d.needs_pass), bool(d.authenticate('wrong')), bool(d.authenticate('s3 cret')))", str(out)],
                           capture_output=True, text=True, check=True).stdout.split()
    assert check == ["True", "False", "True"]


def test_printauth_writes_a_private_file_cups_reads(tmp_path, monkeypatch):
    import printauth
    monkeypatch.setenv("HOME", str(tmp_path))
    cups = tmp_path / ".cups"
    cups.mkdir()
    (cups / "lpoptions").write_text("Default office media=a4 auth-info=old,one\nDest other sides=two-sided-long-edge\n")
    (cups / "lpoptions").chmod(0o644)
    assert printauth.set_auth("office", "alice", 'p a,s"s\'d') == {"ok": True}
    text = (cups / "lpoptions").read_text()
    # escaping as measured against a real CUPS backend
    assert text == "Default office media=a4 auth-info=alice,p\\ a\\\\\\,s\\\"s\\'d\nDest other sides=two-sided-long-edge\n"
    assert ((cups / "lpoptions").stat().st_mode & 0o777) == 0o600
    assert printauth.set_auth("new", "bob", "x") == {"ok": True}
    assert (cups / "lpoptions").read_text().endswith("Dest new auth-info=bob,x\n")
    assert "error" in printauth.set_auth("office", "alice", "back\\slash")
    assert "error" in printauth.set_auth("a b", "alice", "x")


def test_encrypt_capture_takes_no_passphrase_argument():
    t = (ROOT / "shani/Services/Screenshots.qml").read_text()
    assert 'encProc.command = ["python3", tool, "encrypt", path];' in t
