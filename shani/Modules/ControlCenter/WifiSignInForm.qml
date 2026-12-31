// The sign-in of a work or university network, under its row in the Wi-Fi list:
// a username and a password for most, the rest folded away with good defaults.
import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Services
import "../../Common/FilePaths.js" as FilePaths

ColumnLayout {
    id: root
    readonly property var f: WifiSignIn.form
    readonly property bool busy: WifiSignIn.status === "connecting"
    spacing: Theme.px(8)
    enabled: !busy
    function fileName(p) { return String(p).split("/").pop(); }

    // the fields follow the profile file, and never fight the person's typing
    component Field: TextField {
        required property string key
        Layout.fillWidth: true
        label: placeholder
        text: root.f[key] || ""
        onTextChanged: WifiSignIn.set(key, text)
        Connections { target: WifiSignIn; function onFormChanged() { const v = WifiSignIn.form[key] || ""; if (text !== v) text = v; } }
        onAccepted: WifiSignIn.connect()
    }
    component FileRow: RowLayout {
        id: fileRow
        property string key
        property string label
        property var exts: []
        Layout.fillWidth: true
        spacing: Theme.px(8)
        Text { Layout.fillWidth: true; elide: Text.ElideMiddle; text: root.f[fileRow.key] ? root.fileName(root.f[fileRow.key]) : fileRow.label
               color: root.f[fileRow.key] ? Theme.text : Theme.dim; font.family: Theme.font; font.pixelSize: Theme.type("small"); textFormat: Text.PlainText }
        Button { text: Tr.t("Choose…"); Accessible.name: Tr.t("Choose: %1", fileRow.label); onClicked: WifiSignIn.pick(fileRow.key, fileRow.exts, fileRow.label) }
    }

    Text {
        Layout.fillWidth: true
        text: Tr.t("This network asks who you are. Use the account your work or university gave you.")
        color: Theme.dim; wrapMode: Text.Wrap; font.family: Theme.font; font.pixelSize: Theme.type("small"); textFormat: Text.PlainText
    }
    Field { id: user; key: "username"; placeholder: Tr.t("Username, often name@organisation"); mode: "email"; onAccepted: pass.visible ? pass.input.forceActiveFocus() : WifiSignIn.connect() }
    Field { id: pass; key: "password"; visible: root.f.method !== "tls"; placeholder: Tr.t("Password"); secret: true }
    FileRow { visible: root.f.method === "tls"; key: "clientCert"; label: Tr.t("Your certificate"); exts: ["p12", "pfx", "pem", "crt", "cer"] }
    FileRow { visible: root.f.method === "tls" && root.f.clientCert !== "" && !/\.(p12|pfx)$/i.test(root.f.clientCert); key: "key"; label: Tr.t("Its key"); exts: ["key", "pem"] }
    Field { key: "keyPassword"; visible: root.f.method === "tls"; placeholder: Tr.t("The certificate's password"); secret: true }

    Picks {
        label: Tr.t("How to know it is the real network")
        options: [{ label: Tr.t("By its server's name"), value: "system" }, { label: Tr.t("By a certificate file"), value: "file" }, { label: Tr.t("Don't check"), value: "none" }]
        current: root.f.check
        onPicked: v => WifiSignIn.set("check", v)
    }
    Field { key: "domain"; visible: root.f.check === "system"; label: Tr.t("Server name"); mode: "url"
            placeholder: WifiSignIn.domainGuess !== "" ? WifiSignIn.domainGuess : Tr.t("Server name, such as radius.organisation.org") }
    FileRow { visible: root.f.check === "file"; key: "ca"; label: Tr.t("The organisation's certificate"); exts: ["pem", "crt", "cer", "der"] }
    Text {
        visible: root.f.check === "none"
        Layout.fillWidth: true
        text: Tr.t("Anyone nearby could set up a network with this name and collect your password.")
        color: Theme.danger; wrapMode: Text.Wrap; font.family: Theme.font; font.pixelSize: Theme.type("small"); textFormat: Text.PlainText
    }

    Button { Layout.fillWidth: true; text: Tr.t("Fill in from a profile file…"); onClicked: WifiSignIn.pickProfile() }
    Advanced {
        Layout.fillWidth: true
        hint: Tr.t("Sign-in method, outer name")
        Picks {
            label: Tr.t("Sign-in method")
            options: [{ label: "PEAP", value: "peap" }, { label: "TTLS", value: "ttls" }, { label: Tr.t("Certificate (TLS)"), value: "tls" }]
            current: root.f.method
            onPicked: v => WifiSignIn.set("method", v)
        }
        Picks {
            visible: root.f.method !== "tls"
            label: Tr.t("Inside it")
            options: [{ label: "MSCHAPv2", value: "mschapv2" }].concat(root.f.method === "ttls" ? [{ label: "PAP", value: "pap" }] : []).concat([{ label: "GTC", value: "gtc" }])
            current: root.f.inner
            onPicked: v => WifiSignIn.set("inner", v)
        }
        Field { key: "anonymous"; placeholder: Tr.t("Name shown to others (optional)") }
    }

    Text {
        visible: text !== ""
        Layout.fillWidth: true
        text: root.busy ? Tr.t("Signing in…") : WifiSignIn.message
        color: WifiSignIn.status === "failed" ? Theme.danger : Theme.dim
        wrapMode: Text.Wrap; font.family: Theme.font; font.pixelSize: Theme.type("small"); textFormat: Text.PlainText
        Accessible.role: Accessible.StaticText; Accessible.name: text
    }
    RowLayout {
        Layout.fillWidth: true
        Item { Layout.fillWidth: true }
        Button { text: Tr.t("Cancel"); onClicked: WifiSignIn.close() }
        Button { text: Tr.t("Connect"); kind: "primary"; enabled: WifiSignIn.ready; onClicked: WifiSignIn.connect() }
    }
    // it opens under the last row of a long panel: brought into view, its top first
    function reveal() {
        for (let p = root.parent; p; p = p.parent) {
            if (!(p instanceof Flickable)) continue;
            const top = root.mapToItem(p.contentItem, 0, 0).y - Theme.px(60), bottom = top + root.height + Theme.px(76);
            if (top < p.contentY || bottom > p.contentY + p.height)
                p.contentY = Math.max(p.originY, Math.min(top, p.originY + p.contentHeight - p.height));
            return;
        }
    }
    onHeightChanged: settle.restart()
    Timer { id: settle; interval: 60; onTriggered: root.reveal() }
    Component.onCompleted: Qt.callLater(() => user.input.forceActiveFocus())
}
