.pragma library
// A pen on the board (Modules/Whiteboard; docs/FORM-FACTORS.md, the board):
// how wide its line is from how hard it presses, and which touches are a
// resting hand rather than a finger writing. Pure, tested in node
// (tests/test_pen.py).

// pressure 0..1 from a pen: light is thin, hard is thick (0.35x to 1.65x the
// chosen width); the mouse and fingers report no pressure (0) or always 1:
// the chosen width
function width(base, pressure, isPen) {
    if (!isPen || !(pressure > 0))
        return base;
    var p = Math.min(1, pressure);
    return base * (0.35 + 1.3 * p);
}

// a touch is a palm (or a sleeve, a forearm) when its contact is broad: a
// finger's is ~10-20 mm, a resting hand's several times that. maxPx: the
// broadest a finger may be, in the panel's pixels.
function isPalm(diameterW, diameterH, maxPx) {
    return Math.max(diameterW || 0, diameterH || 0) > maxPx;
}

// what the board ignores: every touch while the pen is on the board or just
// above it (the hand holding it rests there), and a palm at any time
function rejectTouch(penNear, diameterW, diameterH, maxPx) {
    return !!penNear || isPalm(diameterW, diameterH, maxPx);
}

// A resting hand on a panel that does not say how broad a contact is (most
// infrared boards): it lands as several contacts close together at almost the
// same moment, where fingers writing - one person's or a class's - land one by
// one or far apart. Which of the touches now down are a hand:
//   - a broad one, however it came (it may grow after it lands)
//   - three or more within `reach` of one another that landed within 150 ms
//   - one that lands beside a contact already known to be the hand
// down: [{ id, x, y, at, w, h, hand }]; at: ms when it landed. Returns the ids.
var TOGETHER_MS = 150;
function hands(down, maxPx, reach) {
    function near(a, b, r) { return Math.hypot(a.x - b.x, a.y - b.y) <= r; }
    var hand = {};
    down.forEach(function (t) {
        if (t.hand || isPalm(t.w, t.h, maxPx))
            hand[t.id] = true;
        var group = down.filter(function (o) { return Math.abs(o.at - t.at) <= TOGETHER_MS && near(o, t, reach / 2); });
        if (group.length >= 3)
            group.forEach(function (o) { hand[o.id] = true; });
    });
    down.forEach(function (t) {
        // half the reach: the finger that writes above its own resting hand is further
        if (!hand[t.id] && down.some(function (o) { return o.id !== t.id && hand[o.id] && t.at >= o.at && near(o, t, reach / 4); }))
            hand[t.id] = true;
    });
    return down.filter(function (t) { return hand[t.id]; }).map(function (t) { return t.id; });
}
