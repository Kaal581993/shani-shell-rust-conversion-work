// ShaniOS greeter — Quickshell + greetd, same palette as the shell.
// Runs as the `greeter` user inside a bare niri that greetd starts
// (shani-desktop-niri: /etc/greetd/shani-niri-greeter.kdl), and talks to greetd
// through Quickshell's built-in client, which reads $GREETD_SOCK.
//
// The PAM conversation is not assumed to be one password prompt: every
// authMessage that wants an answer becomes the next prompt, so OTP or
// fingerprint-then-password stacks work without code here knowing about them.
//@ pragma IconTheme Adwaita
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Greetd
import Quickshell.Services.UPower
import QtQuick
import "Common/FilePaths.js" as FilePaths
import QtQuick.Layouts
import qs.Common

ShellRoot {
    id: root

    // the shell's own tokens (Common/ is shared with shani/), so the login
    // screen and the desktop behind it are one design
    readonly property color bg: Theme.bg
    readonly property color accent: Theme.accent
    readonly property color textColor: Theme.text
    readonly property color dimColor: Theme.dim
    readonly property color errColor: Theme.danger

    // What a successful login starts; SHANI_GREETER_SESSION overrides it
    // (space-separated) so another session can be tried without a rebuild.
    readonly property var defaultCmd: (Quickshell.env("SHANI_GREETER_SESSION") || "niri-session").split(" ")
    // Every desktop installed (/usr/share/wayland-sessions, as GDM's gear lists
    // them): the one picked last by each person is theirs next time.
    property var sessions: []           // [{ file, name, exec }]
    property string sessionFile: ""     // picked; "" = the default
    readonly property var picked: sessions.find(x => x.file === sessionFile) || null
    readonly property var sessionCmd: picked ? picked.exec.replace(/ ?%[a-zA-Z]/g, "").trim().split(/\s+/) : defaultCmd
    Process {
        running: true
        command: ["sh", "-c", 'for f in "${SHANI_SESSIONS_DIR:-/usr/share/wayland-sessions}"/*.desktop; do [ -e "$f" ] || continue; '
            + 'grep -qE "^(NoDisplay|Hidden)=true" "$f" && continue; '
            + 'printf "%s\\t%s\\t%s\\n" "$(basename "$f" .desktop)" "$(sed -n "s/^Name=//p" "$f" | head -1)" "$(sed -n "s/^Exec=//p" "$f" | head -1)"; done']
        stdout: StdioCollector {
            onStreamFinished: {
                root.sessions = text.split("\n").filter(l => l.split("\t").length === 3 && l.split("\t")[2])
                    .map(l => { const f = l.split("\t"); return { file: f[0], name: f[1] || f[0], exec: f[2] }; });
                root.recallSession();
            }
        }
    }
    // each person's last session, kept by the greeter (homes are not its to read)
    FileView {
        id: sessionMemory
        path: Quickshell.statePath("sessions.json")
        blockLoading: true
        blockWrites: true
        printErrors: false
    }
    function sessionsKept() { try { return JSON.parse(sessionMemory.text() || "{}"); } catch (e) { return {}; } }
    function recallSession() {
        const kept = sessionsKept()[(root.knownUser || "").trim() || lastUser.text().trim()] || "";
        // the default desktop's own entry when nothing was kept
        const mine = root.sessions.find(x => x.exec.split(/\s+/)[0] === root.defaultCmd[0]);
        root.sessionFile = root.sessions.some(x => x.file === kept) ? kept : (mine ? mine.file : "");
    }
    // the login banner an administrator sets (GDM's banner message): plain text
    FileView {
        id: bannerFile
        path: Quickshell.env("SHANI_LOGIN_BANNER") || "/etc/shani/login-banner"
        blockLoading: true
        printErrors: false
    }
    readonly property string banner: (bannerFile.text() || "").trim()
    // An administrator can hide who has an account here (GDM's disable-user-list):
    // the file /etc/shani/login-hide-users being there is enough. Then no list of
    // people, no last name filled in - everyone types their account name.
    property bool hideUsers: Quickshell.env("SHANI_GREETER_HIDE_USERS") === "1"
    FileView {
        path: Quickshell.env("SHANI_GREETER_HIDE_USERS_FILE") || "/etc/shani/login-hide-users"
        blockLoading: true
        printErrors: false
        onLoaded: root.hideUsers = true
    }
    readonly property string wallpaper: Quickshell.env("SHANI_GREETER_WALLPAPER")
        || "/usr/share/backgrounds/shani/shani-dark.jpg"

    property string prompt: Tr.n("Password")
    property bool echo: false
    property string info: ""
    property string error: ""
    // The answer typed before greetd asked for it: the first prompt arrives
    // after createSession(), but the user types the password up front.
    property string pending: ""
    // an answer is waiting - an empty one too (the guest has no password)
    property bool pendingSet: false
    readonly property bool busy: Greetd.state !== GreetdState.Inactive

    // ---- typing without a keyboard, and typing the right thing ----------------------
    // the screen keyboard: open by itself on a computer with a touchscreen (a tablet
    // at the sign-in screen has no other way in), a tap away everywhere else
    property bool kb: Quickshell.env("SHANI_GREETER_KEYBOARD") === "1"
    Process {
        // a touchscreen, or no keyboard at all (or only buttons and virtual ones):
        // bridge/input-kinds.py, from udev's database
        running: Quickshell.env("SHANI_GREETER_KEYBOARD") === ""
        command: ["python3", Quickshell.env("SHANI_INPUT_KINDS_TOOL") || "/usr/lib/shani-shell/input-kinds.py"]
        stdout: StdioCollector {
            onStreamFinished: { try { const k = JSON.parse(text); if (!k.keyboard || k.touchscreen) root.kb = true; } catch (e) {} }
        }
    }
    property bool showPass: false
    // Caps Lock on while a password is typed: said, since nothing else shows it here
    property bool caps: false
    Process {
        id: capsProbe
        command: ["sh", "-c", "cat /sys/class/leds/*::capslock/brightness 2>/dev/null | grep -qv '^0$'"]
        onExited: code => root.caps = code === 0
    }

    // Fingerprint (fprintd): greetd runs one PAM conversation at a time, and
    // fprintd blocks it until a finger or its timeout, so it can't wait beside
    // the password field the way GDM's second conversation does. It is asked for
    // instead - Enter on an empty password, or "Use fingerprint" - by leaving a
    // flag that /etc/pam.d/shani-greetd's first line looks for (pam_exec): the
    // greeter can only choose the fingerprint path, never skip the check.
    property bool fingerprint: Quickshell.env("SHANI_GREETER_FINGERPRINT") === "1"
    // the guest account (Settings > Users > Guest): it has no password, so its
    // empty answer is the password, not "use fingerprint"
    property string guest: ""
    Process {
        running: true
        command: ["sh", "-c", 'head -n1 "${SHANI_GUEST_MARKER:-/etc/shani/guest}" 2>/dev/null']
        stdout: StdioCollector { onStreamFinished: root.guest = text.trim() }
    }
    readonly property string runDir: Quickshell.env("SHANI_GREETER_RUN") || "/run/shani-greeter"
    Process {
        running: Quickshell.env("SHANI_GREETER_FINGERPRINT") === ""
        command: ["sh", "-c", "test -e /usr/lib/security/pam_fprintd.so && command -v fprintd-verify >/dev/null"]
        onExited: code => root.fingerprint = code === 0
    }
    // Face (linux-hello, Windows Hello's way, IR camera): quick enough - a few
    // seconds, then the password - to go first in the one conversation, so the
    // session starts as soon as the user is known and a look is all it takes.
    // Its PAM module skips straight to the password when its daemon is not up.
    property bool face: Quickshell.env("SHANI_GREETER_FACE") === "1"
    Process {
        running: Quickshell.env("SHANI_GREETER_FACE") === ""
        command: ["sh", "-c", "test -e /usr/lib/security/pam_linux_hello.so && test -S /run/linux-hello.sock"]
        onExited: code => { root.face = code === 0; root.lookForFace(); }
    }
    property string knownUser: Quickshell.env("SHANI_GREETER_USER") || (root.hideUsers ? "" : lastUser.text().trim())
    // The password first after a restart: only it unlocks GNOME Keyring, so with
    // no session of this account open yet (logind's /run/user/<uid>) the face
    // and the fingerprint are not offered - /etc/pam.d/shani-greetd's
    // greeter-signed-in jumps over them anyway; this keeps the screen honest.
    readonly property string sessionsDir: Quickshell.env("SHANI_GREETER_SESSIONS") || "/run/user"
    property bool firstSignIn: true
    property string probedUser: ""
    // the account in the name field: whether it is signed in already, and its own session
    onKnownUserChanged: { probeSession(); recallSession(); }
    function probeSession() {
        if (knownUser.trim() === "") return;
        probedUser = knownUser.trim();
        sessionProbe.running = false;
        sessionProbe.running = true;
    }
    Process {
        id: sessionProbe
        command: ["sh", "-c", 'u=$(id -u -- "$1" 2>/dev/null) && test -d "$2/$u"', "sh", root.probedUser, root.sessionsDir]
        onExited: code => {
            root.firstSignIn = code !== 0;
            if (root.firstSignIn && root.info === "" && root.probedUser !== root.guest)   // the guest has no password
                root.info = Tr.n("Type your password - the first time after a restart, so your saved passwords unlock too");
            else if (!root.firstSignIn && root.info.startsWith("Type your password - the first"))
                root.info = "";
            root.lookForFace();
        }
    }
    Component.onCompleted: probeSession()   // then the face, when it may be used
    property bool faceTried: false         // once per user picked: not again after it fell to the password
    function lookForFace() {
        if (face && !firstSignIn && !faceTried && !busy && knownUser.trim() !== "") {
            faceTried = true;
            info = Tr.n("Looking for your face…");
            root.pamSaid = "";
            root.collectSaid = false;
            Greetd.createSession(knownUser.trim());
        }
    }
    // a prompt is waiting for an answer: before one is, what is typed is kept
    property bool asked: false
    property string fingerUser: ""
    Process {
        id: askFinger
        command: ["sh", "-c", 'touch "$1/fingerprint"', "sh", root.runDir]
        onExited: code => {
            if (code !== 0) {
                root.reset(Tr.n("Fingerprint sign-in is not available here"));
                return;
            }
            root.info = Tr.n("Touch the fingerprint reader");
            root.pamSaid = "";
            root.collectSaid = false;
            Greetd.createSession(root.fingerUser);
        }
    }
    function useFingerprint(user) {
        if (!fingerprint || firstSignIn || busy || user.trim() === "")
            return;
        error = "";
        pending = "";
        pendingSet = false;
        fingerUser = user.trim();
        askFinger.running = true;
    }

    function submit(user, answer) {
        error = "";
        if (Greetd.state === GreetdState.Inactive) {
            if (user.trim() === "")
                return;
            if (answer === "" && fingerprint && !firstSignIn && user.trim() !== guest) {
                useFingerprint(user);
                return;
            }
            pending = answer;
            pendingSet = answer !== "" || user.trim() === guest;
            root.pamSaid = "";
            root.collectSaid = true;
            Greetd.createSession(user.trim());
        } else if (Greetd.state === GreetdState.Authenticating) {
            if (asked) {
                asked = false;
                Greetd.respond(answer);
            } else {
                pending = answer;          // still looking for a face: the password waits its turn
                pendingSet = answer !== "" || user.trim() === guest;
            }
        }
    }

    property string pamSaid: ""
    property bool collectSaid: false
    function reset(message) {
        asked = false;
        error = message;
        info = "";
        prompt = Tr.n("Password");
        echo = false;
        pending = "";
        pendingSet = false;
    }

    Connections {
        target: Greetd

        function onAuthMessage(message, isError, responseRequired, echoResponse) {
            if (!responseRequired) {
                if (isError)
                    root.error = message;
                else
                    root.info = message;
                // a password attempt's own words (faillock sends "The account
                // is locked due to 3 failed logins." and "(9 minutes left to
                // unlock)" as info), kept for the failure; a face or finger
                // attempt's prompts ("touch the reader") are not reasons
                if (root.collectSaid)
                    root.pamSaid = root.pamSaid === "" ? message : root.pamSaid + " " + message;
                return;
            }
            root.info = "";
            if (root.pendingSet && !echoResponse) {
                const answer = root.pending;
                root.pending = "";
                root.pendingSet = false;
                Greetd.respond(answer);
                return;
            }
            root.prompt = message.replace(/:\s*$/, "");
            root.echo = echoResponse;
            root.asked = true;
        }

        // PAM's own words for this attempt first ("the account is locked ...
        // minutes left to unlock"): greetd's generic failure used to replace
        // them, so a locked-out person saw only "Login failed" and kept trying
        function onAuthFailure(message) {
            const said = root.pamSaid;
            root.pamSaid = "";
            root.reset(said || message || Tr.n("Login failed"));
        }

        function onError(message) {
            Greetd.cancelSession();
            root.reset(message);
        }

        function onReadyToLaunch() {
            root.info = Tr.n("Starting session…");
            lastUser.setText(Greetd.user);
            if (root.sessionFile !== "") {
                const kept = root.sessionsKept(); kept[Greetd.user] = root.sessionFile;
                sessionMemory.setText(JSON.stringify(kept));
            }
            // quit=true: Quickshell exits once greetd accepts the session, and
            // the greeter niri's spawn line then ends the compositor.
            Greetd.launch(root.sessionCmd, [], true);
        }
    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: win
            required property var modelData
            readonly property bool primary: modelData === Quickshell.screens[0]

            screen: modelData
            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }
            exclusionMode: ExclusionMode.Ignore
            color: root.bg
            WlrLayershell.namespace: "shani-greeter"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: primary ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

            // Super+Alt+S, the screen reader - the shortcut GNOME and Plasma use
            // too: someone who cannot see the screen cannot find its button
            Shortcut {
                sequences: ["Meta+Alt+S"]
                context: Qt.WindowShortcut
                onActivated: root.screenReader = !root.screenReader
            }

            Image {
                anchors.fill: parent
                source: root.wallpaper === "" ? "" : FilePaths.fileUrl(root.wallpaper)
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
            }

            Rectangle {
                anchors.fill: parent
                color: Theme.alpha(Theme.bg, 0.45)
            }

            // the screen keyboard: into whichever field has focus
            ScreenKeyboard {
                visible: root.kb && win.primary
                z: 10
                anchors.bottom: parent.bottom
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottomMargin: 72
                width: Math.min(900, parent.width - 40)
                target: userField.input.activeFocus ? userField.input : passField.input
                onEntered: (userField.input.activeFocus ? userField : passField).accepted()
                onHideRequested: root.kb = false
            }

            // the battery, on a machine that has one (GDM's top bar shows it)
            Row {
                visible: win.primary && UPower.displayDevice && UPower.displayDevice.isLaptopBattery
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.margins: 20
                spacing: 6
                readonly property var dev: UPower.displayDevice
                Accessible.role: Accessible.StaticText
                Accessible.name: Tr.t("Battery %1%", Math.round((dev ? dev.percentage : 0) * 100))
                Icon {
                    name: !parent.dev ? "battery" : parent.dev.state === UPowerDeviceState.Charging ? "battery-good-charging"
                        : parent.dev.percentage < 0.15 ? "battery-caution" : parent.dev.percentage < 0.5 ? "battery-low" : "battery-good"
                    size: 20; color: root.textColor; anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    text: Math.round((parent.dev ? parent.dev.percentage : 0) * 100) + "%"
                    color: root.textColor; font.family: Theme.font; font.pixelSize: 14 * Theme.fontScale
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                }
            }
            // accessibility, before anything is typed
            Row {
                visible: win.primary
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.margins: 20
                spacing: 6
                Icon { name: "preferences-desktop-accessibility"; size: 20; color: Theme.text; anchors.verticalCenter: parent.verticalCenter }
                Choice { text: Tr.t("Larger text"); selected: Settings.data.largeText; onClicked: Settings.data.largeText = !Settings.data.largeText }
                Choice { text: Tr.t("High contrast"); selected: Settings.data.highContrast; onClicked: Settings.data.highContrast = !Settings.data.highContrast }
                Choice { text: Tr.t("Screen reader"); selected: root.screenReader; onClicked: root.screenReader = !root.screenReader }
            }
            // the machine itself: sleep, restart, power off (logind; an active local session may)
            Row {
                visible: win.primary
                anchors.bottom: parent.bottom
                anchors.right: parent.right
                anchors.margins: 20
                spacing: 8
                // which desktop starts, when there is more than one
                Repeater {
                    model: root.sessions.length > 1 ? root.sessions : []
                    Choice {
                        required property var modelData
                        text: modelData.name
                        selected: root.sessionFile === modelData.file
                        Accessible.name: Tr.t("Start %1 after signing in", modelData.name)
                        onClicked: root.sessionFile = modelData.file
                    }
                }
                Choice {
                    visible: root.layout !== ""
                    text: root.layout
                    Accessible.name: Tr.t("Keyboard layout %1, click for the next", root.layout)
                    onClicked: { Quickshell.execDetached(["niri", "msg", "action", "switch-layout", "next"]); layoutDelay.restart(); }
                }
                IconButton { icon: "input-keyboard"; on: root.kb; Accessible.name: root.kb ? Tr.t("Hide the screen keyboard") : Tr.t("Screen keyboard"); onClicked: root.kb = !root.kb }
                IconButton { icon: "weather-clear-night"; Accessible.name: Tr.t("Sleep"); onClicked: Quickshell.execDetached(["systemctl", "suspend"]) }
                // restart and power off: a second tap, so a brushed button turns nothing off
                Repeater {
                    model: [{ icon: "system-reboot", name: Tr.n("Restart"), cmd: "reboot" }, { icon: "system-shutdown", name: Tr.n("Power off"), cmd: "poweroff" }]
                    Row {
                        id: powerKey
                        required property var modelData
                        property bool armed: false
                        spacing: 4
                        Timer { running: powerKey.armed; interval: 4000; onTriggered: powerKey.armed = false }
                        Text {
                            visible: powerKey.armed
                            anchors.verticalCenter: parent.verticalCenter
                            text: Tr.t("%1?", Tr.t(powerKey.modelData.name))
                            color: Theme.danger
                            font.family: Theme.font
                            font.pixelSize: 13 * Theme.fontScale
                            textFormat: Text.PlainText
                        }
                        IconButton {
                            icon: powerKey.modelData.icon
                            on: powerKey.armed
                            Accessible.name: powerKey.armed ? Tr.t("%1, press again to confirm", Tr.t(powerKey.modelData.name)) : Tr.t(powerKey.modelData.name)
                            onClicked: powerKey.armed ? Quickshell.execDetached(["systemctl", powerKey.modelData.cmd]) : (powerKey.armed = true)
                        }
                    }
                }
            }
            Timer { id: layoutDelay; interval: 300; onTriggered: root.readLayout() }

            ColumnLayout {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top
                anchors.topMargin: parent.height * 0.16
                spacing: 2

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: Qt.formatTime(clock.date, root.clockLocale, Locale.ShortFormat)
                    font.features: { "tnum": 1 }
                    color: root.textColor
                    font.family: Theme.font
                    font.pixelSize: 84 * Theme.fontScale
                    font.weight: Font.Light
                    textFormat: Text.PlainText
                }
                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: Qt.formatDate(clock.date, root.clockLocale, Locale.LongFormat)
                    color: root.dimColor
                    font.family: Theme.font
                    font.pixelSize: 18 * Theme.fontScale
                    textFormat: Text.PlainText
                }
                Rectangle {
                    visible: root.banner !== ""
                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: 14
                    Layout.preferredWidth: Math.min(bannerText.implicitWidth + 32, 640)
                    implicitHeight: bannerText.implicitHeight + 20
                    radius: 12
                    color: Theme.surface1
                    border.color: Theme.stroke
                    Text {
                        id: bannerText
                        anchors.fill: parent; anchors.margins: 10; anchors.leftMargin: 16; anchors.rightMargin: 16
                        text: root.banner
                        wrapMode: Text.Wrap
                        horizontalAlignment: Text.AlignHCenter
                        color: root.textColor
                        font.family: Theme.font
                        font.pixelSize: 14 * Theme.fontScale
                        Accessible.role: Accessible.StaticText
                        Accessible.name: text
                        textFormat: Text.PlainText
                    }
                }
            }

            // the glass material is the design language: blur the wallpaper
            // behind the card so it reads as a floating layer, not a hole
            BackgroundEffect.blurRegion: Theme.blurred && card.visible ? cardRegion : null
            Region { id: cardRegion; item: card; radius: 22 }

            Rectangle {
                id: card
                visible: win.primary
                anchors.centerIn: parent
                // when the screen keyboard is up, the card sits above it rather
                // than behind it — the form is centred in the space left over
                anchors.verticalCenterOffset: root.kb && win.primary ? -parent.height * 0.22 : parent.height * 0.08
                width: 380
                height: form.implicitHeight + 48
                radius: 22
                color: Theme.glassStrong
                border.color: Theme.alpha(Theme.text, 0.08)

                ColumnLayout {
                    id: form
                    anchors.fill: parent
                    anchors.margins: 24
                    spacing: 12

                    Avatar {
                        Layout.alignment: Qt.AlignHCenter
                        size: 64
                        user: userField.text.trim()
                        home: ""            // the greeter cannot read homes; AccountsService it can
                        visible: userField.text.trim() !== ""
                    }
                    // one click picks who signs in: their picture (AccountsService) and name
                    Flow {
                        Layout.fillWidth: true
                        visible: root.users.length > 1
                        spacing: 8
                        Repeater {
                            model: root.users
                            Rectangle {
                                id: who
                                required property var modelData
                                readonly property bool chosen: userField.text.trim() === modelData.name
                                width: 76
                                height: 84
                                radius: 12
                                color: chosen ? Theme.accentSoft : (pick.containsMouse ? Theme.hover : "transparent")
                                border.color: chosen ? Theme.accent : "transparent"
                                Accessible.role: Accessible.Button
                                Accessible.onPressAction: { root.otherUser = false; userField.text = who.modelData.name; pending = ""; pendingSet = false; passField.input.clear(); passField.input.forceActiveFocus(); root.faceTried = false; root.lookForFace(); }
                                Accessible.name: Tr.t("Sign in as %1", modelData.fullname || modelData.name)
                                Column {
                                    anchors.centerIn: parent
                                    spacing: 4
                                    Avatar { anchors.horizontalCenter: parent.horizontalCenter; size: 44; user: who.modelData.name; home: "" }
                                    Text {
                                        width: 70
                                        horizontalAlignment: Text.AlignHCenter
                                        text: (who.modelData.fullname || who.modelData.name).split(" ")[0]
                                        color: Theme.text
                                        elide: Text.ElideRight
                                        font.family: Theme.font
                                        font.pixelSize: 11 * Theme.fontScale
                                        textFormat: Text.PlainText
                                    }
                                }
                                MouseArea {
                                    id: pick
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: { root.otherUser = false; userField.text = who.modelData.name; pending = ""; pendingSet = false; passField.input.clear(); passField.input.forceActiveFocus(); root.faceTried = false; root.lookForFace(); }
                                }
                                KeyFocus { onActivated: { root.otherUser = false; userField.text = who.modelData.name; pending = ""; pendingSet = false; passField.input.clear(); passField.input.forceActiveFocus(); root.faceTried = false; root.lookForFace(); } }
                            }
                        }
                    }
                    // who is signing in, by name - the field only for someone not listed
                    readonly property bool picked: !root.otherUser && root.users.some(u => u.name === userField.text.trim())
                    onPickedChanged: if (picked && win.primary) passField.input.forceActiveFocus()
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        visible: form.picked
                        text: root.fullnameOf(userField.text.trim())
                        color: root.textColor
                        font.family: Theme.font
                        font.pixelSize: 18 * Theme.fontScale
                        font.weight: Font.DemiBold
                        textFormat: Text.PlainText
                    }

                    Field {
                        id: userField
                        Layout.fillWidth: true
                        visible: !form.picked
                        placeholder: Tr.t("User name")
                        enabled: !root.busy
                        text: Quickshell.env("SHANI_GREETER_USER") || (root.hideUsers ? "" : lastUser.text().trim() || (root.users.length === 1 ? root.users[0].name : ""))
                        onTextChanged: if (win.primary) root.knownUser = text
                        onAccepted: { passField.input.forceActiveFocus(); root.faceTried = false; root.lookForFace(); }
                    }

                    Text {
                        Layout.fillWidth: true
                        visible: root.asked && root.prompt !== "" && root.prompt !== "Password"
                        text: Tr.t("Enter the code from your authenticator, or the one sent to you.")
                        color: root.dimColor
                        wrapMode: Text.Wrap
                        font.family: Theme.font
                        font.pixelSize: 12 * Theme.fontScale
                        textFormat: Text.PlainText
                    }

                    Field {
                        id: passField
                        Layout.fillWidth: true
                        placeholder: Tr.t(root.prompt)          // PAM's own prompts too, when the catalog has them
                        secret: !root.echo && !root.showPass
                        input.onTextChanged: capsProbe.running = true
                        enabled: Greetd.state !== GreetdState.ReadyToLaunch
                        onAccepted: {
                            root.submit(userField.text, text);
                            text = "";
                        }
                    }

                    // feedback belongs beside the field that caused it, not at
                    // the bottom of the card where it reads as an afterthought
                    Text {
                        Layout.fillWidth: true
                        visible: text !== ""
                        text: Tr.t(root.error !== "" ? root.error : root.info)
                        color: root.error !== "" ? root.errColor : root.dimColor
                        wrapMode: Text.Wrap
                        font.family: Theme.font
                        font.pixelSize: 13 * Theme.fontScale
                        font.weight: root.error !== "" ? Font.DemiBold : Font.Normal
                        textFormat: Text.PlainText
                    }
                    // an error on its own is a dead end: say what to do next,
                    // the way GDM and the loginwindow do after a wrong password
                    Text {
                        Layout.fillWidth: true
                        visible: root.error !== "" && !root.asked
                        text: Tr.t("Check what you typed and try again.")
                        color: root.dimColor
                        wrapMode: Text.Wrap
                        font.family: Theme.font
                        font.pixelSize: 12 * Theme.fontScale
                        textFormat: Text.PlainText
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        Text {
                            Layout.fillWidth: true
                            visible: root.caps
                            text: Tr.t("Caps Lock is on")
                            color: Theme.amber
                            font.family: Theme.font
                            font.pixelSize: 12 * Theme.fontScale
                            textFormat: Text.PlainText
                        }
                        Item { Layout.fillWidth: true; visible: !root.caps }
                        Choice {
                            visible: form.picked && !root.busy && !root.asked
                            text: Tr.t("Someone else")
                            onClicked: { root.otherUser = true; userField.text = ""; userField.input.forceActiveFocus(); }
                        }
                        // without the code there must still be a way out of
                        // a prompt that named an account not in the list
                        Choice {
                            visible: root.asked
                            text: Tr.t("Cancel — use another account")
                            onClicked: { Greetd.cancelSession(); root.reset(""); }
                        }
                        Choice {
                            visible: !root.echo
                            text: root.showPass ? Tr.t("Hide password") : Tr.t("Show password")
                            selected: root.showPass
                            onClicked: root.showPass = !root.showPass
                        }
                    }

                    Button {
                        Layout.alignment: Qt.AlignHCenter
                        kind: "primary"
                        visible: Greetd.state !== GreetdState.ReadyToLaunch
                        enabled: root.asked || userField.text !== ""
                        text: Tr.t("Sign in")
                        onClicked: { root.submit(userField.text, passField.text); passField.text = ""; }
                    }

                    Button {
                        Layout.alignment: Qt.AlignHCenter
                        visible: root.fingerprint && !root.firstSignIn && !root.busy
                        text: Tr.t("Use fingerprint")
                        onClicked: root.useFingerprint(userField.text)
                    }

                }

                Component.onCompleted: (userField.text === "" ? userField : passField).input.forceActiveFocus()
            }
        }
    }

    // everyone who can sign in here (UID 1000–59999 with a login shell), with a picture
    property var users: []                // [{ name, fullname }]
    onHideUsersChanged: if (hideUsers) users = []
    // the person picked, not typed: one account is chosen already; several are a
    // click each; "Someone else" opens the name field for an account not listed
    property bool otherUser: false
    function fullnameOf(n) { const u = users.find(x => x.name === n); return u ? (u.fullname || u.name) : n; }
    Process {
        running: !root.hideUsers
        command: ["sh", "-c", 'getent passwd | awk -F: "\\$3 >= 1000 && \\$3 < 60000 && \\$7 !~ /(nologin|false)\\$/ {print \\$1 \\":\\" \\$5}"']
        stdout: StdioCollector {
            onStreamFinished: if (!root.hideUsers) root.users = text.trim().split("\n").filter(x => x).map(x => {
                const i = x.indexOf(":");
                return { name: x.slice(0, i), fullname: x.slice(i + 1).split(",")[0] };
            })
        }
    }
    // the keyboard layout a password will be typed in (the greeter niri's, from localed)
    property string layout: ""
    function readLayout() { layoutProc.running = true; }
    Process {
        id: layoutProc
        running: true
        command: ["sh", "-c", 'niri msg -j keyboard-layouts 2>/dev/null']
        stdout: StdioCollector {
            onStreamFinished: { try { const k = JSON.parse(text); root.layout = k.names.length > 1 ? k.names[k.current_idx] : ""; } catch (e) {} }
        }
    }
    property bool screenReader: false
    Process { running: root.screenReader; command: ["orca", "--replace"] }

    // the last user who logged in here, so the next login is one field
    FileView {
        id: lastUser
        path: Quickshell.statePath("last-user")
        blockLoading: true
        blockWrites: true       // written just before launch(quit=true) exits the greeter
        printErrors: false
    }

    // first-boot setup writes LANG through localectl (=/etc/locale.conf); the
    // greeter runs before any user config exists, so read that file directly and
    // fall back to the process environment. The clock is the first thing a new
    // user sees, so it must speak their language.
    property string systemLocale: Quickshell.env("LC_ALL") || Quickshell.env("LANG") || ""
    FileView {
        path: Quickshell.env("SHANI_GREETER_LOCALE_CONF") || "/etc/locale.conf"
        printErrors: false
        onLoaded: { const m = /^LANG=(\S+)/m.exec(text()); if (m) root.systemLocale = m[1]; }
    }
    readonly property var clockLocale: root.systemLocale
        ? Qt.locale(root.systemLocale.split(".")[0]) : Qt.locale()

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    component Field: Rectangle {
        id: field
        property alias text: input.text
        property alias input: input
        property string placeholder: ""
        property bool secret: false
        signal accepted()

        implicitHeight: 42
        radius: 12
        color: Theme.alpha(Theme.text, 0.06)
        border.color: input.activeFocus ? root.accent : Theme.alpha(Theme.text, 0.10)
        opacity: enabled ? 1 : 0.5

        TextInput {
            id: input
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: 14
            verticalAlignment: TextInput.AlignVCenter
            color: root.textColor
            selectionColor: root.accent
            font.family: Theme.font
            font.pixelSize: 15 * Theme.fontScale
            echoMode: field.secret ? TextInput.Password : TextInput.Normal
            enabled: field.enabled
            clip: true
            onAccepted: field.accepted()

            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: input.text === ""
                text: field.placeholder
                color: root.dimColor
                font: input.font
                textFormat: Text.PlainText
            }
        }
    }
}
