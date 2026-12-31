pragma Singleton
// Parental controls (malcontent): the apps this person's app filter blocks, from
// bridge/appfilter.py, which waits on the system bus and tells again when the
// filter changes. The launcher and the dock leave them out, as GNOME Shell does
// (Flatpak itself refuses to run a blocked Flatpak). Settings > Users sets it for
// a standard account (Modules/Settings/ParentalControls).
import Quickshell
import Quickshell.Io
import QtQuick
import "../Common/ToolPath.js" as ToolPath

Singleton {
    id: root
    readonly property string tool: ToolPath.of(Quickshell.env("SHANI_APPFILTER_TOOL"), "appfilter.py")
    property bool available: false
    property var blocked: []              // desktop ids

    function allowed(id) { return !id || blocked.indexOf(id) < 0; }
    function refresh() { bridge.running = false; Qt.callLater(() => bridge.running = true); }

    Process {
        id: bridge
        running: true
        command: [root.tool, "--watch"]
        stdout: SplitParser {
            onRead: line => {
                try {
                    const d = JSON.parse(line);
                    root.available = !!d.available;
                    root.blocked = d.blocked || [];
                } catch (e) {}
            }
        }
    }
}
