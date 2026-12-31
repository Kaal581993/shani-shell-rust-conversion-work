"""A pen on the board (shani/Common/Pen.js), run in node."""
import json
import shutil
import subprocess
from pathlib import Path

import pytest

JS = Path(__file__).resolve().parent.parent / "shani" / "Common" / "Pen.js"
node = shutil.which("node")
pytestmark = pytest.mark.skipif(node is None, reason="node is not installed")


def call(fn, *args):
    prog = JS.read_text().replace(".pragma library", "") + "\nprocess.stdout.write(JSON.stringify(%s(...%s)));" % (fn, json.dumps(list(args)))
    return json.loads(subprocess.run([node, "-e", prog], capture_output=True, text=True, check=True).stdout)


def test_pressure_makes_the_line_thicker():
    light, hard = call("width", 6, 0.1, True), call("width", 6, 1.0, True)
    assert light < 6 < hard
    assert abs(hard - 6 * 1.65) < 1e-9
    assert call("width", 6, 2.5, True) == hard            # past 1: as at 1


def test_the_mouse_and_fingers_draw_the_chosen_width():
    assert call("width", 6, 1.0, False) == 6
    assert call("width", 6, 0, True) == 6                  # a pen that reports nothing


def test_a_broad_contact_is_a_palm():
    assert call("isPalm", 120, 90, 60) is True
    assert call("isPalm", 25, 20, 60) is False
    assert call("isPalm", None, None, 60) is False         # a panel that does not say


def test_touch_is_ignored_while_the_pen_is_near():
    assert call("rejectTouch", True, 20, 20, 60) is True
    assert call("rejectTouch", False, 20, 20, 60) is False
    assert call("rejectTouch", False, 200, 150, 60) is True


def touch(i, x, y, at=0, w=0, h=0, hand=False):
    return {"id": i, "x": x, "y": y, "at": at, "w": w, "h": h, "hand": hand}


def test_a_hand_on_a_panel_that_gives_no_size_is_contacts_landing_together():
    palm = [touch(1, 500, 400), touch(2, 522, 386, 10), touch(3, 480, 388, 20)]
    assert call("hands", palm, 60, 140) == [1, 2, 3]
    # two are not enough to say, nor three that came one by one, nor far apart
    assert call("hands", palm[:2], 60, 140) == []
    assert call("hands", [touch(1, 500, 400), touch(2, 522, 386, 400), touch(3, 480, 388, 800)], 60, 140) == []
    assert call("hands", [touch(1, 100, 400), touch(2, 500, 400), touch(3, 900, 400)], 60, 140) == []


def test_a_finger_writing_beside_a_resting_hand_still_writes():
    palm = [touch(i, 500 + 15 * i, 400, 0, hand=True) for i in range(3)]
    assert 9 not in call("hands", palm + [touch(9, 500, 290, 900)], 60, 140)
    assert 9 in call("hands", palm + [touch(9, 520, 420, 900)], 60, 140)      # more of the same hand


def test_a_contact_that_grows_becomes_a_hand():
    assert call("hands", [touch(1, 5, 5, 0, 20, 20)], 60, 140) == []
    assert call("hands", [touch(1, 5, 5, 0, 90, 70)], 60, 140) == [1]
