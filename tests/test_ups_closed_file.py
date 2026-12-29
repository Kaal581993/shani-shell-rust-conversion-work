"""upsmon.conf is root:nut 0640 on an install (its MONITOR line holds the UPS
password), so the signed-in person cannot read it.

The policy save ignored that read error and built the file from its seven keys
alone: the root helper would have installed a upsmon.conf with no MONITOR line,
and NUT would have stopped watching the UPS. Now a save that cannot read the
file refuses; a closed file is read through shani-admin's upsmon-get, and the
page asks for that on a click instead of offering to save over it.
"""

import importlib.util
import json
import os
import subprocess
import sys
from pathlib import Path

import pytest

from test_ups import CONF, MONITOR_SECRET, calls, one, setup, values

ROOT = Path(__file__).resolve().parent.parent
BRIDGE = ROOT / "bridge" / "ups.py"

pytestmark = pytest.mark.skipif(os.geteuid() == 0, reason="root reads a 0000 file")


def closed(tmp_path, admin_answers=True):
    """The conf as the person sees it on an install, and a root stand-in."""
    env, conf = setup(tmp_path)
    # write-only for the person: the stand-in root writer can still install it
    conf.chmod(0o200)
    admin = tmp_path / "admin.py"
    admin.write_text(
        "import json, os, sys\n"
        "assert sys.argv[1:] == ['upsmon-get'], sys.argv\n"
        f"p = {str(conf)!r}\n"
        + (
            # root reads any file: open it up for the read, then close it again
            "os.chmod(p, 0o600); t = open(p).read(); os.chmod(p, 0o200)\n"
            "print(json.dumps({'ok': True, 'present': True, 'text': t}))\n"
            if admin_answers
            else "print(json.dumps({'ok': False, 'error': 'Not authorized'})); sys.exit(1)\n"
        )
    )
    env["SHANI_ADMIN_TOOL"] = str(admin)
    return env, conf


def bridge(env, *args, body=""):
    return one(subprocess.run([sys.executable, str(BRIDGE), *args], input=body,
                              capture_output=True, text=True, timeout=60, env=env))


def test_policy_says_closed_without_asking_for_a_password(tmp_path):
    env, conf = closed(tmp_path)
    got = bridge(env, "policy")
    conf.chmod(0o644)
    assert got["error"] == "closed" and got["present"] is False and got["keys"] == {}


def test_policy_as_admin_reads_the_closed_file(tmp_path):
    env, conf = closed(tmp_path)
    got = bridge(env, "policy", "--as-admin")
    conf.chmod(0o644)
    assert got["error"] == "" and got["keys"]["DEADTIME"] == "15"
    assert got["monitored"] == "ups1"
    assert MONITOR_SECRET not in json.dumps(got)


def test_save_over_a_closed_file_keeps_the_monitor_line(tmp_path):
    env, conf = closed(tmp_path)
    got = bridge(env, "policy-save", body=json.dumps(values(DEADTIME="30")))
    conf.chmod(0o644)
    sent = conf.read_text()
    assert got["ok"] is True, got
    assert "MONITOR ups1@localhost" in sent and "DEADTIME 30" in sent, (got, sent)
    assert "UNMANAGED keep-me" in sent


def test_save_refuses_when_the_file_cannot_be_read_at_all(tmp_path):
    env, conf = closed(tmp_path, admin_answers=False)
    got = bridge(env, "policy-save", body=json.dumps(values(DEADTIME="30")))
    conf.chmod(0o644)
    assert got["ok"] is False and got["error"] == "unreadable"
    assert calls(tmp_path) == ""  # the root helper was never asked
    assert conf.read_text() == CONF


def test_shani_admin_upsmon_get(tmp_path):
    spec = importlib.util.spec_from_file_location("sa_ups", str(ROOT / "bridge/shani-admin.py"))
    sa = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(sa)
    sa.UPSMON_CONF = tmp_path / "upsmon.conf"
    assert sa.upsmon_get({}) == {"text": "", "present": False}
    sa.UPSMON_CONF.write_text(CONF)
    assert sa.upsmon_get({}) == {"text": CONF, "present": True}
    assert "upsmon-get" in sa.COMMANDS


def test_polkit_rules_that_cannot_be_listed_are_not_no_rules(tmp_path, monkeypatch):
    rules = tmp_path / "rules.d"
    rules.mkdir()
    (rules / "50-x.rules").write_text('polkit.addRule(function(a){ if (a.id == "org.x.y") return "yes"; });')
    rules.chmod(0o000)  # root:polkitd 0750 on Arch
    monkeypatch.setenv("SHANI_POLKIT_DIR", str(rules))
    spec = importlib.util.spec_from_file_location("sa_acc_pk", str(ROOT / "bridge/system_access.py"))
    acc = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(acc)
    try:
        out = acc.privileges()
    finally:
        rules.chmod(0o755)
    assert out["error"] == "polkit rules directory is not readable"


def test_the_page_never_offers_to_save_over_a_file_it_could_not_read():
    page = (ROOT / "shani/Modules/Settings/SettingsUps.qml").read_text()
    assert "You can still choose values and save them." not in page
    assert "Ups.loadPolicyAsAdmin()" in page and "Ups.policyClosed" in page
    save = page[page.index('text: Tr.t("Save shutdown policy")'):]
    save = save[: save.index("onConfirmed")]
    assert "Ups.policy.present === true" in save
    svc = (ROOT / "shani/Services/Ups.qml").read_text()
    assert '"policy", "--as-admin"' in svc and 'r.error === "unreadable"' in svc
