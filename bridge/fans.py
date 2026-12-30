#!/usr/bin/env python3
"""fans - the fans a person can set, through lm_sensors' fancontrol daemon.

    fans.py list      {"fans": [{"pwm", "chip", "label", "rpm", "fan"}],
                       "temps": [{"input", "chip", "label", "c"}],
                       "current": {"<pwm>": {"preset", "temp"}}, "running": bool,
                       "have": {"fancontrol": bool}}

A fan is a hwmon pwmN with a pwmN_enable beside it (the chip lets software set
it). The curve is one of three presets - nothing to type - and fancontrol
(lm_sensors, /etc/fancontrol) runs it: the shell has no daemon of its own.
Writing /etc/fancontrol is root's: shani-admin.py fan-config-set takes the
picks, checks every path against the hwmon tree here, and builds the file with
config() below - it never takes the file's text from the page.

SHANI_FANS_HWMON_ROOT (or SHANI_HWMON_ROOT), SHANI_FANCONTROL_CONF and
SHANI_FANCONTROL are stand-ins for the tests.
"""
from __future__ import annotations

import glob
import json
import os
import re
import shutil
import subprocess
import sys

HWMON_ROOT = os.environ.get("SHANI_FANS_HWMON_ROOT") or os.environ.get("SHANI_HWMON_ROOT", "/sys/class/hwmon")
FANCONTROL = os.environ.get("SHANI_FANCONTROL", "fancontrol")
CONF = os.environ.get("SHANI_FANCONTROL_CONF", "/etc/fancontrol")

# temperatures in °C and pwm 0-255. The fan never stops (MINPWM = MINSTOP):
# what a fan needs to keep turning differs by fan, so stopping is not offered.
PRESETS = {
    "quiet": {"mintemp": 50, "maxtemp": 85, "minstart": 150, "minstop": 90, "minpwm": 90, "maxpwm": 255},
    "balanced": {"mintemp": 40, "maxtemp": 75, "minstart": 150, "minstop": 100, "minpwm": 100, "maxpwm": 255},
    "cool": {"mintemp": 30, "maxtemp": 65, "minstart": 150, "minstop": 120, "minpwm": 120, "maxpwm": 255},
}
PWM = re.compile(r"^hwmon\d+/pwm\d+$")
TEMP = re.compile(r"^hwmon\d+/temp\d+_input$")
FAN = re.compile(r"^hwmon\d+/fan\d+_input$")


def _read(path: str) -> str:
    try:
        with open(path, encoding="utf-8") as f:
            return f.read().strip()
    except OSError:
        return ""


def _hwmons() -> list[str]:
    return sorted(glob.glob(os.path.join(HWMON_ROOT, "hwmon*")), key=lambda p: int(re.sub(r"\D", "", os.path.basename(p)) or 0))


def fans() -> list[dict]:
    out = []
    for hw in _hwmons():
        chip = _read(os.path.join(hw, "name")) or os.path.basename(hw)
        for pwm in sorted(glob.glob(os.path.join(hw, "pwm[0-9]*"))):
            base = os.path.basename(pwm)
            if not re.fullmatch(r"pwm\d+", base) or not os.path.exists(pwm + "_enable"):
                continue
            n = base[3:]
            fan_in = os.path.join(hw, "fan%s_input" % n)
            rpm = _read(fan_in)
            out.append({
                "pwm": os.path.basename(hw) + "/" + base, "chip": chip,
                "label": _read(os.path.join(hw, "fan%s_label" % n)) or "Fan %s" % n,
                "rpm": int(rpm) if rpm.isdigit() else -1,
                "fan": os.path.basename(hw) + "/fan%s_input" % n if os.path.exists(fan_in) else "",
            })
    return out


def temps() -> list[dict]:
    out = []
    for hw in _hwmons():
        chip = _read(os.path.join(hw, "name")) or os.path.basename(hw)
        for t in sorted(glob.glob(os.path.join(hw, "temp[0-9]*_input"))):
            v = _read(t)
            if not re.fullmatch(r"-?\d+", v):
                continue
            n = os.path.basename(t)[4:-6]
            out.append({"input": os.path.basename(hw) + "/" + os.path.basename(t), "chip": chip,
                        "label": _read(os.path.join(hw, "temp%s_label" % n)) or chip, "c": int(v) / 1000})
    return out


