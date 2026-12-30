// The game overlay (Super+G): over a fullscreen game or film, the few things
// a person wants without leaving it - the time and battery, what played, the
// volume, the notifications that waited (fullscreen holds them back) and Do not
// disturb. It sits on the overlay layer and takes the keyboard only while open;
// Escape, Super+G or a click outside closes it, and the game keeps its window.
import Quickshell
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Services

PanelWindow {
    id: win
    visible: Ui.gameOverlay
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "shani-game-overlay"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: visible && !Osk.remote ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    readonly property var player: Media.current
    // what waited while the screen was fullscreen
    readonly property var waited: Notifs.suppressed.filter(s => s.reason === "quiet").slice().reverse()
    onVisibleChanged: if (visible) keys.forceActiveFocus()
    // what the panel lists (the tests read it)
    readonly property var listed: visible ? win.waited.slice(0, 4).map(s => s.summary) : []
    onListedChanged: Ui.gameOverlayListed = listed
    SystemClock { id: clock; precision: SystemClock.Minutes }

    MouseArea { anchors.fill: parent; onClicked: Ui.gameOverlay = false }
    Rectangle { anchors.fill: parent; color: Theme.scrim; opacity: 0.35 }

    Item {
        id: keys
        focus: true
        Keys.onEscapePressed: Ui.gameOverlay = false
    }

    Glass {
        id: panel
        objectName: "game-overlay"
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.margins: Theme.space(6)
        width: Theme.px(380)
        height: col.implicitHeight + Theme.space(8)
        radius: Theme.radiusLarge
        strong: true
        Accessible.role: Accessible.Dialog
        Accessible.name: Tr.t("Game overlay")
        MouseArea { anchors.fill: parent }       // a click on the panel stays on it

        ColumnLayout {
            id: col
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Theme.space(4)
            spacing: Theme.space(3)

            // the time, and the charge when there is a battery
            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: Qt.formatTime(clock.date, Settings.data.use24h ? "HH:mm" : "h:mm AP")
                    color: Theme.text
                    font.family: Theme.font
                    font.pixelSize: Theme.type("display")
                    font.weight: Font.DemiBold
                    font.features: { "tnum": 1 }
                    textFormat: Text.PlainText
                }
                Item { Layout.fillWidth: true }
                Text {
                    visible: Power.hasBattery
                    text: (Power.charging ? Tr.t("Charging") + " · " : "") + Math.round(Power.percent * 100) + "%"
                    color: Power.lowAndDischarging ? Theme.amber : Theme.dim
                    font.family: Theme.font
                    font.pixelSize: Theme.type("body")
                    textFormat: Text.PlainText
                }
            }

            // what plays
            RowLayout {
                Layout.fillWidth: true
                visible: win.player !== null
                spacing: Theme.space(2)
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    Text {
                        Layout.fillWidth: true
                        text: win.player ? (win.player.trackTitle || win.player.identity) : ""
                        color: Theme.text
                        font.family: Theme.font
                        font.pixelSize: Theme.type("body")
                        font.weight: Font.Medium
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                    }
                    Text {
                        Layout.fillWidth: true
                        text: win.player ? (win.player.trackArtist || "") : ""
                        visible: text !== ""
                        color: Theme.dim
                        font.family: Theme.font
                        font.pixelSize: Theme.type("small")
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                    }
                }
                IconButton {
                    icon: "media-skip-backward"
                    tip: Tr.t("Previous")
                    enabled: !!win.player && win.player.canGoPrevious
                    onClicked: win.player.previous()
                }
                IconButton {
                    icon: win.player && win.player.isPlaying ? "media-playback-pause" : "media-playback-start"
                    tip: win.player && win.player.isPlaying ? Tr.t("Pause") : Tr.t("Play")
                    enabled: !!win.player && win.player.canTogglePlaying
                    onClicked: win.player.togglePlaying()
                }
                IconButton {
                    icon: "media-skip-forward"
                    tip: Tr.t("Next")
                    enabled: !!win.player && win.player.canGoNext
                    onClicked: win.player.next()
                }
            }

            SliderRow {
                Layout.fillWidth: true
                icon: Audio.muted ? "audio-volume-muted" : "audio-volume-high"
                label: Tr.t("Volume")
                value: Audio.volume
                muted: Audio.muted
                onMoved: v => Audio.setVolume(v)
                onIconClicked: Audio.toggleMute()
            }

            SwitchRow {
                Layout.fillWidth: true
                text: Tr.t("Do not disturb")
                hint: Tr.t("keep notifications back after the game too")
                checked: Notifs.dnd
                onToggled: on => Notifs.setDnd(on)
            }

            // what waited
            SectionTitle {
                text: win.waited.length ? Tr.t("Waiting for you") : Tr.t("Nothing is waiting")
            }
            Repeater {
                model: win.waited.slice(0, 4)
                ColumnLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: 0
                    Text {
                        Layout.fillWidth: true
                        text: modelData.summary
                        color: Theme.text
                        font.family: Theme.font
                        font.pixelSize: Theme.type("body")
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                    }
                    Text {
                        Layout.fillWidth: true
                        text: modelData.app + " · " + Qt.formatTime(new Date(modelData.time), "HH:mm")
                        color: Theme.dim
                        font.family: Theme.font
                        font.pixelSize: Theme.type("caption")
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                    }
                }
            }
        }
    }
}
