"""A settings page left open must not undo what changed on disk meanwhile.

Each page saved its whole list as it read it: a sudo grant revoked by hand
came back when the still-open page added another. Now every read carries the
file's SHA-256 ("base"), every save sends it back, and shani-admin refuses
("changed") when the file is no longer that. Also here, from the same audit:
the sudoers drop-in is root-only so the page read nothing (each grant replaced
the others), Samba's stage wrote the new share alone (deleting the rest), and
the Sharing page never read most of its SSH settings (a save reset them).
"""

import hashlib
import importlib.util
import os
from pathlib import Path

import pytest

from test_shani_admin_crud import load_admin

ROOT = Path(__file__).resolve().parent.parent
BRIDGE = ROOT / "bridge"


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def load(name, file):
    spec = importlib.util.spec_from_file_location(name, str(BRIDGE / file))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


# ---- shani-admin: the base check -------------------------------------------


def test_sudoers_grant_revoked_by_hand_does_not_come_back(tmp_path, monkeypatch):
    sa = load_admin(tmp_path, monkeypatch)
    monkeypatch.setattr(sa.os, "chown", lambda *a, **k: None, raising=False)
    sa.SUDOERS_DROPIN.write_text("alice ALL=(ALL) NOPASSWD: ALL\n")
    base = sa.sudoers_get({})["base"]  # the page opens
    sa.SUDOERS_DROPIN.write_text("")  # alice revoked by hand
    rows = [
        {"who": "alice", "runas": "ALL", "tags": ["NOPASSWD"], "commands": ["ALL"]},
        {"who": "carol", "runas": "", "tags": [], "commands": ["/usr/bin/journalctl"]},
    ]
    with pytest.raises(sa.Refused, match="^changed$"):
        sa.sudoers_set({"rows": rows, "other": [], "base": base})
    assert sa.SUDOERS_DROPIN.read_text() == ""
    # the refusal refreshed the copy the page reloads from
    assert sa.SUDOERS_MIRROR.read_text() == ""


def test_sudoers_save_with_the_current_base_writes_and_mirrors(tmp_path, monkeypatch):
    sa = load_admin(tmp_path, monkeypatch)
    out = sa.sudoers_set({"text": "%wheel ALL=(ALL:ALL) ALL\n", "base": ""})
    assert sa.SUDOERS_MIRROR.read_bytes() == sa.SUDOERS_DROPIN.read_bytes()
    assert out["base"] == sha(sa.SUDOERS_DROPIN.read_bytes())
    # the answer's base is good for the next save from the same page
    sa.sudoers_set({"text": "%wheel ALL=(ALL:ALL) /usr/bin/true\n", "base": out["base"]})
    # removing every rule removes the copy too
    sa.sudoers_set({"text": "", "base": sha(sa.SUDOERS_DROPIN.read_bytes())})
    assert not sa.SUDOERS_DROPIN.exists() and not sa.SUDOERS_MIRROR.exists()


def test_a_page_that_saw_no_file_cannot_overwrite_one(tmp_path, monkeypatch):
    """base "" = there was no file; the old pages could not read the drop-in."""
    sa = load_admin(tmp_path, monkeypatch)
    sa.SUDOERS_DROPIN.write_text("bob ALL=(ALL) /usr/bin/systemctl\n")
    with pytest.raises(sa.Refused, match="^changed$"):
        sa.sudoers_set({"text": "carol ALL=(ALL) /usr/bin/true\n", "base": ""})
    assert "bob" in sa.SUDOERS_MIRROR.read_text()


def test_without_base_the_old_callers_still_work(tmp_path, monkeypatch):
    sa = load_admin(tmp_path, monkeypatch)
    sa.SUDOERS_DROPIN.write_text("bob ALL=(ALL) /usr/bin/systemctl\n")
    sa.sudoers_set({"text": "carol ALL=(ALL) /usr/bin/true\n"})
    assert "carol" in sa.SUDOERS_DROPIN.read_text()


