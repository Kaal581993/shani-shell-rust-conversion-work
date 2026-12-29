pragma Singleton
// What the machine's administrator decided, on top of the person's settings.
//
// /etc/shani-shell/policy.json and /etc/shani-shell/policy.d/*.json, read in
// that order (later files win, key by key):
//
//   { "defaults": { "dock": false },             // a starting value: still theirs to change
//     "locked":   { "nightLight": true },         // the value, and no way to change it
//     "reasons":  { "nightLight": "Required on shared screens." },
//     "reason":   "Managed by the IT team - ask them to change it." }
//
// The person controls their desktop unless something here says otherwise, and
// a restriction covers only the keys it names. A file counts only when root
// owns it and nobody else can write it: a policy anyone could write is not the
// administrator's. SHANI_SHELL_POLICY points at another file (the suite uses
// it); such a file can lock only this person's own settings, which grants
// nothing. Policy can take a choice away, never add a capability - every key
// is a setting the person could already set to that value themselves.
//
// Settings applies it: defaults go under the person's file, locked values over
// it, and a locked value is put back whatever wrote it (a Settings page, a
// Quick Settings tile, IPC, a hand edit of settings.json). Rows that name their
// key (`setting:`) show the lock and the reason instead of a control that
// silently springs back.
import Quickshell
import Quickshell.Io
import QtQuick
import "FilePaths.js" as FilePaths
import Qt.labs.folderlistmodel

Singleton {
    id: root

    readonly property string override: Quickshell.env("SHANI_SHELL_POLICY") || ""
    readonly property string path: root.override || "/etc/shani-shell/policy.json"
    readonly property string dir: root.path.substring(0, root.path.lastIndexOf("/")) + "/policy.d"

    property var defaults: ({})
    property var locked: ({})
    property var reasons: ({})
    property string reason: ""
    property var sources: []          // the files that counted, in order
    property var ignored: []          // files skipped for their owner or mode, with why
    property bool loaded: false

    readonly property int lockedCount: Object.keys(root.locked).length

    function isLocked(key) { return !!key && Object.prototype.hasOwnProperty.call(root.locked, key); }
    function lockedValue(key) { return root.locked[key]; }
    // plain words for a locked setting: its own reason, the general one, or the fact
    function why(key) {
        return root.reasons[key] || root.reason || Tr.t("Set by your administrator");
    }

    function reload() { read.running = false; read.running = true; }

    // One record per file: \x1e path \x1f verdict \x1f contents. The owner and
    // mode are checked here, by stat, not trusted from the name.
    Process {
        id: read
        command: ["sh", "-c",
            'for f in "$1" "$2"/*.json; do [ -f "$f" ] || continue; ' +
            // owner: root, except for an override file (the suite's, or one
            // that can only lock this person's own settings); never writable
            // by anyone else, override or not
            'v=ok; o=$(stat -c %u "$f"); m=$(stat -c %a "$f"); ' +
            '[ -n "$3" ] || [ "$o" = 0 ] || v="not owned by root"; ' +
            'case "$m" in *[2367]?|*[2367]) v="writable by others";; esac; ' +
            'printf "\\036%s\\037%s\\037" "$f" "$v"; cat "$f"; done',
            "sh", root.path, root.dir, root.override]
        stdout: StdioCollector {
            onStreamFinished: root.apply(text)
        }
    }

    function apply(text) {
        const d = {}, l = {}, r = {};
        let general = "";
        const used = [], skipped = [];
        for (const rec of text.split("\x1e")) {
            if (!rec)
                continue;
            const parts = rec.split("\x1f");
            if (parts.length < 3)
                continue;
            const file = parts[0], verdict = parts[1], body = parts.slice(2).join("\x1f");
            if (verdict !== "ok") {
                skipped.push(file + ": " + verdict);
                continue;
            }
            let p;
            try {
                p = JSON.parse(body);
            } catch (e) {
                skipped.push(file + ": not valid JSON");
                continue;
            }
            if (!p || typeof p !== "object")
                continue;
            Object.assign(d, p.defaults || {});
            Object.assign(l, p.locked || {});
            Object.assign(r, p.reasons || {});
            if (typeof p.reason === "string" && p.reason)
                general = p.reason;
            used.push(file);
        }
        root.defaults = d;
        root.locked = l;
        root.reasons = r;
        root.reason = general;
        root.sources = used;
        root.ignored = skipped;
        root.loaded = true;
        if (skipped.length)
            console.warn("policy: ignored " + skipped.join("; "));
    }

    // policy.json is watched, and so is policy.d: a file added, replaced or
    // removed there (the fleet agent writes 50-fleet.json by renaming a
    // finished file into place) applies within a second, with no sign-out.
    // The package ships the empty folder, because a folder that does not exist
    // cannot be watched.
    FileView {
        path: root.path
        watchChanges: true
        printErrors: false
        onFileChanged: root.reload()
    }
    FolderListModel {
        id: dropIns
        folder: FilePaths.fileUrl(root.dir)
        nameFilters: ["*.json"]
        showDirs: false
        showHidden: false
        onCountChanged: settle.restart()
        onRowsInserted: settle.restart()
        onRowsRemoved: settle.restart()
        onDataChanged: settle.restart()
        onModelReset: settle.restart()
    }
    // one read for a burst of changes (a rename is a remove and an insert)
    Timer {
        id: settle
        interval: 300
        onTriggered: root.reload()
    }
    Component.onCompleted: root.reload()
}
