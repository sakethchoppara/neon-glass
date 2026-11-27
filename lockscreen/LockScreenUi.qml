/*
    Neon Glass lock screen: the Pixel Sakura way of logging in, in Pixelify Sans.
    At rest: the wallpaper stays sharp; a big clock, the date, battery, now playing and a hint.
    Any key or a click (not pointer movement): the wallpaper blurs, the clock lifts, and the login shows: the user name in spaced
    capitals, an underline password with ■ echo and a fading block cursor, red capitals for errors with a
    short damped shake, and ✦ text actions. Colours come from the lock wallpaper (colors.js, by neon-theme).
    Uses what kscreenlocker provides: authenticator, kscreenlocker_userName, wallpaper, root's suspend signals.
*/
import QtQuick
import QtMultimedia
import Qt5Compat.GraphicalEffects
import org.kde.plasma.private.sessions 2.0
import org.kde.plasma.private.keyboardindicator as KeyboardIndicator
import org.kde.plasma.private.mpris as Mpris
import org.kde.plasma.plasma5support as P5Support
import "colors.js" as Colors

Item {
    id: ui
    focus: true
    Component.onCompleted: pw.forceActiveFocus()

    property color accent: Colors.accent         // follows the live video while locked
    property color glass: Colors.glass
    readonly property color ink: Qt.rgba(1, 1, 1, 0.96)
    readonly property color ink2: Qt.rgba(1, 1, 1, 0.6)
    readonly property color danger: "#ff5a5a"
    readonly property string face: "Pixelify Sans"
    // icons are SVG files written by install-lockscreen.sh (the greeter blocks data: URLs); tone: ink, ink2, dark
    function icon(name, tone) { return Qt.resolvedUrl("icons/" + name + "-" + tone + ".svg"); }
    readonly property real u: height / 960          // laid out on a 960 px tall screen, scaled to any other

    property bool auth: false                       // the login is showing
    property bool unlocking: false
    property string message: ""
    property bool busy: false                       // checking a password, or waiting after a wrong one
    property bool confirmUnlock: false              // authenticated without a prompt: Enter or a click unlocks
    function confirm() { if (confirmUnlock) { ui.unlocking = true; quitTimer.start(); } }

    function showLogin() {
        fadeTimer.restart();
        if (auth) return;
        auth = true;
        authenticator.startAuthenticating();
    }
    function hideLogin() {
        auth = false;
        clearPassword();
        message = "";
    }
    // typing replaces the field's binding, so clearing sets both the field and the value shared across screens
    function clearPassword() { PasswordSync.password = ""; pw.text = ""; }
    function submit() {
        if (busy || pw.text.length === 0) return;
        busy = true;
        message = "";
        authenticator.respond(pw.text);
    }

    Connections {
        target: authenticator
        function onFailed(kind) {
            if (kind !== 0) return;                 // only the password prompt, not fingerprint and the like
            ui.message = "Wrong password";
            shake.restart();
            retry.restart();
        }
        function onSucceeded() {
            console.warn("neon-glass lock: authentication succeeded, hadPrompt =", authenticator.hadPrompt);
            if (authenticator.hadPrompt) {           // the password (or another prompt) was answered: unlock
                ui.unlocking = true;
                quitTimer.start();
            } else {
                // succeeded without asking anything (a password-less PAM setup or similar): like Plasma, wait for
                // the person at the keyboard to confirm, so the screen never unlocks by itself
                ui.confirmUnlock = true;
                ui.showLogin();
            }
        }
        function onInfoMessageChanged() { if (authenticator.infoMessage) ui.message = authenticator.infoMessage; }
        function onErrorMessageChanged() { if (authenticator.errorMessage) ui.message = authenticator.errorMessage; }
        function onPromptForSecretChanged() { ui.busy = false; pw.forceActiveFocus(); }
    }
    Connections {
        target: root
        function onClearPassword() { ui.clearPassword(); }
    }
    Timer { id: retry; interval: 1200; onTriggered: { ui.clearPassword(); ui.busy = false; authenticator.startAuthenticating(); } }
    // other screens' lock screens share what is typed
    Connections { target: PasswordSync; function onPasswordChanged() { if (pw.text !== PasswordSync.password) pw.text = PasswordSync.password; } }
    Timer { id: quitTimer; interval: 700; onTriggered: Qt.quit() }
    Timer { id: fadeTimer; interval: 12000; onTriggered: if (pw.text.length === 0 && !ui.busy) ui.hideLogin() }

    SessionManagement { id: sessions }
    Connections { target: sessions; function onAboutToSuspend() { root.clearPassword(); } }
    KeyboardIndicator.KeyState { id: caps; key: Qt.Key_CapsLock }
    P5Support.DataSource { id: power; engine: "powermanagement"; connectedSources: ["Battery", "AC Adapter"] }
    readonly property int battery: power.data["Battery"] && power.data["Battery"]["Has Battery"] ? power.data["Battery"]["Percent"] : -1
    readonly property bool charging: !!(power.data["AC Adapter"] && power.data["AC Adapter"]["Plugged in"])

    // a click brings up the login (keys go straight to the password field below); moving the pointer only
    // shows it, so a nudged mouse does not wake the login
    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        property bool pointerSeen: false
        cursorShape: ui.auth || pointerSeen ? Qt.ArrowCursor : Qt.BlankCursor
        onPressed: { ui.showLogin(); pw.forceActiveFocus(); }
        onDoubleClicked: ui.confirm()
        onPositionChanged: pointerSeen = true
    }

    // ---------- the background: the lock wallpaper, then the live catalog shuffling by itself ----------
    // The greeter reads its wallpaper setting only when the screen locks, so while locked the lock screen plays
    // the catalog (colors.js, written by neon-theme --lock) itself: a crossfade to another random video every
    // shuffleMinutes, with the accent following each video.
    property var catalog: Colors.catalog || []
    property var played: (Colors.played || []).slice()   // this round so far (a shuffle bag: no repeats until all have played)
    property string playing: Colors.current || ""
    property bool frontIsA: true
    Item {
        id: scene
        anchors.fill: parent
        ShaderEffectSource { anchors.fill: parent; sourceItem: wallpaper; live: true; hideSource: false; visible: liveA.opacity < 1 && liveB.opacity < 1 }
        Video { id: liveA; anchors.fill: parent; muted: true; loops: MediaPlayer.Infinite; fillMode: VideoOutput.PreserveAspectCrop; opacity: 0; Behavior on opacity { NumberAnimation { duration: 900 } } }
        Video { id: liveB; anchors.fill: parent; muted: true; loops: MediaPlayer.Infinite; fillMode: VideoOutput.PreserveAspectCrop; opacity: 0; Behavior on opacity { NumberAnimation { duration: 900 } } }
    }
    Timer {
        interval: Math.max(1, Colors.shuffleMinutes || 10) * 60000
        repeat: true
        running: ui.catalog.length > 1 && !ui.unlocking && Colors.shuffleMinutes > 0     // 0 = shuffle off
        onTriggered: {
            if (ui.played.indexOf(ui.playing) < 0) ui.played.push(ui.playing);
            let pool = ui.catalog.filter(c => ui.played.indexOf(c.url) < 0);
            if (pool.length === 0) {                   // all played: a new round, just not the one on screen
                ui.played = [ui.playing];
                pool = ui.catalog.filter(c => c.url !== ui.playing);
            }
            const next = pool[Math.floor(Math.random() * pool.length)];
            ui.played.push(next.url);
            const back = ui.frontIsA ? liveB : liveA, front = ui.frontIsA ? liveA : liveB;
            back.source = next.url;
            back.play();
            back.opacity = 1;                         // fades in over the current one
            front.opacity = 0;
            fadeDone.target = front; fadeDone.restart();
            ui.frontIsA = !ui.frontIsA;
            ui.playing = next.url;
            ui.accent = next.accent;
            ui.glass = next.glass;
        }
    }
    Timer { id: fadeDone; property var target: null; interval: 1000; onTriggered: if (target) target.stop() }   // the old one stops decoding

    // ---------- the wallpaper: sharp at rest, blurred while the login shows ----------
    Item {
        anchors.fill: parent
        opacity: ui.auth && !ui.unlocking ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 600; easing.type: Easing.OutCubic } }
        FastBlur { anchors.fill: parent; source: scene; radius: 64 }
        Rectangle { anchors.fill: parent; color: Qt.rgba(0, 0, 0, 0.22) }
    }

    // ---------- battery, top right ----------
    Rectangle {
        visible: ui.battery >= 0
        anchors { top: parent.top; right: parent.right; topMargin: 18 * ui.u; rightMargin: 24 * ui.u }
        height: 34 * ui.u; width: battRow.implicitWidth + 28 * ui.u; radius: height / 2
        color: Qt.rgba(0, 0, 0, 0.28)
        opacity: ui.unlocking ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: 400 } }
        Row {
            id: battRow
            anchors.centerIn: parent; spacing: 8 * ui.u
            Image { anchors.verticalCenter: parent.verticalCenter; width: 16 * ui.u; height: width; source: ui.icon(ui.charging ? "plug" : "batt", "ink2") }
            Text { anchors.verticalCenter: parent.verticalCenter; text: ui.battery + "%"; color: ui.ink2; font { family: ui.face; pixelSize: 12 * ui.u; weight: Font.Medium } }
        }
    }

    // ---------- the clock: centred at rest, lifted and smaller while the login shows ----------
    Column {
        id: clockBox
        anchors.horizontalCenter: parent.horizontalCenter
        y: (ui.auth ? 70 : 150) * ui.u
        scale: ui.auth ? 0.6 : 1
        transformOrigin: Item.Top
        opacity: ui.unlocking ? 0 : 1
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
        text: "PRESS ANY KEY OR CLICK TO UNLOCK"
        color: ui.ink2; font { family: ui.face; pixelSize: 12 * ui.u; weight: Font.Medium; letterSpacing: 2 * ui.u }
        opacity: ui.auth || ui.unlocking ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: 300 } }
    }

    // ---------- the login ----------
    Column {
        id: login
        anchors.horizontalCenter: parent.horizontalCenter
        property real shakeX: 0
        anchors.horizontalCenterOffset: shakeX
        y: (ui.auth ? 440 : 470) * ui.u
        opacity: ui.auth && !ui.unlocking ? 1 : 0
        spacing: 14 * ui.u      // (stays enabled: typing at rest goes straight into the password)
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
            text: kscreenlocker_userName.toUpperCase()
            color: ui.ink; font { family: ui.face; pixelSize: 28 * ui.u; weight: Font.Bold; letterSpacing: 7 * ui.u }
        }

        // the password: an underline with a ■ per character and a fading block cursor
        Item {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 284 * ui.u; height: 46 * ui.u
            TextInput {
                id: pw
                anchors.fill: parent
                opacity: 0                       // typed text is never drawn; the echo below shows ■ instead
                echoMode: TextInput.Password
                focus: true
                onTextEdited: { PasswordSync.password = text; ui.showLogin(); }
                onAccepted: ui.confirmUnlock ? ui.confirm() : ui.submit()
                enabled: !ui.busy
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Escape) { ui.hideLogin(); event.accepted = true; return; }
                    ui.showLogin();
                }
            }
            Text {
                visible: pw.text.length === 0
                anchors.centerIn: parent
                text: ui.confirmUnlock ? "PRESS ENTER TO UNLOCK" : ui.busy ? "CHECKING…" : "PASSWORD"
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
            text: (ui.message || (caps.locked ? "Caps Lock is on" : "")).toUpperCase()
            color: ui.danger; font { family: ui.face; pixelSize: 11 * ui.u; weight: Font.Bold; letterSpacing: 2 * ui.u }
        }

        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            enabled: ui.auth
            topPadding: 8 * ui.u
            spacing: 30 * ui.u
            Action { text: "Sleep"; visible: root.suspendToRamSupported; onClicked: root.suspendToRam() }
            Action { text: "Hibernate"; visible: root.suspendToDiskSupported; onClicked: root.suspendToDisk() }
            Action { text: "Switch user"; visible: sessions.canSwitchUser; onClicked: sessions.switchUser() }
        }
    }

    Text {
        anchors.centerIn: parent
        horizontalAlignment: Text.AlignHCenter
        text: "WELCOME BACK"
        color: ui.ink; font { family: ui.face; pixelSize: 56 * ui.u; weight: Font.Bold; letterSpacing: 8 * ui.u }
        opacity: ui.unlocking ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 450 } }
    }

    // ---------- now playing, bottom left ----------
    Repeater {
        model: Mpris.MultiplexerModel { }
        Rectangle {
            id: media
            required property var model
            x: 24 * ui.u; y: ui.height - height - 24 * ui.u
            width: 300 * ui.u; height: 128 * ui.u; radius: 22 * ui.u
            color: ui.auth ? ui.glass : Qt.rgba(0, 0, 0, 0.28)
            border.color: Qt.rgba(1, 1, 1, 0.1)
            opacity: ui.unlocking ? 0 : 1
            Behavior on color { ColorAnimation { duration: 600 } }
            Behavior on opacity { NumberAnimation { duration: 400 } }
            Row {
                x: 16 * ui.u; y: 16 * ui.u; spacing: 12 * ui.u
                Rectangle {
                    width: 46 * ui.u; height: width; radius: 13 * ui.u; clip: true; color: Qt.rgba(1, 1, 1, 0.06)
                    Image { anchors.fill: parent; source: media.model.artUrl || ""; fillMode: Image.PreserveAspectCrop; asynchronous: true }
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: media.width - 90 * ui.u; spacing: 3 * ui.u
                    Text { width: parent.width; elide: Text.ElideRight; text: media.model.track || media.model.identity; color: ui.ink; font { family: ui.face; pixelSize: 14 * ui.u; weight: Font.DemiBold } }
                    Text { width: parent.width; elide: Text.ElideRight; text: media.model.artist || media.model.identity; color: ui.ink2; font { family: ui.face; pixelSize: 11 * ui.u } }
                }
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                y: 74 * ui.u; spacing: 26 * ui.u
                MediaButton { icon: "prev"; enabled: media.model.canGoPrevious; onClicked: media.model.container.Previous() }
                Rectangle {
                    width: 38 * ui.u; height: width; radius: width / 2; color: ui.accent
                    Image { anchors.centerIn: parent; width: 16 * ui.u; height: width; source: ui.icon(media.model.playbackStatus === Mpris.PlaybackStatus.Playing ? "pause" : "play", "dark") }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: media.model.container.PlayPause() }
                }
                MediaButton { icon: "next"; enabled: media.model.canGoNext; onClicked: media.model.container.Next() }
            }
        }
    }

    component Action: Text {
        id: act
        signal clicked
        text: ""
        color: hover.containsMouse ? ui.accent : ui.ink2
        font { family: ui.face; pixelSize: 13 * ui.u; weight: Font.Bold; letterSpacing: 2 * ui.u }
        Component.onCompleted: text = "✦ " + text.toUpperCase()
        MouseArea { id: hover; anchors.fill: parent; anchors.margins: -6; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: act.clicked() }
    }
    component MediaButton: Item {
        id: mb
        property string icon
        signal clicked
        width: 38 * ui.u; height: width
        opacity: enabled ? 1 : 0.35
        Image { anchors.centerIn: parent; width: 18 * ui.u; height: width; source: ui.icon(mb.icon, "ink") }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: mb.clicked() }
    }
}
