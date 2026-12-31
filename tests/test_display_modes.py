"""The built-in panel's mode on battery (shani/Services/DisplayModes.js), run in node."""
import json
import shutil
import subprocess
from pathlib import Path

import pytest

JS = Path(__file__).resolve().parent.parent / "shani" / "Services" / "DisplayModes.js"
node = shutil.which("node")
pytestmark = pytest.mark.skipif(node is None, reason="node is not installed")

PANEL = {"name": "eDP-1", "mode": "2560x1600@165.000",
         "modes": [{"w": 2560, "h": 1600, "r": 165.0}, {"w": 2560, "h": 1600, "r": 60.0},
                   {"w": 2560, "h": 1600, "r": 48.0}, {"w": 1920, "h": 1200, "r": 165.0},
                   {"w": 1920, "h": 1200, "r": 59.95}]}


def battery_mode(output, configured=""):
    src = JS.read_text().replace(".pragma library", "")
    prog = src + "\nprocess.stdout.write(JSON.stringify(batteryMode(%s, %s)));" % (json.dumps(output), json.dumps(configured))
    return json.loads(subprocess.run([node, "-e", prog], capture_output=True, text=True, check=True).stdout)


def test_a_fast_panel_steps_down_to_60_not_below() -> None:
    assert battery_mode(PANEL) == "2560x1600@60.000"


def test_the_configured_resolution_is_kept() -> None:
    assert battery_mode(PANEL, "1920x1200@165.000") == "1920x1200@59.950"


def test_a_60hz_panel_is_left_alone() -> None:
    assert battery_mode({"name": "eDP-1", "mode": "1920x1080@60.000", "modes": [{"w": 1920, "h": 1080, "r": 60.0}]}) == ""


def test_an_external_monitor_is_never_touched() -> None:
    assert battery_mode(dict(PANEL, name="DP-2")) == ""


# ---- the display switch (Super+P) -----------------------------------------------


def run(expr):
    src = JS.read_text().replace(".pragma library", "")
    return json.loads(subprocess.run([node, "-e", src + "\nprocess.stdout.write(JSON.stringify(%s));" % expr],
                                     capture_output=True, text=True, check=True).stdout)


def arrange(outputs, how):
    return run("arrangement(%s, %s)" % (json.dumps(outputs), json.dumps(how)))


LAPTOP = {"name": "eDP-1", "on": True, "x": 0, "width": 1600}
TV = {"name": "DP-2", "on": True, "x": 1600, "width": 1920}


def off(o):
    return dict(o, on=False)


def test_one_screen_has_nothing_to_switch():
    assert arrange([LAPTOP], "second") is None and run("arranged(%s, false)" % json.dumps([LAPTOP])) == ""


def test_only_what_changes_is_changed():
    assert arrange([TV, LAPTOP], "extend") == {"changes": [], "mirror": None}
    assert arrange([TV, LAPTOP], "second")["changes"] == [{"name": "eDP-1", "patch": {"off": True}}]


def test_the_screen_coming_on_is_named_before_the_one_going_off():
    assert arrange([off(TV), LAPTOP], "second")["changes"] == [
        {"name": "DP-2", "patch": {"off": False}}, {"name": "eDP-1", "patch": {"off": True}}]


def test_a_screen_coming_back_goes_to_the_right():
    assert arrange([off(TV), LAPTOP], "extend")["changes"] == [{"name": "DP-2", "patch": {"off": False, "x": 1600, "y": 0}}]


def test_mirroring_shows_the_built_in_screen_on_the_other():
    got = arrange([off(TV), LAPTOP], "mirror")
    assert got["mirror"] == {"target": "DP-2", "source": "eDP-1"} and got["changes"]


@pytest.mark.parametrize("outputs,mirroring,want", [
    ([LAPTOP, TV], False, "extend"), ([LAPTOP, TV], True, "mirror"),
    ([LAPTOP, off(TV)], False, "first"), ([off(LAPTOP), TV], False, "second")])
def test_what_is_in_use_now(outputs, mirroring, want):
    assert run("arranged(%s, %s)" % (json.dumps(outputs), json.dumps(mirroring))) == want
