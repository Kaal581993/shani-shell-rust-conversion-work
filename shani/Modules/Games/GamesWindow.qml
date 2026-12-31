// Games: Minesweeper and Solitaire, drawn by the shell (no network, nothing
// saved but the last game chosen). Rules in Mines.js and Klondike.js.
import Quickshell
import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Services
// a window loaded by path finds its neighbours only through its own module
import qs.Modules.Games

AppWindow {
    id: win
    appName: "Games"
    lowHeight: Theme.px(440)
    visible: Ui.games
    onGone: Ui.games = false
    implicitWidth: Theme.px(860)
    implicitHeight: Theme.px(720)
    readonly property string game: Ui.gamesPick === "solitaire" ? "solitaire" : "mines"

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Theme.edge(Theme.space(4))
        spacing: Theme.space(3)
        SegmentedTabs {
            Layout.alignment: Qt.AlignHCenter
            options: [Tr.t("Minesweeper"), Tr.t("Solitaire")]
            segmentWidth: Theme.px(130)
            currentIndex: win.game === "solitaire" ? 1 : 0
            onActivated: index => Ui.gamesPick = index === 1 ? "solitaire" : "mines"
        }
        Loader {
            Layout.fillWidth: true
            Layout.fillHeight: true
            sourceComponent: win.game === "solitaire" ? solitaire : mines
        }
    }
    Component { id: mines; MinesBoard {} }
    Component { id: solitaire; SolitaireTable { focus: true } }
}