def _devpath(hw: str) -> str:
    """hwmonN's device, relative to /sys, as fancontrol checks it."""
    dev = os.path.realpath(os.path.join(HWMON_ROOT, hw, "device"))
    return dev[len("/sys/"):] if dev.startswith("/sys/") else dev.lstrip("/")


def config(picks: list[dict]) -> str:
    """The /etc/fancontrol text for [{"pwm", "temp", "preset"}]; ValueError on
    anything that is not a fan, a temperature input or a preset here."""
    known_pwm = {f["pwm"]: f for f in fans()}
    known_temp = {t["input"] for t in temps()}
    rows, seen = [], set()
    for p in picks:
        pwm, temp, preset = str(p.get("pwm", "")), str(p.get("temp", "")), str(p.get("preset", ""))
        if not PWM.match(pwm) or pwm not in known_pwm:
            raise ValueError("not a fan this computer can set: %s" % pwm)
        if not TEMP.match(temp) or temp not in known_temp:
            raise ValueError("not a temperature input: %s" % temp)
        if preset not in PRESETS:
            raise ValueError("no such curve: %s" % preset)
        if pwm in seen:
            raise ValueError("the same fan twice: %s" % pwm)
        seen.add(pwm)
        rows.append((pwm, temp, known_pwm[pwm]["fan"], PRESETS[preset]))
    if not rows:
        raise ValueError("no fans")
    hws = sorted({r[0].split("/")[0] for r in rows} | {r[1].split("/")[0] for r in rows})

    def line(key, values):
        return key + "=" + " ".join(values)

    out = ["# Written by Shani's settings (Settings > Power > Fans); fancontrol runs it.", "INTERVAL=10",
           line("DEVPATH", ["%s=%s" % (h, _devpath(h)) for h in hws]),
           line("DEVNAME", ["%s=%s" % (h, _read(os.path.join(HWMON_ROOT, h, "name"))) for h in hws]),
           line("FCTEMPS", ["%s=%s" % (r[0], r[1]) for r in rows])]
    with_fan = [r for r in rows if r[2]]
    if with_fan:
        out.append(line("FCFANS", ["%s=%s" % (r[0], r[2]) for r in with_fan]))
    for key in ("mintemp", "maxtemp", "minstart", "minstop", "minpwm", "maxpwm"):
        out.append(line(key.upper(), ["%s=%d" % (r[0], r[3][key]) for r in rows]))
    return "\n".join(out) + "\n"


def current(text: str | None = None) -> dict:
    """What /etc/fancontrol asks of each fan, named as a preset when it is one."""
    if text is None:
        text = _read(CONF)
    kv = {}
    for raw in text.splitlines():
        if "=" not in raw or raw.lstrip().startswith("#"):
            continue
        key, _, rest = raw.partition("=")
        kv[key.strip()] = dict(item.split("=", 1) for item in rest.split() if "=" in item)
    out = {}
    for pwm, temp in kv.get("FCTEMPS", {}).items():
        have = {k: int(kv.get(k.upper(), {}).get(pwm, -1)) for k in PRESETS["quiet"]}
        preset = next((name for name, p in PRESETS.items() if all(have[k] == v for k, v in p.items())), "custom")
        out[pwm] = {"preset": preset, "temp": temp}
    return out


def running() -> bool:
    try:
        return subprocess.run(["systemctl", "is-active", "--quiet", "fancontrol.service"], timeout=5).returncode == 0
    except (OSError, subprocess.TimeoutExpired):
        return False


def main(argv: list[str]) -> int:
    if argv[1:2] != ["list"]:
        print(__doc__, file=sys.stderr)
        return 2
    print(json.dumps({"fans": fans(), "temps": temps(), "current": current(), "running": running(),
                      "have": {"fancontrol": shutil.which(FANCONTROL) is not None}}))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
