.pragma library
// Edge swipes on a touch screen (docs/FORM-FACTORS.md, the tablet): which
// swipe a finger made from an edge, by how far it came in and how straight.
// Pure, run in node by tests/test_gestures.py.
//
//   from the bottom -> the launcher       from the top   -> Quick Settings
//   from the left   -> back               from the right -> the overview

var ACTIONS = { bottom: "launcher", top: "quick-settings", left: "back", right: "overview" };
// A classroom board is used standing at one side of it: as Promethean's Unified
// Menu, SMART's and ViewSonic's side toolbars and BenQ's sidebar do, the tools
// (the Ring) come in from whichever side the teacher stands at, the apps from
// the bottom; the top is out of reach, so nothing is there.
var BOARD = { bottom: "launcher", top: "", left: "ring-left", right: "ring-right" };
function boardAction(edge, action) {
    return action ? (BOARD[edge] || "") : "";
}

// edge: where the finger went down; dx, dy: how far it moved (screen pixels,
// y down); min: how far in counts as a swipe (a tap or a short slip is not one)
function classify(edge, dx, dy, min) {
    var inward = { bottom: -dy, top: dy, left: dx, right: -dx }[edge];
    var across = (edge === "top" || edge === "bottom") ? Math.abs(dx) : Math.abs(dy);
    if (inward === undefined || !(inward >= min) || across > inward * 0.75)
        return "";
    return ACTIONS[edge];
}

// A finger has no right button. A long press asks for what the right button
// asks for, and the click that follows on release must not fire as well - the
// menu would open and the item under the finger would open too. One state per
// item, in the QML that owns it:
//
//   property var held: Hold.state()
//   onPressed: Hold.press(held)
//   onPressAndHold: Hold.hold(held)          // then what the right button does
//   onClicked: if (Hold.swallowed(held)) return; ...
function state() {
    return { long: false };
}

function press(s) {
    if (s)
        s.long = false;
}

function hold(s) {
    if (s)
        s.long = true;
}

// true (once) when this click is the end of a long press: swallow it
function swallowed(s) {
    if (!s || !s.long)
        return false;
    s.long = false;
    return true;
}

// A pinch on something that zooms in whole steps (the map's levels): one step
// each time the fingers double (or halve) the distance since the last step.
// scale: the pinch so far (1 at the start); base: the scale at the last step.
// Returns { steps: +1 / -1 / 0, base: the new base }.
function pinchSteps(scale, base) {
    if (!(scale > 0) || !(base > 0))
        return { steps: 0, base: base > 0 ? base : 1 };
    var r = Math.log(scale / base) / Math.LN2;
    if (r >= 1)
        return { steps: 1, base: base * 2 };
    if (r <= -1)
        return { steps: -1, base: base / 2 };
    return { steps: 0, base: base };
}

// A finger swiping a panel away, toward the edge it came from (Quick Settings
// to the right, the quick panel to the right, the launcher down): far enough,
// and more along that way than across it (a scroll is not a swipe away).
// dir: "right" / "left" / "down" / "up"; dx, dy: how far the finger moved.
function dismissed(dir, dx, dy, min) {
    var along = { right: dx, left: -dx, down: dy, up: -dy }[dir];
    var across = (dir === "left" || dir === "right") ? Math.abs(dy) : Math.abs(dx);
    return along !== undefined && along >= min && across <= along * 0.75;
}

// heldMs is time stationary after crossing the swipe threshold, not total
// contact time: neither a slow swipe nor waiting before swiping is a hold.
var HOLD_MS = 400;

function classifyHold(edge, dx, dy, min, heldMs) {
    var swipe = classify(edge, dx, dy, min);
    if (swipe === "" || !(heldMs >= HOLD_MS))
        return swipe;
    return edge === "bottom" ? "overview" : swipe;
}

function startSwipe(x, y) {
    return { x: x, y: y, anchorX: x, anchorY: y, stillSince: null, history: [] };
}

function moveSwipe(s, edge, x, y, min, jitter, now) {
    if (!s)
        return;
    s.history = s.history.slice(-12).concat([[x, y, now]]);
    if (!classify(edge, x - s.x, y - s.y, min)) {
        s.stillSince = null;
        s.anchorX = x;
        s.anchorY = y;
    } else if (s.stillSince === null
               || Math.hypot(x - s.anchorX, y - s.anchorY) > jitter) {
        s.stillSince = now;
        s.anchorX = x;
        s.anchorY = y;
    }
}

function finishSwipe(s, edge, x, y, min, jitter, now) {
    if (!s)
        return "";
    moveSwipe(s, edge, x, y, min, jitter, now);
    // a quick flick that covered part of the way counts for where it was going
    var dx = x - s.x, dy = y - s.y;
    if (!classify(edge, dx, dy, min) && classify(edge, dx, dy, min * 0.35)) {
        var v = velocity(s.history, now);
        return classify(edge, dx + project(v.x), dy + project(v.y), min);
    }
    return classifyHold(edge, x - s.x, y - s.y, min,
                        s.stillSince === null ? 0 : now - s.stillSince);
}

// ---- flicks: where the finger was going, not only where it let go ----------
// px per second over the last 100 ms of a [[x, y, ms] ...] history. A finger
// that stopped before lifting has no speed, so a pause is never a flick.
function velocity(history, now) {
    var h = (history || []).filter(function (p) { return now - p[2] <= 100; });
    if (h.length === 0)
        return { x: 0, y: 0 };
    var a = h[0], b = h[h.length - 1], dt = b[2] - a[2];
    // a slow frame hands a whole flick over in one lump, all stamped alike: the
    // speed is then that of the whole of it, if the whole of it was quick
    if (dt < 16 && now - history[0][2] <= 400) {
        a = history[0];
        dt = Math.max(16, now - a[2]);
    }
    return dt > 0 ? { x: (b[0] - a[0]) * 1000 / dt, y: (b[1] - a[1]) * 1000 / dt } : { x: 0, y: 0 };
}

// how much further something moving at v would coast (px)
function project(v) { return v / 1000 * 0.99 / (1 - 0.99); }

// past its end a thing follows the finger less and less, never stopping dead
function rubberband(over, size) {
    var o = Math.abs(over);
    return size > 0 ? (over < 0 ? -1 : 1) * o * size * 0.55 / (size + 0.55 * o) : 0;
}

// The home bar of a phone: up is home, along it the app before (right) or
// after (left). dx, dy: how far the finger went; v: its speed when it let go.
function homeBar(dx, dy, v, min) {
    if (Math.hypot(dx, dy) < min / 4)
        return "";
    var x = dx + project(v.x), y = dy + project(v.y);
    if (-y >= min && -y >= Math.abs(x))
        return "home";
    if (Math.abs(x) >= min && Math.abs(x) > Math.abs(y))
        return x > 0 ? "app-before" : "app-after";
    return "";
}

// What a finger dragging over a playing video changes, settled by its first
// real movement: along it the position, up and down the brightness (left half)
// or the volume (right half).
function videoDrag(x, dx, dy, width, slop) {
    if (Math.max(Math.abs(dx), Math.abs(dy)) < slop)
        return "";
    if (Math.abs(dx) >= Math.abs(dy))
        return "seek";
    return x < width / 2 ? "brightness" : "volume";
}
