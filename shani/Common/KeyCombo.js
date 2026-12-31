.pragma library
// A key press as niri names it ("Mod+Shift+F9"), for every place that asks
// "press the keys": Settings > Keyboard shortcuts and an app's own shortcuts
// (Modules/Portal). "" while it is not a shortcut yet: a modifier on its own, or
// a bare letter, which would then not type anywhere.
var NAMES = {};
NAMES[Qt.Key_Space] = "Space"; NAMES[Qt.Key_Return] = "Return"; NAMES[Qt.Key_Tab] = "Tab"; NAMES[Qt.Key_Backtab] = "Tab";
NAMES[Qt.Key_Left] = "Left"; NAMES[Qt.Key_Right] = "Right"; NAMES[Qt.Key_Up] = "Up"; NAMES[Qt.Key_Down] = "Down";
NAMES[Qt.Key_Home] = "Home"; NAMES[Qt.Key_End] = "End"; NAMES[Qt.Key_PageUp] = "Page_Up"; NAMES[Qt.Key_PageDown] = "Page_Down";
NAMES[Qt.Key_Delete] = "Delete"; NAMES[Qt.Key_Insert] = "Insert"; NAMES[Qt.Key_Comma] = "Comma"; NAMES[Qt.Key_Period] = "Period";
NAMES[Qt.Key_Slash] = "Slash"; NAMES[Qt.Key_Minus] = "Minus"; NAMES[Qt.Key_Equal] = "Equal"; NAMES[Qt.Key_Semicolon] = "Semicolon";
NAMES[Qt.Key_Apostrophe] = "Apostrophe"; NAMES[Qt.Key_BracketLeft] = "BracketLeft"; NAMES[Qt.Key_BracketRight] = "BracketRight";
NAMES[Qt.Key_Backslash] = "Backslash"; NAMES[Qt.Key_QuoteLeft] = "Grave";

function keyName(key) {
    if ((key >= Qt.Key_A && key <= Qt.Key_Z) || (key >= Qt.Key_0 && key <= Qt.Key_9))
        return String.fromCharCode(key);
    if (key >= Qt.Key_F1 && key <= Qt.Key_F24)
        return "F" + (key - Qt.Key_F1 + 1);
    return NAMES[key] || "";
}

function from(e) {
    const k = keyName(e.key);
    if (k === "")
        return "";
    const mods = [];
    if (e.modifiers & Qt.MetaModifier) mods.push("Mod");
    if (e.modifiers & Qt.ControlModifier) mods.push("Ctrl");
    if (e.modifiers & Qt.AltModifier) mods.push("Alt");
    if (e.modifiers & Qt.ShiftModifier) mods.push("Shift");
    if (!mods.some(m => m !== "Shift") && !/^F\d+$/.test(k))
        return "";
    return mods.concat([k]).join("+");
}

// the same keys in any order, and Mod = Super
function norm(k) {
    return String(k || "").toLowerCase().replace(/\bsuper\b/, "mod").split("+").sort().join("+");
}
function pretty(k) {
    return String(k || "").replace(/\bMod\b/, "Super").replace(/_/g, " ").replace(/\+/g, " + ");
}
