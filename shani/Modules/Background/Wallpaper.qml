// The wallpaper, drawn by the shell on the background layer of every screen —
// so the settings page can change it live (with a cross-fade), and the lock
// screen and greeter show the same picture.
//
// The overview's backdrop (behind the zoomed-out workspaces) gets its own copy,
// made only while the overview is open: niri's layer rule places the
// "shani-backdrop" surface there. The wallpaper itself is not moved there - a
// surface in the backdrop is hidden behind the workspaces the rest of the
// time, and niri then asks it for a frame every second, which redrew the whole
// picture once a second, idle.
import Quickshell
import Quickshell.Wayland
import QtQuick
import "../../Common/FilePaths.js" as FilePaths
import "../../Common/Span.js" as Span
import QtMultimedia
import qs.Common
import qs.Services
import "../../Common/Gestures.js" as Hold

Variants {
    model: Quickshell.screens
    Scope {
    id: scr
    required property var modelData
    // the picture's place: the screen, or its part of one picture over them all
    readonly property var area: Span.area(Array.from(Quickshell.screens).map(q => ({ x: q.x, y: q.y, width: q.width, height: q.height })),
                                          { x: modelData.x, y: modelData.y, width: modelData.width, height: modelData.height }, Settings.data.wallpaperSpan)
    LazyLoader {
        active: Niri.overviewOpen
        PanelWindow {
            screen: scr.modelData
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            color: Theme.bg
            WlrLayershell.namespace: "shani-backdrop"
            WlrLayershell.layer: WlrLayer.Background
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            Image {
                x: scr.area.x; y: scr.area.y; width: scr.area.width; height: scr.area.height
                fillMode: Image.PreserveAspectCrop
                clip: true
                asynchronous: true
                sourceSize: Qt.size(scr.area.width, scr.area.height)
                source: Theme.wallpaper ? FilePaths.fileUrl(Theme.wallpaper) : ""
                visible: status !== Image.Error
            }
        }
    }
    PanelWindow {
        id: wallpaperWin
        screen: scr.modelData
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        color: Theme.bg
        WlrLayershell.namespace: "shani-wallpaper"
        WlrLayershell.layer: WlrLayer.Background
        // the desktop menu takes the keyboard while it is open (arrows, Enter, Escape)
        WlrLayershell.keyboardFocus: (deskMenu.visible) && !Osk.remote ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        // from the keyboard (IPC desktopMenu): in the middle of the screen being worked on
        Connections {
            target: Ui
            function onDesktopMenuChanged() {
                if (!Ui.desktopMenu || scr.modelData.name !== (Niri.focusedOutput || Quickshell.screens[0].name))
                    return;
                Ui.desktopMenu = false;
                deskMenu.openAt((deskMenu.parent.width - deskMenu.width) / 2, (deskMenu.parent.height - deskMenu.height) / 3);
            }
        }

        // two images, so a change fades from the old picture to the new one
        readonly property string wanted: {
            if (Settings.data.wallpaperPerMonitor && !Settings.data.wallpaperSpan) {
                const perMon = Settings.data.wallpapersByMonitor || {};
                const monWall = perMon[scr.modelData.name];
                if (monWall) return monWall;
            }
            return Theme.wallpaper;
        }
        onWantedChanged: swap()
        Component.onCompleted: swap()

        // right-click on the empty desktop: what people look for there
        MouseArea {
            // the desktop: a right-click its menu - with keys the Menu key, a pad's X (Ui.desktopMenu)
            objectName: "nav:pointer"
            anchors.fill: parent
            z: 10
            acceptedButtons: Qt.RightButton | Qt.LeftButton
            // a finger has no right button: a long press opens the same menu
            property var held: Hold.state()
            onPressed: Hold.press(held)
            onPressAndHold: {
                Hold.hold(held);
                deskMenu.openAt(mouseX, mouseY);
            }
            onClicked: e => {
                if (Hold.swallowed(held)) return;      // the click that ends a long press
                if (e.button !== Qt.RightButton) {
                    deskMenu.visible = false;
                    return;
                }
                deskMenu.openAt(e.x, e.y);
            }
        }
        Glass {
            id: deskMenu
            visible: false
            transform: Grow { id: deskGrow; shown: deskMenu.visible }
            opacity: deskGrow.shade
            // kept on the screen, and growing out of the point that was clicked
            function openAt(px, py) {
                x = Math.min(px, parent.width - width - 8);
                y = Math.min(py, parent.height - height - 8);
                deskGrow.origin = Qt.vector3d(px - x, py - y, 0);
                visible = true;
            }
            focus: visible
            onVisibleChanged: if (visible) Ui.focusFirst(deskMenu)
            Keys.onEscapePressed: deskMenu.visible = false
            Accessible.role: Accessible.Pane
            Accessible.name: Tr.t("Desktop menu")
            strong: true
            radius: Theme.px(12)
            z: 11
            width: Theme.px(240)
            height: deskCol.implicitHeight + 12
            Column {
                id: deskCol
                x: 6; y: 6
                width: parent.width - 12
                Repeater {
                    model: [{ icon: "preferences-desktop-wallpaper", label: Tr.t("Change wallpaper"), run: () => Ui.openSettings("personal") },
                            { icon: "view-grid", label: Tr.t("Desktop widgets"), run: () => Ui.openSettings("personal") },
                            { icon: Settings.data.desktopIcons ? "view-hidden" : "user-desktop",
                              label: Settings.data.desktopIcons ? Tr.t("Hide desktop icons") : Tr.t("Show desktop icons"),
                              run: () => Settings.data.desktopIcons = !Settings.data.desktopIcons },
                            { icon: "video-display", label: Tr.t("Displays"), run: () => Ui.openSettings("displays") },
                            { icon: "utilities-terminal", label: Tr.t("Open a terminal"), run: () => Quickshell.execDetached(["sh", "-c", 'cd ~ && exec "$1"', "sh", Launch.terminal || "foot"]) },
                            { icon: "preferences-system", label: Tr.t("Settings"), run: () => Ui.openSettings("") }]
                    ListRow {
                        required property var modelData
                        width: deskCol.width
                        icon: modelData.icon
                        title: modelData.label
                        onClicked: { deskMenu.visible = false; modelData.run(); }
                    }
                }
            }
        }
        function swap() {
            const src = wallpaperWin.wanted ? FilePaths.fileUrl(wallpaperWin.wanted) : "";
            if (!src) {
                a.opacity = 0; b.opacity = 0;
                a.source = ""; b.source = "";
                return;
            }
            const next = a.opacity > 0.5 ? b : a;
            if (FilePaths.fromUrl(String(next.source)) === wallpaperWin.wanted) {
                // the hidden image already holds that exact file: assigning the
                // same source is a no-op and Ready never fires again — clear it
                // first so the toggle always completes (and fades)
                next.source = "";
                Qt.callLater(() => { if (wallpaperWin.wanted) next.source = FilePaths.fileUrl(wallpaperWin.wanted); });
            } else {
                next.source = src;
            }
        }

        // once the cross-fade is over, the picture that faded out lets its pixels go:
        // two full-screen images were kept per screen, one of them never seen
        Timer {
            id: releaseOld
            interval: Theme.anim * 4 + 200
            onTriggered: {
                if (a.opacity === 0 && b.opacity === 1) a.source = "";
                else if (b.opacity === 0 && a.opacity === 1) b.source = "";
            }
        }
        Image {
            id: a
            x: scr.area.x; y: scr.area.y; width: scr.area.width; height: scr.area.height
            fillMode: Image.PreserveAspectCrop
            clip: true
            asynchronous: true
            sourceSize: Qt.size(scr.area.width, scr.area.height)
            opacity: 0
            onStatusChanged: {
                // the path, not the URL text: Qt writes a space back unescaped
                // ("beach #2.png" came back "beach %232.png", not "beach%20%232.png")
                if (status === Image.Ready && FilePaths.fromUrl(String(source)) === wallpaperWin.wanted) { opacity = 1; b.opacity = 0; releaseOld.restart(); }
                else if (status === Image.Error) { opacity = 0; source = ""; }
            }
            Behavior on opacity { NumberAnimation { duration: Theme.fade(640); easing.type: Easing.InOutQuad } }
        }
        Image {
            id: b
            x: scr.area.x; y: scr.area.y; width: scr.area.width; height: scr.area.height
            fillMode: Image.PreserveAspectCrop
            clip: true
            asynchronous: true
            sourceSize: Qt.size(scr.area.width, scr.area.height)
            opacity: 0
            onStatusChanged: {
                // the path, not the URL text: Qt writes a space back unescaped
                // ("beach #2.png" came back "beach %232.png", not "beach%20%232.png")
                if (status === Image.Ready && FilePaths.fromUrl(String(source)) === wallpaperWin.wanted) { opacity = 1; a.opacity = 0; releaseOld.restart(); }
                else if (status === Image.Error) { opacity = 0; source = ""; }
            }
            Behavior on opacity { NumberAnimation { duration: Theme.fade(640); easing.type: Easing.InOutQuad } }
        }

        // the live wallpaper (Services/LiveWallpaper): made only when one is chosen,
        // played only while it can be seen; its first frame fades in over the picture
        Loader {
            x: scr.area.x; y: scr.area.y; width: scr.area.width; height: scr.area.height
            active: LiveWallpaper.enabled
            sourceComponent: Item {
                id: live
                readonly property string why: LiveWallpaper.why[scr.modelData.name] || ""
                onWhyChanged: why === "" ? player.play() : player.pause()
                MediaPlayer {
                    id: player
                    source: FilePaths.fileUrl(LiveWallpaper.video)
                    videoOutput: out
                    loops: MediaPlayer.Infinite
                    audioOutput: AudioOutput { muted: true }
                    Component.onCompleted: if (live.why === "") play()
                    onPlaybackStateChanged: Ui.liveWallpaperPlaying = Object.assign({}, Ui.liveWallpaperPlaying, { [scr.modelData.name]: playbackState === MediaPlayer.PlayingState })
                }
                VideoOutput {
                    id: out
                    anchors.fill: parent
                    fillMode: VideoOutput.PreserveAspectCrop
                    opacity: player.position > 0 ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: Theme.fade(640); easing.type: Easing.InOutQuad } }
                }
            }
        }
    }
}
}