def test_hosts_refuses_a_stale_page(tmp_path, monkeypatch):
    sa = load_admin(tmp_path, monkeypatch)
    hosts = tmp_path / "hosts"
    monkeypatch.setattr(sa, "_hosts_path", lambda: hosts)
    hosts.write_text("127.0.0.1 localhost\n::1 localhost\n")
    base = sha(hosts.read_bytes())
    hosts.write_text("127.0.0.1 localhost\n::1 localhost\n10.0.0.5 nas\n")
    with pytest.raises(sa.Refused, match="^changed$"):
        sa.hosts_set({"text": "127.0.0.1 localhost\n::1 localhost\n", "base": base})
    assert "nas" in hosts.read_text()
    out = sa.hosts_set({"text": hosts.read_text() + "10.0.0.6 tv\n", "base": sha(hosts.read_bytes())})
    assert out["base"] == sha(hosts.read_bytes())


def test_ssh_server_refuses_a_stale_page(tmp_path, monkeypatch):
    sa = load_admin(tmp_path, monkeypatch)
    sa.SSHD_DROPIN.write_text("PasswordAuthentication no\n")
    stale = sha(b"PasswordAuthentication yes\n")
    with pytest.raises(sa.Refused, match="^changed$"):
        sa.remote_access_set({"text": "PasswordAuthentication yes\n",
                              "sha256": sha(b"PasswordAuthentication yes\n"), "base": stale})
    assert sa.SSHD_DROPIN.read_text() == "PasswordAuthentication no\n"


@pytest.mark.parametrize("verb,attr", [
    ("nfs_exports_set", "EXPORTS_FILE"),
    ("smb_share_set", "SMB_DROPIN"),
    ("pkcs11_mapping_set", "PKCS11_MAP_FILE"),
])
def test_staged_files_refuse_a_stale_page(tmp_path, monkeypatch, verb, attr):
    sa = load_admin(tmp_path, monkeypatch)
    path = tmp_path / attr
    setattr(sa, attr, path)
    monkeypatch.setattr(sa, "run", lambda *a, **k: None)
    path.write_text("kept by hand\n")
    text = "from the page\n"
    req = {"text": text, "sha256": sha(text.encode()), "base": sha(b"what the page saw\n")}
    with pytest.raises(sa.Refused, match="^changed$"):
        getattr(sa, verb)(req)
    assert path.read_text() == "kept by hand\n"
    req["base"] = sha(b"kept by hand\n")
    assert getattr(sa, verb)(req)["base"] == sha(text.encode())


# ---- readers carry the base ------------------------------------------------


@pytest.mark.skipif(os.geteuid() == 0, reason="root reads any file")
def test_sudoers_reader_uses_the_copy_when_the_drop_in_is_root_only(tmp_path, monkeypatch):
    closed = tmp_path / "sudoers.d"
    closed.mkdir()
    (closed / "50-shani-shell").write_text("alice ALL=(ALL) ALL\n")
    closed.chmod(0o000)  # like Arch's drwxr-x--- root root
    mirror = tmp_path / "copy"
    mirror.write_text("alice ALL=(ALL) ALL\n")
    monkeypatch.setenv("SHANI_SUDOERS", str(closed / "50-shani-shell"))
    monkeypatch.setenv("SHANI_SUDOERS_MIRROR", str(mirror))
    try:
        out = load("sa_access", "system_access.py").sudoers()
    finally:
        closed.chmod(0o755)
    assert [r["raw"] for r in out["rows"]] == ["alice ALL=(ALL) ALL"]
    assert out["base"] == sha(b"alice ALL=(ALL) ALL\n")


