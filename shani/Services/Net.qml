pragma Singleton
// Wi-Fi and wired state come from Quickshell's NetworkManager client. What it
// does not cover — airplane mode (rfkill), hotspot and VPN (nmcli) — follows
// their own event streams (`rfkill event`, `nmcli monitor`), never a poll loop.
import Quickshell
import Quickshell.Io
import Quickshell.Networking
import Quickshell.Bluetooth
import QtQuick
import qs.Common

Singleton {
    id: root

    readonly property var wifiDevice: Networking.devices.values.find(d => d.type === DeviceType.Wifi) || null
    readonly property var wiredDevice: Networking.devices.values.find(d => d.type === DeviceType.Wired) || null
    readonly property bool wifiEnabled: Networking.wifiEnabled
    readonly property bool wiredConnected: wiredDevice !== null && wiredDevice.connected
    readonly property var networks: wifiDevice ? wifiDevice.networks.values.slice().sort((a, b) => (b.connected - a.connected) || (b.signalStrength - a.signalStrength)) : []
    readonly property var activeWifi: networks.find(n => n.connected) || null
    readonly property real signal: activeWifi ? activeWifi.signalStrength : 0
    readonly property bool online: Networking.connectivity === NetworkConnectivity.Full
    // a network that wants a sign-in page first (a hotel's, a café's): NetworkManager's
    // connectivity check is answered by something else than the internet.
    // portalForced: the tests (no real portal in the dev session)
    property bool portalForced: false
    readonly property bool portal: portalForced || Networking.connectivity === NetworkConnectivity.Portal
    property int portalOpens: 0
    function openPortal() {
        portalOpens++;
        // a plain http page: the portal answers it with its sign-in page
        Qt.openUrlExternally("http://nmcheck.gnome.org/");
    }
    onPortalChanged: if (portal) portalNote.running = true
    Process {
        id: portalNote
        command: ["notify-send", "-a", Tr.t("Network"), "-i", "network-wireless-hotspot", "-A", "open=" + Tr.t("Sign in"),
                  Tr.t("This network wants you to sign in"), Tr.t("Open its sign-in page to reach the internet. A public network is still public: prefer sites with https.")]
        stdout: StdioCollector { onStreamFinished: if (text.trim() === "open") root.openPortal() }
    }

    property bool airplane: false
    property bool hotspotOn: false
    property string hotspotSsid: ""
    property var vpns: []           // [{ name, active }]
    readonly property bool vpnActive: vpns.some(v => v.active)
    // wifiForced: the tests (the dev session has no Wi-Fi card)
    property bool wifiForced: false
    readonly property bool hasWifi: wifiForced || wifiDevice !== null

    readonly property string icon: {
        if (airplane)
            return "airplane-mode";
        if (wiredConnected)
            return "network-wired";
        if (!wifiEnabled)
            return "network-wireless-disabled";
        if (!activeWifi)
            return "network-wireless-offline";
        // connected to Wi-Fi but the connectivity check finds no internet:
        // a portal has its own warning glyph, so exclude it here
        if (!online && !portal)
            return "network-wireless-offline";
        const s = signal;
        return s > 0.75 ? "network-wireless-signal-excellent" : s > 0.5 ? "network-wireless-signal-good"
             : s > 0.25 ? "network-wireless-signal-ok" : "network-wireless-signal-weak";
    }
    readonly property string label: airplane ? Tr.t("Airplane mode") : portal ? Tr.t("Sign-in needed") : wiredConnected ? Tr.t("Wired")
        : activeWifi && !online ? Tr.t("No internet") : activeWifi ? activeWifi.name : (wifiEnabled ? "Not connected" : "Wi-Fi off")

    function setWifi(on) {
        Networking.wifiEnabled = on;
    }
    function scan(on) {
        if (wifiDevice)
            wifiDevice.scannerEnabled = on;
    }
    function setAirplane(on) {
        airplaneCmd.run(["rfkill", on ? "block" : "unblock", "all"], on ? "airplane-on" : "airplane-off");
    }
    // the chosen name (hotspotName empty: <hostname>-hotspot) and band
    function setHotspot(on) {
        if (on) {
            const name = Settings.data.hotspotName.trim() || (Quickshell.env("HOSTNAME") || "shani") + "-hotspot";
            const band = Settings.data.hotspotBand === "bg" ? ["band", "bg"] : Settings.data.hotspotBand === "a" ? ["band", "a"] : [];
            hotspotCmd.run(["nmcli", "device", "wifi", "hotspot", "ssid", name].concat(band), "hotspot-on");
        } else
            hotspotCmd.run(["nmcli", "connection", "down", "Hotspot"], "hotspot-off");
    }
    // random MAC for every saved Wi-Fi network (NM: 802-11-wireless.cloned-mac-address)
    function setMacRandom(on) {
        macCmd.command = ["sh", "-c", 'for u in $(nmcli -t -f UUID,TYPE connection show 2>/dev/null | grep ":802-11-wireless[$]" | cut -d: -f1); do nmcli connection modify "$u" 802-11-wireless.cloned-mac-address ' + (on ? "random" : "preserve") + '; done'];
        macCmd.running = true;
    }
    Process { id: macCmd }
    // Wake on LAN for every saved wired network (NM: 802-3-ethernet.wake-on-lan)
    function setWakeOnLan(on) {
        wolCmd.command = ["sh", "-c", 'for u in $(nmcli -t -f UUID,TYPE connection show 2>/dev/null | grep ":802-3-ethernet[$]" | cut -d: -f1); do nmcli connection modify "$u" 802-3-ethernet.wake-on-lan ' + (on ? "magic" : "default") + '; done'];
        wolCmd.running = true;
    }
    Process { id: wolCmd }
    function setVpn(name, on) {
        vpnCmd.subject = name;
        vpnCmd.run(["nmcli", "connection", on ? "up" : "down", name], on ? "vpn-on" : "vpn-off");
    }

    // ---- a switch that could not move says why ------------------------------
    // The state is read back either way (rfkill and nmcli monitor), so a refused
    // change only sprang back - nothing said that the Wi-Fi card cannot host a
    // hotspot, or that the VPN wants its password. The reason goes out as a
    // notification, nmcli's own line under it for whoever reports the bug.
    property string lastFailure: ""          // the last reason said (the tests read it)
    function actionFailure(what, raw, subject) {
        const r = String(raw || "");
        if (what === "hotspot-on") {
            if (/AP mode|not support|doesn.t support/i.test(r))
                return Tr.t("This Wi-Fi card can't share a connection");
            if (/no suitable device|no wi-?fi device|not available|unavailable/i.test(r))
                return Tr.t("No Wi-Fi card is free to share a connection from");
            return Tr.t("Couldn't start the hotspot");
        }
        if (what === "hotspot-off")
            return Tr.t("Couldn't stop the hotspot");
        if (what === "vpn-on") {
            if (/secret|password|passphrase/i.test(r))
                return Tr.t("%1 needs its password — open it in Network settings", subject);
            if (/time ?out|timed out|no response/i.test(r))
                return Tr.t("%1 didn't answer — try again later", subject);
            return Tr.t("Couldn't connect to %1", subject);
        }
        if (what === "vpn-off")
            return Tr.t("Couldn't disconnect from %1", subject);
        if (what === "airplane-on" || what === "airplane-off")
            return /not permitted|permission|denied/i.test(r) ? Tr.t("Airplane mode isn't allowed to switch the radios here")
                : Tr.t("Couldn't switch airplane mode");
        if (what === "mobile-on" || what === "mobile-off")
            return Tr.t("Couldn't switch mobile data");
        return Tr.t("That didn't work");
    }
    function report(what, raw, subject) {
        const reason = root.actionFailure(what, raw, subject);
        root.lastFailure = reason;
        const detail = String(raw || "").trim().split("\n").pop() || "";
        Quickshell.execDetached(["notify-send", "-a", Tr.t("Network"), "-i", "dialog-warning", reason, detail]);
    }
    component Act: Process {
        property string what: ""
        property string subject: ""
        function run(cmd, kind) { what = kind; command = cmd; running = true; }
        stderr: StdioCollector {}
        stdout: StdioCollector {}
        onExited: code => {
            if (code !== 0)
                root.report(what, stderr.text || stdout.text, subject);
        }
    }
    Act { id: airplaneCmd }
    Act { id: hotspotCmd }
    Act { id: vpnCmd }
    Act { id: mobileCmd }
    // a network that does not broadcast its name; the password goes in on
    // nmcli's stdin (--ask), never on a command line other users can read
    property string hiddenStatus: ""     // "", "connecting", "failed: <friendly>", "connected"
    property string hiddenRaw: ""        // last nmcli stderr line, for the "Show error details" row
    // a network read from a code: joined the same way, and told of in a notification
    property string joining: ""
    function joinScanned(ssid, psk) { connectHidden(ssid, psk); joining = ssid; }
    function connectHidden(ssid, psk) {
        joining = "";
        hiddenStatus = "connecting";
        hiddenRaw = "";
        // written to nmcli's stdin by the Process: an argument (even to sh,
        // even for a builtin printf) sits in /proc for every account to read
        hidden.payload = psk + "\n";
        hidden.command = ["nmcli", "--ask", "device", "wifi", "connect", ssid, "hidden", "yes"];
        hidden.stdinEnabled = true;
        hidden.running = true;
    }
    // nmcli's last stderr line belongs in a bug report, not on the status line
    function hiddenFailure(raw) {
        const r = String(raw || "");
        if (/secret|password|passphrase|psk|key/i.test(r))
            return Tr.t("Wrong password — check it and try again");
        if (/range|not found|no network|ssid/i.test(r))
            return Tr.t("Network not in range — move closer and try again");
        if (/dhcp|lease|address|timeout/i.test(r))
            return Tr.t("Couldn't get an address from the network — try again");
        if (/auth|802\.1x|eap|rejected/i.test(r))
            return Tr.t("Sign-in was rejected — check the network's username and password");
        return Tr.t("Couldn't connect to the hidden network — try again");
    }
    Process {
        id: hidden
        property string payload: ""
        stdinEnabled: true
        onStarted: { write(payload); payload = ""; stdinEnabled = false; }
        stderr: StdioCollector { id: hiddenErr }
        onExited: code => {
            const raw = hiddenErr.text.trim().split("\n").pop() || "";
            root.hiddenRaw = code === 0 ? "" : raw;
            root.hiddenStatus = code === 0 ? "connected" : "failed: " + root.hiddenFailure(raw);
            if (root.joining !== "")
                Quickshell.execDetached(["notify-send", "-a", Tr.t("Network"), "-i", code === 0 ? "network-wireless" : "dialog-warning",
                    code === 0 ? Tr.t("Connected to %1", root.joining) : Tr.t("Couldn't join %1", root.joining), code === 0 ? "" : root.hiddenFailure(raw)]);
            root.joining = "";
        }
    }
    // mobile data: a cellular modem (ModemManager) as NetworkManager sees it
    property bool hasModem: false
    property bool wwanOn: false
    property string modemState: ""
    Process {
        id: wwan
        command: ["sh", "-c", 'nmcli -t -f TYPE,STATE device 2>/dev/null | grep "^gsm:" | head -1; echo "radio=$(nmcli radio wwan 2>/dev/null)"']
        stdout: StdioCollector {
            onStreamFinished: {
                const l = text.trim().split("\n");
                const g = l.find(x => x.startsWith("gsm:"));
                root.hasModem = !!g;
                root.modemState = g ? g.slice(4) : "";
                root.wwanOn = /radio=enabled/.test(text);
            }
        }
    }
    function setMobile(on) {
        mobileCmd.run(["nmcli", "radio", "wwan", on ? "on" : "off"], on ? "mobile-on" : "mobile-off");
        wwanRecheck.restart();
    }
    Timer { id: wwanRecheck; interval: 1500; onTriggered: wwan.running = true }
    // asked at start, when ModemManager reports a modem coming or going, and
    // every 20 s only while there is one (its state: searching, registered…)
    Component.onCompleted: wwan.running = true
    // Bluetooth at sign-in, where the person asked for it
    Timer {
        interval: 1500
        onTriggered: {
            const b = Bluetooth.defaultAdapter;
            if (Settings.data.bluetoothOnBoot && b && !b.enabled)
                b.enabled = true;
        }
    }
    Connections { target: Modem; function onModemChanged() { wwanRecheck.restart(); } }
    Timer { interval: 20000; running: root.hasModem; repeat: true; onTriggered: wwan.running = true }

    // Tailscale, beside NetworkManager's VPNs: its own daemon and CLI
    property bool hasTailscale: false
    property bool tailscaleUp: false
    property string tailscaleNote: ""
    // the peers offering to be an exit node: all traffic leaves through the one picked
    property var exitNodes: []           // [{ name, ip, on, online }]
    Process {
        id: tsStatus
        command: ["tailscale", "status", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const st = JSON.parse(text);
                    root.hasTailscale = true;
                    root.tailscaleUp = st.BackendState === "Running";
                    root.exitNodes = Object.values(st.Peer || {}).filter(p => p.ExitNodeOption)
                        .map(p => ({ name: (p.HostName || p.DNSName || "").split(".")[0], ip: (p.TailscaleIPs || [""])[0],
                                     on: !!p.ExitNode, online: !!p.Online }))
                        .sort((a, b) => a.name.localeCompare(b.name));
                } catch (e) { root.hasTailscale = false; }
            }
        }
    }
    Process {
        id: tsSet
        stderr: StdioCollector { id: tsErr }
        onExited: code => {
            root.tailscaleNote = code === 0 ? "" : /access denied|operator|permission/i.test(tsErr.text)
                ? Tr.t("Make this account Tailscale's operator once: sudo tailscale set --operator=$USER") : (tsErr.text.trim().split("\n").pop() || "");
            tsStatus.running = true;
        }
    }
    // "" = none: traffic goes out directly again
    function setExitNode(ip) {
        tsSet.command = ["tailscale", "set", "--exit-node=" + ip];
        tsSet.running = true;
    }
    function setTailscale(on) {
        tsSet.command = ["tailscale", on ? "up" : "down"];
        tsSet.running = true;
    }
    // only where Tailscale is installed; often while the control centre shows it
    Process {
        running: true
        command: ["sh", "-c", "command -v tailscale"]
        onExited: code => { root.hasTailscaleCli = code === 0; if (code === 0) tsStatus.running = true; }
    }
    property bool hasTailscaleCli: false
    Timer { interval: Ui.controlCenter ? 5000 : 60000; running: root.hasTailscaleCli; repeat: true; onTriggered: tsStatus.running = true }

    function editConnections() {
        Quickshell.execDetached(["nm-connection-editor"]);
    }

    function refresh() {
        rfkillList.running = true;
        nmList.running = true;
    }

    Process {
        id: rfkillList
        running: true
        command: ["rfkill", "-J", "-o", "TYPE,SOFT"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const devs = JSON.parse(text).rfkilldevices || [];
                    const radios = devs.filter(d => d.type === "wlan" || d.type === "bluetooth" || d.type === "wwan");
                    root.airplane = radios.length > 0 && radios.every(d => d.soft === "blocked");
                } catch (e) {}
            }
        }
    }
    Process {
        running: true
        command: ["rfkill", "event"]
        stdout: SplitParser { onRead: _ => rfkillDebounce.restart() }
    }
    Timer { id: rfkillDebounce; interval: 200; onTriggered: rfkillList.running = true }

    Process {
        id: nmList
        running: true
        command: ["nmcli", "-t", "-f", "NAME,TYPE,ACTIVE", "connection", "show"]
        stdout: StdioCollector {
            onStreamFinished: {
                const v = [];
                let hs = false, ssid = "";
                for (const line of text.trim().split("\n")) {
                    // nmcli -t escapes ':' inside fields as '\:'
                    const f = line.split(/(?<!\\):/).map(s => s.replace(/\\:/g, ":"));
                    if (f.length < 3)
                        continue;
                    if (f[1] === "vpn" || f[1] === "wireguard")
                        v.push({ name: f[0], active: f[2] === "yes" });
                    if (f[0] === "Hotspot" && f[2] === "yes") {
                        hs = true;
                        ssid = f[0];
                    }
                }
                root.vpns = v;
                root.hotspotOn = hs;
                root.hotspotSsid = ssid;
            }
        }
    }
    Process {
        running: true
        command: ["nmcli", "monitor"]
        stdout: SplitParser { onRead: _ => nmDebounce.restart() }
    }
    Timer { id: nmDebounce; interval: 300; onTriggered: nmList.running = true }
}
