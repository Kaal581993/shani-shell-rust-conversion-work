// Solitaire's table (rules in Klondike.js). Click a card to pick it up (a
// face-up card in a column takes the cards on it along), click where it goes;
// a double-click sends it home to a foundation if it fits. Click the stock to
// turn cards. The keyboard reaches every pile: arrows move, Enter picks up or
// puts down, Menu / Shift+F10 sends a card home, D turns cards.
import QtQuick
import QtQuick.Layouts
import qs.Common
import "Klondike.js" as K

ColumnLayout {
    id: table
    spacing: Theme.space(3)
    property int draw: 1
    property var g: K.deal(1, Math.random)
    property int rev: 0
    property var sel: null               // { from, col, index } of the picked-up card
    readonly property bool won: (table.rev, K.won(table.g))
    readonly property bool finishable: (table.rev, K.canFinish(table.g))

    function fresh() { table.g = K.deal(table.draw, Math.random); table.sel = null; table.rev++; Ui.gamesState = "playing"; }
    function changed() { table.rev++; if (K.won(table.g)) Ui.gamesState = "won"; }
    function same(a, b) { return a && b && a.from === b.from && a.col === b.col && a.index === b.index; }
    // a click on a card or an empty pile: pick up, or put down what is held
    function clickAt(src, dst) {
        if (table.sel && dst) {
            const moved = K.move(table.g, table.sel, dst);
            table.sel = null;
            if (moved) { table.changed(); return; }
        }
        if (!src || table.same(src, table.sel)) { table.sel = null; table.rev++; return; }
        table.sel = K.taken(table.g, src).length ? src : null;
        table.rev++;
    }
    function home(src) { table.sel = null; if (K.autoMove(table.g, src)) table.changed(); else table.rev++; }
    function turn() { table.sel = null; K.drawCards(table.g); table.changed(); }
    Component.onCompleted: fresh()

    readonly property real cardW: Math.min(Theme.px(96), (width - 6 * Theme.space(2)) / 7)
    readonly property real cardH: cardW * 1.4
    readonly property real fan: cardH * 0.24
    readonly property real fanDown: cardH * 0.1

    Keys.onPressed: e => { if (e.key === Qt.Key_D) { table.turn(); e.accepted = true; } }

    // one card, face up or down
    component CardFace: Rectangle {
        id: face
        property var card: null
        property bool picked: false
        width: table.cardW
        height: table.cardH
        radius: Theme.px(6)
        color: card && card.up ? "white" : Theme.accent
        border.width: picked ? Theme.px(3) : 1
        border.color: picked ? Theme.amber : Theme.alpha("black", 0.25)
        Text {
            visible: !!face.card && face.card.up
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.margins: Theme.px(5)
            text: face.card && face.card.up ? K.label(face.card) : ""
            color: face.card && K.red(face.card) ? "#c62828" : "#1b1b1b"
            font.family: Theme.font
            font.pixelSize: table.cardW * 0.2
            font.weight: Font.Bold
            textFormat: Text.PlainText
        }
        Text {
            visible: !!face.card && face.card.up
            anchors.centerIn: parent
            anchors.verticalCenterOffset: table.cardH * 0.08
            text: face.card && face.card.up ? K.SUITS[face.card.s] : ""
            color: face.card && K.red(face.card) ? "#c62828" : "#1b1b1b"
            font.pixelSize: table.cardW * 0.42
            textFormat: Text.PlainText
        }
    }
    // an empty place: a pile that could take a card
    component Place: Rectangle {
        width: table.cardW
        height: table.cardH
        radius: Theme.px(6)
        color: "transparent"
        border.width: 1
        border.color: Theme.alpha(Theme.text, 0.25)
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.space(2)
        Picks {
            Layout.fillWidth: false
            label: ""
            options: [{ label: Tr.t("Turn one"), value: 1 }, { label: Tr.t("Turn three"), value: 3 }]
            current: table.draw
            onPicked: v => { table.draw = v; table.fresh(); }
        }
        Item { Layout.fillWidth: true }
        Text {
            text: (table.rev, Tr.p(table.g.moves, "%1 move", "%1 moves"))
            color: Theme.dim
            font.family: Theme.font
            font.pixelSize: Theme.type("body")
            textFormat: Text.PlainText
        }
        Button { visible: table.finishable; kind: "primary"; text: Tr.t("Finish"); onClicked: { K.finish(table.g); table.changed(); } }
        Button { text: Tr.t("New game"); onClicked: table.fresh() }
    }
    Text {
        visible: table.won
        text: Tr.t("Solved in %1 moves").arg(table.g.moves)
        color: Theme.success
        font.family: Theme.font
        font.pixelSize: Theme.type("heading")
        font.weight: Font.DemiBold
        textFormat: Text.PlainText
    }

    // stock, waste, and the four foundations
    Row {
        spacing: Theme.space(2)
        Item {
            width: table.cardW; height: table.cardH
            Place { visible: (table.rev, table.g.stock.length === 0) }
            CardFace { visible: (table.rev, table.g.stock.length > 0); card: ({ up: false }) }
            Accessible.role: Accessible.Button
            Accessible.name: (table.rev, table.g.stock.length) ? Tr.p(table.g.stock.length, "Stock, %1 card: turn", "Stock, %1 cards: turn") : Tr.t("Stock empty: turn the waste over")
            Accessible.onPressAction: table.turn()
            MouseArea { anchors.fill: parent; onClicked: table.turn() }
            KeyFocus { onActivated: table.turn() }
        }
        Item {
            width: table.cardW + (table.draw === 3 ? table.cardW * 0.4 : 0); height: table.cardH
            Place { visible: (table.rev, table.g.waste.length === 0) }
            Repeater {
                model: (table.rev, table.g.waste.slice(-table.draw))
                CardFace {
                    required property var modelData
                    required property int index
                    x: index * table.cardW * 0.2
                    card: modelData
                    picked: table.sel && table.sel.from === "waste" && index === Math.min(table.draw, table.g.waste.length) - 1
                }
            }
            Accessible.role: Accessible.Button
            Accessible.name: (table.rev, table.g.waste.length) ? Tr.t("Waste: %1").arg(K.label(K.top(table.g.waste))) : Tr.t("Waste empty")
            Accessible.onPressAction: table.clickAt({ from: "waste" }, null)
            MouseArea { anchors.fill: parent; onClicked: table.clickAt({ from: "waste" }, null); onDoubleClicked: table.home({ from: "waste" }) }
            KeyFocus { menuable: true; onActivated: table.clickAt({ from: "waste" }, null); onMenu: table.home({ from: "waste" }) }
        }
        Item { width: table.cardW; height: 1 }
        Repeater {
            model: 4
            Item {
                id: fpile
                required property int index
                width: table.cardW; height: table.cardH
                readonly property var pile: (table.rev, table.g.found[index])
                Place {}
                CardFace { visible: fpile.pile.length > 0; card: K.top(fpile.pile); picked: table.sel && table.sel.from === "found" && table.sel.col === fpile.index }
                Accessible.role: Accessible.Button
                Accessible.name: fpile.pile.length ? Tr.t("Foundation: %1").arg(K.label(K.top(fpile.pile))) : Tr.t("Empty foundation")
                Accessible.onPressAction: table.clickAt(fpile.pile.length ? { from: "found", col: fpile.index } : null, { to: "found", col: fpile.index })
                MouseArea { anchors.fill: parent; onClicked: table.clickAt(fpile.pile.length ? { from: "found", col: fpile.index } : null, { to: "found", col: fpile.index }) }
                KeyFocus { onActivated: table.clickAt(fpile.pile.length ? { from: "found", col: fpile.index } : null, { to: "found", col: fpile.index }) }
            }
        }
    }

    // the seven columns
    Row {
        Layout.fillHeight: true
        spacing: Theme.space(2)
        Repeater {
            model: 7
            Item {
                id: col
                required property int index
                readonly property var pile: (table.rev, table.g.tab[index])
                width: table.cardW
                height: Math.max(table.cardH, col.yOf(pile.length - 1) + table.cardH)
                function yOf(i) {
                    let y = 0;
                    for (let k = 0; k < i; k++) y += col.pile[k].up ? table.fan : table.fanDown;
                    return y;
                }
                Place {
                    Accessible.role: Accessible.Button
                    Accessible.name: Tr.t("Empty column")
                    Accessible.onPressAction: table.clickAt(null, { to: "tab", col: col.index })
                    MouseArea { anchors.fill: parent; onClicked: table.clickAt(null, { to: "tab", col: col.index }) }
                    KeyFocus { onActivated: table.clickAt(null, { to: "tab", col: col.index }) }
                    visible: col.pile.length === 0
                }
                Repeater {
                    model: col.pile
                    CardFace {
                        id: tc
                        required property var modelData
                        required property int index
                        y: col.yOf(index)
                        card: modelData
                        picked: table.sel && table.sel.from === "tab" && table.sel.col === col.index && index >= table.sel.index
                        Accessible.role: Accessible.Button
                        Accessible.name: modelData.up ? K.label(modelData) : Tr.t("face down")
                        Accessible.onPressAction: table.clickAt(tc.src, { to: "tab", col: col.index })
                        readonly property var src: ({ from: "tab", col: col.index, index: tc.index })
                        MouseArea {
                            anchors.fill: parent
                            enabled: tc.modelData.up
                            onClicked: table.clickAt(tc.src, { to: "tab", col: col.index })
                            onDoubleClicked: if (tc.index === col.pile.length - 1) table.home(tc.src)
                        }
                        KeyFocus {
                            enabled: tc.modelData.up
                            menuable: true
                            onActivated: table.clickAt(tc.src, { to: "tab", col: col.index })
                            onMenu: if (tc.index === col.pile.length - 1) table.home(tc.src)
                        }
                    }
                }
            }
        }
    }
}
