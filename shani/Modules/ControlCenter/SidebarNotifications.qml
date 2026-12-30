// The control centre's notifications (one section of Sidebar.qml).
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
    spacing: Theme.px(14)

    // search/filter state
    property string filter: ""

    SectionTitle {
        Layout.fillWidth: true
        text: Notifs.count > 0 ? Tr.t("Notifications · %1", Notifs.count) : Tr.t("Notifications")
        IconButton {
            icon: Notifs.dnd ? "notifications-disabled" : "preferences-system-notifications"
            tip: Notifs.dnd ? Tr.t("Do not disturb") : Tr.t("Notification settings")
            size: Theme.px(26)
            on: Notifs.dnd
            onClicked: Notifs.setDnd(!Notifs.dnd)
        }
        IconButton { visible: Notifs.count > 1; icon: "chat-message-new"; tip: Tr.t("Summarise"); size: Theme.px(26); onClicked: { Ui.closeAll(); Notifs.summarize(); } }
        IconButton { visible: Notifs.count > 0 || Notifs.earlier.length > 0; icon: "edit-clear-all"; tip: Tr.t("Clear all"); size: Theme.px(26); onClicked: Notifs.clearAll() }
    }
    // search field — shown when there are enough notifications to warrant it
    TextField {
        visible: Notifs.count + Notifs.earlier.length > 5
        Layout.fillWidth: true
        placeholder: Tr.t("Search notifications")
        label: Tr.t("Search notifications")
        text: filter
        onTextChanged: filter = text
        // the field hides itself when the total drops to five or fewer; without
        // this the old query keeps hiding rows with no field left to clear it
        onVisibleChanged: if (!visible) filter = ""
    }
    Text {
        visible: Notifs.count === 0 && Notifs.earlier.length === 0
        Layout.fillWidth: true
        Layout.topMargin: Theme.px(6)
        horizontalAlignment: Text.AlignHCenter
        text: Tr.t("You're all caught up")
        color: Theme.faint
        font.family: Theme.font
        font.pixelSize: Theme.type("body")
        textFormat: Text.PlainText
    }
    Text {
        visible: filter !== "" && Notifs.count + Notifs.earlier.length > 5
            && Notifs.list.filter(n => (n.appName + " " + n.summary + " " + n.body).toLowerCase().indexOf(filter.toLowerCase()) >= 0).length === 0
            && Notifs.earlier.filter(e => (e.app + " " + e.summary + " " + e.body).toLowerCase().indexOf(filter.toLowerCase()) >= 0).length === 0
        Layout.fillWidth: true
        horizontalAlignment: Text.AlignHCenter
        text: Tr.t("No notifications match %1", filter)
        color: Theme.faint
        font.family: Theme.font
        font.pixelSize: Theme.type("body")
        textFormat: Text.PlainText
    }
    // grouped by app, newest group first; the app is named once. The rows hold
    // keys (Common/KeyedList): a card stays the same card - its open state and
    // a half-typed reply - while others arrive and go
    readonly property var groups: {
            const q = filter.toLowerCase();
            const groups = [];
            const byKey = {};
            for (const n of Notifs.list) {
                if (q && (n.appName + " " + n.summary + " " + n.body).toLowerCase().indexOf(q) < 0) continue;
                // group by the desktop entry when present, as Popups.appKey does,
                // so one app's two notification kinds do not split into two groups;
                // keep app as the human name the header and Clear button speak
                const key = n.desktopEntry || n.appName || "Notifications";
                let g = byKey[key];
                if (!g)
                    groups.push(g = byKey[key] = { key: key, app: n.appName || "Notifications", items: [] });
                g.items.push(n);
            }
            return groups;
    }
    readonly property var groupMap: { const m = {}; for (const g of groups) m[g.key] = g; return m; }
    Repeater {
        model: KeyedList { keys: groups.map(g => g.key) }
        ColumnLayout {
            id: group
            required property string k
            readonly property var modelData: groupMap[group.k] || ({ key: group.k, app: "", items: [] })
            readonly property var itemMap: { const m = {}; for (const n of group.modelData.items) m[String(n.id)] = n; return m; }
            Layout.fillWidth: true
            spacing: Theme.px(6)
            RowLayout {
                Layout.fillWidth: true
                visible: group.modelData.items.length > 1
                Text {
                    Layout.fillWidth: true
                    text: group.modelData.app + " · " + group.modelData.items.length
                    color: Theme.dim
                    font.family: Theme.font
                    font.pixelSize: Theme.type("small")
                    font.weight: Font.DemiBold
                    textFormat: Text.PlainText
                }
                Button {
                    text: Tr.t("Clear")
                    // every group has a "Clear" button; name the app so a screen
                    // reader can tell which stack a press will empty
                    Accessible.name: Tr.t("Clear all from %1").arg(group.modelData.app)
                    onClicked: group.modelData.items.slice().forEach(n => n.dismiss())
                }
            }
            Repeater {
                model: KeyedList { keys: group.modelData.items.map(n => String(n.id)) }
                NotificationCard {
                    required property string k
                    Layout.fillWidth: true
                    notification: group.itemMap[k] || null
                    showApp: group.modelData.items.length === 1
                }
            }
        }
    }

    // from before the restart: read here, cleared one by one or all at once
    RowLayout {
        visible: Notifs.earlier.filter(e => filter === "" || (e.app + " " + e.summary + " " + (e.body || "")).toLowerCase().indexOf(filter.toLowerCase()) >= 0).length > 0
        Layout.fillWidth: true
        Layout.topMargin: Theme.px(6)
        Text {
            Layout.fillWidth: true
            text: Tr.t("Earlier") + " · " + Notifs.earlier.filter(e => filter === "" || (e.app + " " + e.summary + " " + (e.body || "")).toLowerCase().indexOf(filter.toLowerCase()) >= 0).length
            color: Theme.dim
            font.family: Theme.font
            font.pixelSize: Theme.type("small")
            font.weight: Font.DemiBold
            textFormat: Text.PlainText
        }
        Button {
            text: Tr.t("Clear")
            Accessible.name: Tr.t("Clear all earlier notifications")
            onClicked: Notifs.forgetEarlier()
        }
    }
    Repeater {
        // capped like the launcher's history: 50 stored rows would bury the
        // sidebar; the header above still counts them all, and search narrows
        model: Notifs.earlier.filter(e => filter === "" || (e.app + " " + e.summary + " " + (e.body || "")).toLowerCase().indexOf(filter.toLowerCase()) >= 0).slice(0, 8)
        ListRow {
            required property var modelData
            Layout.fillWidth: true
            icon: "preferences-system-notifications"
            title: modelData.summary
            subtitle: modelData.app + " · " + Tr.date(new Date(modelData.time), Settings.data.use24h ? "ddd HH:mm" : "ddd h:mm AP")
                + (modelData.body ? " - " + modelData.body : "")
            // a tap forgets this row; say so to a screen reader, not just in the Hint
            Accessible.description: subtitle + ". " + Tr.t("Click to clear it")
            onClicked: Notifs.forgetEarlier(modelData)
            Hint { text: Tr.t("From before the restart - click to clear it") }
        }
    }
}
