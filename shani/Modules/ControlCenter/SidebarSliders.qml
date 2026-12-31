// The control centre's sliders (one section of Sidebar.qml).
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import Quickshell.Services.Notifications
import Quickshell.Bluetooth
import Quickshell.Networking
import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Services
import qs.Modules.Notifications

ColumnLayout {
    required property var sidebar
    // the sound devices, opened by a slider's arrow: Sidebar scrolls to and focuses them
    readonly property alias audioChoices: audioPanel
    spacing: Theme.px(14)

    SliderRow {
        Layout.fillWidth: true
        icon: Audio.icon
        value: Audio.volume / Audio.maxVolume
        // the row prints value*100; with over-amplification that understates the
        // level, so name the real percent here (tip + accessible name)
        label: Tr.t("Volume %1%", Audio.realPercent)
        muted: Audio.muted
        hasDetail: true
        expanded: Ui.expanded === "audio"
        onMoved: v => Audio.setVolume(v * Audio.maxVolume)
        onIconClicked: Audio.toggleMute()
        onDetail: Ui.expanded = Ui.expanded === "audio" ? "" : "audio"
    }
    SliderRow {
        Layout.fillWidth: true
        visible: Audio.source !== null
        icon: Audio.micMuted ? "microphone-sensitivity-muted" : "audio-input-microphone"
        value: Audio.micVolume
        muted: Audio.micMuted
        level: micLevel.enabled ? Math.min(1, micLevel.peak * 1.5) : -1
        hasDetail: true
        expanded: Ui.expanded === "audio"
        onMoved: v => Audio.setMicVolume(v)
        onIconClicked: Audio.toggleMic()
        onDetail: Ui.expanded = Ui.expanded === "audio" ? "" : "audio"
        PwNodePeakMonitor {
            id: micLevel
            node: Audio.source
            enabled: sidebar.visible && Ui.controlCenter && !Audio.micMuted
        }
    }
    SliderRow {
        Layout.fillWidth: true
        visible: Brightness.available
        icon: "display-brightness"
        value: Brightness.value
        onMoved: v => Brightness.set(v)
    }

    ColumnLayout {
        id: audioPanel
        visible: Ui.expanded === "audio"
        Layout.fillWidth: true
        spacing: 2
        SectionTitle { text: Tr.t("Output") }
        Repeater {
            model: Audio.sinks
            ListRow {
                required property var modelData
                Layout.fillWidth: true
                icon: "audio-speakers"
                title: Audio.nodeName(modelData)
                selected: Audio.playsOn(modelData)
                onClicked: Audio.useSink(modelData)
            }
        }
        // more than one at once: tick the outputs that should play
        ListRow {
            id: several
            property bool open: false
            property var picked: []
            visible: Audio.sinks.length > 1 || Audio.togetherOn
            Layout.fillWidth: true
            icon: "view-grid"
            title: Tr.t("Several at once")
            subtitle: Audio.togetherError !== "" ? Audio.togetherError
                : several.open && several.picked.length < 2 ? Tr.t("pick two or more") : ""
            onClicked: {
                several.picked = Audio.togetherOn ? Audio.together : Audio.sinks.filter(n => Audio.playsOn(n)).map(n => n.name);
                several.open = !several.open;
            }
        }
        Flow {
            visible: several.visible && several.open
            Layout.fillWidth: true
            Layout.bottomMargin: Theme.px(6)
            spacing: Theme.px(6)
            Repeater {
                model: several.open ? Audio.sinks : []
                Choice {
                    required property var modelData
                    text: Audio.nodeName(modelData)
                    selected: several.picked.indexOf(modelData.name) >= 0
                    onClicked: {
                        const rest = several.picked.filter(n => n !== modelData.name);
                        several.picked = rest.length < several.picked.length ? rest : rest.concat([modelData.name]);
                        if (several.picked.length > 1 || Audio.togetherOn) Audio.setTogether(several.picked);
                    }
                }
            }
        }
        SectionTitle { visible: Audio.players.length > 0; text: Tr.t("Apps") }
        Repeater {
            model: Audio.players
            ColumnLayout {
            id: app
            required property var modelData
            readonly property int minutesLeft: Audio.mutedLeft(modelData)
            property bool open: false
            Layout.fillWidth: true
            spacing: Theme.px(4)
            SliderRow {
                readonly property var modelData: app.modelData
                Layout.fillWidth: true
                label: Audio.streamName(modelData)
                hasDetail: true
                expanded: app.open
                onDetail: app.open = !app.open
                icon: modelData.audio && modelData.audio.muted ? "audio-volume-muted" : "audio-volume-high"
                value: modelData.audio ? modelData.audio.volume : 0
                muted: modelData.audio ? modelData.audio.muted : false
                onMoved: v => modelData.audio.volume = v
                onIconClicked: Audio.toggleAppMute(modelData)
                Text {
                    text: Audio.streamName(modelData)
                    color: Theme.dim
                    font.family: Theme.font
                    font.pixelSize: Theme.type("caption")
                    Layout.maximumWidth: Theme.px(90)
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                }
            }
            // quiet for a while, and its sound back by itself
            Flow {
                visible: app.open || app.minutesLeft > 0
                Layout.fillWidth: true
                Layout.bottomMargin: Theme.px(6)
                spacing: Theme.px(6)
                Text {
                    height: Theme.px(28)
                    verticalAlignment: Text.AlignVCenter
                    Accessible.role: Accessible.StaticText
                    Accessible.name: text
                    text: app.minutesLeft > 0 ? Tr.p(app.minutesLeft, "Muted for %1 more minute", "Muted for %1 more minutes") : Tr.t("Mute for")
                    color: Theme.dim
                    font.family: Theme.font
                    font.pixelSize: Theme.type("small")
                    textFormat: Text.PlainText
                }
                Repeater {
                    model: app.open ? [{ m: 15, t: Tr.t("15 min") }, { m: 60, t: Tr.t("1 hour") }, { m: 480, t: Tr.t("8 hours") }] : []
                    Choice {
                        required property var modelData
                        text: modelData.t
                        accessibleName: Tr.t("Mute %1 for %2").arg(Audio.streamName(app.modelData)).arg(modelData.t)
                        onClicked: { Audio.muteFor(app.modelData, modelData.m); app.open = false; }
                    }
                }
                Choice { visible: app.minutesLeft > 0; text: Tr.t("Unmute now"); onClicked: Audio.muteFor(app.modelData, 0) }
            }
            }
        }
        // a heading only over a list: with no microphone to pick it read as broken
        SectionTitle { visible: Audio.sources.length > 0; text: Tr.t("Input") }
        Repeater {
            model: Audio.sources
            ListRow {
                required property var modelData
                Layout.fillWidth: true
                icon: "audio-input-microphone"
                title: Audio.nodeName(modelData)
                selected: modelData === Audio.source
                onClicked: Audio.useSource(modelData)
            }
        }
    }
}
