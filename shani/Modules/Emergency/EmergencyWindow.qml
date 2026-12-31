// Emergency, unlocked: the same card as the lock screen's (EmergencyCard), in
// a window of the Calls app - a number opens its dial pad, filled in.
import Quickshell
import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Services
import qs.Modules.Emergency

AppWindow {
    id: win
    appName: "Calls"
    doc: Tr.t("Emergency")
    visible: Ui.emergency
    onGone: Ui.emergency = false
    implicitWidth: Theme.px(520)
    implicitHeight: Theme.px(560)
    Flickable {
        anchors.fill: parent
        anchors.margins: Theme.edge(Theme.space(5))
        contentHeight: card.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        EmergencyCard {
            id: card
            width: parent.width
            onDone: Ui.emergency = false
        }
    }
}
