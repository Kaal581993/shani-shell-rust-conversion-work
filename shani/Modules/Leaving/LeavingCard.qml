// "Waiting for Text Editor": what holds up a log out, a restart or a shut down
// (Services/Leaving). It takes no keys until it is clicked, so the app's own
// "Save changes?" can be answered; the launcher has both answers too, by name.
import Quickshell
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Services

PanelWindow {
    id: win
    readonly property string verb: Leaving.kind === "logout" ? Tr.t("Log out anyway")
        : Leaving.kind === "poweroff" ? Tr.t("Shut down anyway") : Tr.t("Restart anyway")
    screen: Quickshell.screens.find(s => s.name === Niri.focusedOutput) || Quickshell.screens[0]
    visible: Leaving.active && Leaving.slow && !Lock.locked
    anchors.top: true
    margins.top: Theme.px(64)
    implicitWidth: Math.min(Theme.px(440), screen ? screen.width - Theme.px(16) : Theme.px(440))
    implicitHeight: card.implicitHeight
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "shani-leaving"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
    BackgroundEffect.blurRegion: Settings.blurWanted && visible ? blurArea : null
    Region { id: blurArea; item: card; radius: card.radius }

    Glass {
        id: card
        width: parent.width
        implicitHeight: col.implicitHeight + Theme.px(36)
        strong: true
        radius: Theme.radiusLarge
        Accessible.role: Accessible.Dialog
        Accessible.name: title.text
        Keys.onEscapePressed: Leaving.cancel()
        ColumnLayout {
            id: col
            x: Theme.px(18); y: Theme.px(18)
            width: parent.width - Theme.px(36)
            spacing: Theme.px(10)
            Text {
                id: title
                Layout.fillWidth: true
                text: Leaving.waiting.length === 1 ? Tr.t("Waiting for %1", Leaving.waiting[0]) : Tr.t("Waiting for %1 apps", Leaving.waiting.length)
                color: Theme.text
                wrapMode: Text.Wrap
                font.family: Theme.font
                font.pixelSize: Theme.type("heading")
                font.weight: Font.DemiBold
                textFormat: Text.PlainText
            }
            Text {
                Layout.fillWidth: true
                text: (Leaving.waiting.length > 1 ? Leaving.waiting.join(", ") + ". " : "")
                    + Tr.t("It may have work that is not saved. Save it there, and this carries on by itself.")
                color: Theme.dim
                wrapMode: Text.Wrap
                font.family: Theme.font
                font.pixelSize: Theme.type("body")
                textFormat: Text.PlainText
            }
            Flow {
                Layout.fillWidth: true
                spacing: Theme.px(8)
                Button { kind: "primary"; text: Tr.t("Stay signed in"); onClicked: Leaving.cancel() }
                Button { visible: Leaving.left.length > 0; text: Tr.t("Show it"); onClicked: Leaving.show() }
                Button { kind: "danger"; text: win.verb; onClicked: Leaving.go() }
            }
        }
    }
}
