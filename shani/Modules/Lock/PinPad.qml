// The digits for a PIN, for fingers: a phone's pad. Typing works as well.
import QtQuick
import QtQuick.Layouts
import qs.Common

GridLayout {
    id: root
    signal digit(string d)
    signal back()
    property real key: Theme.px(56)
    property bool wide: false          // a phone on its side: two rows, not four
    columns: wide ? 6 : 3
    rowSpacing: Theme.px(5)
    columnSpacing: wide ? Theme.px(6) : Theme.px(18)
    Repeater {
        model: ["1", "2", "3", "4", "5", "6", "7", "8", "9"].concat(root.wide ? ["0", "back"] : ["", "0", "back"])
        Rectangle {
            id: cell
            required property string modelData
            readonly property bool isBack: modelData === "back"
            function press() { if (isBack) root.back(); else root.digit(modelData); }
            opacity: modelData === "" ? 0 : 1
            enabled: modelData !== ""
            implicitWidth: root.key
            implicitHeight: root.key
            radius: width / 2
            color: area.pressed ? Theme.pressed : isBack ? "transparent" : Theme.surface2
            Accessible.role: Accessible.Button
            Accessible.name: isBack ? Tr.t("Delete") : modelData
            Accessible.ignored: modelData === ""
            Accessible.onPressAction: press()
            Icon { visible: cell.isBack; anchors.centerIn: parent; name: "edit-clear"; size: Theme.px(22) }
            Text {
                visible: !cell.isBack
                anchors.centerIn: parent
                text: cell.modelData
                color: Theme.text
                font.family: Theme.font
                font.pixelSize: Theme.type("title")
                textFormat: Text.PlainText
            }
            MouseArea { id: area; anchors.fill: parent; onClicked: cell.press() }
            KeyFocus { enabled: cell.enabled; name: cell.isBack ? Tr.t("Delete") : cell.modelData; onActivated: cell.press() }
        }
    }
}
