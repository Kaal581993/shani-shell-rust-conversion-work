pragma Singleton
// The lock screen's PIN (bridge/lock-pin.py): whether there is one, how many
// tries are left, and asking whether one is right. It travels on a pipe.
import Quickshell
import Quickshell.Io
import QtQuick
import "../Common/ToolPath.js" as ToolPath

Singleton {
    id: root
    readonly property string tool: ToolPath.of(Quickshell.env("SHANI_LOCK_PIN_TOOL"), "lock-pin.py")
    property bool isSet: false
    property int length: 0
    property int left: 0
    readonly property bool usable: isSet && left > 0      // after five wrong ones: the password first
    readonly property bool busy: run.running

    // done(answer): the tool's own, or null when it could not run
    function ask(what, pin, done) {
        if (run.running) return false;
        run.done = done || null;
        run.said = pin || "";
        run.command = ["python3", root.tool, what];
        run.running = true;
        return true;
    }
    function check(pin, done) { return ask("check", pin, done); }
    function save(pin, done) { return ask("set", pin, done); }
    function clear() { ask("clear"); }
    function passwordUsed() { if (isSet && left < 5) ask("reset"); }
    Component.onCompleted: ask("status")

    Process {
        id: run
        property var done: null
        property string said: ""
        stdinEnabled: true
        onStarted: { write(said + "\n"); said = ""; }
        stdout: StdioCollector { id: out }
        onExited: {
            let a = null;
            try { a = JSON.parse(out.text); } catch (e) {}
            if (a) { root.isSet = a.set; root.length = a.length; root.left = a.left; }
            const f = done;
            done = null;
            if (f) f(a);
        }
    }
}
