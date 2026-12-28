pragma Singleton
// Remote Hosts: SSH, serial and remote desktop (RDP, VNC) connections with
// host groups and key management. Hosts are stored in ~/.ssh/shani-terminal-hosts.json.
// Keys are listed/generated via ssh-keygen, stored in ~/.ssh/.
import Quickshell
import Quickshell.Io
import QtQuick
import qs.Common

Singleton {
    id: root
    property var hosts: []               // [{ id, name, host, port, user, key, type }]; type ssh | serial | rdp | vnc
    property var keys: []                // [{ id, name, fingerprint, path }]
    property var tunnels: []             // [{ id, pidfile, label, host, localPort, remoteHost, remotePort }]
    property var snippets: Settings.loaded ? (Settings.data.sshSnippets || []) : []
    property bool busy: false
    property string error: ""
    readonly property string sshDir: Quickshell.env("HOME") + "/.ssh"
    readonly property string hostsFile: sshDir + "/shani-terminal-hosts.json"

    function refresh() { hostsProc.running = true; keys.running = true; }

    // ---- the kinds of connection ----
    // a remote desktop opens in its own viewer window: freerdp's SDL client
    // (Wayland-native) for RDP, TigerVNC's viewer for VNC
    readonly property var viewers: ({ rdp: { cmd: "sdl-freerdp3", pkg: "freerdp" }, vnc: { cmd: "vncviewer", pkg: "tigervnc" } })
    function defaultPort(type) { return type === "rdp" ? 3389 : type === "vnc" ? 5900 : 22; }
    function isDesktop(h) { return !!h && (h.type === "rdp" || h.type === "vnc"); }
    // the argv a connection runs - never a shell string, so nothing typed into
    // a host's fields can become another command. ssh and serial need a
    // terminal: the desktop's own, through xdg-terminal-exec.
    function connectArgs(h) {
        const port = parseInt(h.port) || defaultPort(h.type);
        if (h.type === "serial")
            return ["xdg-terminal-exec", "picocom", String(h.port)];
        if (h.type === "rdp") {
            // /cert:tofu: trust a server's certificate the first time, refuse it if it changes
            const a = ["sdl-freerdp3", "/v:" + String(h.host) + ":" + port, "/dynamic-resolution", "+clipboard", "/cert:tofu"];
            if (h.user) a.push("/u:" + String(h.user));
            return a;
        }
        if (h.type === "vnc")
            return ["vncviewer", String(h.host) + "::" + port];
        return ["xdg-terminal-exec"].concat(sshArgs(h));
    }

    // ---- host management ----
    function addHost(name, host, port, user, key, type, opts) {
        const o = opts || {};
        const h = {
            id: String(Date.now()) + Math.floor(Math.random() * 1000),
            name: name || host, host: host, port: parseInt(port) || defaultPort(type),
            // a remote desktop asks for its account in its own window; no name is assumed
            user: user || (type === "rdp" || type === "vnc" ? "" : Quickshell.env("USER")),
            key: key || "", type: type || "ssh", pinned: false,
            proxyJump: o.proxyJump || "", forwardAgent: !!o.forwardAgent, x11: !!o.x11,
            compression: !!o.compression, extraOpts: Array.isArray(o.extraOpts) ? o.extraOpts : [],
            lastConnected: 0, status: "", lastTested: 0,
        };
        hosts = hosts.concat([h]);
        saveHostsTimer.restart();
    }
    function updateHost(id, fields) {
        hosts = hosts.map(h => h.id === id ? Object.assign({}, h, fields) : h);
        saveHostsTimer.restart();
    }
    function deleteHost(id) {
        hosts = hosts.filter(h => h.id !== id);
        saveHostsTimer.restart();
    }
    function togglePin(id) {
        const h = hosts.find(h => h.id === id);
        if (h) updateHost(id, { pinned: !h.pinned });
    }

    // ---- key management ----
    function generateKey(name, bits) {
        busy = true;
        genProc.command = ["sh", "-c",
            'ssh-keygen -t rsa -b ' + String(bits || 2048) + ' -f "$1" -N "" -C "$2" 2>/dev/null && echo "OK"'
        , "sh", sshDir + "/" + String(name || ("key-" + Date.now())), name || "ssh-key"];
        genProc.running = true;
    }
    function importKey(srcPath, name) {
        if (!srcPath || !name) return;
        Quickshell.execDetached(["sh", "-c",
            'mkdir -p "$2"; cp "$1" "$2"; chmod 600 "$2" 2>/dev/null; fp=$(ssh-keygen -lf "$2" 2>/dev/null | awk "{print \\$2}") || fp="unknown"; echo "$fp" > "$2.fingerprint" 2>/dev/null || true'
        , "sh", srcPath, sshDir + "/" + name]);
        refresh();
    }

    // ---- connect / test ----
    // Build ssh's argv directly — no shell string, so an option typed by the
    // person can never become another command. ProxyJump, forwarding, X11,
    // compression and arbitrary -o values are all ordinary argv slots.
    function sshArgs(host, extra) {
        const a = ["ssh", "-o", "StrictHostKeyChecking=accept-new",
                   "-o", "UserKnownHostsFile=" + sshDir + "/known_hosts.shani",
                   "-p", String(host.port || 22)];
        if (host.key) a.push("-i", sshDir + "/" + host.key);
        if (host.proxyJump) a.push("-J", String(host.proxyJump));
        if (host.forwardAgent) a.push("-A");
        if (host.x11) a.push("-X");
        if (host.compression) a.push("-C");
        for (const o of (host.extraOpts || [])) a.push("-o", String(o));
        return a.concat(extra || [], [String(host.user || "") + "@" + host.host]);
    }
    property var lastLaunch: []          // the argv of the last connection (for `state`)
    // each host in brief, for `state` (shell=remote-hosts)
    function brief() { return root.hosts.map(h => ({ name: h.name, type: h.type, port: h.port, user: h.user, status: h.status || "" })); }
    function connect(host) {
        if (!host) return;
        const argv = connectArgs(host);
        root.lastLaunch = argv;
        root.error = "";
        const viewer = root.viewers[host.type];
        if (viewer) {
            // the viewer may not be installed: say which package, not nothing
            launchProc.viewer = viewer;
            // its own words (a refused password, a changed certificate) go to a
            // log beside the session's, not nowhere
            launchProc.command = ["sh", "-c", 'command -v "$1" >/dev/null || exit 127; log="${XDG_RUNTIME_DIR:-/tmp}/shani-remote-desktop.log"; setsid -f "$@" >"$log" 2>&1 </dev/null', "sh"].concat(argv);
            launchProc.running = true;
        } else {
            Quickshell.execDetached(argv);
        }
        // a recents list: when this host was last launched (not proof it stayed up)
        if (host.id !== undefined) updateHost(host.id, { lastConnected: Date.now() });
    }
    function testConnection(host, cb) {
        if (!host) { cb("error", Tr.t("No host selected")); return; }
        busy = true;
        // a remote desktop: does its port answer (the viewer asks for the password)
        testProc.command = isDesktop(host)
            ? ["timeout", "6", "bash", "-c", 'exec 3<>"/dev/tcp/$1/$2" && echo OK', "bash", String(host.host), String(parseInt(host.port) || defaultPort(host.type))]
            : sshArgs(host, ["-o", "BatchMode=yes", "-o", "ConnectTimeout=5", "echo", "OK"]);
        testProc.running = true;
        cbStore = cb;
        testedId = host.id;
    }
    property var testedId: null
    function recordTest(id, ok) {
        if (id !== undefined && id !== null)
            updateHost(id, { status: ok ? "ok" : "failed", lastTested: Date.now() });
    }

    // ---- port forwards: -L local, -R remote, -D dynamic SOCKS, kept in the background ----
    // For -R the "local port" is the port opened on the server; for -D only a
    // port is needed. Every value reaches ssh as argv, never inside a shell string.
    function tunnel(h, localPort, remoteHost, remotePort, mode) {
        if (!h) return "";
        const lp = parseInt(localPort, 10), rp = parseInt(remotePort, 10);
        if (!lp || lp < 1 || lp > 65535) return "";
        const m = ["L", "R", "D"].indexOf(mode) >= 0 ? mode : "L";
        if (m !== "D" && (!rp || rp < 1 || rp > 65535)) return "";
        if (m !== "D" && !remoteHost) return "";
        const id = String(Date.now()) + Math.floor(Math.random() * 1000);
        const pidfile = (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/shani-tunnel-" + id + ".pid";
        const sshArgs = ["ssh", "-N", "-o", "StrictHostKeyChecking=accept-new", "-p", String(h.port || 22)];
        if (h.key) sshArgs.push("-i", sshDir + "/" + h.key);
        if (m === "L") sshArgs.push("-L", lp + ":" + remoteHost + ":" + rp);
        else if (m === "R") sshArgs.push("-R", lp + ":" + remoteHost + ":" + rp);
        else sshArgs.push("-D", String(lp));
        sshArgs.push(h.user + "@" + h.host);
        // $1 is the pidfile; the rest is the ssh command, run detached with nohup
        Quickshell.execDetached(["sh", "-c", 'pf=$1; shift; nohup "$@" >/dev/null 2>&1 & echo $! > "$pf"', "sh", pidfile].concat(sshArgs));
        const label = m === "D" ? "SOCKS " + lp : (m === "R" ? "remote " : "") + lp + " → " + remoteHost + ":" + rp;
        root.tunnels = root.tunnels.concat([{ id: id, pidfile: pidfile, mode: m,
            label: label + " · " + (h.name || h.host),
            host: h.host, localPort: lp, remoteHost: remoteHost, remotePort: rp }]);
        return id;
    }
    function stopTunnel(id) {
        const t = root.tunnels.find(x => x.id === id);
        if (!t) return;
        Quickshell.execDetached(["sh", "-c", 'if [ -f "$1" ]; then kill "$(cat "$1")" 2>/dev/null || true; rm -f "$1"; fi', "sh", t.pidfile]);
        root.tunnels = root.tunnels.filter(x => x.id !== id);
    }

    // ---- hosts JSON import / export -------------------------------------------
    // The whole host list moves in and out as JSON, so it can be moved to a
    // new machine. Import merges by id; it never drops a host already here.
    function exportHosts(path) {
        if (!path) return false;
        exportProc.command = ["sh", "-c", 'd=${1%/*}; [ -n "$d" ] && [ "$d" != "$1" ] && mkdir -p "$d"; printf "%s" "$2" > "$1"',
            "sh", path, JSON.stringify(hosts)];
        exportProc.running = true;
        return true;
    }
    function importHosts(path) {
        if (!path) return false;
        importProc.command = ["sh", "-c", 'cat "$1" 2>/dev/null || echo "[]"', "sh", path];
        importProc.running = true;
        return true;
    }
    Process { id: exportProc; stdout: StdioCollector { onStreamFinished: { root.error = ""; } } }
    Process {
        id: importProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const incoming = JSON.parse(text);
                    if (!Array.isArray(incoming)) throw new Error("not a list");
                    const seen = {};
                    for (const h of hosts) seen[h.id] = true;
                    const add = incoming.filter(h => h && h.host && h.id && !seen[h.id]).map(h => ({
                        id: String(h.id), name: h.name || h.host, host: String(h.host),
                        port: parseInt(h.port) || 22, user: h.user || Quickshell.env("USER"),
                        key: h.key || "", type: h.type || "ssh", pinned: !!h.pinned,
                        proxyJump: h.proxyJump || "", forwardAgent: !!h.forwardAgent,
                        x11: !!h.x11, compression: !!h.compression,
                        extraOpts: Array.isArray(h.extraOpts) ? h.extraOpts : [],
                        lastConnected: h.lastConnected || 0, status: h.status || "", lastTested: h.lastTested || 0,
                    }));
                    root.hosts = root.hosts.concat(add);
                    saveHostsTimer.restart();
                    root.error = "";
                } catch (e) {
                    root.error = Tr.t("That file is not a host list");
                }
            }
        }
    }

    // ---- SSH snippets: stored in Settings.data.sshSnippets ----
    function addSnippet(name, command) {
        name = String(name || "").trim();
        command = String(command || "").trim();
        if (!name || !command) return;
        const next = root.snippets.filter(s => s.name !== name).concat([{ name: name, command: command }]);
        root.snippets = next;
        Settings.data.sshSnippets = next;
    }
    function deleteSnippet(name) {
        const next = root.snippets.filter(s => s.name !== name);
        root.snippets = next;
        Settings.data.sshSnippets = next;
    }

    // ---- internals ----
    property var cbStore: null
    Timer { id: saveHostsTimer; interval: 500; onTriggered: writeHosts() }
    function writeHosts() {
        // a Timer has no setText: the list was never saved - hand it the text, then start it
        writeFileTimer.text = JSON.stringify(root.hosts);
        writeFileTimer.restart();
    }
    // ~/.ssh may not exist yet (a new account), and FileView makes no folders:
    // made here, private (700), and the list written whole through a rename
    Timer { id: writeFileTimer; interval: 300; onTriggered: {
        saveProc.command = ["sh", "-c", 'mkdir -p -m 700 "$1" && printf "%s" "$3" > "$2.tmp" && chmod 600 "$2.tmp" && mv -f "$2.tmp" "$2"',
                            "sh", root.sshDir, root.hostsFile, text];
        saveProc.running = true;
    } property string text: "" }
    Process {
        id: saveProc
        stderr: StdioCollector { id: saveErr }
        onExited: code => { if (code !== 0) root.error = Tr.t("Could not save the hosts: %1").arg(saveErr.text.trim()); }
    }

    Process {
        id: genProc
        stdout: StdioCollector { onStreamFinished: { if (text.trim() === "OK") { root.busy = false; root.refresh(); } } }
        onExited: code => { root.busy = false; if (code !== 0) root.error = Tr.t("Could not generate the key"); else root.refresh(); }
    }
    Process {
        id: testProc
        stdout: StdioCollector { onStreamFinished: {
            const t = text.trim();
            const ok = t === "OK";
            if (ok) { root.busy = false; root.recordTest(root.testedId, true); root.cbStore && root.cbStore("ok", "OK"); root.cbStore = null; }
            else { root.busy = false; root.recordTest(root.testedId, false); root.cbStore && root.cbStore("error", t || Tr.t("Could not connect")); root.cbStore = null; }
        } }
        onExited: code => { root.busy = false; if (code !== 0 && root.cbStore) { root.recordTest(root.testedId, false); root.cbStore("error", Tr.t("Could not connect: %1", root.testErr)); root.cbStore = null; } }
        stderr: StdioCollector { id: testErr }
    }
    property string testErr: ""
    Process {
        id: launchProc
        property var viewer: null
        onExited: code => {
            if (code === 127 && launchProc.viewer)
                root.error = Tr.t("Remote desktop needs %1: install the %2 package (Software)").arg(launchProc.viewer.cmd).arg(launchProc.viewer.pkg);
        }
    }

    // not `id: hosts`: an id shadows the property of the same name, and every
    // `hosts = hosts.concat(...)` then reached this Process - no host could be added
    Process { id: hostsProc; command: ["sh", "-c", 'cat "$1" 2>/dev/null || echo "[]"', "sh", root.hostsFile]
        stdout: StdioCollector { onStreamFinished: { try { root.hosts = JSON.parse(text); } catch (e) { root.hosts = []; } } }
        onExited: code => { if (code !== 0) root.hosts = []; }
    }
    Process { id: keys; command: ["sh", "-c",
        'd="$1"; [ -d "$d" ] || exit 0; for f in "$d"/*.pub "$d"/*.pem; do [ -f "$f" ] && echo "$(ssh-keygen -lf "$f" 2>/dev/null | awk "{print \\$2}") $(basename "$f")"; done 2>/dev/null | head -20', "sh", root.sshDir]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n").filter(l => l !== "");
                root.keys = lines.map((line, i) => {
                    const parts = line.split(" ");
                    const name = (parts[1] ? parts[1].replace(/\.ssh$/, "").replace(/\.pem$/, "") : "key-" + i) || ("key-" + i);
                    return { id: "k" + i + Date.now(), name: name, fingerprint: parts[0] || "", path: root.sshDir + "/" + name };
                });
            }
        }
    }

    Component.onCompleted: refresh()
}
