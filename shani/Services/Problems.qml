pragma Singleton
// This boot's errors, for the "Problems today" desktop widget: the journal at
// priority err and worse (journalctl -b -p 3), read every five minutes and
// only while something wants it (the widget is on). The system's errors show
// when the person may read the system journal (wheel / systemd-journal), their
// own session's always. Repeats are folded into one line with a count.
import Quickshell
import Quickshell.Io
import QtQuick
import qs.Common

Singleton {
    id: root
    property bool wanted: Settings.loaded && Array.from(Settings.data.desktopWidgets).indexOf("problems") >= 0
    property var items: []             // [{ who, msg, count, time }], newest first
    property int total: 0              // errors this boot (before folding)
    property bool read: false          // a read has finished

    // fold the same message from the same program into one row
    function fold(lines) {
        const seen = {}, out = [];
        for (const e of lines) {
            const who = String(e.SYSLOG_IDENTIFIER || e._COMM || e._SYSTEMD_UNIT || "?");
            let msg = e.MESSAGE;
            if (Array.isArray(msg)) msg = String.fromCharCode.apply(null, msg.slice(0, 400));
            msg = String(msg || "").split("\n")[0].trim();
            if (msg === "") continue;
            const key = who + "\u0000" + msg;
            const time = Number(e.__REALTIME_TIMESTAMP || 0) / 1000;
            if (seen[key]) { seen[key].count++; seen[key].time = Math.max(seen[key].time, time); continue; }
            seen[key] = { who: who, msg: msg, count: 1, time: time };
            out.push(seen[key]);
        }
        return out.sort((a, b) => b.time - a.time);
    }
    function refresh() {
        if (!reader.running) reader.running = true;
    }
    Process {
        id: reader
        command: Quickshell.env("SHANI_PROBLEMS_FEED")
            ? ["sh", "-c", Quickshell.env("SHANI_PROBLEMS_FEED")]
            : ["journalctl", "-b", "-p", "3", "-o", "json", "-n", "200", "--no-pager"]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = [];
                for (const l of String(text || "").split("\n")) {
                    if (!l.trim()) continue;
                    try { lines.push(JSON.parse(l)); } catch (e) {}
                }
                root.total = lines.length;
                root.items = root.fold(lines);
                root.read = true;
            }
        }
    }
    Timer {
        interval: 5 * 60 * 1000
        running: root.wanted
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }
}
