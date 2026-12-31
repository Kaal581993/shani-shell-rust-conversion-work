pragma Singleton
// Pictures of windows: the dock's hover preview, and the tiles of Alt+Tab.
// grim -T captures one window by its ext-foreign-toplevel identifier, which in
// niri is the window's own id (niri 26.12: src/window/mapped.rs,
// to_protocol_identifier), so a covered window, or one scrolled off the screen
// or on another workspace, shows itself and not what lies on top of it.
// The pictures stay in the session's runtime folder (this account's only) and
// go when the switcher closes.
import Quickshell
import Quickshell.Io
import QtQuick
import qs.Common

Singleton {
    id: root
    property string path: ""           // the captured PNG
    property string title: ""
    property string windowId: ""
    readonly property bool shown: path !== ""
    readonly property string dir: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/shani-shell-preview"

    // a window this wide or more is captured smaller: a preview is 360 wide
    function factor(win) {
        const w = win && win.layout && win.layout.tile_size ? win.layout.tile_size[0] : 0;
        return w > 1440 ? "0.25" : w > 480 ? "0.5" : "1";
    }

    function capture(win) {
        if (!win || win.id === undefined) { clear(); return; }
        const file = dir + "/win-" + String(win.id) + ".png";
        if (path === file && clearTimer.running) { clearTimer.restart(); return; }
        cap.pendingFile = file;
        cap.pendingTitle = win.title || win.app_id || "";
        cap.pendingId = String(win.id);
        cap.command = ["sh", "-c",
            'mkdir -p "$1" && grim -T "$2" -s "$3" -l 1 "$4" 2>/dev/null && printf %s "$4"',
            "sh", dir, String(win.id), factor(win), file];
        cap.running = true;
        clearTimer.restart();
    }
    Process {
        id: cap
        property string pendingFile: ""
        property string pendingTitle: ""
        property string pendingId: ""
        stdout: StdioCollector {
            onStreamFinished: {
                const out = text.trim();
                // a capture from an earlier hover can finish after the pending
                // fields moved to another window: never show its image with the
                // new window's title/id (or resurrect it after clear())
                if (out !== "" && out === cap.pendingFile) {
                    root.path = out;
                    root.title = cap.pendingTitle;
                    root.windowId = cap.pendingId;
                }
            }
        }
        stderr: StdioCollector {}
    }
    Timer {
        id: clearTimer
        interval: 3000
        onTriggered: clear()
    }
    function clear() {
        cap.pendingFile = "";          // invalidate any capture still in flight
        path = ""; title = ""; windowId = "";
        clearTimer.stop();
    }

    // ---- a picture of each window in a list (Alt+Tab) --------------------------
    property var thumbs: ({})          // window id -> its picture's path
    property int batch: 0              // a new name each time: Image keeps a path it has read
    function shoot(wins) {
        dropThumbs();
        const args = [];
        for (const w of wins)
            args.push(String(w.id), factor(w));
        if (args.length === 0) return;
        batch++;
        many.command = ["sh", "-c",
            'd="$1"; b="$2"; shift 2; mkdir -p "$d"; while [ $# -ge 2 ]; do f="$d/tile-$b-$1.png"; '
            + 'grim -T "$1" -s "$2" -l 1 "$f" 2>/dev/null && printf "%s %s\\n" "$1" "$f"; shift 2; done',
            "sh", dir, String(batch)].concat(args);
        many.running = true;
    }
    Process {
        id: many
        stdout: SplitParser {
            onRead: line => {
                const at = line.indexOf(" ");
                if (at < 1 || line.indexOf("/tile-" + root.batch + "-") < 0) return;
                root.thumbs = Object.assign({}, root.thumbs, { [line.slice(0, at)]: line.slice(at + 1) });
            }
        }
        stderr: StdioCollector {}
    }
    function dropThumbs() {
        many.running = false;
        if (Object.keys(thumbs).length === 0) return;
        const files = Object.values(thumbs);
        thumbs = ({});
        Quickshell.execDetached(["rm", "-f", "--"].concat(files));
    }
}
