pragma Singleton
// "Files stopped unexpectedly": an app of this person's that crashed is said by
// name, once. systemd-coredump records each crash in the journal (MESSAGE_ID
// below); one journalctl follows those entries for this user's own programs -
// no poll, nothing at rest. Settings > Notifications, "Tell me when an app
// crashes", turns it off.
import Quickshell
import Quickshell.Io
import QtQuick
import qs.Common
import "../Common/ToolPath.js" as ToolPath

Singleton {
    id: root
    // systemd's catalog id for "process dumped core"
    readonly property string messageId: "fc2e22bc6ee647b6b90729ab34a250b1"
    readonly property bool wanted: Settings.loaded && Settings.data.crashNotices !== false
    property var last: null               // { app, signal, at } - the last one told (the tests read it)
    property var _told: ({})              // app -> when it was last told: a crash loop is one notice a minute

    function entryOf(comm, exe) {
        const id = String(comm || exe || "").split("/").pop();
        return id ? (DesktopEntries.byId(id) || DesktopEntries.heuristicLookup(id)) : null;
    }
    function nameOf(comm, exe) {
        const e = root.entryOf(comm, exe);
        return e ? e.name : String(comm || exe || "").split("/").pop();
    }
    // the crash the details window shows: the journal entry, the app's desktop
    // entry, and what bridge/crash-report.py made of them
    property var shown: null              // { app, desktopId, entry }
    property var report: null             // crash-report.py's answer
    function showDetails(c) {
        root.shown = c;
        root.report = null;
        reportProc.command = ["python3", ToolPath.of(Quickshell.env("SHANI_CRASH_REPORT_TOOL"), "crash-report.py"), c.desktopId || ""];
        reportProc.running = true;
        Ui.crashDetails = true;
    }
    function reopen(c) {
        const e = c && c.desktopId ? DesktopEntries.byId(c.desktopId) : null;
        if (e) e.execute();
    }
    Process {
        id: reportProc
        stdinEnabled: true
        onStarted: { write(JSON.stringify(root.shown ? root.shown.entry : {})); stdinEnabled = false; }
        stdout: StdioCollector {
            onStreamFinished: { try { root.report = JSON.parse(text); } catch (e) { root.report = { error: text.trim() }; } }
        }
        onExited: stdinEnabled = true
    }
    function crashed(entry) {
        const app = root.nameOf(entry.COREDUMP_COMM, entry.COREDUMP_EXE);
        if (!app)
            return;
        const now = Date.now();
        if (root._told[app] && now - root._told[app] < 60000)
            return;
        root._told[app] = now;
        root.last = { app: app, signal: entry.COREDUMP_SIGNAL_NAME || "", at: now };
        const de = root.entryOf(entry.COREDUMP_COMM, entry.COREDUMP_EXE);
        const c = { app: app, desktopId: de ? de.id : "", entry: entry };
        // the notice offers what to do next: see what happened, or open it again
        const n = noticeProc.createObject(root, { crash: c });
        n.command = ["notify-send", "-a", Tr.t("System"), "-i", "dialog-warning", "--wait",
            "--action=details=" + Tr.t("Details"), "--action=reopen=" + Tr.t("Reopen"),
            Tr.t("%1 stopped unexpectedly").arg(app),
            Tr.t("It closed after an error. Opening it again usually works.")];
        n.running = true;
    }
    Component {
        id: noticeProc
        Process {
            id: np
            property var crash
            stdout: StdioCollector {
                onStreamFinished: {
                    const act = text.trim();
                    if (act === "details") root.showDetails(np.crash);
                    else if (act === "reopen") root.reopen(np.crash);
                }
            }
            onExited: destroy()
        }
    }

    Process {
        running: root.wanted
        command: Quickshell.env("SHANI_CRASH_FEED")
            ? ["sh", "-c", Quickshell.env("SHANI_CRASH_FEED")]
            : ["sh", "-c", 'exec journalctl -f -n 0 -o json MESSAGE_ID="$1" COREDUMP_UID="$(id -u)"', "sh", root.messageId]
        stdout: SplitParser {
            onRead: line => {
                let e;
                try { e = JSON.parse(line); } catch (err) { return; }
                root.crashed(e);
            }
        }
    }
}
