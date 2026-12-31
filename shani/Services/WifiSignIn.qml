pragma Singleton
// Wi-Fi that asks who you are - an office's, a university's, eduroam - joined
// through bridge/wifi_enterprise.py. What is typed lives here, so choosing a
// certificate in the file picker does not lose it; it goes when the form closes.
import Quickshell
import Quickshell.Io
import QtQuick
import qs.Common
import "../Common/ToolPath.js" as ToolPath

Singleton {
    id: root
    property string network: ""            // the one being signed in to ("" = none)
    property bool hidden: false
    property string status: ""             // "" | connecting | saved | failed
    property string message: ""
    property string detail: ""             // the raw reason, for a bug report

    readonly property var blank: ({ method: "peap", inner: "mschapv2", username: "", password: "", anonymous: "", check: "system", ca: "", domain: "", clientCert: "", key: "", keyPassword: "" })
    property var form: Object.assign({}, root.blank)
    function set(key, value) {
        if (root.form[key] === value) return;
        const f = Object.assign({}, root.form, { [key]: value });
        if (f.method === "peap" && f.inner === "pap") f.inner = "mschapv2";    // PEAP carries no plain password
        root.form = f;
    }
    // the organisation in the username (asha@uni.example) names its server
    // until something else is typed
    readonly property string domainGuess: { const m = /@([A-Za-z0-9.-]+\.[A-Za-z0-9-]+)$/.exec(root.form.username.trim()); return m ? m[1] : ""; }
    readonly property bool ready: root.network.trim() !== "" && root.form.username.trim() !== ""
        && (root.form.method === "tls" ? root.form.clientCert !== "" : root.form.password !== "")
        && (root.form.check === "none" || (root.form.check === "file" ? root.form.ca !== "" : (root.form.domain.trim() || root.domainGuess) !== ""))

    function begin(ssid, isHidden) {
        if (root.status === "connecting") return;
        root.form = Object.assign({}, root.blank);
        root.network = ssid;
        root.hidden = !!isHidden;
        root.status = ""; root.message = ""; root.detail = "";
    }
    function close() {
        if (root.status === "connecting") return;
        root.network = "";
        root.hidden = false;
        root.form = Object.assign({}, root.blank);
    }

    readonly property string tool: ToolPath.of(Quickshell.env("SHANI_WIFI_SIGN_IN_TOOL"), "wifi_enterprise.py")
    function words(reason) {
        return ({
            "sign-in": Tr.t("The network refused the sign-in — check the username, the password and the sign-in method"),
            "address": Tr.t("Signed in, but the network gave no address — try again"),
            "range": Tr.t("Saved — this computer joins when the network is in range"),
            "no-wifi": Tr.t("Saved — this computer joins when its Wi-Fi is on"),
            "domain": Tr.t("Type the name of the network's server, as your organisation gives it"),
            "ca": Tr.t("The certificate file is not there any more"),
            "client-cert": Tr.t("Your certificate file is not there any more"),
            "private-key": Tr.t("The key file is not there any more"),
            "profile": Tr.t("That file is not a Wi-Fi profile"),
            "profile-method": Tr.t("That profile signs in in a way this computer cannot"),
            "ssid": Tr.t("That is not a network name")
        })[reason] || Tr.t("Couldn't connect — try again");
    }
    function connect() {
        if (!root.ready || root.status === "connecting") return;
        root.status = "connecting"; root.message = ""; root.detail = "";
        const f = Object.assign({}, root.form, { ssid: root.network.trim(), hidden: root.hidden });
        if (f.check === "system" && f.domain.trim() === "") f.domain = root.domainGuess;
        join.payload = JSON.stringify(f);         // on stdin: an argument is in /proc for every account
        join.stdinEnabled = true;
        join.running = true;
    }
    Process {
        id: join
        property string payload: ""
        command: ["python3", root.tool, "connect"]
        onStarted: { write(payload); payload = ""; stdinEnabled = false; }
        stdout: StdioCollector { id: joinOut }
        stderr: StdioCollector { id: joinErr }
        onExited: {
            let a = {};
            try { a = JSON.parse(joinOut.text); } catch (e) { a = { ok: false, reason: "failed", error: joinErr.text.trim().split("\n").pop() }; }
            root.detail = a.error || "";
            root.message = a.ok && !a.reason ? "" : root.words(a.reason);
            root.status = a.ok ? "saved" : "failed";
            if (a.ok) { root.network = ""; root.hidden = false; root.form = Object.assign({}, root.blank); }
            Net.refresh();
        }
    }

    // a certificate, or the whole sign-in as a file the organisation hands out
    function pick(key, exts, title) {
        FilePicker.open({ mode: "open", title: title, filters: exts, onPicked: paths => { if (paths.length) root.set(key, paths[0]); } });
    }
    function pickProfile() {
        FilePicker.open({ mode: "open", title: Tr.t("The Wi-Fi profile from your organisation"), filters: ["eap-config", "xml"],
                          onPicked: paths => { if (paths.length) root.readProfile(paths[0]); } });
    }
    function readProfile(path) {
        Proc.run("wifi-profile", ["python3", root.tool, "read", path], out => {
            let a = {};
            try { a = JSON.parse(out); } catch (e) {}
            if (!a.ok) { root.status = "failed"; root.message = root.words(a.reason || "profile"); return; }
            const f = Object.assign({}, root.form);
            for (const k of ["method", "inner", "anonymous", "check", "ca", "domain"]) if (a[k] !== undefined && a[k] !== "") f[k] = a[k];
            if (f.username === "") f.username = a.username || "";
            root.form = f;
            if (root.hidden && root.network === "") root.network = a.ssid || "";
            root.status = ""; root.message = f.username !== "" && !f.username.startsWith("@") && (f.password !== "" || f.method === "tls") ? Tr.t("Filled in from the profile.") : Tr.t("Filled in from the profile. Add your username and password.");
        }, 0);
    }
}
