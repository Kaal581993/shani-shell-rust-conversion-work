"""The Games app's rules (Modules/Games/Mines.js, Klondike.js), run in node with
a seeded random so every run is the same."""
import json
import pathlib
import shutil
import subprocess

import pytest

ROOT = pathlib.Path(__file__).resolve().parents[1] / "shani/Modules/Games"
pytestmark = pytest.mark.skipif(shutil.which("node") is None, reason="node is not installed")
SEED = "var _s = 7; function rnd() { _s = (_s * 1103515245 + 12345) % 2147483648; return _s / 2147483648; }\n"


def run(lib, body):
    js = (ROOT / lib).read_text().replace(".pragma library", "") + "\n" + SEED + body
    out = subprocess.run(["node", "-e", js], capture_output=True, text=True, timeout=30)
    assert out.returncode == 0, out.stderr
    return json.loads(out.stdout)


def test_mines_first_click_is_safe_and_opens_an_area():
    r = run("Mines.js", """
var res = [];
for (var t = 0; t < 50; t++) {
  var b = make(16, 16, 40); open(b, 17 * t % 256, rnd);
  res.push([b.state, b.cells.filter(c => c.mine).length, b.opened]);
}
console.log(JSON.stringify(res));""")
    assert all(state in ("playing", "won") and mines == 40 and opened >= 1 for state, mines, opened in r)
    assert sum(1 for _, _, o in r if o > 1) == len(r), "the first click never lands on a number: its 3x3 is mine-free"


def test_mines_numbers_count_the_neighbours():
    r = run("Mines.js", """
var b = make(9, 9, 10); open(b, 40, rnd);
var bad = b.cells.map((c, i) => c.near - neighbours(b, i).filter(n => b.cells[n].mine).length).filter(x => x !== 0).length;
console.log(JSON.stringify({bad: bad, corner: neighbours(b, 0).length, edge: neighbours(b, 4).length, mid: neighbours(b, 40).length}));""")
    assert r == {"bad": 0, "corner": 3, "edge": 5, "mid": 8}


def test_mines_lose_on_a_mine_and_win_by_opening_the_rest():
    r = run("Mines.js", """
var b = make(9, 9, 10); open(b, 40, rnd);
var lost = JSON.parse(JSON.stringify(b));
open(lost, lost.cells.findIndex(c => c.mine), rnd);
b.cells.forEach((c, i) => { if (!c.mine) open(b, i, rnd); });
console.log(JSON.stringify({lost: lost.state, won: b.state, flagsLeft: flagsLeft(b), afterWin: open(b, 0, rnd).state}));""")
    assert r == {"lost": "lost", "won": "won", "flagsLeft": 0, "afterWin": "won"}


def test_mines_flags_block_opening_and_chord_opens_around():
    r = run("Mines.js", """
var b = make(9, 9, 10); open(b, 40, rnd);
var n = b.cells.findIndex(c => c.open && c.near > 0);
var around = neighbours(b, n);
around.filter(k => b.cells[k].mine).forEach(k => flag(b, k));
var flagged = around.find(k => b.cells[k].flag);
open(b, flagged, rnd);
chord(b, n, rnd);
console.log(JSON.stringify({state: b.state, flaggedStaysShut: !b.cells[flagged].open,
  allSafeOpen: around.filter(k => !b.cells[k].mine).every(k => b.cells[k].open)}));""")
    assert r == {"state": r["state"], "flaggedStaysShut": True, "allSafeOpen": True} and r["state"] in ("playing", "won")


def test_klondike_deal():
    r = run("Klondike.js", """
var g = deal(1, rnd);
var all = g.stock.concat(...g.tab).map(c => c.s * 13 + c.r);
console.log(JSON.stringify({cards: new Set(all).size, stock: g.stock.length,
  cols: g.tab.map(p => p.length), upTops: g.tab.every(p => p[p.length-1].up), hidden: g.tab.every(p => p.slice(0,-1).every(c => !c.up))}));""")
    assert r == {"cards": 52, "stock": 24, "cols": [1, 2, 3, 4, 5, 6, 7], "upTops": True, "hidden": True}


def test_klondike_rules():
    r = run("Klondike.js", """
function g0() { return { stock: [], waste: [], found: [[], [], [], []], tab: [[], [], [], [], [], [], []], draw: 1, moves: 0 }; }
var g = g0();
g.tab[0] = [{s:1, r:5, up:false}, {s:0, r:8, up:true}];       // 8 of spades over a hidden card
g.tab[1] = [{s:1, r:9, up:true}];                             // 9 of hearts
g.tab[2] = [{s:0, r:9, up:true}];                             // 9 of spades
var sameColour = move(g, {from:"tab", col:0}, {to:"tab", col:2});
var ok = move(g, {from:"tab", col:0}, {to:"tab", col:1});
var flipped = g.tab[0][0].up;
g.waste = [{s:2, r:1, up:true}];
var aceUp = autoMove(g, {from:"waste"});
g.tab[3] = [{s:3, r:12, up:true}];
var queenToEmpty = move(g, {from:"tab", col:3}, {to:"tab", col:4});
g.tab[5] = [{s:3, r:13, up:true}];
var kingToEmpty = move(g, {from:"tab", col:5}, {to:"tab", col:6});
var run2 = move(g, {from:"tab", col:1, index:0}, {to:"tab", col:6});
console.log(JSON.stringify({sameColour, ok, flipped, aceUp, ace: g.found.findIndex(p => p.length === 1),
  queenToEmpty, kingToEmpty, run2, col6: g.tab[6].map(label)}));""")
    assert r == {"sameColour": False, "ok": True, "flipped": True, "aceUp": True, "ace": 0,
                 "queenToEmpty": False, "kingToEmpty": True, "run2": False, "col6": ["K♣"]}


def test_klondike_draw_three_and_recycle():
    r = run("Klondike.js", """
var g = deal(3, rnd);
drawCards(g); var w1 = g.waste.length;
for (var i = 0; i < 7; i++) drawCards(g);
var emptied = g.stock.length, waste = g.waste.length;
drawCards(g);
console.log(JSON.stringify({w1, emptied, waste, back: g.stock.length, allDown: g.stock.every(c => !c.up)}));""")
    assert r == {"w1": 3, "emptied": 0, "waste": 24, "back": 24, "allDown": True}


def test_klondike_finish_plays_everything_up():
    r = run("Klondike.js", """
var g = { stock: [], waste: [], found: [[], [], [], []], tab: [[], [], [], [], [], [], []], draw: 1, moves: 0 };
// four columns, each one suit from king down to ace, all face up
for (var s = 0; s < 4; s++) for (var rk = 13; rk >= 1; rk--) g.tab[s].push({s: s, r: rk, up: true});
var can = canFinish(g), made = finish(g);
console.log(JSON.stringify({can, made, won: won(g)}));""")
    assert r == {"can": True, "made": 52, "won": True}
