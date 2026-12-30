// Every shortcut in one sheet: the desktop's (niri's binds, named as niri's own
// overlay names them) and the app in front's own (its menus' accelerators, read
// the way the window menu reads them - Services/AppMenu). Super+Shift+/ shows it;
// Escape or a click outside closes it.
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Services
import "Settings/NiriBinds.js" as NiriBinds

PanelWindow {
    id: win
    visible: Ui.shortcutsSheet
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "shani-shortcuts"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: visible && !Osk.remote ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    property var binds: []
    readonly property var app: Niri.focusedWindow
    readonly property string appName: {
        if (!app) return "";
        const e = DesktopEntries.heuristicLookup(app.app_id || "");
        return e ? e.name : (app.app_id || "");
    }
    // the app's menu items that have a shortcut, flattened: "File › Save", Ctrl+S
    function flatten(items, trail) {
        let out = [];
        for (const it of items || []) {
            const label = String(it.label || "").replace(/_/g, "");
            const path = trail ? trail + " › " + label : label;
            if (it.shortcut)
                out.push({ key: it.shortcut, title: path });
            if (it.items && it.items.length)
                out = out.concat(win.flatten(it.items, path));
        }
        return out;
    }
    readonly property var appKeys: flatten(AppMenu.menus, "")
    onAppKeysChanged: Ui.shortcutsAppListed = appKeys.length
    function keyLabel(k) { return String(k).replace(/\bMod\b/g, "Super").replace(/\+/g, " + "); }

    onVisibleChanged: {
        if (!visible) return;
        bindsRead.running = true;
        if (win.app) AppMenu.load(win.app);
        keys.forceActiveFocus();
    }
    Process {
        id: bindsRead
        // the same file Settings > Keyboard shortcuts reads (SHANI_NIRI_CONFIG for the tests)
        command: ["sh", "-c", 'f="$1"; [ -n "$f" ] || { f="$HOME/.config/niri/config.kdl"; [ -f "$f" ] || f=/etc/niri/config.kdl; }; cat "$f"', "sh", Quickshell.env("SHANI_NIRI_CONFIG") || ""]
        stdout: StdioCollector { onStreamFinished: { win.binds = NiriBinds.parse(text); Ui.shortcutsDesktopListed = win.binds.length; } }
    }

    MouseArea {
        anchors.fill: parent
        onClicked: Ui.shortcutsSheet = false
    }
    Rectangle { anchors.fill: parent; color: Theme.scrim; opacity: 0.5 }

    Glass {
        id: sheet
        anchors.centerIn: parent
        width: Math.min(parent.width - Theme.space(8), Theme.px(980))
        height: Math.min(parent.height - Theme.space(8), Theme.px(680))
        radius: Theme.radiusLarge
        strong: true
        Accessible.role: Accessible.Dialog
        Accessible.name: Tr.t("Keyboard shortcuts")
        MouseArea { anchors.fill: parent }       // a click on the sheet stays on it

        Item {
            id: keys
            focus: true
            Keys.onEscapePressed: Ui.shortcutsSheet = false
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Theme.space(5)
            spacing: Theme.space(3)
            Text {
                text: Tr.t("Keyboard shortcuts")
                color: Theme.text
                font.family: Theme.font
                font.pixelSize: Theme.type("subtitle")
                font.weight: Font.DemiBold
                Accessible.role: Accessible.Heading
                textFormat: Text.PlainText
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: Theme.space(6)
                Repeater {
                    model: [
                        { title: Tr.t("Desktop"), list: win.binds, empty: Tr.t("No shortcuts found in the niri configuration") },
                        { title: win.appName ? Tr.t("In %1").arg(win.appName) : Tr.t("In the app"),
                          list: win.appKeys,
                          empty: AppMenu.loading ? Tr.t("Reading the app's menus…") : Tr.t("This app shows no shortcuts in its menus") }
                    ]
                    ColumnLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 1
                        spacing: Theme.space(2)
                        SectionTitle { text: modelData.title }
                        Text {
                            visible: modelData.list.length === 0
                            text: modelData.empty
                            color: Theme.dim
                            font.family: Theme.font
                            font.pixelSize: Theme.type("body")
                            wrapMode: Text.Wrap
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                        }
                        ListView {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            model: modelData.list
                            spacing: Theme.space(1)
                            boundsBehavior: Flickable.StopAtBounds
                            delegate: RowLayout {
                                required property var modelData
                                width: ListView.view.width
                                spacing: Theme.space(3)
                                Accessible.role: Accessible.ListItem
                                Accessible.name: modelData.title + ", " + win.keyLabel(modelData.key)
                                Text {
                                    Layout.fillWidth: true
                                    text: modelData.title
                                    color: Theme.text
                                    font.family: Theme.font
                                    font.pixelSize: Theme.type("body")
                                    elide: Text.ElideRight
                                    textFormat: Text.PlainText
                                }
                                Rectangle {
                                    radius: Theme.radiusSmall
                                    color: Theme.card
                                    border.color: Theme.cardBorder
                                    implicitWidth: keyText.implicitWidth + Theme.space(3)
                                    implicitHeight: keyText.implicitHeight + Theme.space(1)
                                    Text {
                                        id: keyText
                                        anchors.centerIn: parent
                                        text: win.keyLabel(modelData.key)
                                        color: Theme.text
                                        font.family: Theme.font
                                        font.pixelSize: Theme.type("small")
                                        textFormat: Text.PlainText
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
