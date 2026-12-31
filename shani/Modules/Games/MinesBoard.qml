// Minesweeper's board (rules in Mines.js). Click opens, right-click (or the
// Menu key) flags, a click on an open number with its flags placed opens the
// rest around it. The keyboard reaches every cell: arrows move, Enter opens,
// Menu / Shift+F10 flags.
import QtQuick
import QtQuick.Layouts
import qs.Common
import "Mines.js" as Mines

ColumnLayout {
    id: game
    spacing: Theme.space(3)
    property string size: "small"
    property var board: Mines.make(9, 9, 10)
    property int rev: 0                   // bumped on every change: the cells read it
    property int seconds: 0
    readonly property string status: (game.rev, game.board.state)

    function fresh() {
        const s = Mines.sizes[game.size];
        game.board = Mines.make(s.w, s.h, s.mines);
        game.seconds = 0;
        game.rev++;
    }
    function openCell(i) {
        const b = game.board, c = b.cells[i];
        if (c.open) Mines.chord(b, i, Math.random); else Mines.open(b, i, Math.random);
        game.rev++;
        Ui.gamesState = b.state;
    }
    function flagCell(i) { Mines.flag(game.board, i); game.rev++; }
    Component.onCompleted: fresh()

    Timer {
        interval: 1000
        repeat: true
        running: game.visible && game.status === "playing"
        onTriggered: game.seconds++
    }

    GridLayout {
        Layout.fillWidth: true
        columnSpacing: Theme.space(2)
        rowSpacing: Theme.space(2)
        columns: game.width < Theme.px(520) ? 1 : 2       // a phone: the sizes, then the count and New game
        Picks {
            Layout.fillWidth: false
            label: ""
            options: [{ label: Tr.t("Small"), value: "small" }, { label: Tr.t("Medium"), value: "medium" }, { label: Tr.t("Large"), value: "large" }]
            current: game.size
            onPicked: v => { game.size = v; game.fresh(); }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.space(2)
            Item { Layout.fillWidth: true }
            Text {
                text: (game.rev, Tr.p(Mines.flagsLeft(game.board), "%1 mine left", "%1 mines left")) + "  ·  " + game.seconds + " s"
                color: Theme.dim
                font.family: Theme.font
                font.pixelSize: Theme.type("body")
                font.features: { "tnum": 1 }
                textFormat: Text.PlainText
            }
            Button { text: Tr.t("New game"); onClicked: game.fresh() }
        }
    }
    Text {
        Layout.fillWidth: true
        visible: game.status === "won" || game.status === "lost"
        text: game.status === "won" ? Tr.p(game.seconds, "Cleared in %1 second", "Cleared in %1 seconds") : Tr.t("A mine - try again with New game")
        color: game.status === "won" ? Theme.success : Theme.red
        font.family: Theme.font
        font.pixelSize: Theme.type("heading")
        font.weight: Font.DemiBold
        textFormat: Text.PlainText
    }

    Item {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Grid {
            id: grid
            anchors.centerIn: parent
            columns: game.board.w
            spacing: Theme.px(2)
            readonly property real cell: Math.floor(Math.min((parent.width - (game.board.w - 1) * spacing) / game.board.w,
                                                             (parent.height - (game.board.h - 1) * spacing) / game.board.h, Theme.px(36)))
            Repeater {
                model: game.board.w * game.board.h
                Rectangle {
                    id: cellBox
                    required property int index
                    // a copy each move: the same object handed back is no change to QML, and nothing redrew
                    readonly property var c: (game.rev, Object.assign({}, game.board.cells[index]))
                    width: grid.cell
                    height: grid.cell
                    radius: Theme.px(4)
                    color: c.open ? (c.mine ? Theme.red : Theme.alpha(Theme.text, 0.06))
                                  : area.containsMouse ? Theme.alpha(Theme.accent, 0.35) : Theme.alpha(Theme.text, 0.18)
                    Accessible.role: Accessible.Button
                    Accessible.name: c.open ? (c.mine ? Tr.t("mine") : c.near ? String(c.near) : Tr.t("empty"))
                                            : c.flag ? Tr.t("flagged") : Tr.t("closed")
                    // a screen reader's press opens the cell, as a click does
                    Accessible.onPressAction: game.openCell(index)
                    Text {
                        anchors.centerIn: parent
                        text: cellBox.c.open ? (cellBox.c.mine ? "✱" : cellBox.c.near ? cellBox.c.near : "") : cellBox.c.flag ? "⚑" : ""
                        // a colour per number, from the theme: blue, green, red, then the rest
                        color: cellBox.c.flag && !cellBox.c.open ? Theme.amber
                            : ["", Theme.blue, Theme.success, Theme.red, Theme.accent, Theme.amber, Theme.brand, Theme.text, Theme.dim][cellBox.c.near] || Theme.text
                        font.family: Theme.font
                        font.pixelSize: grid.cell * 0.55
                        font.weight: Font.Bold
                        textFormat: Text.PlainText
                    }
                    MouseArea {
                        id: area
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        onClicked: m => m.button === Qt.RightButton ? game.flagCell(cellBox.index) : game.openCell(cellBox.index)
                        onPressAndHold: game.flagCell(cellBox.index)       // a touch screen's flag
                    }
                    KeyFocus {
                        columns: game.board.w
                        menuable: true
                        onActivated: game.openCell(cellBox.index)
                        onMenu: game.flagCell(cellBox.index)
                    }
                }
            }
        }
    }
}
