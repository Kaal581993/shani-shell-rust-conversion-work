// Emergency: who to call and what to tell them. The local emergency numbers
// (Common/EmergencyNumbers.js, by the country in Settings > Phone or the
// locale), the person's emergency contacts and medical notes. On the lock
// screen a number dials straight through this computer's SIM modem when it has
// one (an emergency call must not wait for a password); unlocked, it opens the
// dial pad, which picks the line. With no line, it says to use a phone.
import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Services
import "../../Common/EmergencyNumbers.js" as EmergencyNumbers

ColumnLayout {
    id: card
    property bool onLock: false
    signal done()
    spacing: Theme.space(3)

    readonly property string country: Settings.data.emergencyCountry || EmergencyNumbers.countryOf(Qt.locale().name)
    readonly property var numbers: EmergencyNumbers.forCountry(card.country)
    readonly property var contacts: Array.from(Settings.data.emergencyContacts || [])
    // the lock screen can only use the modem; unlocked, the dial pad has every line
    readonly property bool canCall: card.onLock ? Modem.canCall : true
    property string called: ""              // the last number pressed (the tests read it)

    function call(number) {
        card.called = number;
        Ui.emergencyCalled = number;
        if (card.onLock) {
            if (Modem.canCall) Modem.dial(number);
        } else {
            Phone.openDial(number);
            card.done();
        }
    }

    Text {
        Layout.fillWidth: true
        text: Tr.t("Emergency")
        color: Theme.red
        font.family: Theme.font
        font.pixelSize: Theme.type("title")
        font.weight: Font.Bold
        textFormat: Text.PlainText
        Accessible.role: Accessible.Heading
        Accessible.name: text
    }
    Flow {
        Layout.fillWidth: true
        spacing: Theme.space(2)
        Repeater {
            model: card.numbers
            Button {
                required property var modelData
                objectName: "emergency-" + modelData.number
                kind: "danger"
                text: modelData.number + "  ·  " + Tr.t(modelData.what)
                enabled: card.canCall
                onClicked: card.call(modelData.number)
            }
        }
    }
    Text {
        Layout.fillWidth: true
        visible: !card.canCall
        text: Tr.t("This computer cannot call from the lock screen. Call one of these numbers from a phone.")
        color: Theme.dim
        wrapMode: Text.Wrap
        font.family: Theme.font
        font.pixelSize: Theme.type("body")
        textFormat: Text.PlainText
    }

    SectionTitle { visible: card.contacts.length > 0; text: Tr.t("Emergency contacts") }
    Repeater {
        model: card.contacts
        ListRow {
            required property var modelData
            Layout.fillWidth: true
            icon: "call-start"
            title: modelData.name
            subtitle: modelData.number
            enabled: card.canCall
            onClicked: card.call(modelData.number)
        }
    }

    SectionTitle { visible: (Settings.data.medicalInfo || "") !== ""; text: Tr.t("Medical information") }
    Text {
        Layout.fillWidth: true
        visible: (Settings.data.medicalInfo || "") !== ""
        text: Settings.data.medicalInfo || ""
        color: Theme.text
        wrapMode: Text.Wrap
        font.family: Theme.font
        font.pixelSize: Theme.type("body")
        textFormat: Text.PlainText
    }
}
