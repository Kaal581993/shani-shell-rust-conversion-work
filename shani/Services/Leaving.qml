pragma Singleton
// Logging out, restarting and shutting down, without losing work. The desktop
// used to end under the apps: niri quits, their connection drops, and an editor
// with an unsaved letter was never even asked. Now every window is asked to
// close first, as its own close button would; each app shows its own "Save
// changes?", and the session ends by itself once the last one is gone. What
// still holds it up is named in Modules/Leaving, with a way back and a way on.
// The shell's own apps live in this process: only their unsaved work counts.
import Quickshell
import QtQuick
import qs.Common

Singleton {
    id: root
    property string kind: ""              // "" | "logout" | "reboot" | "poweroff" | "firmware"
    property bool slow: false             // some took more than a moment: the card shows
    property var asked: []                // the ids of the windows asked to close
    readonly property bool active: kind !== ""

    readonly property var left: Object.values(Niri.windows).filter(w => root.asked.indexOf(w.id) >= 0)
    readonly property var ownUnsaved: (TextDocs.unsaved > 0 ? [Tr.t("Text Editor")] : []).concat(Paint.dirty ? [Tr.t("Paint")] : [])
    // who is waited for, by the name a person knows, each once
    readonly property var waiting: {
        const out = root.ownUnsaved.slice();
        for (const w of root.left) {
            const e = DesktopEntries.byId(w.app_id) || DesktopEntries.heuristicLookup(w.app_id);
            const name = e ? e.name : (w.title || w.app_id);
            if (out.indexOf(name) < 0) out.push(name);
        }
        return out;
    }

    function start(what) {
        if (active) return;
        Reopen.hold();                    // the apps open now, before they close, are the ones to reopen
        asked = Object.values(Niri.windows).filter(w => w.app_id !== "org.quickshell" && !w.shell).map(w => w.id);
        slow = false;
        kind = what;
        for (const id of asked) Niri.action("close-window", "--id", String(id));
    }
    function cancel() {
        kind = ""; asked = []; slow = false;
        Reopen.release();
    }
    function go() {
        const what = kind;
        if (what === "") return;
        kind = ""; asked = []; slow = false;
        const stand = Quickshell.env("SHANI_LEAVE_COMMAND");      // the tests' stand-in for the end of the session
        if (stand) { Quickshell.execDetached([stand, what]); Reopen.release(); }
        else Power.end(what);
    }
    // the first window still open, brought forward: its question may be behind others
    function show() { if (left.length) Niri.focusWin(left[0]); }

    Timer {
        interval: 200; repeat: true
        running: root.active
        property int ticks: 0
        onRunningChanged: ticks = 0
        onTriggered: {
            ticks++;
            // one look at least: the closing is asked through niri, not done here
            if (ticks > 1 && root.waiting.length === 0) { root.go(); return; }
            // locked, nobody can answer: ten seconds to save by themselves, as a shutdown allows
            if (Lock.locked && ticks >= 50) { root.go(); return; }
            if (ticks === 8) { root.slow = true; root.show(); }
        }
    }
}
