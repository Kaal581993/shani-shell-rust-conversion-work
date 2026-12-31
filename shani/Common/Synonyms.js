.pragma library
// The words people already have for things, and where those things are here.
//
// Someone coming from another computer types "task manager" or "time machine";
// someone with a problem types "wifi keeps disconnecting". The app, the setting
// and the guide page all exist, under names they do not know yet. The launcher
// and Settings' search both ask this list, so a word is taught in one place.
//
//   say:  what may be typed (never shown on screen)
//   go:   what to offer - the exact name of an app, a launcher action, a
//         setting (SettingsIndex) or a Settings page
//   read: pages of the guide, [page, heading, title]; the heading is the one
//         on the page ("" for its top), and the title is what the row says
//
// tests/test_synonyms.py checks every name in `go` against the real apps,
// actions and settings, and every page and heading against shani-docs.
var list = [
    // ---- other systems' names for our apps and pages
    { say: ["task manager", "activity monitor", "end task", "kill process", "resource monitor"], go: ["System Monitor"] },
    { say: ["file explorer", "windows explorer", "finder", "my computer", "this pc", "recycle bin", "explorer"], go: ["Files"] },
    { say: ["control panel", "system preferences", "system settings"], go: ["Settings", "Shell settings"] },
    { say: ["device manager", "drivers", "install driver"], go: ["Hardware & drivers", "Kernel modules"] },
    { say: ["disk utility", "disk management", "format usb", "format drive", "partition"], go: ["Disks"] },
    { say: ["event viewer", "system log", "error log"], go: ["Logs", "Journal"], read: [["troubleshooting", "Reading the System Journal", "Reading the system journal"]] },
    { say: ["keychain", "credential manager", "saved passwords", "password manager"], go: ["Passwords and Keys"] },
    { say: ["time machine", "file history", "restore deleted file", "recover file"], go: ["Earlier versions of my files", "Backup"] },
    { say: ["app store", "microsoft store", "play store", "software center", "add or remove programs", "programs and features",
            "uninstall", "remove app", "install program", "install app", "winget", "apt install", "warehouse"], go: ["Software"] },
    { say: ["pacman", "yay", "aur"], go: ["Software"], read: [["troubleshooting", "Can't Install a Package with pacman", "Why pacman cannot install a package"]] },
    { say: ["exe", "msi", "windows program", "windows app", "wine"], go: ["Software"], read: [["software/bottles", "Installing Windows Software", "Installing Windows software"]] },
    { say: ["snipping tool", "snip", "print screen", "screen capture"], go: ["Screenshot"] },
    { say: ["action centre", "action center", "notification centre", "notification center"], go: ["Notifications"] },
    { say: ["mission control", "alt tab", "task view"], go: ["Switch windows"] },
    { say: ["login items", "startup programs", "run at startup", "autostart"], go: ["Startup apps"] },
    { say: ["focus assist", "do not disturb", "silent mode"], go: ["Do Not Disturb", "Do not disturb"] },
    { say: ["night shift", "true tone", "blue light"], go: ["Night light"] },
    { say: ["airdrop", "quick share", "nearby share"], go: ["Nearby Share", "Sharing"] },
    { say: ["airplay", "miracast", "chromecast", "wireless display"], go: ["Cast screen"] },
    { say: ["remote desktop", "rdp", "vnc", "screen sharing", "share screen"], go: ["Sharing"] },
    { say: ["kde connect", "phone link", "link phone", "pair phone"], go: ["Devices"] },
    { say: ["parental controls", "family safety", "child account"], go: ["Screen time", "Users"] },
    { say: ["docker", "podman", "distrobox", "toolbox"], go: ["Containers"] },
    { say: ["android apps", "waydroid", "apk"], go: ["Containers"], read: [["software/waydroid", "Installing Android Apps", "Installing Android apps"]] },
    { say: ["vmware", "virtualbox", "hyper-v", "virtual machine"], go: ["Virtualization", "Containers"] },
    { say: ["narrator", "voiceover", "read screen"], go: ["Accessibility settings", "Screen reader"] },
    { say: ["on-screen keyboard", "virtual keyboard", "touch keyboard"], go: ["Screen keyboard", "Keyboard & input"] },
    { say: ["high contrast", "colour blind", "color blind"], go: ["Accessibility settings", "High contrast"] },
    { say: ["trackpad", "natural scrolling", "scroll direction", "stylus", "pen"], go: ["Keyboard & input"] },
    { say: ["hindi", "marathi", "input method", "ime", "type in another language"], go: ["Keyboard & input", "Date & language"] },
    { say: ["file associations", "open with", "default program", "default programs"], go: ["Default apps"] },
    { say: ["camera access", "microphone access", "app permissions", "flatpak permissions"], go: ["Privacy", "Default apps"] },
    { say: ["system information", "serial number", "computer name", "specs", "what version"], go: ["About this computer", "About"] },
    { say: ["game mode", "gamemode", "steam"], go: ["Games"] },
    { say: ["hibernate", "sleep mode"], go: ["Power settings", "Power"] },
    { say: ["hotspot", "tethering"], go: ["Network settings", "Hotspot name"] },
    { say: ["second screen", "second monitor", "extend display", "projector"], go: ["Displays"] },

    // ---- the system: updates, going back, starting over
    { say: ["windows update", "software update", "system update", "update system", "check for updates"], go: ["Updates"] },
    { say: ["roll back", "rollback", "undo update", "previous version", "restore point", "system restore", "broken update", "bad update"],
      go: ["Updates", "Boot & Recovery"], read: [["updates/system", "Rolling Back", "Going back to the version before"]] },
    { say: ["reset this pc", "factory reset", "start over", "erase everything"], go: ["Maintenance"], read: [["updates/shani-reset", "What Gets Wiped", "What a reset removes, and what it keeps"]] },
    { say: ["report a bug", "bug report", "send feedback"], go: ["Maintenance"], read: [["troubleshooting", "Gathering Logs for Bug Reports", "What to send with a bug report"]] },
    { say: ["crash", "crashed", "app closes"], go: ["Logs"], read: [["troubleshooting", "A Flatpak App Fails to Launch or Behaves Unexpectedly", "An app will not start or misbehaves"]] },

    // ---- security
    { say: ["bitlocker", "filevault", "disk encryption", "unlock disk", "tpm", "recovery key"], go: ["Security", "Encryption and boot"], read: [["security/tpm2", "", "Unlocking the disk with the TPM"]] },
    { say: ["passphrase", "disk password", "encryption password"], go: ["Security", "Encryption and boot"], read: [["troubleshooting", "Forgot LUKS Passphrase", "Forgotten the disk's passphrase"]] },
    { say: ["touch id", "fingerprint", "fingerprint login"], go: ["Your account"], read: [["security/fingerprint-login", "", "Signing in with a fingerprint"]] },
    { say: ["windows hello", "face id", "face unlock"], go: ["Your account"] },
    { say: ["forgot password", "reset password", "change password"], go: ["Your account", "Users"] },
    { say: ["windows defender", "antivirus", "virus", "malware"], go: ["Security"], read: [["security/features", "", "What protects this computer"]] },

    // ---- something is wrong
    { say: ["no sound", "no audio", "sound", "audio", "speakers not working"], go: ["Sound effects", "Sound"], read: [["troubleshooting", "No Audio at Boot", "No sound after starting up"]], problem: true },
    { say: ["microphone", "mic"], go: ["Privacy", "Sound"], read: [["troubleshooting", "Microphone Not Working in Flatpak Apps", "The microphone does not work in an app"]], problem: true },
    { say: ["bluetooth", "headphones", "earbuds"], go: ["Devices"], read: [["troubleshooting", "Device Pairs But Won't Connect", "A Bluetooth device pairs but will not connect"]], problem: true },
    { say: ["wifi", "wi-fi", "internet", "no internet", "no connection", "wifi disconnects"], go: ["Network settings", "Network"], read: [["troubleshooting", "Wi-Fi Disconnects Frequently", "Wi-Fi keeps disconnecting"]], problem: true },
    { say: ["printer", "printing"], go: ["Printers"], problem: true },
    { say: ["black screen", "blank screen"], go: ["Hardware & drivers"], read: [["troubleshooting", "Black Screen After Update (GPU / NVIDIA)", "A black screen after an update"]] },
    { say: ["nvidia", "graphics card"], go: ["Hardware & drivers"], read: [["troubleshooting", "NVIDIA GPU Not Detected", "An NVIDIA card is not found"]] },
    { say: ["screen tearing", "tearing", "flicker"], go: ["Displays"], read: [["troubleshooting", "Display Tearing (AMD/Intel)", "The picture tears"]] },
    { say: ["external monitor", "monitor", "hdmi"], go: ["Displays"], read: [["troubleshooting", "External Monitor Not Detected", "A monitor is not found"]], problem: true },
    { say: ["disk full", "not enough space", "storage full", "low disk space", "free up space", "disk cleanup"], go: ["Disk Usage", "Storage"], read: [["troubleshooting", "Disk Filling Up Unexpectedly", "The disk keeps filling up"]] }
];

