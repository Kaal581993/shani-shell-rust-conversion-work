pragma Singleton
// What an edge swipe does (Modules/EdgeSwipe; Common/Gestures.js names it):
// one place, so a finger, the IPC and the tests do the same.
import Quickshell
import QtQuick
import qs.Common

Singleton {
    id: root
    property string last: ""              // the last swipe's action (the tests)
    // touch-first screens: the strips are up (Modules/EdgeStrips)
    readonly property bool touchFirst: ["tablet", "phone", "board"].indexOf(FormFactor.focused.profile) >= 0
    readonly property int strips: Settings.data.edgeSwipes && touchFirst && !Lock.locked ? 4 : 0
    function run(action) {
        if (!action || Lock.locked) return;
        last = action;
        if (action === "launcher") {
            const open = Ui.launcher;
            Ui.closeAll();
            if (!open) Ui.toggleLauncher("");
        } else if (action === "quick-settings") {
            const open = Ui.controlCenter;
            Ui.closeAll();
            if (!open) Ui.toggleControlCenter();
        } else if (action === "back") {
            // one Back for the remote, the edge swipe and the IPC
            Ui.back();
        } else if (action === "overview")
            Niri.action("toggle-overview");
        else if (action === "home") {
            // what lies over the app first, then the app, then every app
            const over = Ui.launcher || Ui.controlCenter || Ui.quickPanel || Ui.settingsOpen;
            const seen = Niri.overviewOpen;
            Ui.closeAll();
            if (seen) Niri.action("close-overview");
            if (!Niri.goHome() && !over && !seen) Ui.toggleLauncher("");
        } else if (action === "app-before" || action === "app-after")
            root.step(action === "app-before" ? 1 : -1);
    }
    // The apps in the order they were last used. The order is kept while the
    // person is flicking through them: taken afresh each time, the second flick
    // would only go back to the first app.
    property var order: []
    property int at: 0
    Timer { id: keep; interval: 4000; onTriggered: root.order = [] }
    function step(by) {
        if (!order.length) {
            order = Niri.mru().map(w => w.id);
            at = Niri.focusedWindow ? 0 : -1;      // from home, the app before is the last one used
        }
        order = order.filter(id => Niri.windows[id]);
        const to = Math.max(0, Math.min(order.length - 1, at + by));
        keep.restart();
        if (!order.length || to === at) return;
        at = to;
        Ui.closeAll();
        Niri.focusWin(Niri.windows[order[at]]);
    }
}
