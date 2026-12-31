pragma Singleton
// The file-chooser portal's shell half: bridge/portal.py (org.freedesktop.impl.
// portal.FileChooser) asks for a file - a Flatpak's Open or Save dialog - with an
// id; the shell's own picker shows it; the bridge fetches the answer by that id.
// One picker at a time: a second ask while one is open waits (the bridge keeps
// asking until the picker is free).
import Quickshell
import QtQuick
import Quickshell.Io
import qs.Common

Singleton {
    id: root
    property var answers: ({})            // id -> { paths } | { cancelled }
    property string current: ""           // the id the picker is showing
    // base64 to a byte string (Qt 6.11's array-like Qt.atob: the string form is deprecated)
    function unbase64(text) {
        const bytes = new Uint8Array(Qt.atob(Array.from(text)));
        let out = "";
        for (let i = 0; i < bytes.length; i++)
            out += String.fromCharCode(bytes[i]);
        return out;
    }
    function pick(id, optsJson) {
        if (!id || FilePicker.shown) return;
        // the options come base64-encoded JSON (qs ipc splits arguments at commas)
        let o = {};
        try { o = JSON.parse(decodeURIComponent(escape(root.unbase64(optsJson || "")))); } catch (e) { try { o = JSON.parse(optsJson || "{}"); } catch (e2) {} }
        root.current = id;
        // asked by another app's window: the picker comes up over everything (Ui.closeAll)
        Ui.closeAll();
        FilePicker.open({
            mode: o.mode === "save" ? "save" : o.directory ? "folder" : "open",
            title: o.title || "",
            multiple: !!o.multiple,
            filters: o.filters || [],
            defaultName: o.name || "",
            startPath: o.folder || "",
            onPicked: paths => { root._answer(id, { paths: paths }); },
            onCancelled: () => { root._answer(id, { cancelled: true }); }
        });
    }
    function _answer(id, a) {
        const m = Object.assign({}, root.answers); m[id] = a; root.answers = m;
        if (root.current === id) root.current = "";
    }
    // the answer, once; "" only while this id is the one being chosen. Any
    // other unanswered id is busy: another app's picker is up, and the bridge
    // must keep asking instead of waiting on an answer that will never come.
    function result(id) {
        const a = root.answers[id];
        if (!a) return root.current === id || (root.asking && root.asking.id === id) ? "" : JSON.stringify({ busy: true });
        const m = Object.assign({}, root.answers); delete m[id]; root.answers = m;
        return JSON.stringify(a);
    }
    function cancel(id) {
        if (root.current === id) FilePicker.cancel();
        if (root.asking && root.asking.id === id) root.answerShortcuts(null);
    }

    // ---- an app's own shortcuts (bridge/portal_shortcuts.py) ----------------------
    // { id, app, shortcuts: [{ id, description, key }] } while the person is asked
    // (Modules/Portal/AppShortcuts); one at a time, as the picker
    property var asking: null
    function askShortcuts(id, optsJson) {
        if (!id || root.asking) return;
        let o = {};
        try { o = JSON.parse(decodeURIComponent(escape(root.unbase64(optsJson || "")))); } catch (e) { return; }
        root.asking = { id: id, app: String(o.app || ""), shortcuts: Array.from(o.shortcuts || []) };
    }
    // keys: { shortcut id: "Ctrl+F9" | "" }; null: not now, the app may ask again
    function answerShortcuts(keys) {
        if (!root.asking) return;
        const id = root.asking.id;
        root.asking = null;
        root._answer(id, keys ? { keys: keys } : { cancelled: true });
        if (keys) kept.restart();
    }
    // the first app's answer makes the file, which a watch on a missing file does not see
    Timer { id: kept; interval: 1200; onTriggered: keptFile.reload() }
    function appName(app) {
        if (!app) return Tr.t("An app");
        const e = DesktopEntries.byId(app) || DesktopEntries.heuristicLookup(app);
        return e ? e.name : app;
    }
    // what was allowed: [{ app, shortcuts: [{ id, description, key }] }]
    readonly property var shortcutApps: Object.keys(root._kept).sort().map(app => ({
        app: app, shortcuts: Object.keys(root._kept[app] || {}).map(id => Object.assign({ id: id, key: "", description: id }, root._kept[app][id])) }))
    property var _kept: ({})
    function forgetShortcuts(app) {
        const m = Object.assign({}, root._kept);
        delete m[app];
        root._kept = m;
        keptFile.setText(JSON.stringify(m, null, 1));     // the bridge watches it and gives the keys back
    }
    FileView {
        id: keptFile
        path: Quickshell.env("SHANI_APP_SHORTCUTS") || ((Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")) + "/shani-shell/app-shortcuts.json")
        watchChanges: true
        atomicWrites: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            let m = {};
            try { m = JSON.parse(text()); } catch (e) {}
            root._kept = m && typeof m === "object" && !Array.isArray(m) ? m : ({});
        }
        onLoadFailed: root._kept = ({})
    }
}