// Words that say "something is wrong" or only make a sentence. Dropped before
// matching, so "my wifi is not working" is about wifi; that it is a problem
// still counts: an everyday word like "bluetooth" (marked `problem`) already
// finds its settings, and gets its guide page only when something is wrong.
var filler = ["my", "the", "a", "an", "is", "are", "was", "be", "how", "do", "does", "did", "i", "to", "can", "in", "on", "of", "for",
              "it", "its", "and", "with", "me", "please", "help", "where", "what", "why", "use", "get", "keeps", "again", "change", "set", "turn", "off", "make"];
var trouble = ["not", "cant", "cannot", "wont", "doesnt", "isnt", "dont", "didnt", "working", "work", "works", "broken", "fix", "problem", "problems",
               "issue", "issues", "fails", "failed", "failing", "stopped", "error", "connecting", "connect", "detected", "found", "missing", "disconnects", "disconnecting"];

// punctuation by its codes: Qt's engine takes \p{L} and quietly never matches it
function _words(text) {
    return String(text || "").toLowerCase().replace(/['’]/g, "").split(/[\s!-\/:-@\[-`{-~\u00a1-\u00bf\u2010-\u206f]+/).filter(function (w) { return w.length > 0; });
}
function _key(text) {
    var all = _words(text);
    var some = all.filter(function (w) { return filler.indexOf(w) < 0 && trouble.indexOf(w) < 0; });
    return some.length ? some : all;      // "work" alone is still a word
}

var _said = null;      // each saying's words, split once
function _prepare() {
    if (!_said)
        _said = list.map(function (e) { return e.say.map(function (s) { var w = _words(s); return { plain: w.join(" "), words: w }; }); });
}

// how well an entry answers what was typed: 0 not at all, 3 the very words,
// 2 the start of them (still typing), 1 its words somewhere in a sentence
function _fits(said, plain, all) {
    var best = 0;
    for (var i = 0; i < said.length; i++) {
        var s = said[i];
        if (s.plain === plain)
            return 3;
        if (plain.length >= 4 && s.plain.indexOf(plain) === 0)
            best = Math.max(best, 2);
        else if (s.words.every(function (w) { return all.indexOf(w) >= 0; }))
            best = Math.max(best, 1);
    }
    return best;
}

// What was typed → { go: [names], read: [{ page, heading, title }], words }.
// `words` is the query without the sentence around it, "" when that changes
// nothing: "bluetooth not working" is then searched for as "bluetooth".
function find(query) {
    var none = { go: [], read: [], words: "" };
    var all = _words(query);
    var plain = all.join(" ");
    if (plain.length < 3)
        return none;
    _prepare();
    var words = _key(query);
    var wrong = all.some(function (w) { return trouble.indexOf(w) >= 0 || w === "no"; });
    var hits = [];
    for (var i = 0; i < list.length; i++) {
        var fit = _fits(_said[i], plain, all);
        if (fit > 0 && (!list[i].problem || wrong))
            hits.push({ e: list[i], fit: fit, order: i });
    }
    hits.sort(function (a, b) { return b.fit - a.fit || a.order - b.order; });
    var out = { go: [], read: [], words: words.join(" ") === plain ? "" : words.join(" ") };
    hits.slice(0, 3).forEach(function (h) {
        h.e.go.forEach(function (g) { if (out.go.indexOf(g) < 0) out.go.push(g); });
        (h.e.read || []).forEach(function (r) {
            if (!out.read.some(function (x) { return x.page === r[0] && x.heading === r[1]; }))
                out.read.push({ page: r[0], heading: r[1], title: r[2] });
        });
    });
    return out;
}
