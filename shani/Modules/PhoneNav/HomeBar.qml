// A phone's home bar: a thin line at the bottom edge in place of the three
// navigation keys, so the app has their room (Settings > Personalisation >
// Swipes instead of buttons; off brings the keys back, Modules/PhoneNav).
//   up               home (from home: every app)
//   up, then pause   the open apps
//   along it         the app before, or after
//   held             the keyboard
// Back is a swipe in from the left edge (Modules/EdgeStrips). The line follows
// the finger all the way, and a quick flick counts as a long swipe does
// (Common/Gestures.js). It stays over a full-screen app, dimmed: it is the way out.
import Quickshell
import Quickshell.Wayland
import QtQuick
import qs.Common
import qs.Services
import "../../Common/Gestures.js" as G

PanelWindow {
    id: home
    required property var modelData
    screen: modelData
    visible: FormFactor.homeBar(modelData.name) && !Lock.locked
    anchors { left: true; right: true; bottom: true }
    implicitHeight: Theme.px(64)
    exclusiveZone: FormFactor.homeBarHeight
    color: "transparent"
    WlrLayershell.namespace: "shani-home-bar"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    mask: Region {
        item: zone
        Region { item: turn }
    }
    readonly property bool over: !!(GameMode.top && GameMode.top.fullscreen)

    Item {
        id: zone
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: Theme.px(20)
        Accessible.role: Accessible.Button
        Accessible.name: Tr.t("Home")
        Accessible.onPressAction: EdgeSwipe.run("home")
        KeyFocus { name: Tr.t("Home"); onActivated: EdgeSwipe.run("home") }
        MouseArea {
            id: finger
            anchors.fill: parent
            property real fromX: 0
            property real fromY: 0
            property real dx: 0
            property real dy: 0
            property var history: []
            property bool done: false            // the pause already opened the apps
            property real stillX: 0
            property real stillY: 0
            readonly property real distance: Theme.px(44)
            function end() { pause.stop(); dx = 0; dy = 0; history = []; }
            onPressed: m => {
                const p = mapToGlobal(m.x, m.y);
                fromX = p.x; fromY = p.y; dx = 0; dy = 0; done = false;
                history = [[p.x, p.y, Date.now()]];
            }
            onPositionChanged: m => {
                if (!pressed || done) return;
                const p = mapToGlobal(m.x, m.y);
                dx = p.x - fromX; dy = p.y - fromY;
                history = history.slice(-12).concat([[p.x, p.y, Date.now()]]);
                if (-dy < distance || Math.abs(dx) > -dy) pause.stop();
                else if (!pause.running || Math.hypot(p.x - stillX, p.y - stillY) > Theme.px(8)) {
                    stillX = p.x; stillY = p.y;
                    pause.restart();
                }
            }
            onReleased: {
                const action = done ? "" : G.homeBar(dx, dy, G.velocity(history, Date.now()), distance);
                end();
                EdgeSwipe.run(action);
            }
            onCanceled: end()
            onPressAndHold: if (Math.hypot(dx, dy) < Theme.px(8)) { done = true; Osk.toggle(); }
            Timer {
                id: pause
                interval: G.HOLD_MS
                onTriggered: { finger.done = true; finger.end(); EdgeSwipe.run("overview"); }
            }
        }
    }
    Rectangle {
        id: line
        width: Math.min(Theme.px(140), home.width / 3) * (finger.pressed ? 1.08 : 1)
        height: Theme.px(5)
        radius: height / 2
        x: (home.width - width) / 2 + G.rubberband(finger.dx, home.width / 2)
        y: home.height - height - Theme.px(6) + G.rubberband(Math.min(0, finger.dy), Theme.px(80))
        color: Theme.text
        opacity: finger.pressed ? 1 : home.over ? 0.25 : 0.7
        // let go, it springs back from where the finger left it
        Behavior on x { enabled: !finger.pressed && !Settings.lessMotion; SpringAnimation { spring: 5; damping: 0.45; epsilon: 0.5 } }
        Behavior on y { enabled: !finger.pressed && !Settings.lessMotion; SpringAnimation { spring: 5; damping: 0.45; epsilon: 0.5 } }
        Behavior on opacity { NumberAnimation { duration: Theme.fade(Theme.durMicro); easing.type: Easing.OutCubic } }
    }
    // held another way with auto-rotate off: turn the screen to match (a few seconds)
    Item {
        id: turn
        readonly property bool wanted: AutoRotate.suggest !== ""
        anchors { right: parent.right; rightMargin: Theme.px(12); bottom: parent.bottom; bottomMargin: Theme.px(18) }
        width: wanted ? Theme.px(44) : 0
        height: wanted ? Theme.px(44) : 0
        IconButton {
            visible: turn.wanted
            anchors.fill: parent
            icon: "object-rotate-right"
            on: true
            tip: Tr.t("Rotate the screen")
            onClicked: AutoRotate.rotateToHeld()
        }
    }
}
