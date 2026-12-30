"""Common/KeyedList keeps a list's rows in place (node runs its sync() on a
fake ListModel): a key that stays keeps its row, so its delegate - a popup
mid-slide, a card with a half-typed reply - is not made again."""
import json, re, subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SRC = (ROOT / "shani/Common/KeyedList.qml").read_text()
SYNC = re.search(r"function sync\(\) \{.*?\n    \}\n", SRC, re.S).group(0)

HARNESS = r"""
const rows = []; let made = 0, gone = 0;
const model = {
  get count() { return rows.length; },
  get(i) { return rows[i]; },
  remove(i) { rows.splice(i, 1); gone++; },
  insert(i, r) { rows.splice(i, 0, { k: r.k, id: ++made }); },
  move(from, to, n) { const r = rows.splice(from, n); rows.splice(to, 0, ...r); },
};
with (model) { var keys = []; eval("var sync = " + SYNC.replace("function sync()", "function()")); }
function step(k) { model.keys = k; keys = k; with (model) { sync(); } return rows.map(r => r.k + ":" + r.id).join(","); }
"""


def run(seq):
    js = "const SYNC = %s;\n%s\nconsole.log(JSON.stringify(%s.map(k => step(k))));" % (json.dumps(SYNC), HARNESS, json.dumps(seq))
    return json.loads(subprocess.run(["node", "-e", js], capture_output=True, text=True, check=True).stdout)


def test_rows_stay_while_others_come_and_go():
    out = run([["a"], ["b", "a"], ["c", "b", "a"], ["c", "a"], ["a", "c"], []])
    assert out == ["a:1", "b:2,a:1", "c:3,b:2,a:1", "c:3,a:1", "a:1,c:3", ""]


def test_duplicates_are_one_row():
    assert run([["x", "x", "y"]]) == ["x:1,y:2"]


def test_lists_that_change_use_it():
    for f in ("Modules/Notifications/Popups.qml", "Modules/ControlCenter/SidebarNotifications.qml"):
        assert "KeyedList {" in (ROOT / "shani" / f).read_text(), f
