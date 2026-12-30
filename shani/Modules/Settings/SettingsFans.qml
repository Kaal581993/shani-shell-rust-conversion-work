// Settings > Power > Fans: a curve for each fan the chip lets software set,
// run by lm_sensors' fancontrol. Pick a curve (Quiet, Balanced, Cool) and the
// temperature it follows; "The computer decides" turns fancontrol off and the
// chip's own curves come back. Read by bridge/fans.py (no password); saved by
// shani-admin.py fan-config-set, which builds /etc/fancontrol itself. Shown
// only where there is a fan to set and fancontrol is installed.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Services

ColumnLayout {
    id: page
    spacing: Theme.px(8)
    property bool active: false
    readonly property var adminCmd: (Quickshell.env("SHANI_ADMIN_TOOL") || "pkexec /usr/lib/shani-shell/shani-admin.py").split(" ")
    readonly property string tool: Quickshell.env("SHANI_FANS_TOOL") || "/usr/lib/shani-shell/fans.py"
    property var info: ({ fans: [], temps: [], current: {}, running: false, have: { fancontrol: false } })
    property string note: ""
    // the picks being shown: { "<pwm>": { preset, temp } }, from the file, then edits
    property var picks: ({})
    visible: info.fans.length > 0 && info.have.fancontrol

    onActiveChanged: if (active) reader.running = true
    Component.onCompleted: if (active) reader.running = true
    Process {
        id: reader
        command: ["python3", page.tool, "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { page.info = JSON.parse(text); } catch (e) { return; }
                page.picks = JSON.parse(JSON.stringify(page.info.current || {}));
                Ui.fansListed = page.info.fans.length;
            }
        }
    }
    // the hottest-sounding default: the CPU package if there is one, else the first
    function defaultTemp() {
        const t = page.info.temps;
        const cpu = t.find(x => /package|tctl|tdie|cpu/i.test(x.label + " " + x.chip));
        return cpu ? cpu.input : (t[0] ? t[0].input : "");
    }
    function pick(pwm, preset, temp) {
        const p = JSON.parse(JSON.stringify(page.picks));
        if (preset === "auto") delete p[pwm];
        else p[pwm] = { preset: preset, temp: temp || (p[pwm] && p[pwm].temp) || page.defaultTemp() };
        page.picks = p;
        page.save();
    }
    function save() {
        if (writer.running) return;
        const fans = Object.keys(page.picks).filter(k => page.picks[k].preset !== "custom")
            .map(k => ({ pwm: k, temp: page.picks[k].temp, preset: page.picks[k].preset }));
        writer.payload = JSON.stringify(fans.length ? { fans: fans } : {});
        writer.command = page.adminCmd.concat([fans.length ? "fan-config-set" : "fan-config-off"]);
        writer.stdinEnabled = true;
        writer.running = true;
    }
    Process {
        id: writer
        stdinEnabled: true
        property string payload: ""
        stdout: StdioCollector {
            onStreamFinished: {
                let r;
                try { r = JSON.parse(text); } catch (e) { r = { ok: false, error: text.trim() || Tr.t("cancelled") }; }
                page.note = r.ok ? "" : r.error;
                Ui.fansSaved = r.ok ? JSON.stringify(r.current || {}) : "error: " + r.error;
                reader.running = true;
            }
        }
        onStarted: { write(payload + "\n"); stdinEnabled = false; }
    }
    Timer {
        // the speeds, while the page is open
        interval: 3000
        repeat: true
        running: page.active && page.visible
        onTriggered: if (!reader.running && !writer.running) reader.running = true
    }

    SectionTitle { objectName: "fans"; Layout.topMargin: Theme.px(8); text: Tr.t("Fans") }
    Repeater {
        model: page.info.fans
        ColumnLayout {
            id: fanRow
            required property var modelData
            readonly property var p: page.picks[modelData.pwm] || null
            Layout.fillWidth: true
            spacing: Theme.px(4)
            Text {
                Layout.fillWidth: true
                text: fanRow.modelData.label + " · " + fanRow.modelData.chip
                      + (fanRow.modelData.rpm >= 0 ? "  ·  " + Tr.t("%1 RPM").arg(fanRow.modelData.rpm) : "")
                color: Theme.text
                font.family: Theme.font
                font.pixelSize: Theme.type("body")
                font.weight: Font.Medium
                textFormat: Text.PlainText
            }
            Picks {
                label: Tr.t("Curve")
                options: [{ label: Tr.t("The computer decides"), value: "auto" }, { label: Tr.t("Quiet"), value: "quiet" },
                          { label: Tr.t("Balanced"), value: "balanced" }, { label: Tr.t("Cool"), value: "cool" }]
                    .concat(fanRow.p && fanRow.p.preset === "custom" ? [{ label: Tr.t("Set by hand"), value: "custom" }] : [])
                current: fanRow.p ? fanRow.p.preset : "auto"
                onPicked: v => { if (v !== "custom") page.pick(fanRow.modelData.pwm, v, ""); }
            }
            Picks {
                visible: !!fanRow.p && fanRow.p.preset !== "custom"
                label: Tr.t("Follows")
                options: page.info.temps.map(t => ({ label: t.label + " · " + Math.round(t.c) + " °C", value: t.input }))
                current: fanRow.p ? fanRow.p.temp : ""
                onPicked: v => page.pick(fanRow.modelData.pwm, fanRow.p.preset, v)
            }
        }
    }
    Text {
        Layout.fillWidth: true
        text: Tr.t("Quiet lets the computer get warmer before the fans speed up; Cool speeds them up early. A fan never stops.")
        color: Theme.dim
        wrapMode: Text.Wrap
        font.family: Theme.font
        font.pixelSize: Theme.type("caption")
        textFormat: Text.PlainText
    }
    InfoBanner {
        Layout.fillWidth: true
        visible: page.note !== ""
        tone: "warn"
        text: page.note
    }
}
