.pragma library
// Solitaire (Klondike) rules, apart from the table on screen (tests/test_games.py
// runs them in node). A card is { s: 0-3, r: 1-13, up: bool }; suits 0 and 3
// are black (spades, clubs), 1 and 2 red (hearts, diamonds). A game is
// { stock: [], waste: [], found: [[], [], [], []], tab: [[] x7], draw: 1|3, moves }.
// The last card of each array is the top one.

var SUITS = ["♠", "♥", "♦", "♣"];
var RANKS = ["", "A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K"];

function red(c) { return c.s === 1 || c.s === 2; }
function label(c) { return RANKS[c.r] + SUITS[c.s]; }

// rand: a function giving [0, 1) - Math.random, or a seeded one for the tests
function deal(draw, rand) {
    var deck = [];
    for (var s = 0; s < 4; s++)
        for (var r = 1; r <= 13; r++) deck.push({ s: s, r: r, up: false });
    for (var i = deck.length - 1; i > 0; i--) {
        var j = Math.floor(rand() * (i + 1));
        var t = deck[i]; deck[i] = deck[j]; deck[j] = t;
    }
    var tab = [];
    for (var col = 0; col < 7; col++) {
        tab.push(deck.splice(0, col + 1));
        tab[col][col].up = true;
    }
    return { stock: deck, waste: [], found: [[], [], [], []], tab: tab, draw: draw === 3 ? 3 : 1, moves: 0 };
}

function top(a) { return a.length ? a[a.length - 1] : null; }

// turn cards from the stock to the waste; an empty stock takes the waste back
function drawCards(g) {
    if (g.stock.length === 0) {
        g.stock = g.waste.reverse().map(function (c) { c.up = false; return c; });
        g.waste = [];
    } else {
        for (var i = 0; i < g.draw && g.stock.length; i++) {
            var c = g.stock.pop();
            c.up = true;
            g.waste.push(c);
        }
    }
    g.moves++;
    return g;
}

function fitsFoundation(c, pile) {
    var t = top(pile);
    return t ? (t.s === c.s && c.r === t.r + 1) : c.r === 1;
}

function fitsTableau(c, pile) {
    var t = top(pile);
    return t ? (t.up && red(t) !== red(c) && c.r === t.r - 1) : c.r === 13;
}

// where a card can be taken from: { from: "waste" | "tab" | "found", col, index }
// returns the cards that would move (a run from a tableau index), or []
function taken(g, src) {
    if (src.from === "waste") return g.waste.length ? [top(g.waste)] : [];
    if (src.from === "found") return g.found[src.col].length ? [top(g.found[src.col])] : [];
    var pile = g.tab[src.col];
    var i = src.index === undefined ? pile.length - 1 : src.index;
    if (i < 0 || i >= pile.length || !pile[i].up) return [];
    return pile.slice(i);
}

function _remove(g, src, n) {
    if (src.from === "waste") g.waste.pop();
    else if (src.from === "found") g.found[src.col].pop();
    else {
        var pile = g.tab[src.col];
        pile.splice(pile.length - n, n);
        var t = top(pile);
        if (t) t.up = true;
    }
}

// move from src to dst ({ to: "found" | "tab", col }); returns true if it moved
function move(g, src, dst) {
    var cards = taken(g, src);
    if (!cards.length) return false;
    if (dst.to === "found") {
        if (cards.length !== 1 || !fitsFoundation(cards[0], g.found[dst.col])) return false;
        if (src.from === "found" && src.col === dst.col) return false;
        _remove(g, src, 1);
        g.found[dst.col].push(cards[0]);
    } else {
        if (src.from === "tab" && src.col === dst.col) return false;
        if (!fitsTableau(cards[0], g.tab[dst.col])) return false;
        _remove(g, src, cards.length);
        g.tab[dst.col] = g.tab[dst.col].concat(cards);
    }
    g.moves++;
    return true;
}

// a double-click: to a foundation if it fits, else the first tableau column it fits
function autoMove(g, src) {
    var cards = taken(g, src);
    if (!cards.length) return false;
    if (cards.length === 1)
        for (var f = 0; f < 4; f++) if (move(g, src, { to: "found", col: f })) return true;
    for (var c = 0; c < 7; c++) if (move(g, src, { to: "tab", col: c })) return true;
    return false;
}

function won(g) {
    return g.found.every(function (p) { return p.length === 13; });
}

// every card face up and the stock and waste empty: the rest is mechanical
function canFinish(g) {
    return !won(g) && g.stock.length === 0 && g.waste.length === 0
        && g.tab.every(function (p) { return p.every(function (c) { return c.up; }); });
}

// play the cards up to the foundations, lowest first; returns the moves made
function finish(g) {
    var made = 0, moved = true;
    while (moved) {
        moved = false;
        for (var c = 0; c < 7 && !moved; c++)
            if (g.tab[c].length)
                for (var f = 0; f < 4 && !moved; f++)
                    if (move(g, { from: "tab", col: c }, { to: "found", col: f })) { moved = true; made++; }
    }
    return made;
}
