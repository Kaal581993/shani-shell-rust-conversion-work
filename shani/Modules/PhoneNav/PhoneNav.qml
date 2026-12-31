// For who prefers keys to the home bar's swipes (HomeBar.qml, the default).
// A phone's navigation bar: Back, Home and Recents along the bottom edge, as a
// phone has them (a phone has no keys to go back with), and the keyboard at its
// end. Only on a phone-sized screen, below its dock of favourites; a tablet, a
// board and a handheld keep Back and the keyboard in the dock (Modules/Dock).
// Held on its side the keys stand at the right edge, as Android puts them: the
// height is what is short there.
// Settings > Personalisation > Back and keyboard buttons turns it off.
import Quickshell
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Services

PanelWindow {
    id: nav
    required property var modelData
    screen: modelData
    readonly property bool side: FormFactor.sideways(modelData.name)
    anchors { left: !nav.side; right: true; bottom: true; top: nav.side }
    implicitWidth: Theme.px(44)
    implicitHeight: Theme.px(44)
    exclusiveZone: Theme.px(44)
    color: Theme.alpha(Theme.bg, 0.92)
    WlrLayershell.namespace: "shani-phone-nav"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    visible: FormFactor.navKeys(modelData.name) && !Lock.locked

    component NavKey: Item {
        id: key
        property string icon
        property string label
        property bool lit: false
        property bool small: false              // an end key, not one of the three
        signal pressed()
        Layout.fillWidth: nav.side || !key.small
        Layout.fillHeight: !nav.side || !key.small
        Layout.preferredWidth: Theme.px(56)
        Layout.preferredHeight: Theme.px(56)
        Rectangle {
            anchors.centerIn: parent
            width: nav.side ? Theme.px(34) : Theme.px(56); height: nav.side ? Theme.px(56) : Theme.px(34); radius: Math.min(width, height) / 2
            color: area.pressed ? Theme.hover : "transparent"
        }
        Icon { anchors.centerIn: parent; name: key.icon; size: Theme.px(20); color: key.lit ? Theme.accent : Theme.text }
        MouseArea { id: area; anchors.fill: parent; onClicked: key.pressed() }
        KeyFocus { name: key.label; onActivated: key.pressed() }
        Accessible.role: Accessible.Button
        Accessible.name: key.label
        Accessible.onPressAction: key.pressed()
    }

    GridLayout {
        anchors.fill: parent
        columns: nav.side ? 1 : 5
        rowSpacing: 0
        columnSpacing: 0
        NavKey { icon: "go-previous"; label: Tr.t("Back"); onPressed: Ui.back() }
        NavKey { icon: "go-home"; label: Tr.t("Home"); lit: Niri.desktopShown.length > 0; onPressed: EdgeSwipe.run("home") }
        NavKey { icon: "focus-windows"; label: Tr.t("Recent apps"); lit: Niri.overviewOpen; onPressed: Niri.action("toggle-overview") }
        // held another way with auto-rotate off: turn the screen to match (a few seconds)
        NavKey { visible: AutoRotate.suggest !== ""; small: true; icon: "object-rotate-right"; label: Tr.t("Rotate the screen"); lit: true; onPressed: AutoRotate.rotateToHeld() }
        NavKey { small: true; icon: "input-keyboard"; label: Osk.shown ? Tr.t("Hide the keyboard") : Tr.t("Show the keyboard"); lit: Osk.shown; onPressed: Osk.toggle() }
    }
}
