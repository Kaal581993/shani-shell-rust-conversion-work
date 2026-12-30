// Settings > Windows > Workspace profiles: what apps started on each workspace
// may touch (Services/WorkspaceProfiles, bridge/sandbox.py). Normal, Throwaway
// (changes to your home folder vanish when the app closes; Downloads stays) or
// Sandboxed (a home folder of its own, the system read-only, the network if
// allowed). Apps already open keep running as they started.
import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Services

ColumnLayout {
    id: page
    spacing: Theme.px(8)
    readonly property bool manyScreens: new Set(Niri.workspaces.map(w => w.output)).size > 1
    readonly property var spaces: Niri.workspaces.slice().sort((a, b) => String(a.output).localeCompare(String(b.output)) || a.idx - b.idx)

    SectionTitle { Layout.topMargin: Theme.px(8); text: Tr.t("Workspace profiles") }
    Text {
        Layout.fillWidth: true
        text: Tr.t("Apps you start on a workspace follow its profile. Throwaway: changes to your home folder disappear when the app closes, except in Downloads. Sandboxed: the app gets a home folder of its own and cannot see your files.")
        color: Theme.dim
        wrapMode: Text.Wrap
        font.family: Theme.font
        font.pixelSize: Theme.type("caption")
        textFormat: Text.PlainText
    }
    Repeater {
        model: page.spaces
        ColumnLayout {
            id: row
            required property var modelData
            readonly property string profile: WorkspaceProfiles.profileOf(modelData)
            Layout.fillWidth: true
            spacing: Theme.px(4)
            Picks {
                setting: "workspaceProfiles"
                label: Tr.t("Workspace %1").arg(row.modelData.name || String(row.modelData.idx)) + (page.manyScreens ? " · " + row.modelData.output : "")
                options: [{ label: Tr.t("Normal"), value: "normal" }, { label: Tr.t("Throwaway"), value: "throwaway" }, { label: Tr.t("Sandboxed"), value: "sandboxed" }]
                current: row.profile
                onPicked: v => WorkspaceProfiles.set(row.modelData, v, WorkspaceProfiles.netOf(row.modelData))
            }
            SwitchRow {
                visible: row.profile === "sandboxed"
                Layout.fillWidth: true
                text: Tr.t("Internet")
                hint: Tr.t("let sandboxed apps on this workspace go online")
                checked: WorkspaceProfiles.netOf(row.modelData)
                onToggled: on => WorkspaceProfiles.set(row.modelData, "sandboxed", on)
            }
        }
    }
}
