.pragma library
// Minesweeper's rules, apart from the board on screen (tests/test_games.py runs
// them in node). A board is plain data: { w, h, mines, cells: [{ mine, open,
// flag, near }], placed, state: "ready" | "playing" | "won" | "lost", opened }.
// The mines go down on the first click, never on it or next to it, so the
// first click always opens an area.

function make(w, h, mines) {
    var cells = [];
    for (var i = 0; i < w * h; i++)
        cells.push({ mine: false, open: false, flag: false, near: 0 });
    return { w: w, h: h, mines: Math.min(mines, w * h - 9), cells: cells, placed: false, state: "ready", opened: 0 };
}

function neighbours(b, i) {
    var x = i % b.w, y = Math.floor(i / b.w), out = [];
    for (var dy = -1; dy <= 1; dy++)
        for (var dx = -1; dx <= 1; dx++) {
            if (!dx && !dy) continue;
            var nx = x + dx, ny = y + dy;
            if (nx >= 0 && ny >= 0 && nx < b.w && ny < b.h) out.push(ny * b.w + nx);
        }
    return out;
}

// rand: a function giving [0, 1) - Math.random, or a seeded one for the tests
function place(b, first, rand) {
    var keep = {};
    keep[first] = true;
    neighbours(b, first).forEach(function (n) { keep[n] = true; });
    var free = [];
    for (var i = 0; i < b.cells.length; i++) if (!keep[i]) free.push(i);
    for (var m = 0; m < b.mines; m++) {
        var k = m + Math.floor(rand() * (free.length - m));
        var t = free[m]; free[m] = free[k]; free[k] = t;
        b.cells[free[m]].mine = true;
    }
    for (var j = 0; j < b.cells.length; j++)
        b.cells[j].near = neighbours(b, j).filter(function (n) { return b.cells[n].mine; }).length;
    b.placed = true;
    b.state = "playing";
}

function _won(b) {
    return b.opened === b.cells.length - b.mines;
}

// open a cell (and the empty area around it); returns the board
function open(b, i, rand) {
    if (b.state === "won" || b.state === "lost") return b;
    if (!b.placed) place(b, i, rand || Math.random);
    var c = b.cells[i];
    if (c.open || c.flag) return b;
    if (c.mine) {
        c.open = true;
        b.state = "lost";
        b.cells.forEach(function (x) { if (x.mine) x.open = true; });
        return b;
    }
    var stack = [i];
    while (stack.length) {
        var k = stack.pop(), cell = b.cells[k];
        if (cell.open || cell.flag) continue;
        cell.open = true;
        b.opened++;
        if (cell.near === 0) neighbours(b, k).forEach(function (n) { if (!b.cells[n].open) stack.push(n); });
    }
    if (_won(b)) {
        b.state = "won";
        b.cells.forEach(function (x) { if (x.mine) x.flag = true; });
    }
    return b;
}

function flag(b, i) {
    if (b.state !== "playing" && b.state !== "ready") return b;
    var c = b.cells[i];
    if (!c.open) c.flag = !c.flag;
    return b;
}

// on an open number with as many flags around it: open the rest around it
function chord(b, i, rand) {
    var c = b.cells[i];
    if (!c.open || c.near === 0 || b.state !== "playing") return b;
    var around = neighbours(b, i);
    var flags = around.filter(function (n) { return b.cells[n].flag; }).length;
    if (flags !== c.near) return b;
    around.forEach(function (n) { if (!b.cells[n].flag && !b.cells[n].open) open(b, n, rand); });
    return b;
}

function flagsLeft(b) {
    return b.mines - b.cells.filter(function (c) { return c.flag; }).length;
}

var sizes = {
    small: { w: 9, h: 9, mines: 10 },
    medium: { w: 16, h: 16, mines: 40 },
    large: { w: 30, h: 16, mines: 99 }
};
