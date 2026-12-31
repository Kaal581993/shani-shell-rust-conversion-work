.pragma library
// The mode a laptop's built-in panel runs on battery: the same resolution, at the
// lowest refresh of 59 Hz or more - only when it has a faster one to step down from.
// "" = leave it as configured. Plain JS, so tests/test_display_modes.py runs it.

function internal(name) {
    return /^(eDP|LVDS|DSI)/.test(name || "");
}

// Which screens show what, for the display switch (Super+P). outputs: [{ name, on, x,
// width }]; how: "extend" | "mirror" | "first" | "second". The first screen is the
// built-in one, else the leftmost. Returns { changes: [{ name, patch }], mirror:
// { target, source } | null }, or null when there is only one screen.
function arrangement(outputs, how) {
    const all = Array.from(outputs || []);
    if (all.length < 2)
        return null;
    const first = all.find(o => internal(o.name)) || all.slice().sort((a, b) => (b.on - a.on) || (a.x - b.x))[0];
    const rest = all.filter(o => o.name !== first.name);
    const changes = [];
    const turn = (o, on) => { if (o.on !== on) changes.push({ name: o.name, patch: { off: !on } }); };
    if (how === "first") {
        turn(first, true);
        rest.forEach(o => turn(o, false));
    } else if (how === "second") {
        rest.forEach(o => turn(o, true));
        turn(first, false);
    } else {
        // the ones coming on go to the right of what is there
        let edge = all.reduce((m, o) => o.on ? Math.max(m, o.x + o.width) : m, 0);
        for (const o of [first].concat(rest)) {
            if (o.on) continue;
            changes.push({ name: o.name, patch: { off: false, x: edge, y: 0 } });
            edge += o.width;
        }
    }
    return { changes: changes, mirror: how === "mirror" ? { target: rest[0].name, source: first.name } : null };
}
// the arrangement in use now
function arranged(outputs, mirroring) {
    const all = Array.from(outputs || []), on = all.filter(o => o.on);
    if (all.length < 2) return "";
    if (mirroring) return "mirror";
    if (on.length > 1) return "extend";
    const first = all.find(o => internal(o.name)) || all.slice().sort((a, b) => a.x - b.x)[0];
    return on.length && on[0].name === first.name ? "first" : "second";
}

// output: { name, mode: "WxH@R", modes: [{ w, h, r }] }; configured: "WxH@R" or ""
function batteryMode(output, configured) {
    if (!output || !internal(output.name) || !(output.modes || []).length)
        return "";
    const res = (configured || output.mode || "").split("@")[0];
    const same = output.modes.filter(m => m.w + "x" + m.h === res);
    if (!same.some(m => m.r > 61))
        return "";
    const slow = same.filter(m => m.r >= 59).sort((a, b) => a.r - b.r)[0];
    return slow ? slow.w + "x" + slow.h + "@" + slow.r.toFixed(3) : "";
}
