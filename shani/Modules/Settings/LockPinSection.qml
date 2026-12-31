// Settings > Privacy > Lock screen: a PIN beside the password (Services/LockPin).
// Setting one asks for the password first: somebody at an unlocked computer must
// not be able to leave themselves a way back in.
import Quickshell
import Quickshell.Services.Pam
import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Services

ColumnLayout {
    id: root
    property bool editing: false
    property string note: ""
    property bool busy: false
    spacing: Theme.px(8)
    function close() { editing = false; note = ""; password.text = ""; pin.text = ""; again.text = ""; }
    function save() {
        if (busy) return;
        note = "";
        if (pin.text !== again.text) { note = Tr.t("The two PINs are not the same"); return; }
        busy = true;
        pam.secret = password.text;
        if (!pam.start()) { busy = false; note = Tr.t("Could not start authentication"); }
    }
    PamContext {
        id: pam
        property string secret: ""
        config: "shani-lock"
        configDirectory: Quickshell.env("SHANI_PAM_DIR") || "/etc/pam.d"
        user: Quickshell.env("USER") || ""
        onPamMessage: if (responseRequired) { respond(secret); secret = ""; }
        onError: { root.busy = false; root.note = Tr.t("Authentication error"); }
        onCompleted: result => {
            secret = "";
            if (result !== PamResult.Success) { root.busy = false; root.note = Tr.t("Wrong password"); return; }
            const asked = LockPin.save(pin.text, a => {
                root.busy = false;
                if (a && !a.error) root.close();
                else root.note = !a ? Tr.t("The PIN could not be saved")
                    : a.error === "easy" ? Tr.t("That one is too easy to guess") : Tr.t("Use 4 to 12 digits");
            });
            if (!asked) root.busy = false;
        }
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.px(8)
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2
            Text { Layout.fillWidth: true; text: Tr.t("Unlock with a PIN"); color: Theme.text; elide: Text.ElideRight; font.family: Theme.font; font.pixelSize: Theme.type("body"); textFormat: Text.PlainText }
            Text {
                Layout.fillWidth: true
                text: LockPin.isSet ? Tr.t("On. It opens this screen only; five wrong tries ask for the password") : Tr.t("Quicker than the password, for this screen only")
                color: Theme.dim; wrapMode: Text.Wrap
                font.family: Theme.font; font.pixelSize: Theme.type("small"); textFormat: Text.PlainText
            }
        }
        Button { visible: !root.editing; text: LockPin.isSet ? Tr.t("Change the PIN") : Tr.t("Set a PIN"); onClicked: root.editing = true }
        Button { visible: !root.editing && LockPin.isSet; text: Tr.t("Remove the PIN"); onClicked: LockPin.clear() }
    }
    ColumnLayout {
        Layout.fillWidth: true
        visible: root.editing
        spacing: Theme.px(8)
        TextField { id: password; Layout.fillWidth: true; secret: true; placeholder: Tr.t("Your password"); onVisibleChanged: if (visible) input.forceActiveFocus(); onAccepted: pin.input.forceActiveFocus() }
        TextField { id: pin; Layout.fillWidth: true; secret: true; mode: "digits"; placeholder: Tr.t("New PIN, 4 to 12 digits"); onAccepted: again.input.forceActiveFocus() }
        TextField { id: again; Layout.fillWidth: true; secret: true; mode: "digits"; placeholder: Tr.t("The PIN again"); onAccepted: root.save() }
        Text { Layout.fillWidth: true; visible: text !== ""; text: root.note; color: Theme.danger; wrapMode: Text.Wrap; font.family: Theme.font; font.pixelSize: Theme.type("body"); textFormat: Text.PlainText }
        Flow {
            Layout.fillWidth: true
            spacing: Theme.px(8)
            Button { kind: "primary"; busy: root.busy; enabled: password.text !== "" && pin.text !== "" && !root.busy; text: Tr.t("Save the PIN"); onClicked: root.save() }
            Button { text: Tr.t("Cancel"); onClicked: root.close() }
        }
    }
}
