// An app asks for keys that reach it while another window is in front (push to
// talk, start a recording). Each one it wants, with the keys it suggests: press
// others, or leave one out. Services/Portal carries the question and the answer;
// bridge/portal_shortcuts.py has niri watch the keys.
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Services
import "../../Common/KeyCombo.js" as KeyCombo
import "../Settings/NiriBinds.js" as NiriBinds

PanelWindow {
    id: win
    NavWindow {}
    readonly property var ask: Portal.asking
    property var keysOf: ({})             // shortcut id -> keys, "" = not allowed
    property string capturing: ""         // the shortcut whose keys are being pressed
    property var binds: []                // the desktop's own, to name what a key does already
    visible: ask !== null && !Lock.locked
    screen: Quickshell.screens.find(s => s.name === Niri.focusedOutput) || Quickshell.screens[0]
    anchors { top: true; bottom: true; left: true; right: true }
    color: Theme.scrim
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "shani-app-shortcuts"
    BackgroundEffect.blurRegion: Settings.blurWanted && visible ? blurArea : null
    Region { id: blurArea; item: card; radius: card.radius }
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: (visible) && !Osk.remote ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    // while keys are pressed for a shortcut, the desktop's own do not act on them
    ShortcutInhibitor { window: win; enabled: win.capturing !== "" }

    onAskChanged: {
        capturing = "";
        const m = {};
        if (ask) {
            Array.from(ask.shortcuts).forEach(s => m[s.id] = s.key || "");
            reader.running = true;
            Qt.callLater(() => allow.forceActiveFocus());
        }
        keysOf = m;
    }
    Process {
        id: reader
        command: ["sh", "-c", 'f="$1"; [ -n "$f" ] || { f="$HOME/.config/niri/config.kdl"; [ -f "$f" ] || f=/etc/niri/config.kdl; }; cat "$f"', "sh", Quickshell.env("SHANI_NIRI_CONFIG") || ""]
        stdout: StdioCollector { onStreamFinished: win.binds = NiriBinds.parse(text) }
    }
    // what these keys do already: the desktop, a shortcut of the person's own,
    // or another line of this window
    function takenBy(id, key) {
        if (!key) return "";
        const n = KeyCombo.norm(key);
        const b = win.binds.find(x => KeyCombo.norm(x.key) === n) || Array.from(Settings.data.customBinds || []).find(x => KeyCombo.norm(x.key) === n);
        if (b) return b.title || b.command;
        const other = ask ? Array.from(ask.shortcuts).find(s => s.id !== id && KeyCombo.norm(win.keysOf[s.id]) === n) : null;
        return other ? other.description : "";
    }
    function setKey(id, key) { win.keysOf = Object.assign({}, win.keysOf, { [id]: key }); }
    readonly property bool clash: ask !== null && Array.from(ask.shortcuts).some(s => win.takenBy(s.id, win.keysOf[s.id]) !== "")
    readonly property bool any: Object.values(keysOf).some(k => k !== "")

    Glass {
        id: card
        Accessible.role: Accessible.Dialog
        Accessible.name: title.text
        strong: true
        anchors.centerIn: parent
        width: Math.min(parent.width - Theme.px(24), Theme.px(560))
        height: Math.min(parent.height - Theme.px(48), form.implicitHeight + Theme.px(44))
        radius: Theme.radiusLarge
        focus: true
        Keys.onPressed: e => {
            if (win.capturing === "") {
                if (e.key === Qt.Key_Escape) { Portal.answerShortcuts(null); e.accepted = true; }
                return;
            }
            e.accepted = true;
            if (e.key === Qt.Key_Escape && !(e.modifiers & ~Qt.KeypadModifier)) { win.capturing = ""; return; }
            const c = KeyCombo.from(e);
            if (c === "") return;
            win.setKey(win.capturing, c);
            win.capturing = "";
            allow.forceActiveFocus();
        }

        ColumnLayout {
            id: form
            anchors.fill: parent
            anchors.margins: Theme.px(22)
            spacing: Theme.px(12)
            Text {
                id: title
                Layout.fillWidth: true
                text: win.ask ? Tr.t("%1 would like shortcuts", Portal.appName(win.ask.app)) : ""
                color: Theme.text
                wrapMode: Text.Wrap
                font.family: Theme.font
                font.pixelSize: Theme.type("heading")
                font.weight: Font.DemiBold
                textFormat: Text.PlainText
            }
            Text {
                Layout.fillWidth: true
                text: Tr.t("These keys reach it even while you work in another window. It learns only that they were pressed.")
                color: Theme.dim
                wrapMode: Text.Wrap
                font.family: Theme.font
                font.pixelSize: Theme.type("body")
                textFormat: Text.PlainText
            }
            Flickable {
                Layout.fillWidth: true
                Layout.fillHeight: true
                implicitHeight: rows.implicitHeight
                contentHeight: rows.implicitHeight
                clip: true
                ColumnLayout {
                    id: rows
                    width: parent.width
                    spacing: Theme.px(8)
                    Repeater {
                        model: win.ask ? Array.from(win.ask.shortcuts) : []
                        ColumnLayout {
                            id: row
                            required property var modelData
                            readonly property string key: win.keysOf[modelData.id] || ""
                            readonly property string taken: win.takenBy(modelData.id, key)
                            readonly property bool listening: win.capturing === modelData.id
                            Layout.fillWidth: true
                            spacing: Theme.px(4)
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Theme.px(8)
                                Text {
                                    Layout.fillWidth: true
                                    text: row.modelData.description
                                    color: Theme.text
                                    wrapMode: Text.Wrap
                                    font.family: Theme.font
                                    font.pixelSize: Theme.type("body")
                                    textFormat: Text.PlainText
                                }
                                Button {
                                    text: row.listening ? Tr.t("Press the keys…") : row.key !== "" ? KeyCombo.pretty(row.key) : Tr.t("Choose keys")
                                    Accessible.name: Tr.t("Keys for %1: %2", row.modelData.description, text)
                                    onClicked: { win.capturing = row.listening ? "" : row.modelData.id; if (win.capturing !== "") card.forceActiveFocus(); }
                                }
                                IconButton {
                                    icon: "edit-clear"
                                    enabled: row.key !== ""
                                    tip: Tr.t("No keys for %1", row.modelData.description)
                                    onClicked: win.setKey(row.modelData.id, "")
                                }
                            }
                            Text {
                                Layout.fillWidth: true
                                visible: row.taken !== ""
                                text: Tr.t("Already used: %1. Press others, or leave it out.", row.taken)
                                color: Theme.danger
                                wrapMode: Text.Wrap
                                font.family: Theme.font
                                font.pixelSize: Theme.type("small")
                                textFormat: Text.PlainText
                            }
                        }
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.px(8)
                Item { Layout.fillWidth: true }
                Button { text: Tr.t("Don't allow"); onClicked: { const m = {}; Object.keys(win.keysOf).forEach(k => m[k] = ""); Portal.answerShortcuts(m); } }
                Button {
                    id: allow
                    text: Tr.t("Allow")
                    kind: "primary"
                    enabled: win.any && !win.clash && win.capturing === ""
                    onClicked: Portal.answerShortcuts(win.keysOf)
                }
            }
        }
    }
}
