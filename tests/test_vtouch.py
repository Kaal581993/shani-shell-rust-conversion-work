"""The harness's fingers (dev/vtouch.py): the events each step makes, without
weston. The live side is dev/shell-parts/multitouch.sh."""

import importlib.util
import math
from pathlib import Path

import pytest

spec = importlib.util.spec_from_file_location("vtouch", Path(__file__).resolve().parents[1] / "dev" / "vtouch.py")
vt = importlib.util.module_from_spec(spec)
spec.loader.exec_module(vt)


def path(events, finger):
    return [(x, y) for _, kind, f, x, y in events if f == finger and kind in (vt.DOWN, vt.MOTION)]


def balanced(events):
    down = set()
    for _, kind, f, _, _ in events:
        if kind == vt.DOWN:
            assert f not in down
            down.add(f)
        elif kind is not None:
            assert f in down
            if kind == vt.UP:
                down.remove(f)
    return not down


def test_a_pinch_is_two_fingers_about_one_point():
    e = vt.plan("pinch 200 400 80 240 200".split())
    a, b = path(e, 0), path(e, 1)
    assert balanced(e) and len(a) == len(b)
    assert a[0] == (160, 400) and b[0] == (240, 400)
    assert a[-1] == (80, 400) and b[-1] == (320, 400)
    assert all(math.isclose((p[0] + q[0]) / 2, 200) for p, q in zip(a, b))
    # both are down before either moves
    assert [k for _, k, *_ in e[:3]] == [vt.DOWN, vt.DOWN, vt.MOTION]
    assert math.isclose(sum(w for w, *_ in e), 0.2)


def test_a_twist_keeps_the_fingers_apart_and_turns_them():
    e = vt.plan("twist 200 400 100 90".split())
    a, b = path(e, 0), path(e, 1)
    assert all(math.isclose(math.dist(p, q), 100) for p, q in zip(a, b))
    assert b[-1] == pytest.approx((200, 450)) and balanced(e)


def test_fingers_swipe_together_side_by_side():
    e = vt.plan("swipes 3 200 500 200 300".split())
    ends = sorted(path(e, f)[-1] for f in range(3))
    assert ends == [(140, 300), (200, 300), (260, 300)] and balanced(e)


def test_named_fingers_and_the_old_steps():
    e = vt.plan("down@0 1 2 down@1 3 4 move@1 5 6 up@1 up".split())
    assert [(k, f) for _, k, f, *_ in e] == [(vt.DOWN, 0), (vt.DOWN, 1), (vt.MOTION, 1), (vt.UP, 1), (vt.UP, 0)]
    assert balanced(vt.plan("tap 5 5 wait 90 swipe 0 0 100 0 150".split()))
    assert path(vt.plan("swipe 0 0 100 0 150".split()), 0)[-1] == (100, 0)


@pytest.mark.parametrize("bad", ["pinch 1 2 3", "pinch@1 1 2 3 4", "poke 1 2", "down@x 1 2"])
def test_a_mistyped_step_puts_no_finger_down(bad):
    with pytest.raises(SystemExit):
        vt.plan(bad.split())


def test_a_hand_is_five_contacts_landing_almost_together():
    e = vt.plan("palm 500 400 200".split())
    downs = [(x, y) for _, k, _, x, y in e if k == vt.DOWN]
    assert len(downs) == 5 and balanced(e)
    assert all(math.dist(d, (500, 400)) < 40 for d in downs)
    assert sum(w for w, k, *_ in e if k == vt.DOWN) == pytest.approx(0.04)
    assert path(vt.plan("wipe 100 100 500 100".split()), 0)[-1] == (500, 100)
