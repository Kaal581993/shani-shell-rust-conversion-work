// Settings > System > Hardware and drivers: every device with the driver it runs
// on, the ones that need a driver and have none first; then the cards, the render
// nodes a card offers and the OpenGL answer. About keeps the short summary;
// driver updates stay in Software. One read of system_machine.py answers both
// the graphics and the drivers questions.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import qs.Common
import "../../Common/ToolPath.js" as ToolPath

ColumnLayout {
    id: page
    spacing: Theme.px(12)
    property bool active: false
    readonly property string tool: ToolPath.of(Quickshell.env("SHANI_SYSTEM_MACHINE_TOOL"), "system_machine.py")
    property var report: ({})
    property bool busy: false
    property string note: ""
    property bool noteOk: true

    // every device: PCI and USB (system_machine.py devices)
    property var all: ({})
    property bool listing: false
    readonly property var hardware: Array.isArray(page.all.devices) ? page.all.devices : []
    readonly property var missing: page.hardware.filter(d => d.missing)
    readonly property var kinds: ({
        graphics: ["video-display", Tr.t("Graphics")], network: ["network-wireless", Tr.t("Network")], sound: ["audio-card", Tr.t("Sound")],
        storage: ["drive-harddisk", Tr.t("Storage")], usb: ["media-removable", Tr.t("USB ports")], camera: ["camera-web", Tr.t("Cameras")],
        bluetooth: ["bluetooth", Tr.t("Bluetooth")], input: ["input-keyboard", Tr.t("Keyboards and pointers")], printer: ["printer", Tr.t("Printers")],
        other: ["application-x-firmware", Tr.t("Other parts")]
    })
    function deviceText() {
        return page.hardware.map(d => [d.maker, d.name].filter(x => x).join(" ") + " (" + d.bus + "): " + (d.driver || "no driver")).join("\n");
    }
    property bool copied: false
    Process {
        id: devicesProc
        command: ["python3", page.tool, "devices"]
        stdout: StdioCollector {
            onStreamFinished: {
                let r = {};
                try { r = JSON.parse(text); } catch (e) { r = {}; }
                page.all = r && typeof r === "object" ? r : {};
                page.listing = false;
                page.publish();
            }
        }
        onExited: page.listing = false
    }
    readonly property var devices: Array.isArray(page.report.devices) ? page.report.devices : []
    readonly property var render: Array.isArray(page.report.render) ? page.report.render : []

    onActiveChanged: if (active) load()
    Component.onCompleted: if (active) load()

    function publish() {
        const o = Object.assign({}, Ui.systemState || {});
        o.graphics = {
            devices: page.devices.map(d => String(d && d.name || "")),
            render: page.render.map(p => String(p || "")),
            gl: String(page.report.gl || "")
        };
        o.hardware = { count: page.hardware.length, missing: page.missing.map(d => d.name) };
        Ui.systemState = o;
    }
    function load() {
        page.busy = true;
        page.note = "";
        page.listing = true;
        devicesProc.running = true;
        proc.command = ["python3", page.tool, "graphics"];
        proc.running = false;
        proc.running = true;
    }
    Process {
        id: proc
        stdout: StdioCollector {
            onStreamFinished: {
                let r = {};
                try { r = JSON.parse(text); } catch (e) { r = {}; }
                page.report = r && typeof r === "object" ? r : {};
                page.publish();
            }
        }
        stderr: StdioCollector { id: errOut }
        onExited: code => {
            page.busy = false;
            page.noteOk = code === 0;
            if (code !== 0)
                page.note = errOut.text.trim().split("\n").pop() || Tr.t("Could not read the graphics cards");
        }
    }

    SettingsSection {
        Layout.fillWidth: true
        title: Tr.t("Hardware")
        hint: Tr.t("What is in this computer and plugged into it, with the driver each part runs on.")

        BusyNote { Layout.fillWidth: true; visible: page.listing; note: Tr.t("Looking at the hardware…"); iconSize: Theme.px(16) }
        InfoBanner {
            Layout.fillWidth: true
            visible: !page.listing && page.hardware.length > 0
            tone: page.missing.length ? "warn" : "ok"
            text: page.missing.length
                ? Tr.p(page.missing.length, "%1 part has no driver, so it does not work. A system update may bring one.", "%1 parts have no driver, so they do not work. A system update may bring one.")
                : Tr.t("Every part that needs a driver has one.")
        }
        InfoBanner { Layout.fillWidth: true; visible: !page.listing && page.all.have !== undefined && page.all.have.lspci === false; tone: "info"; text: Tr.t("Only USB devices are listed: the tool that lists the built-in parts is not installed.") }
        Repeater {
            model: page.missing
            ListRow {
                required property var modelData
                Layout.fillWidth: true
                interactive: false
                icon: "dialog-warning"
                title: String(modelData.name)
                subtitle: [modelData.maker, (page.kinds[modelData.kind] || page.kinds.other)[1],
                    modelData.modules.length ? Tr.t("no driver running; it could use %1", modelData.modules.join(", ")) : Tr.t("no driver for it")].filter(x => x).join("  ·  ")
            }
        }
        Repeater {
            model: Object.keys(page.kinds).filter(k => page.hardware.some(d => d.kind === k && !d.missing))
            ColumnLayout {
                id: group
                required property string modelData
                property bool open: false
                readonly property var parts: page.hardware.filter(d => d.kind === modelData && !d.missing)
                Layout.fillWidth: true
                spacing: Theme.px(2)
                ListRow {
                    Layout.fillWidth: true
                    icon: page.kinds[group.modelData][0]
                    title: page.kinds[group.modelData][1]
                    subtitle: group.parts.map(d => d.name).join(", ")
                    trailing: String(group.parts.length)
                    onClicked: group.open = !group.open
                }
                Repeater {
                    model: group.open ? group.parts : []
                    ListRow {
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.leftMargin: Theme.px(24)
                        interactive: false
                        title: String(modelData.name)
                        subtitle: [modelData.maker, modelData.driver ? Tr.t("driver %1", modelData.driver) : Tr.t("needs no driver")].filter(x => x).join("  ·  ")
                    }
                }
            }
        }
        Button {
            visible: page.hardware.length > 0
            text: page.copied ? Tr.t("Copied") : Tr.t("Copy the list")
            onClicked: { Quickshell.clipboardText = page.deviceText(); page.copied = true; }
        }
    }

    SettingsSection {
        Layout.fillWidth: true
        title: Tr.t("Graphics")
        hint: Tr.t("The cards this machine found, and the driver each one uses. About keeps the short summary; Software owns driver updates.")

        BusyNote { Layout.fillWidth: true; visible: page.busy; note: Tr.t("Looking at the graphics cards…"); iconSize: Theme.px(16) }
        EmptyState {
            Layout.fillWidth: true
            visible: !page.busy && page.devices.length === 0 && page.note === ""
            icon: "video-display"
            title: Tr.t("No graphics card reported")
            subtitle: page.report.have && page.report.have.lspci === false
                ? Tr.t("The tool that lists cards is not installed")
                : Tr.t("No card was found in this machine")
        }
        Repeater {
            model: page.devices
            ListRow {
                required property var modelData
                Layout.fillWidth: true
                interactive: false
                icon: "video-display"
                title: String(modelData.name || Tr.t("Graphics card"))
                subtitle: [String(modelData.vendor || ""), modelData.driver
                    ? Tr.t("driver %1", String(modelData.driver)) : Tr.t("no driver bound")]
                    .filter(x => x !== "").join("  ·  ")
            }
        }
    }

    SettingsSection {
        Layout.fillWidth: true
        title: Tr.t("Render nodes")
        hint: Tr.t("A card with no render node is present but unusable for drawing.")

        ListRow {
            Layout.fillWidth: true
            interactive: false
            icon: "video-display"
            title: page.render.length ? page.render.join(", ") : Tr.t("No render node found")
            subtitle: page.render.length > 0 ? Tr.p(page.render.length, "%1 node", "%1 nodes") : ""
        }
        ListRow {
            Layout.fillWidth: true
            interactive: false
            icon: "application-x-executable"
            title: Tr.t("OpenGL")
            subtitle: String(page.report.gl || Tr.t("Not reported"))
        }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.px(6)
        Button { text: Tr.t("Check again"); enabled: !page.busy; busy: page.busy; onClicked: page.load() }
    }
    InfoBanner {
        Layout.fillWidth: true
        visible: page.note !== ""
        tone: page.noteOk ? "ok" : "error"
        text: page.note
    }
}
