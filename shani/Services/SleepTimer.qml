pragma Singleton
// The sleep timer (Clocks > Sleep): after a chosen time the music stops, the
// computer sleeps, or it shuts down. A minute before, a notification offers more
// time or to call it off. The end is a clock time, so a computer that slept past
// it does nothing on waking.
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import QtQuick
import qs.Common

Singleton {
    id: root
    property string then: "suspend"       // music | suspend | poweroff
    property real until: 0                // ms since the epoch; 0 = not set
    property int left: 0                  // seconds
    property bool warned: false
    readonly property bool running: until > 0
    readonly property string label: Math.floor(left / 60) + ":" + String(left % 60).padStart(2, "0")
    readonly property var choices: [["music", Tr.t("Stop the music")], ["suspend", Tr.t("Sleep")], ["poweroff", Tr.t("Shut down")]]

    // answered here, or no longer true: the notification goes too
    function takeBack() { ask.running = false; if (warned) Notifs.dismissApp(Tr.t("Sleep timer")); }
    property int total: 0                 // seconds asked for, to show the choice in use
    function start(minutes) { startSeconds(minutes * 60); }
    function startSeconds(s) {
        takeBack();
        warned = false;
        left = s;
        total = s;
        until = Date.now() + s * 1000;
    }
    function more(minutes) { if (running) startSeconds(left + minutes * 60); }
    function stop() { takeBack(); until = 0; left = 0; warned = false; }
    function pauseMusic() { for (const p of Mpris.players.values) if (p.isPlaying && p.canPause) p.pause(); }
    function finish() {
        const what = then;
        stop();
        const stand = Quickshell.env("SHANI_LEAVE_COMMAND");     // the tests' stand-in, as in Leaving
        pauseMusic();
        if (what === "music") return;
        if (stand) Quickshell.execDetached([stand, what]);
        else if (what === "poweroff") Power.poweroff();          // the apps are asked to close first
        else Power.suspend();
    }
    function tick() {
        const l = Math.ceil((until - Date.now()) / 1000);
        if (l < -60) { stop(); return; }                         // the computer slept past the end
        left = Math.max(0, l);
        if (l <= 0) finish();
        else if (l <= 60 && !warned && then !== "music") { warned = true; ask.running = true; }
    }
    Timer { interval: 1000; repeat: true; running: root.running; onTriggered: root.tick() }
    Process {
        id: ask
        command: ["notify-send", "-u", "critical", "-a", Tr.t("Sleep timer"), "-i", "alarm-symbolic", "-t", "60000", "-A", "more=" + Tr.t("15 more minutes"), "-A", "stop=" + Tr.t("Not now"),
            root.then === "poweroff" ? Tr.t("Shutting down in a minute") : Tr.t("Going to sleep in a minute"), Tr.t("The sleep timer you set is ending.")]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root.warned) return;                        // answered after it was stopped
                const a = text.trim();
                if (a === "more") root.more(15);
                else if (a === "stop") root.stop();
            }
        }
    }
}
