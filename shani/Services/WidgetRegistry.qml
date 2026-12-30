pragma Singleton
// The desktop widgets' catalogue: what each one is, how big it starts, which
// existing service it reads and what it needs before it has anything to show.
// Metadata only - no data source, no poller, no window. The toggles live in
// SettingsPage, the cards in DesktopWidgets and MoreWidgets.
import Quickshell
import QtQuick
import qs.Common

Singleton {
    id: root
    // label, desc and note are untranslated source strings: callers pass them
    // through the translation helper. `need` drives isAvailable(); `service` is the singleton
    // the widget already reads (named here, never instantiated here).
    readonly property var catalog: [
        {
            id: "clock",
            label: Tr.n("Clock"),
            desc: Tr.n("time, date and the next event"),
            size: { w: 216, h: 90 },
            service: "SystemClock",
            need: "always",
            note: ""
        },
        {
            id: "media",
            label: Tr.n("Now playing"),
            desc: Tr.n("art, title and a seek bar while something plays"),
            size: { w: 252, h: 80 },
            service: "Media",
            need: "player",
            note: Tr.n("needs a player")
        },
        {
            id: "weather",
            label: Tr.n("Weather"),
            desc: Tr.n("the current weather for your city"),
            size: { w: 196, h: 92 },
            service: "Weather",
            need: "net",
            note: Tr.n("needs Net and a city")
        },
        {
            id: "stats",
            label: Tr.n("System monitor"),
            desc: Tr.n("cpu and memory levels, the network's throughput"),
            size: { w: 212, h: 156 },
            service: "SysStats",
            need: "always",
            note: ""
        },
        {
            id: "agenda",
            label: Tr.n("Agenda"),
            desc: Tr.n("the next events from your calendar"),
            size: { w: 260, h: 82 },
            service: "Agenda",
            need: "calendar",
            note: Tr.n("needs a calendar")
        },
        {
            id: "battery",
            label: Tr.n("Battery"),
            desc: Tr.n("the charge and time left"),
            size: { w: 196, h: 92 },
            service: "Power",
            need: "battery",
            note: Tr.n("needs a battery")
        },
        {
            id: "note",
            label: Tr.n("Note"),
            desc: Tr.n("your quick note from the control centre"),
            size: { w: 240, h: 90 },
            service: "QuickNotes",
            need: "always",
            note: ""
        },
        {
            id: "clocks",
            label: Tr.n("World clocks"),
            desc: Tr.n("the cities you picked under the calendar"),
            size: { w: 236, h: 70 },
            service: "WorldClock",
            need: "cities",
            note: Tr.n("needs cities under the calendar")
        },
        {
            id: "problems",
            label: Tr.n("Problems today"),
            desc: Tr.n("errors the system logged since it started; opens Logs"),
            size: { w: 280, h: 110 },
            service: "Problems",
            need: "always",
            note: ""
        },
        {
            id: "tip",
            label: Tr.n("Tip"),
            desc: Tr.n("a different shortcut or trick every day"),
            size: { w: 280, h: 96 },
            service: "Tips",
            need: "always",
            note: ""
        }
    ]

    function entry(id) { return catalog.find(x => x.id === id) || null; }
    function labelFor(id) { const e = entry(id); return e ? e.label : ""; }
    function descFor(id) { const e = entry(id); return e ? e.desc : ""; }
    function noteFor(id) { const e = entry(id); return e ? e.note : ""; }

    // Answers from the services the widgets already use; nothing is started
    // and nothing is polled to answer this.
    function isAvailable(id) {
        const e = entry(id);
        if (!e) return false;
        switch (e.need) {
        case "net": return Net.online && Weather.enabled;
        case "calendar": return Agenda.available;
        case "battery": return Power.hasBattery;
        case "cities": return WorldClock.clocks.length > 0;
        case "player": return Media.current !== null;
        default: return true;
        }
    }
}
