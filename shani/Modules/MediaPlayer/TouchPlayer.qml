// A video's controls for fingers, over the picture (the toolbar is a mouse's):
// back, the title and the lock along the top; play and ten seconds each way in
// the middle, where thumbs reach on either side; where it is along the bottom;
// everything else, by name, in a sheet. They fade in on a tap and go by
// themselves (MediaPlayerWindow.chromeShown).
//   tap            show or hide these       twice at a side   10 seconds that way
//   drag along     seek                     hold              twice the speed, until let go
//   drag up/down   brightness, volume       pinch             fill the screen
import QtQuick
import QtQuick.Layouts
import QtMultimedia
import qs.Common
import qs.Services
import "../../Common/Gestures.js" as G

Item {
    id: root
    required property var host        // the window
    required property var media       // its MediaPlayer
    readonly property bool shown: host.chromeShown && !host.touchLocked
    readonly property bool upright: height > width
    readonly property color shade: Theme.alpha(Theme.bg, 0.8)
    readonly property bool timed: media.duration > 0
    property bool countDown: false              // the right-hand time: the whole, or what is left (a tap changes it)

    component Round: Rectangle {
        id: round
        property string icon
        property string name
        property string mark: ""           // a few letters under the icon ("10")
        property real size: Theme.px(56)
        property bool lit: false
        signal clicked()
        Layout.preferredWidth: size
        Layout.preferredHeight: size
        width: size; height: size; radius: size / 2
        color: area.pressed ? Theme.alpha(Theme.text, 0.25) : lit ? Theme.accent : Theme.alpha(Theme.bg, 0.45)
        opacity: enabled ? 1 : 0.35
        scale: area.pressed ? 0.94 : 1
        Behavior on scale { NumberAnimation { duration: Theme.durMicro; easing.type: Easing.OutCubic } }
        Accessible.role: Accessible.Button
        Accessible.name: name
        Accessible.onPressAction: clicked()
        Icon {
            anchors.centerIn: parent
            anchors.verticalCenterOffset: round.mark !== "" ? -Theme.px(6) : 0
            name: round.icon
            size: round.size * 0.42
            color: round.lit ? Theme.accentInk : Theme.text
        }
        Text {
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: Theme.px(8) }
            visible: round.mark !== ""
            text: round.mark
            color: Theme.text
            font.family: Theme.font
            font.pixelSize: Theme.type("caption")
            font.weight: Font.DemiBold
            textFormat: Text.PlainText
        }
        MouseArea { id: area; anchors.fill: parent; onClicked: { round.clicked(); root.host.peek(); } }
        KeyFocus { name: round.name; onActivated: { round.clicked(); root.host.peek(); } }
    }
    component Clock: Text {
        color: Theme.text
        font.family: Theme.font
        font.pixelSize: Theme.type("body")
        font.features: { "tnum": 1 }
        textFormat: Text.PlainText
    }

    Item {
        id: chrome
        anchors.fill: parent
        opacity: root.shown ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Theme.fade(Theme.dur.small); easing.type: Easing.OutCubic } }

        // the picture stays the picture: shaded only where there is something to read
        Rectangle {
            anchors { left: parent.left; right: parent.right; top: parent.top }
            height: top.height + Theme.px(28)
            gradient: Gradient { GradientStop { position: 0; color: root.shade } GradientStop { position: 1; color: "transparent" } }
        }
        Rectangle {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: foot.height + Theme.px(40)
            gradient: Gradient { GradientStop { position: 0; color: "transparent" } GradientStop { position: 1; color: root.shade } }
        }

        RowLayout {
            id: top
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: Theme.px(6) }
            spacing: Theme.px(4)
            IconButton { icon: "go-previous"; tip: Tr.t("Back to the library"); onClicked: root.host.leaveVideo() }
            Text {
                Layout.fillWidth: true
                text: root.host.song ? root.host.song.title : (root.host.tagTitle || PlayQueue.name)
                color: Theme.text
                elide: Text.ElideRight
                font.family: Theme.font
                font.pixelSize: Theme.type("heading")
                font.weight: Font.DemiBold
                textFormat: Text.PlainText
            }
            IconButton { visible: root.host.hasTracks; icon: "media-view-subtitles"; tip: Tr.t("Sound and subtitles"); on: root.host.tracksShown; onClicked: root.host.tracksShown = !root.host.tracksShown }
            IconButton { icon: "changes-prevent-symbolic"; tip: Tr.t("Lock the screen to touches"); onClicked: { root.host.phoneMore = false; root.host.touchLocked = true; root.host.peek(); } }
            IconButton { icon: "view-more"; tip: Tr.t("More playback controls"); on: root.host.phoneMore; onClicked: root.host.phoneMore = !root.host.phoneMore }
        }

        RowLayout {
            anchors.centerIn: parent
            visible: !root.host.phoneMore
            spacing: root.upright ? Theme.px(10) : Theme.px(28)
            Round { visible: PlayQueue.queue.length > 1; size: Theme.px(48); icon: "media-skip-backward"; name: Tr.t("Previous"); onClicked: PlayQueue.previous() }
            Round { visible: root.timed; icon: "media-seek-backward"; mark: "10"; name: Tr.t("Back 10 seconds"); onClicked: root.host.skip(-10) }
            Round { size: Theme.px(76); lit: true; icon: PlayQueue.playing ? "media-playback-pause" : "media-playback-start"; name: PlayQueue.playing ? Tr.t("Pause") : Tr.t("Play"); onClicked: root.host.toggle() }
            Round { visible: root.timed; icon: "media-seek-forward"; mark: "10"; name: Tr.t("On 10 seconds"); onClicked: root.host.skip(10) }
            Round { visible: PlayQueue.queue.length > 1; size: Theme.px(48); icon: "media-skip-forward"; name: Tr.t("Next"); onClicked: PlayQueue.next() }
        }

        ColumnLayout {
            id: foot
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: Theme.px(14); rightMargin: Theme.px(14); bottomMargin: Theme.px(6) }
            visible: !root.host.phoneMore
            spacing: 0
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.px(10)
                Clock { text: PlayQueue.clock((seek.pressed ? seek.at : root.media.position) / 1000) }
                Item {
                    id: bar
                    visible: root.timed
                    Layout.fillWidth: true
                    Layout.preferredHeight: Theme.touchTarget
                    readonly property real part: root.timed ? Math.max(0, Math.min(1, (seek.pressed ? seek.at : root.media.position) / root.media.duration)) : 0
                    Accessible.role: Accessible.Slider
                    Accessible.name: Tr.t("Position") + ": " + PlayQueue.clock(PlayQueue.position) + " / " + PlayQueue.clock(PlayQueue.duration)
                    Rectangle {
                        id: rail
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width
                        height: seek.pressed ? Theme.px(8) : Theme.px(4)       // thicker under the finger
                        radius: height / 2
                        color: Theme.alpha(Theme.text, 0.3)
                        Behavior on height { NumberAnimation { duration: Theme.durMicro; easing.type: Easing.OutCubic } }
                        Rectangle { width: parent.width * bar.part; height: parent.height; radius: parent.radius; color: Theme.accent }
                        Repeater {
                            model: root.timed ? PlayQueue.chapters : []
                            Rectangle {
                                required property var modelData
                                x: rail.width * Math.max(0, Math.min(1, modelData.start / root.media.duration))
                                width: Theme.px(2); height: rail.height
                                color: Theme.bg
                            }
                        }
                    }
                    Rectangle {
                        width: seek.pressed ? Theme.px(20) : Theme.px(14); height: width; radius: width / 2
                        x: rail.width * bar.part - width / 2
                        anchors.verticalCenter: parent.verticalCenter
                        color: Theme.accent
                    }
                    MouseArea {
                        id: seek
                        anchors.fill: parent
                        enabled: root.media.seekable && root.timed
                        preventStealing: true
                        property real at: 0
                        function place(x) { at = Math.max(0, Math.min(1, x / width)) * root.media.duration; root.host.note(PlayQueue.clock(at / 1000)); }
                        onPressed: m => place(m.x)
                        onPositionChanged: m => place(m.x)
                        onReleased: { root.media.position = at; root.host.peek(); }
                    }
                    KeyFocus { enabled: seek.enabled; slider: true; name: Tr.t("Position"); onStep: dir => { root.host.skip(dir * 10); root.host.peek(); } }
                }
                Item { visible: !root.timed; Layout.fillWidth: true }
                Clock {
                    text: !root.timed ? Tr.t("Live") : root.countDown ? "-" + PlayQueue.clock((root.media.duration - root.media.position) / 1000) : PlayQueue.clock(root.media.duration / 1000)
                    MouseArea { objectName: "nav:pointer"; anchors { fill: parent; margins: -Theme.px(12) } onClicked: { root.countDown = !root.countDown; root.host.peek(); } }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.px(4)
                Button {
                    flat: true
                    text: PlayQueue.rate + "×"
                    Accessible.name: Tr.t("Speed %1×", PlayQueue.rate)
                    onClicked: { const s = PlayQueue.speedPresets, i = s.indexOf(PlayQueue.rate); PlayQueue.setRate(s[(i + 1) % s.length]); root.host.peek(); }
                }
                Item { Layout.fillWidth: true }
                Button { flat: true; text: PlayQueue.filling ? Tr.t("Whole picture") : Tr.t("Fill"); onClicked: { PlayQueue.filling = !PlayQueue.filling; root.host.peek(); } }
                IconButton { visible: AutoRotate.output !== ""; icon: "object-rotate-right"; tip: Tr.t("Turn the picture"); onClicked: { AutoRotate.turn(); root.host.peek(); } }
                IconButton { icon: root.host.fullscreen ? "view-restore" : "view-fullscreen"; tip: root.host.fullscreen ? Tr.t("Leave full screen") : Tr.t("Full screen"); onClicked: root.host.fullscreen = !root.host.fullscreen }
            }
        }
    }

    // ---- everything else, by name ----
    MouseArea { objectName: "nav:keys"; anchors.fill: parent; visible: root.host.phoneMore; onClicked: root.host.phoneMore = false }
    Rectangle {
        id: sheet
        readonly property real pulled: Math.max(0, grip.dy)
        visible: root.host.phoneMore
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width, Theme.px(560))
        height: Math.min(parent.height - Theme.px(8), actions.implicitHeight + Theme.px(40))
        y: parent.height - height + pulled
        radius: Theme.radiusLarge
        color: Theme.alpha(Theme.bg, 0.96)
        border.width: 1
        border.color: Theme.border
        MouseArea { objectName: "nav:pointer"; anchors.fill: parent }        // swallows taps on the sheet
        Rectangle { anchors.horizontalCenter: parent.horizontalCenter; y: Theme.px(8); width: Theme.px(40); height: Theme.px(4); radius: height / 2; color: Theme.dim }
        MouseArea {                                     // pulled down, it goes
            id: grip
            objectName: "nav:keys"
            anchors { left: parent.left; right: parent.right; top: parent.top }
            height: Theme.px(28)
            property real dy: 0
            property real fromY: 0
            property var track: []
            onPressed: m => { fromY = mapToItem(root, m.x, m.y).y; track = []; }
            onPositionChanged: m => { const y = mapToItem(root, m.x, m.y).y; dy = y - fromY; track = track.slice(-60).concat([[0, y, Date.now()]]); }
            onReleased: { if (dy + G.project(G.velocity(track, Date.now()).y) > sheet.height * 0.4) root.host.phoneMore = false; dy = 0; }
            onCanceled: dy = 0
        }
        Flickable {
            anchors { fill: parent; topMargin: Theme.px(28); leftMargin: Theme.px(8); rightMargin: Theme.px(8); bottomMargin: Theme.px(8) }
            contentHeight: actions.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            GridLayout {
                id: actions
                width: parent.width
                columns: 2
                rowSpacing: 0
                columnSpacing: Theme.px(4)
                Repeater {
                    model: [
                        { icon: "view-list", name: Tr.t("Queue"), run: () => root.host.listShown = true },
                        { icon: "view-restore", name: Tr.t("Mini player"), run: () => root.host.setMini(true) },
                        { icon: "document-open-recent", name: Tr.t("Recent media"), run: () => root.host.recentShown = true },
                        { icon: "document-open", name: Tr.t("Open a file"), run: () => root.host.pick() },
                        { icon: "network-workgroup", name: Tr.t("Open network stream"), run: () => root.host.streamShown = true },
                        { icon: "video-display", name: Tr.t("Play on a TV"), off: PlayQueue.isStream || !TvCast.canPlay(PlayQueue.current), run: () => { PlayQueue.pauseRequested(); TvCast.pick(PlayQueue.current); } },
                        { icon: "alarm", name: Tr.t("Sleep timer and bookmarks"), run: () => root.host.audiobookShown = true },
                        { icon: "media-playlist-repeat", name: PlayQueue.repeat === "off" ? Tr.t("Repeat: off") : PlayQueue.repeat === "all" ? Tr.t("Repeat: all") : Tr.t("Repeat: this one"), stay: true, run: () => root.host.cycleRepeat() },
                        { icon: "media-playlist-shuffle", name: PlayQueue.shuffle ? Tr.t("Shuffle: on") : Tr.t("Shuffle: off"), stay: true, run: () => PlayQueue.shuffle = !PlayQueue.shuffle },
                        { icon: "camera-photo", name: Tr.t("Save this frame as a picture"), run: () => root.host.saveFrame() },
                        { icon: "document-properties", name: Tr.t("Media properties"), run: () => root.host.infoShown = true },
                        { icon: "document-save-as", name: Tr.t("Convert this file…"), off: PlayQueue.isStream, run: () => { Ui.converterFiles = [PlayQueue.current]; Ui.converter = true; } },
                        { icon: "folder-open", name: Tr.t("Show in Files"), off: PlayQueue.isStream, run: () => root.host.reveal() }
                    ]
                    ListRow {
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1             // two equal columns
                        icon: modelData.icon
                        title: modelData.name
                        enabled: !modelData.off
                        onClicked: { if (!modelData.stay) root.host.phoneMore = false; modelData.run(); root.host.peek(); }
                    }
                }
            }
        }
    }

    // locked: a tap shows only the way to unlock
    Button {
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: Theme.px(28) }
        visible: root.host.touchLocked && root.host.peeking
        text: Tr.t("Unlock the screen")
        kind: "primary"
        onClicked: { root.host.touchLocked = false; root.host.peek(); }
    }

    // the volume or the brightness as a finger drags it: a bar on the side it is on
    Rectangle {
        visible: root.host.touchLevel >= 0
        x: root.host.touchLevelSide === "volume" ? parent.width - width - Theme.px(24) : Theme.px(24)
        anchors.verticalCenter: parent.verticalCenter
        width: Theme.px(44)
        height: Math.min(Theme.px(200), parent.height * 0.6)
        radius: width / 2
        color: root.shade
        clip: true
        Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: parent.height * Math.max(0, root.host.touchLevel); radius: parent.radius; color: Theme.accent }
        Icon {
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: Theme.px(12) }
            name: root.host.touchLevelSide === "volume" ? (root.host.touchLevel > 0 ? "audio-volume-high" : "audio-volume-muted") : "display-brightness"
            size: Theme.px(20)
            color: root.host.touchLevel > 0.12 ? Theme.accentInk : Theme.text
        }
    }
}
