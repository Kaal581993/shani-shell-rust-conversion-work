.pragma library
// One picture across every screen: where the whole picture lies, seen from one
// of them. screens: [{ x, y, width, height }], as the desktop is laid out.
// Off, or with one screen, it is the screen itself.
function area(screens, own, on) {
    var alone = { x: 0, y: 0, width: own.width, height: own.height };
    if (!on || !screens || screens.length < 2)
        return alone;
    var l = own.x, t = own.y, r = own.x + own.width, b = own.y + own.height;
    for (var i = 0; i < screens.length; i++) {
        var s = screens[i];
        l = Math.min(l, s.x);
        t = Math.min(t, s.y);
        r = Math.max(r, s.x + s.width);
        b = Math.max(b, s.y + s.height);
    }
    return { x: l - own.x, y: t - own.y, width: r - l, height: b - t };
}
