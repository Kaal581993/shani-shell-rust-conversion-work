"""One picture across every screen (Common/Span.js): the parts must meet."""
import json
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
pytestmark = pytest.mark.skipif(shutil.which("node") is None, reason="node is not installed")


def areas(screens, on=True):
    src = (ROOT / "shani/Common/Span.js").read_text().replace(".pragma library", "")
    js = src + f"\nvar s={json.dumps(screens)}; console.log(JSON.stringify(s.map(o => area(s, o, {json.dumps(on)}))));"
    return json.loads(subprocess.run(["node", "-e", js], capture_output=True, text=True, check=True).stdout)


def scr(x, y, w, h):
    return {"x": x, "y": y, "width": w, "height": h}


LAYOUTS = [
    [scr(0, 0, 1920, 1080), scr(1920, 0, 1920, 1080)],
    [scr(0, 0, 1920, 1080), scr(-1280, 200, 1280, 1024)],          # left of the first, lower
    [scr(0, 0, 2560, 1440), scr(2560, -400, 1080, 1920), scr(0, 1440, 1920, 1080)],
]


@pytest.mark.parametrize("screens", LAYOUTS)
def test_every_screen_sees_the_same_picture_from_its_own_place(screens):
    got = areas(screens)
    # the picture's corner, on the desktop, is one and the same for all of them
    assert len({(s["x"] + a["x"], s["y"] + a["y"], a["width"], a["height"]) for s, a in zip(screens, got)}) == 1
    for s, a in zip(screens, got):                                  # and covers each screen whole
        assert a["x"] <= 0 and a["y"] <= 0
        assert a["x"] + a["width"] >= s["width"] and a["y"] + a["height"] >= s["height"]


def test_off_or_alone_it_is_the_screen():
    assert areas(LAYOUTS[0], on=False) == [scr(0, 0, 1920, 1080)] * 2
    assert areas([scr(50, 60, 800, 600)]) == [scr(0, 0, 800, 600)]
