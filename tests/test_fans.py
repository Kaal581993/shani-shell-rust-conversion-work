"""bridge/fans.py and shani-admin.py fan-config-*: fan curves through
lm_sensors' fancontrol, on a fake hwmon tree and a stand-in systemctl."""
import importlib.util
import json
import os
import pathlib
import stat
import subprocess
import sys

import pytest

BRIDGE = pathlib.Path(__file__).resolve().parents[1] / "bridge"


def tree(tmp_path):
    root = tmp_path / "hwmon"
    dev = tmp_path / "sys/devices/platform/nct6775.656"
    dev.mkdir(parents=True)
    h = root / "hwmon2"
    h.mkdir(parents=True)
    (h / "device").symlink_to(dev)
    for name, val in {"name": "nct6798", "pwm1": "120", "pwm1_enable": "5", "fan1_input": "812",
                      "pwm2": "90",  # no pwm2_enable: the chip does not let software set it
                      "temp1_input": "41000", "temp1_label": "CPU Package", "temp2_input": "35500"}.items():
        (h / name).write_text(val + "\n")
    return root


def load(name, file, env):
    os.environ.update(env)
    spec = importlib.util.spec_from_file_location(name, BRIDGE / file)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


@pytest.fixture
def fans(tmp_path, monkeypatch):
    root = tree(tmp_path)
    conf = tmp_path / "fancontrol"
    monkeypatch.setenv("SHANI_HWMON_ROOT", str(root))
    monkeypatch.setenv("SHANI_FANCONTROL_CONF", str(conf))
    mod = load("fans", "fans.py", {})
    return mod, conf


def test_only_settable_fans_are_listed(fans):
    mod, _ = fans
    f = mod.fans()
    assert [x["pwm"] for x in f] == ["hwmon2/pwm1"] and f[0]["rpm"] == 812 and f[0]["fan"] == "hwmon2/fan1_input"
    assert {t["input"]: t["label"] for t in mod.temps()} == {"hwmon2/temp1_input": "CPU Package", "hwmon2/temp2_input": "nct6798"}


def test_config_is_what_fancontrol_reads_and_reads_back_as_the_preset(fans):
    mod, _ = fans
    text = mod.config([{"pwm": "hwmon2/pwm1", "temp": "hwmon2/temp1_input", "preset": "quiet"}])
    lines = dict(l.split("=", 1) for l in text.splitlines() if "=" in l and not l.startswith("#"))
    assert lines["DEVPATH"].startswith("hwmon2=") and lines["DEVPATH"].endswith("devices/platform/nct6775.656")
    assert lines["DEVNAME"] == "hwmon2=nct6798"
    assert lines["FCTEMPS"] == "hwmon2/pwm1=hwmon2/temp1_input" and lines["FCFANS"] == "hwmon2/pwm1=hwmon2/fan1_input"
    assert lines["MINTEMP"] == "hwmon2/pwm1=50" and lines["MINPWM"] == lines["MINSTOP"]
    assert int(lines["MINPWM"].split("=")[1]) > 0, "a fan never stops"
    assert mod.current(text) == {"hwmon2/pwm1": {"preset": "quiet", "temp": "hwmon2/temp1_input"}}


@pytest.mark.parametrize("pick", [
    {"pwm": "hwmon2/pwm2", "temp": "hwmon2/temp1_input", "preset": "quiet"},      # not settable
    {"pwm": "hwmon2/pwm1", "temp": "hwmon2/temp9_input", "preset": "quiet"},      # no such input
    {"pwm": "hwmon2/pwm1", "temp": "hwmon2/temp1_input", "preset": "loud"},       # no such curve
    {"pwm": "../../etc/passwd", "temp": "hwmon2/temp1_input", "preset": "quiet"},
])
def test_anything_else_is_refused(fans, pick):
    mod, _ = fans
    with pytest.raises(ValueError):
        mod.config([pick])


def test_hand_written_curves_read_as_custom(fans):
    mod, _ = fans
    text = mod.config([{"pwm": "hwmon2/pwm1", "temp": "hwmon2/temp2_input", "preset": "cool"}]).replace("MINTEMP=hwmon2/pwm1=30", "MINTEMP=hwmon2/pwm1=33")
    assert mod.current(text)["hwmon2/pwm1"]["preset"] == "custom"


def admin(tmp_path, fail_restart=False):
    log = tmp_path / "systemctl.log"
    sc = tmp_path / "systemctl"
    sc.write_text("#!/bin/sh\necho \"$@\" >> %s\n%s\nexit 0\n" % (log, 'case "$1" in restart) echo "fancontrol failed" >&2; exit 1;; esac' if fail_restart else ""))
    sc.chmod(sc.stat().st_mode | stat.S_IEXEC)
    return sc, log


def run_admin(tmp_path, cmd, req, sc):
    env = dict(os.environ, SHANI_SYSTEMCTL=str(sc))
    out = subprocess.run([sys.executable, str(BRIDGE / "shani-admin.py"), cmd], input=json.dumps(req),
                         capture_output=True, text=True, timeout=60, env=env)
    return json.loads(out.stdout)


def test_admin_writes_the_file_and_starts_fancontrol(fans, tmp_path):
    _, conf = fans
    sc, log = admin(tmp_path)
    r = run_admin(tmp_path, "fan-config-set", {"fans": [{"pwm": "hwmon2/pwm1", "temp": "hwmon2/temp1_input", "preset": "balanced"}]}, sc)
    assert r["ok"] and r["current"]["hwmon2/pwm1"]["preset"] == "balanced"
    assert "FCTEMPS=hwmon2/pwm1=hwmon2/temp1_input" in conf.read_text()
    assert log.read_text().split("\n")[:2] == ["enable fancontrol.service", "restart fancontrol.service"]
    off = run_admin(tmp_path, "fan-config-off", {}, sc)
    assert off["ok"] and not conf.exists() and "disable --now fancontrol.service" in log.read_text()


def test_admin_refuses_a_bad_pick_and_keeps_the_old_file_when_fancontrol_fails(fans, tmp_path):
    _, conf = fans
    sc, _ = admin(tmp_path)
    bad = run_admin(tmp_path, "fan-config-set", {"fans": [{"pwm": "hwmon2/pwm2", "temp": "hwmon2/temp1_input", "preset": "quiet"}]}, sc)
    assert not bad["ok"] and not conf.exists()
    conf.write_text("old\n")
    (tmp_path / "failing").mkdir()
    sc2, _ = admin(tmp_path / "failing", fail_restart=True)
    r = run_admin(tmp_path, "fan-config-set", {"fans": [{"pwm": "hwmon2/pwm1", "temp": "hwmon2/temp1_input", "preset": "cool"}]}, sc2)
    assert not r["ok"] and "fancontrol failed" in r["error"] and conf.read_text() == "old\n"
