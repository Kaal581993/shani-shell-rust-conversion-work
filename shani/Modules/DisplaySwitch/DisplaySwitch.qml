// Super+P, or a laptop's display key: extend, mirror, or one screen only. The key
// again, Tab or the arrows step through them, Return or letting Super go uses the
// chosen one, Escape leaves things as they are. A choice that turns a screen off
// is asked about afterwards and undone when unanswered (Modules/DisplayConfirm).
import Quickshell
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Services

PanelWindow {
    id: win
    NavWindow {}
    visible: Ui.displaySwitch && !Lock.locked
    screen: Quickshell.screens.find(s => s.name === Niri.focusedOutput) || Quickshell.screens[0]
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "shani-display-switch"
    BackgroundEffect.blurRegion: Settings.blurWanted && visible ? blurArea : null
    Region { id: blurArea; item: card; radius: card.radius }
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: visible && !Osk.remote ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    readonly property bool several: Displays.outputs.length > 1
    readonly property var choices: [
        { how: "first", icon: "computer-laptop", text: Tr.t("First screen only") },
        { how: "mirror", icon: "view-paged", text: Tr.t("Same on both"), off: !Displays.canMirror },
        { how: "extend", icon: "view-dual", text: Tr.t("Extend") },
        { how: "second", icon: "video-display", text: Tr.t("Second screen only") }
    ]
    property int sel: 0
    property bool stepped: false          // Super let go uses the choice only once the key moved it
    function step(d) {
        if (!several) return;
        stepped = true;
        do sel = (sel + d + choices.length) % choices.length; while (choices[sel].off);
    }
    function use(i) {
        const c = choices[i];
        if (c.off) return;
        Ui.displaySwitch = false;
        if (c.how !== Displays.arranged) Displays.arrange(c.how);
    }
    Component.onCompleted: {
        sel = Math.max(0, choices.findIndex(c => c.how === Displays.arranged));
        keys.forceActiveFocus();
    }
    Connections { target: Ui; function onDisplaySwitchNext() { win.step(1); } }

    MouseArea { anchors.fill: parent; Accessible.ignored: true; onClicked: Ui.displaySwitch = false }
    Glass {
        id: card
        strong: true
        anchors.centerIn: parent
        width: Math.min(parent.width - Theme.px(24), Theme.px(620))
        height: col.implicitHeight + Theme.px(36)
        radius: Theme.radiusLarge
        Accessible.role: Accessible.Dialog
        Accessible.name: Tr.t("Switch screens")
        MouseArea { anchors.fill: parent; Accessible.ignored: true }
        FocusScope {
            id: keys
            anchors.fill: parent
            focus: true
            Keys.onPressed: e => {
                e.accepted = true;
                if (e.key === Qt.Key_Escape) Ui.displaySwitch = false;
                else if (!win.several) e.accepted = false;
                else if (e.key === Qt.Key_Right || e.key === Qt.Key_Down || e.key === Qt.Key_Tab || e.key === Qt.Key_P) win.step(1);
                else if (e.key === Qt.Key_Left || e.key === Qt.Key_Up || e.key === Qt.Key_Backtab) win.step(-1);
                else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) win.use(win.sel);
                else e.accepted = false;
            }
            Keys.onReleased: e => {
                if (win.several && win.stepped && (e.key === Qt.Key_Super_L || e.key === Qt.Key_Super_R || e.key === Qt.Key_Meta)) win.use(win.sel);
            }
            ColumnLayout {
                id: col
                x: Theme.px(18); y: Theme.px(18)
                width: parent.width - Theme.px(36)
                spacing: Theme.px(12)
                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: Tr.t("Switch screens")
                    color: Theme.text
                    font.family: Theme.font
                    font.pixelSize: Theme.type("heading")
                    font.weight: Font.DemiBold
                    textFormat: Text.PlainText
                }
                GridLayout {
                    visible: win.several
                    Layout.fillWidth: true
                    columns: card.width < Theme.px(480) ? 2 : 4
                    columnSpacing: Theme.px(8)
                    rowSpacing: Theme.px(8)
                    uniformCellWidths: true
                    Repeater {
                        model: win.choices
                        Rectangle {
                            id: tile
                            required property var modelData
                            required property int index
                            readonly property bool chosen: win.sel === index
                            readonly property bool now: Displays.arranged === modelData.how
                            Layout.fillWidth: true
                            Layout.preferredHeight: Theme.px(116)
                            enabled: !modelData.off
                            opacity: enabled ? 1 : 0.45
                            radius: Theme.radiusSmall
                            color: chosen ? Theme.accent : area.containsMouse ? Theme.pressed : Theme.hover
                            Accessible.role: Accessible.RadioButton
                            Accessible.name: modelData.text
                            Accessible.checked: now
                            Accessible.description: note.text
                            Accessible.onPressAction: win.use(index)
                            Accessible.onToggleAction: win.use(index)
                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: Theme.px(10)
                                spacing: Theme.px(4)
                                Icon { Layout.alignment: Qt.AlignHCenter; name: tile.modelData.icon; size: Theme.px(34); color: tile.chosen ? Theme.accentInk : Theme.text }
                                Text {
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    text: tile.modelData.text
                                    color: tile.chosen ? Theme.accentInk : Theme.text
                                    wrapMode: Text.Wrap
                                    font.family: Theme.font
                                    font.pixelSize: Theme.type("body")
                                    textFormat: Text.PlainText
                                }
                                Text {
                                    id: note
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    text: tile.now ? Tr.t("In use") : tile.modelData.off ? Tr.t("wl-mirror is not installed") : ""
                                    color: tile.chosen ? Theme.accentInk : Theme.dim
                                    wrapMode: Text.Wrap
                                    font.family: Theme.font
                                    font.pixelSize: Theme.type("small")
                                    textFormat: Text.PlainText
                                }
                            }
                            MouseArea { id: area; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: win.use(tile.index) }
                        }
                    }
                }
                EmptyState {
                    visible: !win.several
                    Layout.fillWidth: true
                    icon: "video-display"
                    title: Tr.t("Only one screen is connected")
                    subtitle: Tr.t("Plug in another, then press the keys again.")
                    actionText: Tr.t("Display settings")
                    onAction: { Ui.closeAll(); Ui.openSettings("displays"); }
                }
            }
        }
    }
}
