"""bridge/lock-pin.py: the lock screen's PIN, its tries and what is kept of it."""
import json
import os
import subprocess
import sys
from pathlib import Path

import pytest

TOOL = Path(__file__).resolve().parents[1] / "bridge/lock-pin.py"


@pytest.fixture
def pin(tmp_path):
    def run(what, said=""):
        r = subprocess.run([sys.executable, str(TOOL), what], input=said + "\n", text=True, capture_output=True,
                           env={**os.environ, "XDG_STATE_HOME": str(tmp_path)}, check=True)
        return json.loads(r.stdout)
    run.file = tmp_path / "shani-shell/lock-pin.json"
    return run


def test_no_pin_opens_nothing(pin):
    assert pin("status") == {"set": False, "length": 0, "left": 0}
    assert not pin("check", "1234")["ok"] and not pin("check", "")["ok"]


def test_the_right_one_and_only_that(pin):
    assert pin("set", "2580") == {"set": True, "length": 4, "left": 5}
    assert pin("check", "2580")["ok"]
    assert pin("check", "2581") == {"ok": False, "set": True, "length": 4, "left": 4}
    assert pin("check", "2580") == {"ok": True, "set": True, "length": 4, "left": 5}


def test_five_wrong_and_the_right_one_is_too_late(pin):
    pin("set", "2580")
    for left in (4, 3, 2, 1, 0):
        assert pin("check", "0852")["left"] == left
    assert not pin("check", "2580")["ok"]
    assert pin("reset")["left"] == 5 and pin("check", "2580")["ok"]


def test_kept_as_a_hash_only_its_owner_reads(pin):
    pin("set", "258046")
    assert pin.file.stat().st_mode & 0o777 == 0o600
    assert "258046" not in pin.file.read_text()


@pytest.mark.parametrize("bad,why", [("123", "length"), ("1" * 13, "length"), ("12a4", "digits"), ("\u0661\u0662\u0663\u0665", "digits"),
                                     ("1111", "easy"), ("3456", "easy"), ("9876", "easy"), ("", "digits")])
def test_ones_that_will_not_do(pin, bad, why):
    assert pin("set", bad)["error"] == why and not pin.file.exists()


@pytest.mark.parametrize("junk", ["", "{}", "[]", '{"salt": "zz", "hash": "", "length": 4, "wrong": 0}'])
def test_a_broken_file_is_no_pin(pin, junk):
    pin("set", "2580")
    pin.file.write_text(junk)
    assert not pin("status")["set"] and not pin("check", "2580")["ok"]


def test_cleared(pin):
    pin("set", "2580")
    assert not pin("clear")["set"] and not pin.file.exists()
