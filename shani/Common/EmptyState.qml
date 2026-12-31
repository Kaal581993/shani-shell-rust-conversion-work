// An empty state: icon + title + subtitle + optional action button.
// Use where a list or panel has nothing to show, so the screen is never blank.
import QtQuick
import QtQuick.Layouts
import qs.Common

ColumnLayout {
    id: root
    property string icon: "preferences-system"
    property string title: ""
    property string subtitle: ""
    property string actionText: ""
    // Same token names as InfoBanner: callers can tune one without breaking
    // the many windows that rely on these defaults.
    property int iconSize: Theme.px(40)
    property int padding: Theme.px(8)
    property int accessibleRole: Accessible.StaticText
    signal action()

    Layout.fillWidth: true
    Layout.alignment: Qt.AlignHCenter
    spacing: root.padding

    // Centred over a list (anchors.centerIn) it has no width of its own, and a
    // long subtitle ran off both sides of a phone: wrap at the parent's width.
    readonly property real room: root.anchors.centerIn && root.parent ? root.parent.width : 0
    function fitted(w) { return root.room > 0 ? Math.min(w, root.room) : -1; }

    // Asked to fill (Layout.fillHeight), these take the room above and below. A
    // layout is never taller than its children can be, so without them the room
    // was shared out between the window's rows, which drifted apart.
    Item { visible: root.Layout.fillHeight; Layout.fillHeight: true }
    Icon {
        Layout.alignment: Qt.AlignHCenter
        name: root.icon
        size: root.iconSize
        color: Theme.faint
    }
    Text {
        Layout.alignment: Qt.AlignHCenter
        Layout.fillWidth: true
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        Layout.preferredWidth: root.fitted(implicitWidth)
        text: root.title
        color: Theme.text
        font.family: Theme.font
        font.pixelSize: Theme.type("heading")
        font.weight: Font.DemiBold
        visible: root.title !== ""
        textFormat: Text.PlainText
    }
    Text {
        Layout.alignment: Qt.AlignHCenter
        Layout.fillWidth: true
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        Layout.preferredWidth: root.fitted(implicitWidth)
        text: root.subtitle
        color: Theme.dim
        font.family: Theme.font
        font.pixelSize: Theme.type("small")
        visible: root.subtitle !== ""
        textFormat: Text.PlainText
    }
    Button {
        Layout.alignment: Qt.AlignHCenter
        visible: root.actionText !== ""
        text: root.actionText
        kind: "primary"
        onClicked: root.action()
    }
    Item { visible: root.Layout.fillHeight; Layout.fillHeight: true }

    Accessible.role: root.accessibleRole
    Accessible.name: root.title.length ? root.title + ". " + root.subtitle : (root.title || root.subtitle)
}
