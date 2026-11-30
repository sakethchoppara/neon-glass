/*
    Neon Glass login screen (SDDM): the lock screen's look before anyone has logged in.
    At rest: the lock wallpaper (a video, with its still as a fallback), a big clock, the date and a hint.
    Any key or a click: the wallpaper blurs, the clock lifts and the login shows. The password is checked by
    PAM; Enter with an empty password goes to the fingerprint reader (touch it within 15 s).
    SDDM cannot read the home folder, so install.sh copies the wallpaper, the fonts and the colours here.
*/
import QtQuick
import QtMultimedia
import Qt5Compat.GraphicalEffects

Item {
    id: ui
    width: 1920; height: 1080

    readonly property color accent: config.accent || "#c8ff2e"
    readonly property color glass: config.glass || "#9e0e0e0e"
    readonly property color ink: Qt.rgba(1, 1, 1, 0.96)
    readonly property color ink2: Qt.rgba(1, 1, 1, 0.6)
    readonly property color danger: "#ff5a5a"
    readonly property string face: "Pixelify Sans"
    readonly property real u: height / 960

    FontLoader { source: "fonts/PixelifySans-Regular.ttf" }
    FontLoader { source: "fonts/PixelifySans-Medium.ttf" }
    FontLoader { source: "fonts/PixelifySans-SemiBold.ttf" }
    FontLoader { source: "fonts/PixelifySans-Bold.ttf" }

    property bool auth: false
    property bool busy: false
    property bool done: false
    property string message: ""
    property int session: sessionModel.lastIndex >= 0 ? sessionModel.lastIndex : 0
    // the last user, else the first one SDDM lists
    Repeater { id: users; model: userModel; Item { required property string name } }
    readonly property string user: userModel.lastUser || (users.count && users.itemAt(0) ? users.itemAt(0).name : "")

    function showLogin() { fadeTimer.restart(); auth = true; pw.forceActiveFocus(); }
    function hideLogin() { auth = false; pw.text = ""; message = ""; }
    function submit() {
        if (busy) return;
        busy = true;
        message = pw.text.length === 0 ? "Touch the fingerprint sensor" : "";
        sddm.login(user, pw.text, session);
    }

    Connections {
        target: sddm
        function onLoginFailed() { ui.busy = false; ui.message = "Wrong password"; pw.text = ""; shake.restart(); pw.forceActiveFocus(); }
        function onLoginSucceeded() { ui.done = true; }
    }
    Timer { id: fadeTimer; interval: 12000; onTriggered: if (pw.text.length === 0 && !ui.busy) ui.hideLogin() }

    MouseArea { anchors.fill: parent; onPressed: ui.showLogin() }

    // ---------- the wallpaper: sharp at rest, blurred while the login shows ----------
    Item {
        id: scene
        anchors.fill: parent
        Rectangle { anchors.fill: parent; color: "#0a0a0a" }
        Image { anchors.fill: parent; source: config.background || ""; fillMode: Image.PreserveAspectCrop; asynchronous: true }
        Video {
            id: video
            anchors.fill: parent
            source: config.video || ""
            muted: true; loops: MediaPlayer.Infinite
            fillMode: VideoOutput.PreserveAspectCrop
            visible: playbackState === MediaPlayer.PlayingState
            Component.onCompleted: if (source != "") play()
        }
    }
    Item {
        anchors.fill: parent
        opacity: ui.auth && !ui.done ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 600; easing.type: Easing.OutCubic } }
        FastBlur { anchors.fill: parent; source: scene; radius: 64 }
        Rectangle { anchors.fill: parent; color: Qt.rgba(0, 0, 0, 0.22) }
    }

    // ---------- the clock ----------
    Column {
        id: clockBox
        anchors.horizontalCenter: parent.horizontalCenter
        y: (ui.auth ? 70 : 150) * ui.u
        scale: ui.auth ? 0.6 : 1
        transformOrigin: Item.Top
        opacity: ui.done ? 0 : 1
        spacing: 18 * ui.u
        Behavior on y { NumberAnimation { duration: 600; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: 600; easing.type: Easing.OutCubic } }
        Behavior on opacity { NumberAnimation { duration: 400 } }
        property date now: new Date()
        Timer { interval: 1000; running: true; repeat: true; onTriggered: clockBox.now = new Date() }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            Text { text: Qt.formatTime(clockBox.now, "HH"); color: ui.ink; font { family: ui.face; pixelSize: 196 * ui.u; weight: Font.Bold } }
            Text {
                text: ":"; color: ui.accent; font { family: ui.face; pixelSize: 196 * ui.u; weight: Font.Bold }
                SequentialAnimation on opacity { loops: Animation.Infinite; PropertyAction { value: 1 } PauseAnimation { duration: 1000 } PropertyAction { value: 0.35 } PauseAnimation { duration: 1000 } }
            }
            Text { text: Qt.formatTime(clockBox.now, "mm"); color: ui.ink; font { family: ui.face; pixelSize: 196 * ui.u; weight: Font.Bold } }
        }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 10 * ui.u
            Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 7 * ui.u; height: width; radius: width / 2; color: ui.accent }
            Text { text: Qt.formatDate(clockBox.now, "dddd, d MMMM").toUpperCase(); color: ui.accent; font { family: ui.face; pixelSize: 14 * ui.u; weight: Font.Bold; letterSpacing: 3 * ui.u } }
        }
    }

    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        y: 835 * ui.u
        text: "PRESS ANY KEY OR CLICK TO LOG IN"
        color: ui.ink2; font { family: ui.face; pixelSize: 12 * ui.u; weight: Font.Medium; letterSpacing: 2 * ui.u }
        opacity: ui.auth || ui.done ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: 300 } }
    }

    // ---------- the login ----------
    Column {
        id: login
        anchors.horizontalCenter: parent.horizontalCenter
        property real shakeX: 0
        anchors.horizontalCenterOffset: shakeX
        y: (ui.auth ? 440 : 470) * ui.u
        opacity: ui.auth && !ui.done ? 1 : 0
        spacing: 14 * ui.u
        Behavior on y { NumberAnimation { duration: 600; easing.type: Easing.OutCubic } }
        Behavior on opacity { NumberAnimation { duration: 450 } }
        SequentialAnimation {
            id: shake
            NumberAnimation { target: login; property: "shakeX"; to: 8 * ui.u; duration: 50 }
            NumberAnimation { target: login; property: "shakeX"; to: -6 * ui.u; duration: 50 }
            NumberAnimation { target: login; property: "shakeX"; to: 4 * ui.u; duration: 50 }
            NumberAnimation { target: login; property: "shakeX"; to: -2 * ui.u; duration: 50 }
            NumberAnimation { target: login; property: "shakeX"; to: 0; duration: 50 }
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: ui.user.toUpperCase()
            color: ui.ink; font { family: ui.face; pixelSize: 28 * ui.u; weight: Font.Bold; letterSpacing: 7 * ui.u }
        }

        Item {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 284 * ui.u; height: 46 * ui.u
            TextInput {
                id: pw
                anchors.fill: parent
                opacity: 0
                echoMode: TextInput.Password
                focus: true
                enabled: !ui.busy
                onTextEdited: ui.showLogin()
                onAccepted: ui.submit()
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Escape) { ui.hideLogin(); event.accepted = true; return; }
                    if (!ui.auth && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)) { ui.showLogin(); event.accepted = true; return; }
                    ui.showLogin();
                }
            }
            Text {
                visible: pw.text.length === 0
                anchors.centerIn: parent
                text: ui.busy ? "CHECKING…" : "PASSWORD"
                color: ui.ink2; font { family: ui.face; pixelSize: 12 * ui.u; weight: Font.Medium; letterSpacing: 3 * ui.u }
            }
            Row {
                anchors.centerIn: parent
                anchors.verticalCenterOffset: -2 * ui.u
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "■".repeat(Math.min(pw.text.length, 24))
                    color: ui.ink; font { family: ui.face; pixelSize: 16 * ui.u; weight: Font.Bold; letterSpacing: 5 * ui.u }
                }
                Rectangle {
                    visible: pw.text.length > 0 && pw.activeFocus
                    anchors.verticalCenter: parent.verticalCenter
                    width: 9 * ui.u; height: 22 * ui.u; color: ui.accent
                    SequentialAnimation on opacity { loops: Animation.Infinite; NumberAnimation { to: 0.1; duration: 400; easing.type: Easing.InOutSine } NumberAnimation { to: 1; duration: 400; easing.type: Easing.InOutSine } }
                }
            }
            Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width; height: 2 * ui.u
                color: pw.activeFocus ? ui.accent : Qt.rgba(1, 1, 1, 0.4)
                opacity: pw.activeFocus ? 1 : 0.55
            }
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            height: 14 * ui.u
            text: (ui.message || (keyboard.capsLock ? "Caps Lock is on" : "")).toUpperCase()
            color: ui.busy ? ui.accent : ui.danger
            font { family: ui.face; pixelSize: 11 * ui.u; weight: Font.Bold; letterSpacing: 2 * ui.u }
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "OR PRESS ENTER, THEN TOUCH THE SENSOR"
            visible: !ui.busy
            color: Qt.rgba(1, 1, 1, 0.4); font { family: ui.face; pixelSize: 10 * ui.u; weight: Font.Medium; letterSpacing: 2 * ui.u }
        }

        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            enabled: ui.auth
            topPadding: 8 * ui.u
            spacing: 30 * ui.u
            Action { text: "Sleep"; visible: sddm.canSuspend; onClicked: sddm.suspend() }
            Action { text: "Restart"; visible: sddm.canReboot; onClicked: sddm.reboot() }
            Action { text: "Shut down"; visible: sddm.canPowerOff; onClicked: sddm.powerOff() }
        }
    }

    // ---------- the session, bottom left (click to change) ----------
    Text {
        visible: sessions.count > 1
        x: 24 * ui.u; y: ui.height - height - 24 * ui.u
        opacity: ui.done ? 0 : 1
        Repeater { id: sessions; model: sessionModel; Item { required property string name } }
        text: "✦ " + (sessions.count && sessions.itemAt(ui.session) ? sessions.itemAt(ui.session).name : "").toUpperCase()
        color: sessHover.containsMouse ? ui.accent : ui.ink2
        font { family: ui.face; pixelSize: 12 * ui.u; weight: Font.Bold; letterSpacing: 2 * ui.u }
        MouseArea { id: sessHover; anchors.fill: parent; anchors.margins: -6; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ui.session = (ui.session + 1) % sessions.count }
    }

    Text {
        anchors.centerIn: parent
        text: "WELCOME"
        color: ui.ink; font { family: ui.face; pixelSize: 56 * ui.u; weight: Font.Bold; letterSpacing: 8 * ui.u }
        opacity: ui.done ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 450 } }
    }

    component Action: Text {
        id: act
        signal clicked
        color: hover.containsMouse ? ui.accent : ui.ink2
        font { family: ui.face; pixelSize: 13 * ui.u; weight: Font.Bold; letterSpacing: 2 * ui.u }
        Component.onCompleted: text = "✦ " + text.toUpperCase()
        MouseArea { id: hover; anchors.fill: parent; anchors.margins: -6; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: act.clicked() }
    }
}
