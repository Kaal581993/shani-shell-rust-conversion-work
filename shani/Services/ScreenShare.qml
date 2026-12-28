pragma Singleton
// Share this screen: another computer sees this session and, unless View only
// is on, controls it - wayvnc, serving this niri session over VNC.
//
// Off by default, and off again at every sign-in: sharing lasts while the shell
// that started it runs (wayvnc is its child), never quietly from a previous day.
// A password is always asked, and sent RSA-AES encrypted (bridge/screen_share.py
// makes the key, the password and the config, readable by this account only).
//
// "local" listens on 127.0.0.1: reached through an SSH tunnel, with
// nothing opened to the network. "lan" listens on every address, and
// the firewall's port is opened for this session only (runtime, not permanent)
// and closed when sharing stops.
//
// Settings: screenShareAllowed, screenShareScope, screenShareViewOnly - an
// administrator's policy (Common/Policy) can lock any of them; a policy that
// forbids sharing stops a share already running.
import Quickshell
import Quickshell.Io
import QtQuick
import qs.Common
import "../Common/ToolPath.js" as ToolPath

Singleton {
    id: root
    readonly property string tool: ToolPath.of(Quickshell.env("SHANI_SCREEN_SHARE_TOOL"), "screen_share.py")
    readonly property string firewallCmd: Quickshell.env("SHANI_FIREWALL_CMD") || "firewall-cmd"
    readonly property int port: parseInt(Quickshell.env("SHANI_SCREEN_SHARE_PORT") || "5900")

    readonly property bool allowed: Settings.data.screenShareAllowed !== false
    readonly property string scope: Settings.data.screenShareScope === "lan" ? "lan" : "local"
    readonly property bool viewOnly: Settings.data.screenShareViewOnly === true

    property bool wanted: false            // the person turned it on this session
    readonly property bool running: server.running
    property string username: ""
    property string password: ""
    property string error: ""
    property string portOpened: ""         // the firewall port this session opened, to close it again
    property bool installed: true          // wayvnc is on this computer

    function start() {
        if (!root.allowed) {
            root.error = Policy.isLocked("screenShareAllowed") ? Policy.why("screenShareAllowed") : Tr.t("Sharing this screen is turned off");
            return;
        }
        root.error = "";
        root.wanted = true;
        root.prepare(false);
    }
    // The command is built here, at the moment it runs: as a binding it could
    // still hold the old scope when onScopeChanged started it, and a config
    // for 127.0.0.1 was written while the firewall was opened for the network.
    function prepare(fresh) {
        if (prep.running) {
            // one at a time; the latest request runs when this one is done
            prep.again = true;
            prep.againFresh = prep.againFresh || fresh;
            return;
        }
        prep.command = ["python3", root.tool, "prepare", "--scope", root.scope, "--port", String(root.port)]
            .concat(fresh ? ["--new-password"] : []);
        prep.running = true;
    }
    function stop() {
        root.wanted = false;
        if (server.running) {
            server.expectedStop = true;
            server.running = false;
        }
        root.closePort();
    }
    function newPassword() {
        root.prepare(true);
    }
    // a changed scope or View only takes effect at once: the server restarts
    function restart() {
        if (!root.wanted)
            return;
        root.closePort();
        root.prepare(false);
    }
    // (re)start the server with a config: a running one is stopped first and
    // started again when it has exited, never two at once
    function launch(config) {
        server.config = config;
        if (server.running) {
            server.pendingStart = true;
            server.expectedStop = true;
            server.running = false;
        } else {
            server.running = true;
        }
    }
    function closePort() {
        if (root.portOpened === "")
            return;
        fw.command = ["sh", "-c", '"$1" --state >/dev/null 2>&1 && "$1" --remove-port="$2" || true', "sh", root.firewallCmd, root.portOpened];
        fw.running = true;
        root.portOpened = "";
    }

    onAllowedChanged: if (!root.allowed && root.wanted) root.stop()
    onScopeChanged: root.restart()
    onViewOnlyChanged: root.restart()

    Process {
        id: prep
        property bool again: false
        property bool againFresh: false
        onExited: if (prep.again) {
            const fresh = prep.againFresh;
            prep.again = false;
            prep.againFresh = false;
            Qt.callLater(() => root.prepare(fresh));
        }
        stdout: StdioCollector {
            onStreamFinished: {
                let r;
                try { r = JSON.parse(text); } catch (e) { r = { ok: false, error: text.trim() || Tr.t("could not prepare sharing") }; }
                if (!r.ok) {
                    root.error = r.error;
                    root.wanted = false;
                    return;
                }
                root.username = r.username;
                root.password = r.password;
                if (!root.wanted)
                    return;                    // a new password while off: just remembered
                if (root.scope === "lan") {
                    const p = root.port + "/tcp";
                    fw.command = ["sh", "-c", '"$1" --state >/dev/null 2>&1 || exit 0; "$1" --add-port="$2"', "sh", root.firewallCmd, p];
                    fw.running = true;
                    root.portOpened = p;
                }
                root.launch(r.config);
            }
        }
    }
    Process {
        id: server
        property string config: ""
        property bool expectedStop: false   // we stopped it: not an error
        property bool pendingStart: false   // and start it again once it has exited
        command: ["sh", "-c", 'command -v wayvnc >/dev/null || { echo "wayvnc-missing" >&2; exit 127; }; exec wayvnc --config "$1" ${2:+-d}', "sh",
            server.config, root.viewOnly ? "1" : ""]
        stderr: StdioCollector { id: serverErr }
        onExited: code => {
            if (server.expectedStop) {
                server.expectedStop = false;
                if (server.pendingStart) {
                    server.pendingStart = false;
                    if (root.wanted)
                        server.running = true;
                }
                return;
            }
            if (code === 127) {
                root.installed = false;
                root.error = Tr.t("Sharing this screen needs wayvnc: install the wayvnc package (Software)");
            } else if (root.wanted) {
                const last = (serverErr.text || "").trim().split("\n").filter(l => l && l.indexOf("Warning") < 0).pop() || "";
                root.error = Tr.t("Sharing stopped: %1").arg(last || ("wayvnc " + code));
            }
            root.wanted = false;
            root.closePort();
        }
    }
    Process { id: fw }

    // the addresses someone would connect to: this computer's own, by name and number
    property string hostName: ""
    property var addresses: []
    Process {
        running: root.wanted
        command: ["sh", "-c", 'hostnamectl hostname 2>/dev/null || uname -n; ip -4 -o addr show scope global 2>/dev/null | awk "{print \\$4}" | cut -d/ -f1']
        stdout: StdioCollector {
            onStreamFinished: {
                const l = text.trim().split("\n").filter(x => x);
                root.hostName = l[0] || "";
                root.addresses = l.slice(1);
            }
        }
    }
    // the shell is ending: the share ends with it, and the port is closed
    Component.onDestruction: root.stop()
}
