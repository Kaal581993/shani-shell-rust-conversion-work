// The sidebar (after Budgie's Raven): one column sliding in from the right edge,
// everything you reach for without opening an app. Top to bottom: the hour and
// the power row, sliders, the quick-settings tiles and their detail lists, a
// calendar, what is playing, and the notifications — each with "Ask Chronoa".
// A tile appears only where it can work (no flashlight on a desktop, no
// auto-rotate without an accelerometer).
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
import QtQuick.Controls
import qs.Common
import qs.Services
import qs.Modules.Notifications
import "../../Common/Gestures.js" as G

PanelWindow {
    id: win
    // after the opening focus (Ui.focusFirst keeps the first control in view,
    // which scrolled straight back to the top) and the details' own layout
    Timer { id: detailsScroll; interval: 200; onTriggered: win.showDetails() }
    // a section jump stays pending until the column has settled tall enough
    // to actually reach it (notes/details load async and grow the column)
    property bool scrollPending: false
    // An open section's content, where it is: most are panes in the details below
    // the tiles, but the power choices are in the header, the sound devices under
    // the sliders and the bell's list at the foot. Scrolling and focusing the
    // details pane for those took the panel away from what was opened (and the
    // pane showed empty).
    function openedSection() {
        switch (Ui.expanded) {
        case "": return null;
        case "power": return headerSection.powerChoices;
        case "audio": return slidersSection.audioChoices;
        case "notifications": return notifSection;
        default: return details;
        }
    }
    // for the tests: the opened section all on screen, and the keyboard in it
    function publishView() {
        const t = win.openedSection();
        const info = { expanded: Ui.expanded };
        if (t && t.visible && win.visible) {
            const top = t.mapToItem(flick.contentItem, 0, 0).y;
            info.shown = top >= flick.contentY - 1 && top + t.height <= flick.contentY + flick.height + 1;
            info.topShown = top >= flick.contentY - 1 && top < flick.contentY + flick.height;
            let f = flick.Window.activeFocusItem, inside = false;
            for (; f; f = f.parent)
                if (f === t) { inside = true; break; }
            info.focusIn = inside;
        }
        Ui.quickView = info;
    }
    Timer { id: viewInfo; interval: 400; onTriggered: win.publishView() }
    Connections { target: Ui; function onExpandedChanged() { viewInfo.restart(); } }
    readonly property bool paneOpen: Ui.expanded !== "" && Ui.expanded !== "power" && Ui.expanded !== "audio" && Ui.expanded !== "notifications"
    function showDetails() {
        if (Ui.expanded === "")
            return;
        scrollPending = true;
        applyScroll();
        // and the keyboard with it: focus left on the first control at the top
        // pulled the panel back up the moment anything in the list relaid out
        // (a rename, a device connecting), since the focused control is kept in view.
        // The bell's section has no detail pane, so focus lands there instead.
        if (!win.narrow && win.openedSection())
            Ui.focusFirst(win.openedSection());
    }
    function applyScroll() {
        // the bell's "notifications" has no detail pane: its section is at
        // the foot of the column. Anything else unknown opens at the sliders.
        const target = win.openedSection();
        if (!target || !target.visible) {
            scrollPending = false;
            return;
        }
        // its place in the scrolling column (the power and sound choices sit inside a section)
        const top = target.mapToItem(flick.contentItem, 0, 0).y - Theme.px(8);
        const bottom = top + target.height + Theme.px(16);
        const shown = () => top >= flick.contentY && bottom <= flick.contentY + flick.height;
        // already all on screen: do not jump (expanding from a tile in view used to
        // yank the column away from under the pointer). Its top in view and the rest
        // below the fold counted as shown too, and the power choices stayed hidden:
        // now it moves just far enough, its top never above the panel's
        if (shown()) {
            scrollPending = false;
            return;
        }
        const want = top < flick.contentY ? top : Math.min(top, bottom - flick.height);
        flick.contentY = Math.max(flick.originY, Math.min(want, flick.originY + flick.contentHeight - flick.height));
        // clamped short of the target: stay pending for the next relayout
        // (a section taller than the panel is settled with its top at the panel's)
        if (shown() || Math.abs(flick.contentY - top) < 1)
            scrollPending = false;
    }
    screen: Ui.screen
    // a phone: the sidebar is a shade that covers the screen, so while it is
    // closed it must not be there at all - a transparent window would still
    // take the taps meant for the desktop
    readonly property bool narrow: FormFactor.focused.profile === "phone"
    visible: Ui.controlCenter || exitDelay.running
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "shani-sidebar"
    WlrLayershell.layer: WlrLayer.Overlay
    // while it is open it owns the keyboard: OnDemand let the arrows reach the
    // window behind the shade, so the d-pad walked out of the grid and B
    // (Escape) closed nothing
    WlrLayershell.keyboardFocus: Ui.controlCenter ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    BackgroundEffect.blurRegion: Settings.blurWanted && Ui.controlCenter ? sideRegion : null
    Region { id: sideRegion; item: slide; radius: Theme.radiusLarge }

    NavWindow {}     // known to the keys-and-controller reach check (Ui.navAuditAll)
    Timer { id: exitDelay; interval: Theme.animExit }

    readonly property var player: Media.current
    // the compass reads only while this is open
    Binding { target: Compass; property: "wanted"; value: Ui.controlCenter }
    readonly property var bt: Bluetooth.defaultAdapter
    property string confirm: ""        // the power action waiting for a second click

    // click outside closes
    MouseArea {
        objectName: "nav:pointer"          // a click outside closes it; Escape (a pad's B) does with keys
        anchors.fill: parent
        onClicked: Ui.closeAll()
    }

    Glass {
        id: slide
        // the window is not an Item: the screen reader's name sits on what is drawn
        Accessible.role: Accessible.Pane
        Accessible.name: Tr.t("Control centre")
        strong: true
        // never wider than the screen (a phone's is ~412)
        readonly property bool narrow: win.narrow
        width: narrow ? parent.width : Math.min(Theme.px(420), parent.width - 20)
        // clear of the bar: on a board the bar is at the bottom, so the sidebar
        // starts at the top instead of below a bar that is not there
        readonly property bool bottomBar: FormFactor.barEdge(win.screen.name) === "bottom"
        // stepped aside (a smart or hidden bar, Services/Hiding): no bar to clear
        readonly property bool barGone: Hiding.barShown[win.screen ? win.screen.name : ""] === false
        // a phone: a shade down from the top, the whole width - it follows the
        // finger that pulled it from the top edge, as a phone's does; everywhere
        // else one column in from the right, clear of the bar (docs/FORM-FACTORS.md)
        readonly property real insetTop: narrow || barGone ? Theme.px(10) : (bottomBar ? Theme.px(10) : Theme.barHeight + 18)
        y: narrow ? (Ui.controlCenter ? insetTop : -height - Theme.px(10)) : insetTop
        height: Math.max(0, (win.screen ? win.screen.height : 0) - Osk.heightOn(win.screen ? win.screen.name : "") - insetTop
                            - (narrow ? 0 : bottomBar ? (barGone ? Theme.px(10) : Theme.barHeight + 18) : 10))
        x: narrow ? 0 : (Ui.controlCenter ? parent.width - width - 10 : parent.width + 10)
        radius: Theme.radiusLarge
        // a finger swiping it away: it follows the finger to the right, then goes
        // or settles back (it only reacted on release, and jumped)
        property real dragX: 0
        transform: Translate { x: slide.dragX }
        onDragXChanged: Ui.controlCenterDrag = dragX
        NumberAnimation {
            id: dragHome
            target: slide; property: "dragX"; to: 0
            duration: Theme.durLarge
            easing.type: Easing.OutBack; easing.overshoot: 0.9
        }
        Behavior on x {
            NumberAnimation {
                duration: Ui.controlCenter ? Theme.animEnter : Theme.animExit
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Ui.controlCenter ? Theme.emphasized : Theme.emphasizedExit
            }
        }
        Behavior on y {
            NumberAnimation {
                duration: Ui.controlCenter ? Theme.animEnter : Theme.animExit
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Ui.controlCenter ? Theme.emphasized : Theme.emphasizedExit
            }
        }
        opacity: Ui.controlCenter ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Ui.controlCenter ? Theme.fade(Theme.dur.small) : Theme.fade(Theme.exit(Theme.dur.medium)); easing.type: Easing.InOutQuad } }
        focus: Ui.controlCenter
        Keys.onEscapePressed: Ui.closeAll()
        Keys.onPressed: (e) => {
            if (e.key === Qt.Key_Home) { flick.contentY = 0; e.accepted = true; }
            else if (e.key === Qt.Key_End) { flick.contentY = Math.max(0, flick.contentHeight - flick.height); e.accepted = true; }
        }
        // opened: the keyboard (or a controller) starts on the first control
        // focusFirst can scroll the first control into view and push the clock
        // header off the top; always open at the top of the panel
        Connections {
            target: Ui
            // A tile's details (Bluetooth devices, Wi-Fi networks, ...) are laid
            // out below the whole tile grid - off-screen on most displays, so
            // expanding one looked like nothing happened. Bring them into view.
            function onExpandedChanged() { if (Ui.expanded !== "") detailsScroll.restart(); }
            function onControlCenterChanged() {
                if (Ui.controlCenter) {
                    exitDelay.stop();
                    if (win.narrow) slide.forceActiveFocus();
                    else Ui.focusFirst(slide);
                    // to the top - or to the details, when a section is open
                    Qt.callLater(() => { if (Ui.controlCenter) flick.contentY = flick.originY; });
                    if (Ui.expanded !== "") detailsScroll.restart();
                } else {
                    if (Theme.animExit > 0) exitDelay.restart();
                    win.confirm = "";      // stale two-click power confirm must not survive a close
                    win.scrollPending = false;
                }
            }
        }

        MouseArea { anchors.fill: parent; objectName: "nav:pointer" }   // swallow clicks so they don't close
        // A shade exits down; a desktop sidebar exits right. Keep vertical
        // dismissal on the shade's top handle so lists retain touch scrolling.
        Rectangle {
            visible: win.narrow
            anchors.horizontalCenter: parent.horizontalCenter
            y: Theme.px(4)
            width: Theme.px(40)
            height: Theme.px(3)
            radius: height / 2
            color: Theme.dim
        }
        Item {
            visible: win.narrow
            width: parent.width
            height: Theme.px(16)
            DragHandler {
                target: null
                xAxis.enabled: false
                acceptedDevices: PointerDevice.TouchScreen
                onActiveChanged: if (!active && G.dismissed("down", translation.x, translation.y, Theme.px(80))) Ui.closeAll()
            }
        }
        DragHandler {
            enabled: !win.narrow
            target: null
            xAxis.enabled: true
            yAxis.enabled: false
            acceptedDevices: PointerDevice.TouchScreen
            // measured on the screen, not in the panel: the panel moves with the
            // finger, so its own coordinates would cancel the drag out
            readonly property real pulled: active ? centroid.scenePosition.x - centroid.scenePressPosition.x : 0
            onPulledChanged: if (active) { dragHome.stop(); slide.dragX = Math.max(0, pulled); }
            onActiveChanged: {
                if (active) return;
                if (G.dismissed("right", slide.dragX, 0, Theme.px(80))) {
                    // it leaves from where the finger let go; the offset goes once it is out
                    Ui.closeAll();
                    dragReset.restart();
                } else {
                    dragHome.restart();
                }
            }
        }
        Timer { id: dragReset; interval: Theme.animExit + 60; onTriggered: { dragHome.stop(); slide.dragX = 0; } }

        Flickable {
            id: flick
            anchors.fill: parent
            anchors.margins: Theme.px(16)
            contentHeight: col.implicitHeight
            onContentHeightChanged: if (win.scrollPending) win.applyScroll()
            onContentYChanged: if (win.visible) viewInfo.restart()
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

            ColumnLayout {
                id: col
                width: flick.width
                spacing: Theme.px(14)

                // ---- header ---------------------------------------------------
                SidebarHeader { id: headerSection; objectName: "region:header"; Layout.fillWidth: true; sidebar: win; sidebarClock: clock }

                // ---- sliders --------------------------------------------------
                SidebarSliders { id: slidersSection; objectName: "region:sliders"; Layout.fillWidth: true; sidebar: win }

                // ---- tiles ----------------------------------------------------
                SidebarTiles { objectName: "region:tiles"; Layout.fillWidth: true; sidebar: win }

                // ---- detail lists -------------------------------------------
                SidebarDetails { id: details; objectName: "region:details"; Layout.fillWidth: true; sidebar: win
                    // only a section with a pane here (see openedSection)
                    visible: win.paneOpen }

                // ---- quick notes ---------------------------------------------------
                SidebarNotes { objectName: "region:notes"; Layout.fillWidth: true }

                // a section with nothing to show takes no room (its own content's
                // condition, lifted here: QML's visible is the effective one, so a
                // section cannot ask its hidden children)
                // ---- screen time -------------------------------------------------
                SidebarScreenTime { objectName: "region:screentime"; Layout.fillWidth: true; visible: Settings.data.screenTime && ScreenTime.todayTotal >= 60 }

                // ---- shelf: the newest screenshots, recordings, downloads -------
                SidebarShelf { objectName: "region:shelf"; Layout.fillWidth: true; visible: Shelf.items.length > 0 }

                // ---- drives ------------------------------------------------------
                SidebarDrives { objectName: "region:drives"; Layout.fillWidth: true; visible: Drives.drives.length > 0 }

                // ---- calendar --------------------------------------------------
                SidebarCalendar { objectName: "region:calendar"; Layout.fillWidth: true; sidebarClock: clock }

                // ---- alarms & stopwatch ---------------------------------------
                SidebarClock { objectName: "region:clock"; Layout.fillWidth: true }

                // ---- now playing ------------------------------------------------
                SidebarNowPlaying { objectName: "region:nowplaying"; Layout.fillWidth: true; sidebar: win; visible: win.player !== null }

                // ---- notifications ------------------------------------------
                SidebarNotifications { id: notifSection; objectName: "region:notifications"; Layout.fillWidth: true }

                Item { implicitHeight: Theme.px(4) }
            }
        }
    }

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }
}
