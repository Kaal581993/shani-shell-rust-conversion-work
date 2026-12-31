// Adding a mail account: name, address and password. The servers are found from
// the address (bridge/mail.py guess); they are asked for only when that fails.
// Nothing is kept until the account has signed in to both of them.
import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Services

Rectangle {
    id: root
    property bool compact: false
    property bool servers: false          // the server fields are shown
    signal closed()
    width: compact ? parent.width - Theme.px(8) : Math.min(parent.width - Theme.px(80), Theme.px(460))
    height: Math.min(parent.height - Theme.px(16), col.implicitHeight + Theme.px(40))
    radius: Theme.radiusLarge
    color: Theme.alpha(Theme.surface2, 1)
    border.width: 1
    border.color: Theme.stroke
    Accessible.role: Accessible.Dialog
    Accessible.name: title.text

    function open() {
        nameBox.text = ""; emailBox.text = ""; passBox.text = ""; userBox.text = "";
        imapHost.text = ""; imapPort.text = "993"; smtpHost.text = ""; smtpPort.text = "587";
        Mail.addError = ""; Mail.addNeeds = null;
        servers = false;
        visible = true;
        nameBox.input.forceActiveFocus();
    }
    function close() { passBox.text = ""; visible = false; closed(); }
    readonly property bool ready: /^[^@\s]+@[^@\s]+$/.test(emailBox.text.trim()) && passBox.text !== "" && (!servers || imapHost.text.trim() !== "" && smtpHost.text.trim() !== "")
    function add() {
        if (!ready || Mail.adding) return;
        const f = { name: nameBox.text.trim(), email: emailBox.text.trim(), password: passBox.text };
        if (servers) {
            f.imap = { host: imapHost.text.trim(), port: Number(imapPort.text) || 993 };
            f.smtp = { host: smtpHost.text.trim(), port: Number(smtpPort.text) || 587 };
            if (userBox.text.trim()) f.user = userBox.text.trim();
        }
        Mail.add(f);
    }
    readonly property string note: Mail.addNeeds && Mail.addNeeds.note || ""
    readonly property string problem: {
        switch (Mail.addError) {
        case "": return "";
        case "settings": return Tr.t("The servers of this address could not be found. Type the ones your provider gives.");
        case "password": return note === "no-password" ? Tr.t("This provider lets apps in only through its web page, which Mail cannot do yet.")
            : note === "app-password" ? Tr.t("Refused. This provider wants an app password: make one in your account's security settings and use it here.")
            : Tr.t("Refused: check the address and the password.");
        case "smtp-password": return Tr.t("Reading works, but the sending server refused the password.");
        case "smtp": return Tr.t("Reading works, but the sending server does not answer. Check its name and port.");
        case "certificate": return Tr.t("The server's certificate is not valid, so the password was not sent.");
        case "unsafe": return Tr.t("The server offers no encryption, so the password was not sent.");
        case "keyring": return Tr.t("The password could not be kept: the keyring is locked or missing.");
        case "twice": return Tr.t("This account is already here.");
        default: return Tr.t("The mail server does not answer. Check its name, and that you are online.");
        }
    }
    Connections {
        target: Mail
        function onAdded() { if (root.visible) root.close(); }
        function onAddErrorChanged() {
            if (["settings", "server", "smtp", "smtp-password", "certificate", "unsafe"].indexOf(Mail.addError) < 0 || root.servers) return;
            // what was tried, to correct rather than to type from nothing
            const n = Mail.addNeeds || {};
            if (n.imap) { imapHost.text = n.imap.host; imapPort.text = String(n.imap.port); }
            if (n.smtp) { smtpHost.text = n.smtp.host; smtpPort.text = String(n.smtp.port); }
            root.servers = true;
        }
    }
    Keys.onEscapePressed: root.close()
    MouseArea { anchors.fill: parent; Accessible.ignored: true }

    Flickable {
        anchors.fill: parent
        anchors.margins: Theme.px(20)
        contentHeight: col.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ColumnLayout {
            id: col
            width: parent.width
            spacing: Theme.px(8)
            Text { id: title; text: Tr.t("Add a mail account"); color: Theme.text; font.family: Theme.font; font.pixelSize: Theme.type("heading"); font.weight: Font.DemiBold; textFormat: Text.PlainText }
            TextField { id: nameBox; Layout.fillWidth: true; placeholder: Tr.t("Your name, as others see it"); label: placeholder }
            TextField { id: emailBox; Layout.fillWidth: true; mode: "email"; placeholder: Tr.t("Email address"); label: placeholder }
            TextField { id: passBox; Layout.fillWidth: true; secret: true; placeholder: Tr.t("Password"); label: placeholder; onAccepted: root.add() }
            ColumnLayout {
                Layout.fillWidth: true
                visible: root.servers
                spacing: Theme.px(8)
                SectionTitle { text: Tr.t("Servers") }
                RowLayout {
                    Layout.fillWidth: true
                    TextField { id: imapHost; Layout.fillWidth: true; placeholder: Tr.t("Server for reading (IMAP)"); label: placeholder }
                    TextField { id: imapPort; Layout.preferredWidth: Theme.px(80); mode: "digits"; text: "993"; placeholder: Tr.t("Port"); label: Tr.t("Port for reading") }
                }
                RowLayout {
                    Layout.fillWidth: true
                    TextField { id: smtpHost; Layout.fillWidth: true; placeholder: Tr.t("Server for sending (SMTP)"); label: placeholder }
                    TextField { id: smtpPort; Layout.preferredWidth: Theme.px(80); mode: "digits"; text: "587"; placeholder: Tr.t("Port"); label: Tr.t("Port for sending") }
                }
                TextField { id: userBox; Layout.fillWidth: true; placeholder: Tr.t("Username, when it is not the address"); label: placeholder }
            }
            InfoBanner { Layout.fillWidth: true; visible: root.problem !== "" && !Mail.adding; tone: "error"; text: root.problem }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.px(6)
                Button { kind: "primary"; text: Mail.adding ? Tr.t("Signing in…") : Tr.t("Add account"); busy: Mail.adding; enabled: root.ready && !Mail.adding; onClicked: root.add() }
                Button { flat: true; visible: !root.servers; text: Tr.t("Set the servers"); onClicked: root.servers = true }
                Item { Layout.fillWidth: true }
                Button { flat: true; text: Tr.t("Cancel"); onClicked: root.close() }
            }
        }
    }
}
