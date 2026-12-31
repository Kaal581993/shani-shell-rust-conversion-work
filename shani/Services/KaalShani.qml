pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick
import "../Common/ToolPath.js" as ToolPath

// Optional KAAL-SHANI-Security bridge. Lazy by design: nothing runs at shell
// startup until a settings page or user action calls refresh() or runAction().
Singleton {
    id: root
    readonly property string tool: ToolPath.of(Quickshell.env("SHANI_KAAL_SHANI_TOOL"), "kaal_shani.py")
    property var report: ({})
    property var lastAction: ({})
    property string lastKind: ""            // the action lastAction answers: "scan-skills" or "shield"
    property bool loaded: false
    property bool busy: false

    function refresh() {
        if (!statusProc.running)
            statusProc.running = true;
    }

    function runAction(args) {
        if (actionProc.running)
            return;
        root.busy = true;
        root.lastKind = args[0] || "";
        root.lastAction = ({});
        actionProc.command = ["python3", root.tool].concat(args);
        actionProc.running = true;
    }

    Process {
        id: statusProc
        command: ["python3", root.tool, "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                let d = {};
                try { d = JSON.parse(text) || {}; } catch (e) { d = {}; }
                root.report = d;
                root.loaded = true;
            }
        }
    }

    Process {
        id: actionProc
        stdout: StdioCollector {
            onStreamFinished: {
                let d = {};
                try { d = JSON.parse(text) || {}; } catch (e) { d = {}; }
                root.lastAction = d;
                root.busy = false;
            }
        }
        onExited: function() {
            root.busy = false;
        }
    }
}
