// A labelled on/off switch.
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.Common

// an Item holding the row, so the search flash can lie over it (a layout
// would place the ring as one more column)
Item {
    id: root
    property string text
    property string hint: ""
    property string info: ""     // hover tooltip for the “why”
    property bool checked: false
    property var defaultValue: undefined   // when set, a reset icon appears when changed
    // the Settings key this row shows: when the administrator locked it
    // (Common/Policy) the switch stops answering and says why
    property string setting: ""
    readonly property bool locked: Policy.isLocked(root.setting)
    readonly property bool live: root.enabled && !root.locked
    signal toggled(bool on)
    signal reset()
    // flashed after a search lands here (see Ui.flashSetting)
    readonly property bool highlighted: Ui.settingsFlash.length > 0 && String(root.text).toLowerCase().indexOf(Ui.settingsFlash) >= 0

    Accessible.role: Accessible.CheckBox
    Accessible.name: root.text
    Accessible.description: root.locked ? Policy.why(root.setting) : root.hint
    Accessible.checkable: true
    Accessible.checked: root.checked
    Accessible.onToggleAction: if (root.live) root.toggled(!root.checked)
    Accessible.onPressAction: if (root.live) root.toggled(!root.checked)
    opacity: root.enabled ? 1 : 0.45    // a disabled switch must not look enabled
    implicitWidth: row.implicitWidth
    implicitHeight: row.implicitHeight
    RowLayout {
        id: row
        anchors.fill: parent
        spacing: Theme.px(10)

        ColumnLayout {
            Layout.fillWidth: true
            spacing: Theme.px(1)
            Text { Layout.fillWidth: true; text: root.text; color: Theme.text; wrapMode: Text.Wrap; font.family: Theme.font; font.pixelSize: Theme.type("body"); textFormat: Text.PlainText }
            Text { Layout.fillWidth: true; visible: root.hint !== "" || root.locked; text: root.locked ? Policy.why(root.setting) : root.hint; color: Theme.dim; wrapMode: Text.Wrap; font.family: Theme.font; font.pixelSize: Theme.type("small"); textFormat: Text.PlainText }
        }
        Icon {
            visible: root.locked
            name: "changes-prevent-symbolic"
            size: Theme.px(14)
            color: Theme.dim
            ToolTip.visible: lockArea.containsMouse
            ToolTip.text: Policy.why(root.setting)
            ToolTip.delay: 300
            MouseArea { id: lockArea; anchors.fill: parent; hoverEnabled: true }
        }
        Icon {
            visible: root.info !== ""
            name: "help-about-symbolic"
            size: Theme.px(14)
            color: Theme.faint
            ToolTip.visible: infoArea.containsMouse
            ToolTip.text: root.info
            ToolTip.delay: 300
            MouseArea {
                id: infoArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.WhatsThisCursor
            }
        }
        Rectangle {
            implicitWidth: Theme.px(40)
            implicitHeight: Theme.px(22)
            radius: Theme.px(11)
            color: root.checked ? Theme.accent : Theme.pressed
            opacity: root.locked ? 0.55 : 1     // shows the value; does not offer to change it
            Behavior on color { ColorAnimation { duration: Theme.anim } }
            Rectangle {
                width: Theme.px(16)
                height: Theme.px(16)
                radius: Theme.px(8)
                y: 3
                x: root.checked ? parent.width - width - 3 : 3
                color: root.checked ? Theme.accentInk : Theme.text
                Behavior on x { NumberAnimation { duration: Theme.anim; easing.type: Easing.OutCubic } }
            }
            MouseArea {
                anchors.fill: parent
                enabled: root.live
                cursorShape: root.live ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: root.toggled(!root.checked)
            }
            KeyFocus { enabled: root.live && root.visible; name: root.text; onActivated: root.toggled(!root.checked) }
        }

        IconButton {
            visible: !root.locked && root.defaultValue !== undefined && root.checked !== root.defaultValue
            enabled: root.enabled
            icon: "view-refresh"
            size: Theme.px(18)
            Accessible.name: Tr.t("Reset this setting")
            onClicked: root.reset()
        }
    }

    // a search landed here: a pulsing accent ring until the flash clears
    Fade {
        id: flashRing
        anchors.fill: parent
        anchors.margins: -4
        radius: Theme.px(10)
        color: Theme.alpha(Theme.accent, 0.18)
        border.width: 1.5
        border.color: Theme.alpha(Theme.accent, 0.8)
        visible: root.highlighted
        z: 10
        active: root.highlighted
        duration: Theme.durPage
    }
}
