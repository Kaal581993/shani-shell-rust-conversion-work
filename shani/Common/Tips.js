.pragma library
// One tip a day for the desktop's Tip widget: short, true of this desktop, and
// each with what to press. The keys are the shipped niri config's binds
// (shani-desktop-niri's config.kdl); tests/test_tips.py checks every one.
// The day picks the tip, so it is the same all day and changes at midnight.

var tips = [
    { text: "Press Super+V to paste something you copied earlier.", keys: "Mod+V" },
    { text: "Super+S lets you select part of the screen to copy its text or ask about it.", keys: "Mod+S" },
    { text: "Super+Period opens the emoji picker in any text field.", keys: "Mod+Period" },
    { text: "Super+D shows the desktop; press it again to bring the windows back.", keys: "Mod+D" },
    { text: "Super+X opens the Ring: the things you use most, in a circle under the pointer.", keys: "Mod+X" },
    { text: "Super+Grave drops a terminal down from the top of the screen.", keys: "Mod+Grave" },
    { text: "Super+Alt+S reads the selected text aloud.", keys: "Mod+Alt+S" },
    { text: "Super+Alt+C turns on live captions for anything that plays sound.", keys: "Mod+Alt+C" },
    { text: "Super+Alt+Z magnifies the part of the screen around the pointer.", keys: "Mod+Alt+Z" },
    { text: "Super+Alt+D lets you draw on the screen, to point something out.", keys: "Mod+Alt+D" },
    { text: "Super+Z offers window layouts: two side by side, three columns and more.", keys: "Mod+Z" },
    { text: "Super+Shift+V lets a window float above the others, or puts it back in the row.", keys: "Mod+Shift+V" },
    { text: "Super+Shift+W opens writing tools for the selected text: shorter, friendlier, fixed.", keys: "Mod+Shift+W" },
    { text: "Super+A asks Chronoa, in your own words.", keys: "Mod+A" },
    { text: "Super+N shows your notifications.", keys: "Mod+N" },
    { text: "Super+Shift+Slash lists every keyboard shortcut, and the open app's own.", keys: "Mod+Shift+Slash" },
    { text: "Super+L locks the screen when you step away.", keys: "Mod+L" },
    { text: "Super+Space finds apps, files and settings - and answers sums like 12*12.", keys: "Mod+Space" },
    { text: "Super+I opens Settings; type in its search to find any switch.", keys: "Mod+I" },
    { text: "Alt+Tab switches between your windows.", keys: "Alt+Tab" }
];

function dayIndex(date) {
    var d = date || new Date();
    var start = new Date(d.getFullYear(), 0, 1);
    return Math.floor((d - start) / 86400000) + d.getFullYear() * 366;
}

function forDay(date) {
    return tips[dayIndex(date) % tips.length];
}

// the shortcut as a person reads it: Mod+Shift+Slash -> Super + Shift + /
function keyLabel(k) {
    return String(k).replace(/\bMod\b/g, "Super").replace(/\bPeriod\b/g, ".").replace(/\bSlash\b/g, "/")
        .replace(/\bGrave\b/g, "`").replace(/\+/g, " + ");
}