def test_readers_report_the_base_of_what_they_read(tmp_path, monkeypatch):
    conf = tmp_path / "sshd.conf"
    conf.write_bytes(b"MaxAuthTries 3\r\n")
    monkeypatch.setenv("SHANI_SSHD_CONF", str(conf))
    acc = load("sa_access2", "system_access.py")
    assert acc.sshd()["base"] == sha(b"MaxAuthTries 3\r\n")
    monkeypatch.setenv("SHANI_SSHD_CONF", str(tmp_path / "none"))
    assert acc.sshd()["base"] == ""
    exports = tmp_path / "exports"
    exports.write_text("/srv *(ro)\n")
    monkeypatch.setenv("SHANI_EXPORTS_FILE", str(exports))
    nfs = load("sa_nfs", "system_nfs.py")
    assert nfs.exports()["base"] == sha(b"/srv *(ro)\n")


# ---- Samba: a second share keeps the first ---------------------------------


def test_samba_stage_keeps_the_other_shares(tmp_path, monkeypatch):
    dropin = tmp_path / "smb.conf"
    dropin.write_text("# Managed by this system\n[music]\n   path = /srv/music\n   read only = yes\n"
                      "   guest ok = no\n   valid users = alice\n\n[old]\n   path = /srv/old\n")
    monkeypatch.setenv("SHANI_SMB_DROPIN", str(dropin))
    smb = load("sa_smb", "system_smb.py")
    out = smb.stage({"shares": [
        {"name": "photos", "path": "/srv/photos", "users": [], "readOnly": True},
        {"name": "OLD", "path": "/srv/new-old", "users": [], "readOnly": False},
    ]})
    assert not out["refuse"], out
    text = out["text"]
    assert "[music]" in text and "   valid users = alice" in text
    assert "[photos]" in text
    assert "/srv/old\n" not in text and "/srv/new-old" in text  # same name: replaced
    assert out["base"] == sha(dropin.read_bytes())
    assert out["sha256"] == sha(text.encode())


# ---- the PAM path sends the base it built from ------------------------------


def test_u2f_sends_the_base_of_the_file_it_edited(tmp_path, monkeypatch):
    u2f = load("sa_u2f", "u2f.py")
    seen = {}
    monkeypatch.setattr(u2f, "shanios_pam_config_set",
                        lambda target, text, digest, base=None: seen.update(base=base) or (True, ""))
    conf = tmp_path / "pam_u2f.conf"
    conf.write_bytes(b"# mine\r\n")
    monkeypatch.setattr(u2f, "conf_path", lambda target: str(conf))
    fn = next(getattr(u2f, n) for n in dir(u2f) if n in ("config_set", "set_config", "cmd_set"))
    fn({"target": "fido2", "settings": {}, "confirm": ""})
    assert seen.get("base") == sha(b"# mine\r\n")


# ---- the pages ---------------------------------------------------------------


def test_pages_send_the_base_they_read():
    sec = (ROOT / "shani/Modules/Settings/SettingsSecurity.qml").read_text()
    assert "base: page.hostsBase" in sec and sec.count("base: page.sudoersBase") == 2
    assert 'cat /etc/sudoers.d' not in sec  # root-only: read through the tool's copy
    acc = (ROOT / "shani/Modules/Settings/SettingsAccess.qml").read_text()
    assert "(page.results.sudoers || {}).base" in acc and "sc.mappingBase" in acc
    shr = (ROOT / "shani/Modules/Settings/SettingsSharing.qml").read_text()
    assert shr.count("page.withBase(") == 3
    assert all(s.count('=== "changed"') for s in (sec, acc, shr))


def test_sharing_reads_every_ssh_setting_it_saves():
    """It read three of eight: a save reset MaxAuthTries 3 to 6 and turned
    forwarding back on."""
    shr = (ROOT / "shani/Modules/Settings/SettingsSharing.qml").read_text()
    grep = next(l for l in shr.splitlines() if "50-shani-shell.conf" in l and "grep -iE" in l)
    for key in ("PasswordAuthentication", "PubkeyAuthentication", "PermitRootLogin", "AllowUsers",
                "AllowGroups", "AllowTcpForwarding", "X11Forwarding", "MaxAuthTries"):
        assert key in grep, key
        assert ('"' + key + '"') in shr, key  # and the page uses it
