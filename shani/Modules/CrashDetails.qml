// What happened to an app that crashed: its name, version, the signal and
// systemd-coredump's stack trace (bridge/crash-report.py), with the next steps -
// copy the report, report it where the app asks (its metainfo's bug tracker),
// or open it again. Nothing is sent anywhere unless the person does it.
import Quickshell
import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Services

AppWindow {
    id: win
    // a crash is a journal entry: the window wears the Logs app's name and icon
    appName: "Logs"
    doc: Tr.t("Crash details")
    visible: Ui.crashDetails
    onGone: Ui.crashDetails = false
    implicitWidth: Theme.px(720)
    implicitHeight: Theme.px(560)

    readonly property var c: Crashes.shown
    readonly property var r: Crashes.report

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Theme.edge(Theme.space(4))
        spacing: Theme.space(3)

        Text {
            Layout.fillWidth: true
            text: win.c ? Tr.t("%1 stopped unexpectedly").arg(win.c.app) : ""
            color: Theme.text
            font.family: Theme.font
            font.pixelSize: Theme.type("title")
            font.weight: Font.DemiBold
            wrapMode: Text.Wrap
            Accessible.role: Accessible.Heading
            textFormat: Text.PlainText
        }
        Text {
            Layout.fillWidth: true
            visible: !!win.r && !win.r.error
            text: win.r ? [win.r.package ? Tr.t("Version: %1").arg((win.r.package + " " + win.r.version).trim()) : "",
                           win.r.signal ? Tr.t("Stopped by: %1").arg(win.r.signal) : ""].filter(s => s).join("  ·  ") : ""
            color: Theme.dim
            font.family: Theme.font
            font.pixelSize: Theme.type("body")
            wrapMode: Text.Wrap
            textFormat: Text.PlainText
        }
        BusyNote {
            visible: !win.r
            note: Tr.t("Reading what happened…")
        }
        // the report itself, selectable
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: !!win.r
            radius: Theme.radius
            color: Theme.card
            border.color: Theme.cardBorder
            Flickable {
                id: view
                anchors.fill: parent
                anchors.margins: Theme.space(2)
                clip: true
                contentWidth: width
                contentHeight: report.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                TextEdit {
                    id: report
                    objectName: "crash-report"
                    width: view.width
                    readOnly: true
                    selectByMouse: true
                    text: win.r ? (win.r.error ? win.r.error : win.r.report) : ""
                    color: Theme.text
                    font.family: "monospace"
                    font.pixelSize: Theme.type("small")
                    wrapMode: TextEdit.Wrap
                    textFormat: TextEdit.PlainText
                    Accessible.name: Tr.t("Crash report")
                }
            }
        }
        Text {
            Layout.fillWidth: true
            text: Tr.t("Nothing is sent automatically.")
            color: Theme.dim
            font.family: Theme.font
            font.pixelSize: Theme.type("small")
            textFormat: Text.PlainText
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.space(2)
            Button {
                id: copyBtn
                property bool copied: false
                text: copied ? Tr.t("Copied") : Tr.t("Copy report")
                enabled: !!win.r && !win.r.error
                onClicked: { Quickshell.clipboardText = win.r.report; copied = true; }
                Connections { target: win; function onRChanged() { copyBtn.copied = false; } }
            }
            Button {
                text: Tr.t("Report issue")
                visible: !!win.r && !!win.r.bugtracker
                onClicked: Qt.openUrlExternally(win.r.bugtracker)
            }
            Item { Layout.fillWidth: true }
            Button {
                text: Tr.t("Reopen")
                visible: !!win.c && !!win.c.desktopId
                onClicked: { Crashes.reopen(win.c); Ui.crashDetails = false; }
            }
        }
    }
}
