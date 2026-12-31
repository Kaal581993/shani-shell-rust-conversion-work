// What a standard account may open and install (Settings > Users, an administrator
// looking at someone else). The filter is malcontent's, read and written by
// bridge/appfilter.py; saving asks for the administrator's password once.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Services

ColumnLayout {
    id: root
    required property string user
    spacing: Theme.px(8)
    property bool open: false
    property var apps: []                 // [{ id, name, icon, blocked, with }]
    property bool installs: true
    property string before: ""            // what is stored, to know whether anything changed
    property string status: ""            // "" | loading | saving | saved | failed
    property string message: ""
    property string find: ""
    function answer() { return JSON.stringify({ blocked: apps.filter(a => a.blocked).map(a => a.id), installs: installs }); }
    readonly property bool changed: status !== "loading" && answer() !== before
    readonly property int blockedCount: apps.filter(a => a.blocked).length

    onOpenChanged: if (open) run("get", "")
    function run(verb, input) {
        status = verb === "get" ? "loading" : "saving";
        message = "";
        tool.input = input;
        tool.verb = verb;
        tool.command = [AppFilter.tool, verb, user];
        tool.stdinEnabled = true;
        tool.running = true;
    }
    // apps that start the same program go together
    function setBlocked(app, blocked) {
        apps = apps.map(a => a.id === app.id || app.with.indexOf(a.name) >= 0 && a.with.indexOf(app.name) >= 0 ? Object.assign({}, a, { blocked: blocked }) : a);
    }
    Process {
        id: tool
        property string input: ""
        property string verb: ""
        stdinEnabled: true
        onStarted: { write(input); stdinEnabled = false; }
        stdout: StdioCollector { id: out }
        onExited: {
            let r = {};
            try { r = JSON.parse(out.text); } catch (e) { r = { ok: false, error: "" }; }
            root.status = !r.ok ? "failed" : tool.verb === "set" ? "saved" : "";
            if (r.ok && tool.verb === "get") { root.apps = r.apps; root.installs = r.installs; }
            if (r.ok) root.before = root.answer();
            root.message = r.ok ? "" : r.error === "denied" ? Tr.t("Nothing was changed: an administrator's password is needed.")
                : r.error === "missing" ? Tr.t("Parental controls are not installed.")
                : r.error === "list" ? Tr.t("This account is limited to a list of allowed apps, set by another tool. Change it there.")
                : r.error || Tr.t("That didn't work");
        }
    }

    ListRow {
        Layout.fillWidth: true
        icon: "preferences-system-parental-controls"
        title: Tr.t("Parental controls")
        subtitle: Tr.t("The apps this person may open and install")
        onClicked: root.open = !root.open
    }
    ColumnLayout {
        visible: root.open
        Layout.fillWidth: true
        spacing: Theme.px(6)
        BusyNote { visible: root.status === "loading"; note: Tr.t("Reading…") }
        SwitchRow {
            Layout.fillWidth: true
            visible: root.apps.length > 0
            text: Tr.t("May install apps")
            hint: Tr.t("from Software, for this account")
            checked: root.installs
            onToggled: on => root.installs = on
        }
        SearchField {
            Layout.fillWidth: true
            visible: root.apps.length > 8
            placeholder: Tr.t("Find an app")
            onTextChanged: root.find = text
        }
        Text {
            Layout.fillWidth: true
            visible: root.apps.length > 0
            text: root.blockedCount ? Tr.p(root.blockedCount, "%1 app turned off", "%1 apps turned off") : Tr.t("Every app is allowed")
            color: Theme.dim
            font.family: Theme.font
            font.pixelSize: Theme.type("small")
            textFormat: Text.PlainText
        }
        ListView {
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(contentHeight, Theme.px(320))
            visible: count > 0
            clip: true
            model: root.apps.filter(a => a.name.toLowerCase().indexOf(root.find.trim().toLowerCase()) >= 0)
            delegate: SwitchRow {
                required property var modelData
                width: ListView.view.width - Theme.px(10)
                text: modelData.name
                hint: modelData.with.length ? Tr.t("together with %1", modelData.with.join(", ")) : ""
                checked: !modelData.blocked
                onToggled: on => root.setBlocked(modelData, !on)
            }
        }
        Text {
            Layout.fillWidth: true
            visible: root.apps.length > 0
            text: Tr.t("Apps turned off leave the launcher and the dock. The desktop's own apps, such as Files and Settings, always stay, and someone who knows the terminal can still start a program that is not a Flatpak.")
            color: Theme.faint
            wrapMode: Text.Wrap
            font.family: Theme.font
            font.pixelSize: Theme.type("small")
            textFormat: Text.PlainText
        }
        InfoBanner { Layout.fillWidth: true; visible: root.message !== ""; tone: "error"; text: root.message }
        RowLayout {
            visible: root.apps.length > 0
            spacing: Theme.px(6)
            Button {
                kind: "primary"
                enabled: root.changed && root.status !== "saving"
                busy: root.status === "saving"
                text: root.status === "saved" && !root.changed ? Tr.t("Saved") : Tr.t("Save")
                onClicked: root.run("set", root.answer())
            }
            Button { visible: root.changed; text: Tr.t("Undo"); onClicked: root.run("get", "") }
        }
    }
}
