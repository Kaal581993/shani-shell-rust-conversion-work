// Life areas: every part of life read from the chart over thirty days, from
// the engine's `aspects` (jyotish-engine, kundali_forecast.py --indications).
// An area with days comes first; a quiet one says why it is quiet. Each row
// opens to what supports and what challenges it. The engine sends stable keys;
// every word is here.
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Services as Services

ColumnLayout {
    id: root
    property string tool
    property string birth: ""            // the birth as the engine takes it; "" reads nothing
    property real lat: 0
    property real lon: 0

    readonly property int span: 30
    property string start: Services.KundaliProfiles.today()
    property var reading: null             // the engine's indications
    property string error: ""
    property string open: ""             // the area whose detail is shown
    readonly property var areas: root.reading ? Object.keys(root.reading.aspects).map(k => Object.assign({ key: k }, root.reading.aspects[k])) : []
    readonly property var active: root.areas.filter(a => a.days.length > 0)
    readonly property var quiet: root.areas.filter(a => a.days.length === 0)

    spacing: Theme.space(5)

    // the words for the engine's areas; an area this list lacks still shows
    readonly property var names: ({
        career: Tr.t("Career and responsibilities"), pay: Tr.t("Pay and finances"), home: Tr.t("Home and property"),
        relationship: Tr.t("Relationships"), travel: Tr.t("Travel"), worship: Tr.t("Worship"),
        care_obligations: Tr.t("Care and obligations"), health: Tr.t("Health and vitality"),
        family_speech: Tr.t("Family and speech"), siblings_communication: Tr.t("Siblings and communication"),
        mother: Tr.t("Mother"), vehicles: Tr.t("Vehicles"), education: Tr.t("Education"), children: Tr.t("Children"),
        romance_creativity: Tr.t("Romance and creativity"), debts_disputes: Tr.t("Debts and disputes"),
        shared_assets: Tr.t("Shared assets and inheritance"), father_mentors: Tr.t("Father and mentors"),
        friends_networks: Tr.t("Friends and networks"), expenses_foreign: Tr.t("Expenses and foreign places"),
        spiritual_retreat: Tr.t("Spiritual life and retreat")
    })
    readonly property var icons: ({
        career: "applications-office", pay: "view-statistics", home: "go-home", relationship: "emblem-favorite",
        travel: "mark-location", children: "system-users", family_speech: "system-users", friends_networks: "system-users"
    })
    readonly property var reasons: ({
        no_period_link: Tr.t("The running periods do not reach this area"),
        no_transit_trigger: Tr.t("The running periods reach this area, but no transit sets it off"),
        birth_time_changes_ascendant: Tr.t("Unknown: a few minutes' difference in the birth time changes the rising sign")
    })
    readonly property var dignities: ({ exalted: Tr.t("exalted"), moolatrikona: Tr.t("in its moolatrikona"),
                                        own_sign: Tr.t("in its own sign"), debilitated: Tr.t("debilitated") })

    function day(iso) { return new Date(iso + "T12:00:00"); }
    function range(a, b) {
        if (a === b) return Tr.date(root.day(a), "d MMM");
        return a.slice(0, 7) === b.slice(0, 7) ? Tr.date(root.day(a), "d") + "–" + Tr.date(root.day(b), "d MMM")
                                               : Tr.date(root.day(a), "d MMM") + " – " + Tr.date(root.day(b), "d MMM");
    }
    function shift(iso, n) {
        const d = root.day(iso);
        d.setDate(d.getDate() + n);
        return Qt.formatDate(d, "yyyy-MM-dd");
    }
    // consecutive days that read the same become one span
    function spans(days) {
        const out = [];
        days.forEach(d => {
            const last = out[out.length - 1];
            if (last && last.status === d.status && root.shift(last.end, 1) === d.date) last.end = d.date;
            else out.push({ start: d.date, end: d.date, status: d.status });
        });
        return out;
    }
    function spanText(s) { return s.status === "mixed" ? Tr.t("%1 (mixed)", root.range(s.start, s.end)) : root.range(s.start, s.end); }
    function summary(a) {
        return a.days.length > 0 ? root.spans(a.days).map(root.spanText).join(", ") : (root.reasons[a.no_call_reason] || "");
    }
    function transitText(b) {
        const what = b.relation === "occupies" ? Tr.t("%1 is in house %2", b.planet, b.house) : Tr.t("Aspect of %1 on house %2", b.planet, b.house);
        const all = root.reading.days;
        const whole = b.start <= all[0].at.slice(0, 10) && b.end >= all[all.length - 1].at.slice(0, 10);
        return whole ? what : what + " · " + root.range(b.start, b.end);
    }
    function natalText(f) {
        if (f.code === "lord_dignity")
            return Tr.t("%1, lord of house %2, is %3", f.planet, f.house, root.dignities[f.dignity] || f.dignity)
                 + (f.cancelled ? " · " + Tr.t("with cancelling conditions") : "");
        if (f.code === "lord_strength")
            return Tr.t("%1, lord of house %2, has %3% of the strength it needs", f.planet, f.house, Math.round(f.ratio * 100));
        if (f.code === "sarvashtakavarga") return Tr.t("House %1 has %2 ashtakavarga points", f.house, f.points);
        return f.code === "occupies" ? Tr.t("%1 is in house %2", f.planet, f.house) : Tr.t("Aspect of %1 on house %2", f.planet, f.house);
    }
    function lines(a, leaning) {
        const now = a.background.filter(b => b.leaning === leaning).map(b => ({ when: Tr.t("Now"), text: root.transitText(b) }));
        return now.concat(a.natal_factors.filter(f => f.leaning === leaning).map(f => ({ when: Tr.t("At birth"), text: root.natalText(f) })));
    }
    function skyText(c) {
        if (c.kind === "ingress") return Tr.t("Sign change: %1 into %2 (house %3)", c.planet, c.sign, c.from_ascendant);
        return c.motion === "retrograde" ? Tr.t("Turning retrograde: %1 in %2 (house %3)", c.planet, c.sign, c.from_ascendant)
                                         : Tr.t("Turning direct: %1 in %2 (house %3)", c.planet, c.sign, c.from_ascendant);
    }

    // one read at a time; a newer birth or month asked meanwhile runs next, and
    // an answer to an older question is dropped
    readonly property string wanted: root.visible && root.birth !== "" ? [root.birth, root.lat, root.lon, root.start].join("|") : ""
    onWantedChanged: root.load()
    Component.onCompleted: root.load()
    function load() {
        if (root.wanted === "" || reader.asked === root.wanted) return;
        root.reading = null;
        root.error = "";
        if (reader.running) return;
        reader.asked = root.wanted;
        reader.command = ["python3", root.tool, root.birth, String(root.lat), String(root.lon), root.start, String(root.span), "--indications"];
        reader.running = true;
    }
    Process {
        id: reader
        property string asked: ""
        stdout: StdioCollector { onStreamFinished: {
            if (reader.asked !== root.wanted) return;
            try {
                const d = JSON.parse(text);
                if (d.error) root.error = Tr.t("Could not compute: %1").arg(d.error);
                else if (!d.indications || !d.indications.aspects) root.error = Tr.t("The Kundali engine on this computer is too old for this page. Update the system to get it.");
                else if (d.indications.days.length === 0) root.error = Tr.t("These days are before the birth");
                else root.reading = d.indications;
            } catch (e) { root.error = Tr.t("The result could not be read"); }
        } }
        onExited: Qt.callLater(root.load)
    }

    component Reasons: ColumnLayout {
        id: why
        property string label
        property string tone
        property var rows: []
        Layout.fillWidth: true
        visible: why.rows.length > 0
        spacing: Theme.space(1)
        StatusPill { tone: why.tone; text: why.label }
        Repeater {
            model: why.rows
            Text {
                required property var modelData
                Layout.fillWidth: true
                text: modelData.when + ": " + modelData.text
                wrapMode: Text.Wrap
                color: Theme.text
                font.family: Theme.font
                font.pixelSize: Theme.type("small")
                textFormat: Text.PlainText
                Accessible.role: Accessible.StaticText
                Accessible.name: text
            }
        }
    }
    component AreaRow: ColumnLayout {
        id: area
        required property var modelData
        readonly property bool shown: root.open === modelData.key
        Layout.fillWidth: true
        spacing: Theme.space(2)
        ListRow {
            Layout.fillWidth: true
            icon: root.icons[area.modelData.key] || "starred"
            title: root.names[area.modelData.key] || area.modelData.key.replace(/_/g, " ")
            subtitle: root.summary(area.modelData)
            selected: area.shown
            trailing: area.modelData.days.length > 0 ? Tr.p(area.modelData.days.length, "%1 day", "%1 days") : ""
            onClicked: root.open = area.shown ? "" : area.modelData.key
        }
        ColumnLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.space(4)
            Layout.rightMargin: Theme.space(4)
            Layout.bottomMargin: Theme.space(3)
            visible: area.shown
            spacing: Theme.space(3)
            // the row's one line can be cut short; here it is whole
            Text {
                Layout.fillWidth: true
                visible: root.width < Theme.px(560) || text.length > 80
                text: root.summary(area.modelData)
                wrapMode: Text.Wrap
                color: Theme.dim
                font.family: Theme.font
                font.pixelSize: Theme.type("small")
                textFormat: Text.PlainText
            }
            Reasons { label: Tr.t("Supportive"); tone: "ok"; rows: area.shown ? root.lines(area.modelData, "supporting") : [] }
            Reasons { label: Tr.t("Challenging"); tone: "warn"; rows: area.shown ? root.lines(area.modelData, "testing") : [] }
        }
    }

    Card {
        Layout.fillWidth: true
        icon: "view-calendar-week"
        title: root.range(root.start, root.shift(root.start, root.span - 1))
        subtitle: Tr.t("Traditional indications from this chart, not certainties")
        actions: [
            IconButton { icon: "go-previous"; tip: Tr.t("The 30 days before"); onClicked: root.start = root.shift(root.start, -root.span) },
            Button { text: Tr.t("Today"); flat: true; enabled: root.start !== Services.KundaliProfiles.today(); onClicked: root.start = Services.KundaliProfiles.today() },
            IconButton { icon: "go-next"; tip: Tr.t("The 30 days after"); onClicked: root.start = root.shift(root.start, root.span) }
        ]
    }
    BusyNote { visible: root.reading === null && root.error === ""; note: Tr.t("Working it out…"); iconSize: Theme.px(16) }
    InfoBanner { Layout.fillWidth: true; visible: root.error !== ""; tone: "warn"; text: root.error }
    Card {
        Layout.fillWidth: true
        visible: root.active.length > 0
        icon: "starred"
        title: Tr.t("Active in these days")
        subtitle: Tr.t("Open an area to see what supports and what challenges it")
        spacing: 0
        Repeater { model: root.active; AreaRow {} }
    }
    Card {
        Layout.fillWidth: true
        visible: root.quiet.length > 0
        icon: "weather-clear-night"
        title: Tr.t("Quiet in these days")
        subtitle: Tr.t("No dates stand out here, which is neither good nor bad")
        spacing: 0
        Repeater { model: root.quiet; AreaRow {} }
    }
    Card {
        Layout.fillWidth: true
        visible: root.reading !== null && root.reading.sky_changes.length > 0
        icon: "weather-clear-night"
        title: Tr.t("Changes in the sky")
        subtitle: Tr.t("Planets entering a sign, or turning retrograde or direct")
        spacing: 0
        Repeater {
            model: root.reading ? root.reading.sky_changes : []
            ListRow {
                required property var modelData
                Layout.fillWidth: true
                interactive: false
                icon: "starred"
                title: Tr.date(root.day(modelData.date), "dddd, d MMMM")
                subtitle: root.skyText(modelData)
            }
        }
    }
}
