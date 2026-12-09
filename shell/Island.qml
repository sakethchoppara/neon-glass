import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.SystemTray
import Quickshell.Services.Notifications
import NeonGlass.Blur

// The dynamic island, top centre. One shape with three states:
//   rest   a small pill: the time, plus whatever is going on (music, red dot recording, orange dot mic, Focus)
// It shows only while its spot is free: any window there (or a fullscreen one) sends it up, and touching
// the top edge right above it brings it back. Alerts still drop in; while a window is fullscreen only the
// ones you cause (volume, brightness, Caps Lock) and low battery do. Focus holds back the rest too.
//   alert  opens for ~2.5 s on volume, brightness, charging, low battery, Bluetooth, Caps Lock, screenshots, mic
//   open   hover (a short pause) or click; tabs for Media, Calendar, System and Shelf; Esc or leaving closes it
// It also holds what the old top-right pill had: battery and Wi-Fi at rest; tray apps and lock in System.
// Scroll on it for volume, swipe sideways for previous / next track, drop files on it to keep them on the shelf.
PanelWindow {
    id: win
    required property var svc
    readonly property var player: svc.player
    readonly property bool live: !!player && svc.playing && !svc.playerIsFullscreen
    property bool open: false
    property string tab: "media"
    property int clipSel: 0          // the clipboard row picked with the arrow keys
    property var alertData: null
    property var lastAlert: ({})
    property var noteData: null          // the notification card showing now
    property var lastNote: ({})          // a copy of it, so the card can fade out after the notification is gone
    property bool dragging: false       // a file is being dragged out of the shelf
    property bool typing: false         // the Wi-Fi password field has focus
    property string sub: ""             // System tab page: "" (toggles), "wifi", "bt" or "keyboard"
    property string joinSsid: ""        // network asking for a password
    property var calDay: null           // Calendar tab: the day picked in the month grid (shows its agenda)
    property var calEvent: null         // Calendar tab: the event whose details are open
    property string wallTarget: "both"  // Walls tab: where a picked video goes (desktop, lock or both)
    onOpenChanged: if (open) clipSel = 0; else { sub = ""; joinSsid = ""; calDay = null; calEvent = null; }
    onTabChanged: { clipSel = 0; sub = ""; if (tab === "system") svc.kbRefresh(); calDay = null; calEvent = null; if (tab === "alerts") svc.unread = 0; }
    Binding { target: win.svc; property: "quickPage"; value: win.open && win.tab === "system" ? win.sub : "" }
    Binding { target: win.svc; property: "statsWanted"; value: win.open && win.tab === "system" }
    Binding { target: win.svc; property: "barsWanted"; value: win.mode === "rest" && win.live && !win.hidden }
    readonly property string mode: open ? "open" : noteData ? "note" : alertData ? "alert" : "rest"

    anchors { top: true }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.namespace: "neon-glass-island"
    WlrLayershell.layer: WlrLayer.Overlay
    // never steals typing; Esc works after a click inside. The clipboard takes the keyboard while it shows
    // (↑↓ pick, Enter copies), as Meta+V opens it without a click; moving the pointer away still closes it.
    WlrLayershell.keyboardFocus: !open ? WlrKeyboardFocus.None : tab === "clipboard" ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.OnDemand
    // Full size (room for the spring's overshoot) only while the island moves or is bigger than the pill; once the
    // pill has settled the surface hugs it, so KWin does not blend 840x394 of nothing over a playing video wallpaper.
    // Any change makes settled false first, so the surface is full size again before the spring starts.
    readonly property bool settled: mode === "rest" && Math.abs(body.width - targetW) < 1
        && Math.abs(body.height - targetH) < 1 && Math.abs(body.y - targetY) < 1
    implicitWidth: settled ? Math.ceil(targetW) + 8 : 840
    implicitHeight: settled ? Math.max(8, Math.ceil(targetY + targetH) + 8) : 394
    // input only where the island is: a 3px strip at the screen edge above it while hidden, else the island
    mask: Region { item: zone }

    // Hidden while any window sits in this screen's island spot (or one is fullscreen on this screen); touching
    // the top edge right above it brings it back over the window.
    readonly property bool hidden: svc.hideTop(screen ? screen.name : "") && mode === "rest"
    Item {
        id: zone
        x: body.x; width: body.width
        height: win.hidden ? 3 : body.y + body.height
        HoverHandler { id: zoneHover }
    }
    // one hover signal for the reveal: the edge strip or the island itself (the island's content can take the
    // hover away from the strip underneath it, so both count)
    readonly property bool anyHover: zoneHover.hovered || hov.hovered
    onAnyHoverChanged: svc.hoverTop(anyHover)

    // seconds only while they are on screen (the Calendar tab); otherwise one tick a minute
    SystemClock { id: clock; precision: win.open && win.tab === "calendar" ? SystemClock.Seconds : SystemClock.Minutes }

    // real glass: KWin blurs exactly the island's current shape behind it (plugin/NeonGlass.Blur)
    // Real glass: KWin blurs exactly the island's current shape, following it frame by frame while it springs
    // (plugin/NeonGlass.Blur keeps one blur and only moves its region, so this does not flicker).
    readonly property real targetW: mode === "open" ? 720 : mode === "note" ? 480 : mode === "alert" ? 440 : restRow.implicitWidth + 28
    readonly property real targetH: mode === "open" ? 300 : mode === "note" ? (lastNote.actions && lastNote.actions.length ? 134 : 96) : mode === "alert" ? 62 : 38
    readonly property real targetR: mode === "open" ? 30 : mode === "note" ? 26 : mode === "alert" ? 24 : 19
    readonly property real targetY: hidden ? -(targetH + 24) : 14
    readonly property var blurShape: body.y + body.height > 0 ? [{ x: body.x, y: body.y, w: body.width, h: body.height, r: body.radius }] : []
    function applyBlur() { if (body.Window.window) Blur.set(body.Window.window, svc.powerSaver ? [] : blurShape); }
    onBlurShapeChanged: applyBlur()
    Connections { target: svc; function onPowerSaverChanged() { win.applyBlur(); } }
    onBackingWindowVisibleChanged: applyBlur()     // the first shape can arrive before the window exists

    Timer { id: openTimer; interval: 250; onTriggered: win.show() }
    Timer { id: closeTimer; interval: 300; onTriggered: if (!win.dragging && !win.typing) win.open = false }
    Timer { id: alertTimer; interval: 2500; onTriggered: win.alertData = null }
    // a notification card stays 6 s (paused while hovered); urgent ones stay until dismissed
    Timer { id: noteTimer; interval: 6000; onTriggered: if (!hov.hovered) win.noteData = null }
    function showNote(n) {
        lastNote = {
            ref: n, app: n.appName || "Notification", summary: n.summary || "", body: n.body || "",
            icon: svc.noteIcon(n), actions: n.actions.filter(a => a.identifier !== "default").map(a => a.text).slice(0, 3),
            urgent: n.urgency === NotificationUrgency.Critical
        };
        noteData = n;
        if (lastNote.urgent) noteTimer.stop(); else noteTimer.restart();
    }
    Connections {
        target: win.svc
        function onShortcut(name) {
            if (name !== "clipboard") return;
            if (win.open && win.tab === "clipboard") win.open = false;
            else win.show("clipboard");
        }
        function onNote(n) {
            if (win.open && win.tab === "alerts") { win.svc.unread = 0; return; }   // it is already in view
            if (win.open) win.open = false;
            win.showNote(n);
        }
    }
    // a card whose notification is closed (by the app, or from the Alerts tab) goes away
    Connections {
        target: win.noteData
        ignoreUnknownSignals: true
        function onClosed() { win.noteData = null; }
    }

    function show(t) {
        if (t) tab = t;
        else if (!open && svc.playing) tab = "media";
        open = true;
        alertData = null;
    }
    function fileName(u) { return decodeURIComponent(String(u).split("/").pop()); }

    Connections {
        target: win.svc
        function onAlert(a) {
            if (win.open) return;          // the open island already shows volume and the rest
            win.alertData = a;
            win.lastAlert = a;
            alertTimer.restart();
        }
    }

    // qs ipc -c neon-glass call island toggle|open|close|tab <media|calendar|system|shelf|alerts|clipboard|walls>|page <wifi|bt>
    IpcHandler {
        target: "island"
        function toggle(): void { if (win.open) win.open = false; else win.show(); }
        function open(): void { win.show(); }
        function close(): void { win.open = false; }
        function tab(name: string): void { win.show(name); }
        function page(name: string): void { win.show("system"); win.sub = name; }   // wifi | bt
        function calendarDay(daysFromToday: int): void { win.show("calendar"); const d = new Date(); d.setDate(d.getDate() + daysFromToday); win.calDay = d; }
        function calendarEvent(upcomingIndex: int): void { win.show("calendar"); win.calEvent = win.svc.upcoming[upcomingIndex] || null; }
    }

    Item {
        focus: true
        Keys.onEscapePressed: win.open = false
        Keys.onPressed: e => {
            const n = win.svc.clips.length;
            if (!win.open || win.tab !== "clipboard" || n === 0) return;
            if (e.key === Qt.Key_Down) win.clipSel = (win.clipSel + 1) % n;          // past the last: back to the top
            else if (e.key === Qt.Key_Up) win.clipSel = (win.clipSel + n - 1) % n;   // above the first: to the bottom
            else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { win.svc.copyClip(win.svc.clips[Math.min(win.clipSel, n - 1)].text); win.open = false; }
            else return;
            e.accepted = true;
        }
    }

    Rectangle {
        id: body
        anchors.horizontalCenter: parent.horizontalCenter
        y: win.targetY
        Behavior on y { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
        width: win.targetW
        height: win.targetH
        radius: win.targetR
        color: Theme.glass
        border.color: Theme.line
        clip: true
        // one shape that stretches with a spring, like the phone's island
        Behavior on width { SpringAnimation { spring: 4; damping: 0.6; epsilon: 0.4 } }
        Behavior on height { SpringAnimation { spring: 4; damping: 0.6; epsilon: 0.4 } }
        Behavior on radius { NumberAnimation { duration: 300 } }

        HoverHandler {
            id: hov
            onHoveredChanged: {
                if (hovered) { closeTimer.stop(); if (!win.open && win.mode !== "note") openTimer.restart(); }
                else { openTimer.stop(); closeTimer.restart(); if (win.mode === "note" && !win.lastNote.urgent) noteTimer.restart(); }
            }
        }
        // click at rest opens at once; click on a screenshot alert opens the picture
        TapHandler {
            enabled: !win.open && win.mode !== "note"     // the card handles its own clicks
            onTapped: {
                openTimer.stop();
                if (win.alertData && win.alertData.open) { Quickshell.execDetached(["xdg-open", String(win.alertData.open)]); win.alertData = null; }
                else win.show();
            }
        }
        // scroll: volume. sideways swipe: previous / next track
        WheelHandler {
            id: wheel
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            property real sx: 0
            onWheel: e => {
                const dx = e.angleDelta.x, dy = e.angleDelta.y;
                if (Math.abs(dx) > Math.abs(dy)) {
                    if (!win.player || (win.open && win.tab !== "media")) return;
                    sx += dx; swipeReset.restart();
                    if (Math.abs(sx) >= 240) { if (sx < 0) win.player.next(); else win.player.previous(); sx = 0; }
                } else if (!(win.open && (win.sub !== "" || win.tab === "alerts" || win.tab === "clipboard" || win.tab === "walls" || win.calDay || win.calEvent))) win.svc.setVolume(win.svc.volume + dy / 120 * 0.04);   // lists scroll there instead
            }
        }
        Timer { id: swipeReset; interval: 350; onTriggered: wheel.sx = 0 }
        // drop files on the island to keep them on the shelf
        DropArea {
            anchors.fill: parent
            keys: ["text/uri-list"]
            onEntered: { closeTimer.stop(); win.show("shelf"); }
            onExited: closeTimer.restart()
            onDropped: d => {
                if (d.hasUrls) win.svc.shelfAdd(d.urls);
                d.acceptProposedAction();
                if (!hov.hovered) closeTimer.restart();
            }
        }

        // ================= rest =================
        Layer {
            shown: win.mode === "rest"
            Row {
                id: restRow
                anchors { left: parent.left; leftMargin: 14; verticalCenter: parent.verticalCenter }
                spacing: 10
                Item { visible: win.live; width: 24; height: 24 }     // the album art (artBox) sits here
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Qt.formatTime(clock.date, "HH:mm")
                    color: Theme.ink; font { family: Theme.font; pixelSize: 16; weight: Font.DemiBold }
                }
                // the next event, once it is within the hour
                Text {
                    visible: win.svc.nextIn >= 0 && win.svc.nextIn <= 60
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, 180); elide: Text.ElideRight
                    text: win.svc.nextEvent ? (win.svc.nextIn === 0 ? "now" : "in " + win.svc.nextIn + "m") + " · " + win.svc.nextEvent.title : ""
                    color: Theme.accent; font { family: Theme.font; pixelSize: 12; weight: Font.Medium }
                }
                Text {
                    visible: !win.live
                    anchors.verticalCenter: parent.verticalCenter
                    text: Qt.formatDate(clock.date, "ddd d")
                    color: Theme.ink2; font { family: Theme.font; pixelSize: 12 }
                }
                Row {
                    visible: win.live
                    anchors.verticalCenter: parent.verticalCenter
                    height: 14; spacing: 2
                    Repeater {
                        model: 5
                        Rectangle {
                            required property int index
                            anchors.bottom: parent.bottom
                            width: 3; radius: 1.5
                            height: Math.max(3, 14 * (win.svc.bars[index * 2] || 0) / 100)
                            color: Theme.accent
                        }
                    }
                }
                Rectangle {
                    visible: win.svc.recording
                    anchors.verticalCenter: parent.verticalCenter
                    width: 8; height: 8; radius: 4; color: Theme.danger
                }
                Rectangle {
                    visible: win.svc.micInUse
                    anchors.verticalCenter: parent.verticalCenter
                    width: 8; height: 8; radius: 4; color: "#ff9f1c"
                }
                Icon { visible: win.svc.focus; anchors.verticalCenter: parent.verticalCenter; name: "moon"; size: 13; color: Theme.accent }
                Row {
                    visible: win.svc.unread > 0
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 3
                    Icon { anchors.verticalCenter: parent.verticalCenter; name: "bell"; size: 13; color: Theme.accent }
                    Text { anchors.verticalCenter: parent.verticalCenter; text: win.svc.unread; color: Theme.accent; font { family: Theme.font; pixelSize: 12; weight: Font.Bold } }
                }
                Icon { visible: !win.svc.wifiOn; anchors.verticalCenter: parent.verticalCenter; name: "wifiOff"; size: 14; color: Theme.ink2 }
                Battery { anchors.verticalCenter: parent.verticalCenter }
            }
        }

        // ================= alert =================
        Layer {
            id: al
            shown: win.mode === "alert"
            readonly property var a: win.lastAlert
            readonly property bool hasValue: a.value !== undefined && a.value >= 0
            readonly property color tint: a.warn ? Theme.danger : Theme.accent
            Row {
                x: 12; anchors.verticalCenter: parent.verticalCenter
                spacing: 12
                Rectangle {
                    width: 38; height: 38; radius: al.a.image ? 10 : 19; clip: true
                    color: Theme.alpha(al.tint, 0.14)
                    Icon { visible: !al.a.image; anchors.centerIn: parent; name: al.a.icon || "bell"; size: 18; color: al.tint }
                    Image { visible: !!al.a.image; anchors.fill: parent; source: al.a.image || ""; fillMode: Image.PreserveAspectCrop; sourceSize: Qt.size(76, 76) }
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: al.hasValue ? 140 : 330; spacing: 2
                    Text {
                        width: parent.width; elide: Text.ElideRight
                        text: al.a.title || ""
                        color: Theme.ink; font { family: Theme.font; pixelSize: 14; weight: Font.DemiBold }
                    }
                    Text {
                        visible: text !== ""; width: parent.width; elide: Text.ElideRight
                        text: al.a.sub || ""
                        color: Theme.ink2; font { family: Theme.font; pixelSize: 11 }
                    }
                }
                Row {
                    visible: al.hasValue
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 10
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 150; height: 6; radius: 3; color: Qt.rgba(1, 1, 1, 0.14)
                        Rectangle {
                            width: parent.width * Math.max(0, Math.min(1, al.a.value || 0)); height: 6; radius: 3
                            color: al.tint
                            Behavior on width { NumberAnimation { duration: 120 } }
                        }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 36; horizontalAlignment: Text.AlignRight
                        text: Math.round((al.a.value || 0) * 100) + "%"
                        color: Theme.ink2; font { family: Theme.font; pixelSize: 12; weight: Font.Medium }
                    }
                }
            }
        }

        // ================= notification card =================
        Layer {
            id: nl
            shown: win.mode === "note"
            readonly property var n: win.lastNote
            Rectangle {
                x: 16; y: 16; width: 44; height: 44; radius: 13; clip: true
                color: nl.n.urgent ? Theme.alpha(Theme.danger, 0.18) : Theme.alpha(Theme.accent, 0.14)
                Image {
                    id: noteImg
                    anchors.fill: parent
                    source: nl.n.icon || ""
                    sourceSize: Qt.size(88, 88)
                    fillMode: Image.PreserveAspectCrop
                    visible: status === Image.Ready
                }
                Icon { visible: noteImg.status !== Image.Ready; anchors.centerIn: parent; name: "bell"; size: 18; color: nl.n.urgent ? Theme.danger : Theme.accent }
            }
            // the text: clicking it does what the notification is for
            Column {
                id: noteText
                x: 74; y: 14; width: parent.width - 74 - 46
                spacing: 3
                Text {
                    width: parent.width; elide: Text.ElideRight
                    text: (nl.n.app || "").toUpperCase() + "  ·  now"
                    color: nl.n.urgent ? Theme.danger : Theme.accent
                    font { family: Theme.font; pixelSize: 10; weight: Font.Bold; letterSpacing: 1 }
                }
                Text {
                    width: parent.width; elide: Text.ElideRight
                    text: nl.n.summary || ""
                    color: Theme.ink; font { family: Theme.font; pixelSize: 14; weight: Font.DemiBold }
                }
                Text {
                    visible: text !== ""
                    width: parent.width; elide: Text.ElideRight; wrapMode: Text.Wrap; maximumLineCount: 2
                    text: nl.n.body || ""
                    color: Theme.ink2; font { family: Theme.font; pixelSize: 12 }
                }
            }
            MouseArea {
                x: noteText.x; y: noteText.y; width: noteText.width; height: noteText.height
                cursorShape: Qt.PointingHandCursor
                onClicked: { win.svc.openNote(nl.n.ref); win.noteData = null; }
            }
            // close the card (the notification stays in Alerts)
            Rectangle {
                x: parent.width - 40; y: 12; width: 26; height: 26; radius: 9
                color: noteX.containsMouse ? Qt.rgba(1, 1, 1, 0.1) : "transparent"
                Icon { anchors.centerIn: parent; name: "x"; size: 12; color: Theme.ink2 }
                MouseArea { id: noteX; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: win.noteData = null }
            }
            // the app's own buttons (Reply, Mark as read, ...)
            Row {
                visible: !!nl.n.actions && nl.n.actions.length > 0
                x: 74; y: 92; spacing: 8
                Repeater {
                    model: nl.n.actions || []
                    SmallButton {
                        required property string modelData
                        required property int index
                        label: modelData
                        primary: index === 0
                        onClicked: {
                            const r = nl.n.ref;
                            const a = r ? r.actions.find(x => x.text === modelData) : null;
                            if (a) a.invoke();          // this also closes it unless the app keeps it
                            win.noteData = null;
                        }
                    }
                }
            }
        }

        // ================= open =================
        Layer {
            shown: win.mode === "open"

            // tabs + time
            Row {
                x: 16; y: 14
                spacing: 6
                TabButton { name: "media"; label: "Media"; icon: "music" }
                TabButton { name: "calendar"; label: "Calendar"; icon: "cal" }
                TabButton { name: "system"; label: "System"; icon: "cpu" }
                TabButton { name: "shelf"; label: "Shelf"; badge: win.svc.shelf.length || ""; icon: "folder" }
                TabButton { name: "alerts"; label: "Alerts"; badge: win.svc.notifications.length || ""; icon: "bell" }
                TabButton { name: "clipboard"; label: "Clips"; icon: "clip" }
                TabButton { name: "walls"; label: "Walls"; icon: "image" }
            }
            Row {
                anchors { right: parent.right; rightMargin: 24 }
                y: 20; spacing: 14
                Text {
                    visible: (win.tab === "shelf" && win.svc.shelf.length > 0) || (win.tab === "alerts" && win.svc.notifications.length > 0) || (win.tab === "clipboard" && win.svc.clips.length > 0)
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Clear"; color: clr.hovered ? Theme.accent : Theme.ink2
                    font { family: Theme.font; pixelSize: 12; weight: Font.Medium }
                    HoverHandler { id: clr; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: win.tab === "alerts" ? win.svc.clearNotes() : win.tab === "clipboard" ? win.svc.clearClips() : win.svc.shelfClear() }
                }
                Battery { anchors.verticalCenter: parent.verticalCenter }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Qt.formatTime(clock.date, "HH:mm")
                    color: Theme.ink; font { family: Theme.font; pixelSize: 18; weight: Font.Bold }
                }
            }

            // ---- media ----
            Layer {
                shown: win.tab === "media"
                // built only while this tab is on screen (and while it fades), to keep the shell light
                Loader {
                    anchors.fill: parent
                    active: parent.visible
                    sourceComponent: Component {
                        Item {
                            Column {
                                x: 168; y: 66
                                width: 528; spacing: 5
                                Text {
                                    text: ((win.player ? win.player.identity : "Media") + " · " + (win.svc.playing ? "now playing" : "paused")).toUpperCase()
                                    color: Theme.accent; font { family: Theme.font; pixelSize: 11; weight: Font.Bold; letterSpacing: 1 }
                                }
                                Text {
                                    width: parent.width; elide: Text.ElideRight
                                    text: win.player ? (win.player.trackTitle || "Unknown track") : "Nothing playing"
                                    color: Theme.ink; font { family: Theme.font; pixelSize: 22; weight: Font.Bold }
                                }
                                Text {
                                    width: parent.width; elide: Text.ElideRight
                                    text: win.player ? [win.player.trackArtist, win.player.trackAlbum].filter(s => s).join(" · ") : "Start a song in any player"
                                    color: Theme.ink2; font { family: Theme.font; pixelSize: 13 }
                                }
                                Item { width: 1; height: 10 }

                                // wavy seek bar: the played part is a moving sine wave, the rest a flat line; drag to seek
                                Item {
                                    id: seek
                                    width: 528; height: 18
                                    property real phase: 0
                                    property real amp: win.svc.playing ? 3.2 : 0
                                    property real dragFrac: -1
                                    readonly property real frac: dragFrac >= 0 ? dragFrac
                                        : (win.player && win.player.length > 0 ? Math.min(1, win.player.position / win.player.length) : 0)
                                    Behavior on amp { NumberAnimation { duration: 400 } }
                                    onFracChanged: wave.requestPaint()
                                    onAmpChanged: wave.requestPaint()
                                    Timer { running: win.open && win.tab === "media" && win.svc.playing; interval: 33; repeat: true; onTriggered: { seek.phase -= 0.13; wave.requestPaint(); } }
                                    Canvas {
                                        id: wave
                                        anchors.fill: parent
                                        onPaint: {
                                            const c = getContext("2d"); c.reset();
                                            const mid = height / 2, x = seek.frac * width;
                                            c.lineCap = "round"; c.lineWidth = 3;
                                            c.strokeStyle = Theme.accent.toString();
                                            c.beginPath(); c.moveTo(1, mid);
                                            for (let i = 2; i <= Math.max(2, x - 6); i += 2) c.lineTo(i, mid + seek.amp * Math.sin(i / 18 * 2 * Math.PI + seek.phase));
                                            c.stroke();
                                            c.strokeStyle = "rgba(255,255,255,0.18)";
                                            c.beginPath(); c.moveTo(Math.min(width, x + 9), mid); c.lineTo(width - 1, mid); c.stroke();
                                        }
                                    }
                                    Rectangle {
                                        x: seek.frac * seek.width - 7; y: 2; width: 14; height: 14; radius: 7
                                        color: "white"
                                        scale: seekArea.containsMouse || seekArea.pressed ? 1.3 : 1
                                        Behavior on scale { NumberAnimation { duration: 150 } }
                                    }
                                    MouseArea {
                                        id: seekArea
                                        anchors.fill: parent; anchors.margins: -6
                                        hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        enabled: !!win.player && win.player.canSeek
                                        function at(mx) { return Math.max(0, Math.min(1, (mx - 6) / seek.width)); }
                                        onPressed: m => seek.dragFrac = at(m.x)
                                        onPositionChanged: m => { if (pressed) seek.dragFrac = at(m.x); }
                                        onReleased: { if (win.player) win.player.position = seek.dragFrac * win.player.length; seek.dragFrac = -1; }
                                    }
                                }
                                Item {
                                    width: 528; height: 12
                                    Text { text: win.player ? win.svc.fmt(seek.frac * win.player.length) : "0:00"; color: Theme.ink2; font { family: Theme.font; pixelSize: 11 } }
                                    Text {
                                        anchors.right: parent.right
                                        text: win.player ? "-" + win.svc.fmt(win.player.length - seek.frac * win.player.length) : "-0:00"
                                        color: Theme.ink2; font { family: Theme.font; pixelSize: 11 }
                                    }
                                }
                            }

                            // controls, left; volume, right
                            Row {
                                x: 32; y: 222; height: 52
                                spacing: 30
                                CtlButton { icon: "shuffle"; on: !!win.player && win.player.shuffle; onClicked: if (win.player && win.player.shuffleSupported) win.player.shuffle = !win.player.shuffle }
                                CtlButton { icon: "prev"; onClicked: if (win.player) win.player.previous() }
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 50; height: 50; radius: 25
                                    color: Theme.accent
                                    scale: ppTap.pressed ? 0.93 : 1
                                    Behavior on scale { NumberAnimation { duration: 120 } }
                                    Icon { anchors.centerIn: parent; name: win.svc.playing ? "pause" : "play"; size: 20; color: "#0a0a0a" }
                                    TapHandler { id: ppTap; onTapped: if (win.player) win.player.togglePlaying() }
                                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                                }
                                CtlButton { icon: "next"; onClicked: if (win.player) win.player.next() }
                                CtlButton {
                                    icon: "repeat"
                                    on: !!win.player && win.player.loopState !== 0
                                    onClicked: if (win.player && win.player.loopSupported) win.player.loopState = (win.player.loopState + 1) % 3
                                }
                            }
                            Row {
                                anchors { right: parent.right; rightMargin: 24 }
                                y: 240; spacing: 12
                                Icon { anchors.verticalCenter: parent.verticalCenter; name: win.svc.muted ? "mute" : "vol"; size: 16; color: Theme.ink; opacity: 0.8 }
                                Slider { anchors.verticalCenter: parent.verticalCenter; width: 200; value: win.svc.volume; onMoved: v => win.svc.setVolume(v) }
                                Text { anchors.verticalCenter: parent.verticalCenter; width: 34; text: Math.round(win.svc.volume * 100) + "%"; color: Theme.ink2; font { family: Theme.font; pixelSize: 11 } }
                            }
                        }
                    }
                }
            }

            // ---- calendar: today, a picked day's agenda, or one event's details ----
            Layer {
                shown: win.tab === "calendar"
                // built only while this tab is on screen (and while it fades), to keep the shell light
                Loader {
                    anchors.fill: parent
                    active: parent.visible
                    sourceComponent: Component {
                        Item {

                            // today: the clock, the date and what is coming up
                            Layer {
                                shown: !win.calDay && !win.calEvent
                                Column {
                                    x: 28; y: 70; spacing: 8
                                    Row {
                                        spacing: 8
                                        Text { id: bigTime; text: Qt.formatTime(clock.date, "HH:mm"); color: Theme.ink; font { family: Theme.font; pixelSize: 64; weight: Font.Bold } }
                                        Text { anchors.baseline: bigTime.baseline; text: Qt.formatTime(clock.date, "ss"); color: Theme.accent; font { family: Theme.font; pixelSize: 18; weight: Font.Bold } }
                                    }
                                    Text { text: Qt.formatDate(clock.date, "dddd, d MMMM"); color: Theme.ink; font { family: Theme.font; pixelSize: 18; weight: Font.DemiBold } }
                                    Text {
                                        readonly property int day: Math.round((new Date(clock.date.getFullYear(), clock.date.getMonth(), clock.date.getDate()) - new Date(clock.date.getFullYear(), 0, 1)) / 864e5) + 1
                                        text: "Week " + win.svc.isoWeek(clock.date) + "  ·  day " + day
                                        color: Theme.ink2; font { family: Theme.font; pixelSize: 13 }
                                    }
                                }
                                Column {
                                    x: 28; y: 212; width: 344; spacing: 2
                                    Text {
                                        visible: win.svc.upcoming.length === 0
                                        text: win.svc.events.length === 0 ? "No calendar connected" : "Nothing coming up"
                                        color: Theme.ink2; font { family: Theme.font; pixelSize: 12 }
                                    }
                                    Repeater {
                                        model: win.svc.upcoming.slice(0, 3)
                                        EventRow { width: 344; showDay: true }
                                    }
                                }
                            }

                            // a picked day: its events
                            Layer {
                                shown: !!win.calDay && !win.calEvent
                                Item {
                                    x: 28; y: 62; width: 344; height: 32
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: win.calDay ? Qt.formatDate(win.calDay, "dddd, d MMMM") : ""
                                        color: Theme.ink; font { family: Theme.font; pixelSize: 16; weight: Font.Bold }
                                    }
                                    Text {
                                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                        text: "Today"; color: todayHover.containsMouse ? Theme.accent : Theme.ink2
                                        font { family: Theme.font; pixelSize: 12; weight: Font.Medium }
                                        MouseArea { id: todayHover; anchors.fill: parent; anchors.margins: -6; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: win.calDay = null }
                                    }
                                }
                                Text {
                                    visible: dayList.count === 0
                                    x: 28; y: 110
                                    text: "No events"; color: Theme.ink2; font { family: Theme.font; pixelSize: 12 }
                                }
                                ListView {
                                    id: dayList
                                    x: 28; y: 100; width: 344; height: 186
                                    clip: true; spacing: 2
                                    boundsBehavior: Flickable.StopAtBounds
                                    model: win.calDay ? win.svc.eventsOn(win.calDay) : []
                                    delegate: EventRow { width: dayList.width; showDay: false }
                                }
                            }

                            MonthCalendar {
                                visible: !win.calEvent
                                x: 400; y: 62; width: 296
                                today: clock.date
                                marks: win.svc.eventDays
                                selected: win.calDay
                                onPicked: day => win.calDay = day
                            }

                            // one event: everything the calendar knows about it
                            Layer {
                                shown: !!win.calEvent
                                readonly property var e: win.calEvent || ({})
                                Item {
                                    x: 24; y: 62; width: 672; height: 40
                                    Rectangle {
                                        width: 32; height: 32; radius: 10; anchors.verticalCenter: parent.verticalCenter
                                        color: evBack.containsMouse ? Theme.tile : "transparent"; border.color: Theme.line
                                        Text { anchors.centerIn: parent; text: "‹"; color: Theme.ink; font { family: Theme.font; pixelSize: 20; weight: Font.Bold } }
                                        MouseArea { id: evBack; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: win.calEvent = null }
                                    }
                                    Column {
                                        x: 44; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 44; spacing: 1
                                        Text { width: parent.width; elide: Text.ElideRight; text: win.calEvent ? win.calEvent.title : ""; color: Theme.ink; font { family: Theme.font; pixelSize: 16; weight: Font.Bold } }
                                        Text {
                                            width: parent.width; elide: Text.ElideRight
                                            text: win.calEvent ? win.svc.eventSpan(win.calEvent) + "  ·  " + win.calEvent.cal : ""
                                            color: Theme.accent; font { family: Theme.font; pixelSize: 11; weight: Font.Bold }
                                        }
                                    }
                                }
                                // location and description (scrolls)
                                Flickable {
                                    id: evText
                                    x: 24; y: 112; width: 400; height: 172
                                    clip: true; contentHeight: evCol.implicitHeight
                                    boundsBehavior: Flickable.StopAtBounds
                                    Column {
                                        id: evCol
                                        width: evText.width - 10; spacing: 10
                                        Row {
                                            visible: !!(win.calEvent && win.calEvent.location)
                                            spacing: 8
                                            Text { text: "⌖"; color: Theme.accent; font { family: Theme.font; pixelSize: 13 } }
                                            Text { width: evCol.width - 24; wrapMode: Text.Wrap; text: win.calEvent ? win.calEvent.location : ""; color: Theme.ink; font { family: Theme.font; pixelSize: 12 } }
                                        }
                                        Text {
                                            width: evCol.width; wrapMode: Text.Wrap
                                            text: win.calEvent && win.calEvent.description ? win.calEvent.description : "No description"
                                            color: win.calEvent && win.calEvent.description ? Theme.ink2 : Qt.rgba(1, 1, 1, 0.35)
                                            font { family: Theme.font; pixelSize: 12 }
                                            lineHeight: 1.15
                                        }
                                    }
                                    Rectangle {
                                        visible: evText.contentHeight > evText.height
                                        x: evText.width - 3; width: 3; radius: 2
                                        y: evText.visibleArea.yPosition * evText.height
                                        height: evText.visibleArea.heightRatio * evText.height
                                        color: Theme.alpha(Theme.accent, 0.6)
                                    }
                                }
                                // links, attachments and people
                                Flickable {
                                    id: evSide
                                    x: 444; y: 112; width: 252; height: 172
                                    clip: true; contentHeight: sideCol.implicitHeight
                                    boundsBehavior: Flickable.StopAtBounds
                                    Column {
                                        id: sideCol
                                        width: evSide.width; spacing: 6
                                        Repeater {
                                            model: win.calEvent ? win.calEvent.links.concat(win.calEvent.attachments.map(a => ({ text: "📎 " + a.name, url: a.url }))) : []
                                            Rectangle {
                                                required property var modelData
                                                required property int index
                                                width: sideCol.width; height: 34; radius: 11
                                                color: index === 0 && modelData.text.indexOf("Join") === 0 ? Theme.accent : linkHover.containsMouse ? Qt.rgba(1, 1, 1, 0.08) : Theme.tile
                                                border.color: Theme.line
                                                Text {
                                                    anchors { left: parent.left; leftMargin: 12; right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                                                    elide: Text.ElideRight
                                                    text: modelData.text
                                                    color: parent.color === Theme.accent ? "#0a0a0a" : Theme.ink
                                                    font { family: Theme.font; pixelSize: 12; weight: Font.DemiBold }
                                                }
                                                MouseArea {
                                                    id: linkHover; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                    onClicked: { Quickshell.execDetached(["xdg-open", modelData.url]); win.open = false; }
                                                }
                                            }
                                        }
                                        Text {
                                            visible: !!(win.calEvent && (win.calEvent.organizer || win.calEvent.attendees.length))
                                            topPadding: 4
                                            text: "PEOPLE"; color: Theme.ink2; font { family: Theme.font; pixelSize: 10; weight: Font.Bold; letterSpacing: 1 }
                                        }
                                        Repeater {
                                            model: win.calEvent ? [win.calEvent.organizer].concat(win.calEvent.attendees.filter(a => a !== win.calEvent.organizer)).filter(x => x) : []
                                            Text {
                                                required property string modelData
                                                required property int index
                                                width: sideCol.width; elide: Text.ElideRight
                                                text: modelData + (index === 0 && win.calEvent.organizer ? "  · organiser" : "")
                                                color: Theme.ink; font { family: Theme.font; pixelSize: 12 }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ---- system ----
            Layer {
                shown: win.tab === "system"
                // built only while this tab is on screen (and while it fades), to keep the shell light
                Loader {
                    anchors.fill: parent
                    active: parent.visible
                    sourceComponent: Component {
                        Item {
                            // the toggles, meters and tray
                            Layer {
                                shown: win.sub === ""
                                Column {
                                    x: 24; y: 66; width: 320; spacing: 12
                                    Column {
                                        width: 320; spacing: 6
                                        StatLabel { width: 320; label: "CPU"; value: win.svc.cpu + "%" }
                                        Canvas {
                                            id: spark
                                            width: 320; height: 34
                                            onVisibleChanged: if (visible) requestPaint()
                                            Connections { target: win.svc; function onCpuHistoryChanged() { if (win.open && win.tab === "system") spark.requestPaint(); } }
                                            onPaint: {
                                                const c = getContext("2d"); c.reset();
                                                const h = win.svc.cpuHistory; if (h.length < 2) return;
                                                c.strokeStyle = Theme.accent.toString(); c.lineWidth = 1.6; c.lineJoin = "round";
                                                c.beginPath();
                                                h.forEach((v, i) => { const x = i * width / (h.length - 1), y = height - 2 - (height - 4) * v / 100; i ? c.lineTo(x, y) : c.moveTo(x, y); });
                                                c.stroke();
                                            }
                                        }
                                    }
                                    Meter { width: 320; label: "Memory"; value: win.svc.memUsed + " / " + win.svc.memTotal + " GB"; frac: win.svc.memPct / 100 }
                                    Meter { width: 320; label: "Temp"; value: win.svc.temp + "°C"; frac: Math.min(1, win.svc.temp / 100) }
                                    Meter {
                                        width: 320; label: "Battery"
                                        value: win.svc.batteryPct + "%" + (win.svc.charging ? " · charging" : win.svc.timeToEmpty > 0 ? " · " + Math.floor(win.svc.timeToEmpty / 3600) + "h " + Math.floor(win.svc.timeToEmpty % 3600 / 60) + "m left" : "")
                                        frac: Math.max(0, win.svc.batteryPct) / 100
                                    }
                                }
                                Grid {
                                    x: 376; y: 66
                                    columns: 2; spacing: 8
                                    Toggle { label: "Wi-Fi"; icon: "wifi"; on: win.svc.wifiOn; page: "wifi"; onClicked: win.svc.setWifi(!win.svc.wifiOn) }
                                    Toggle { label: "Bluetooth"; icon: "bt"; on: win.svc.btOn; page: "bt"; onClicked: win.svc.setBt(!win.svc.btOn) }
                                    Toggle { label: "Focus"; icon: "moon"; on: win.svc.focus; onClicked: win.svc.focus = !win.svc.focus }
                                    Toggle {
                                        id: night
                                        label: "Night light"; icon: "night"; on: nightOn
                                        property bool nightOn: false
                                        onClicked: { nightOn = !nightOn; Quickshell.execDetached(["qdbus6", "org.kde.KWin", "/org/kde/KWin/NightLight", "org.kde.KWin.NightLight." + (nightOn ? "preview" : "stopPreview"), "3400"]); }
                                    }
                                }
                                Row {
                                    x: 376; y: 162; spacing: 8
                                    Toggle {
                                        label: "Power saver"; icon: "leaf"; on: win.svc.powerSaver
                                        onClicked: win.svc.setPowerSaver(!win.svc.powerSaver)
                                    }
                                    // the keyboard's lights (neon-keyboard): click switches them, › opens the Keyboard page
                                    Toggle {
                                        label: "Keyboard"; icon: "keyboard"; page: "keyboard"
                                        on: !!win.svc.kb.connected && (win.svc.kb.effect > 0 || win.svc.kb.live)
                                        onClicked: win.svc.kbRun(["effect", on ? "0" : String(win.svc.kbLastEffect)])
                                    }
                                }

                                // tray apps (left click: open, middle: secondary action, right: menu) and lock
                                Rectangle {
                                    x: 376; y: 214; width: 308; height: 44; radius: 14
                                    color: Theme.tile; border.color: Theme.line
                                    Text {
                                        visible: SystemTray.items.values.length === 0
                                        x: 14; anchors.verticalCenter: parent.verticalCenter
                                        text: "No tray apps"; color: Theme.ink2; font { family: Theme.font; pixelSize: 12 }
                                    }
                                    Row {
                                        x: 14; anchors.verticalCenter: parent.verticalCenter
                                        spacing: 14
                                        Repeater {
                                            model: SystemTray.items
                                            Item {
                                                id: trayItem
                                                required property var modelData
                                                width: 18; height: 18
                                                Image {
                                                    anchors.fill: parent
                                                    source: trayItem.modelData.icon
                                                    sourceSize: Qt.size(36, 36)
                                                    opacity: trayHover.hovered ? 1 : 0.8
                                                }
                                                HoverHandler { id: trayHover; cursorShape: Qt.PointingHandCursor }
                                                MouseArea {
                                                    anchors.fill: parent
                                                    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                                                    onClicked: m => {
                                                        const it = trayItem.modelData;
                                                        if (m.button === Qt.RightButton || it.onlyMenu) {
                                                            const p = mapToItem(win.contentItem, 0, height + 8);
                                                            if (it.hasMenu) it.display(win, p.x, p.y);
                                                        } else if (m.button === Qt.MiddleButton) it.secondaryActivate();
                                                        else it.activate();
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    Rectangle {
                                        anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                                        width: 76; height: 32; radius: 10
                                        color: lockHover.hovered ? Theme.alpha(Theme.accent, 0.14) : "transparent"
                                        border.color: lockHover.hovered ? Theme.alpha(Theme.accent, 0.4) : Theme.line
                                        Row {
                                            anchors.centerIn: parent; spacing: 6
                                            Icon { anchors.verticalCenter: parent.verticalCenter; name: "lock"; size: 14; color: lockHover.hovered ? Theme.accent : Theme.ink }
                                            Text { anchors.verticalCenter: parent.verticalCenter; text: "Lock"; color: lockHover.hovered ? Theme.accent : Theme.ink; font { family: Theme.font; pixelSize: 12; weight: Font.Medium } }
                                        }
                                        HoverHandler { id: lockHover; cursorShape: Qt.PointingHandCursor }
                                        TapHandler { onTapped: { win.open = false; Quickshell.execDetached(["loginctl", "lock-session"]); } }
                                    }
                                }
                            }

                            // ---- Wi-Fi page ----
                            Layer {
                                shown: win.sub === "wifi"
                                PageHeader {
                                    title: "Wi-Fi"
                                    sub: { const a = win.svc.wifiNetworks.filter(n => n.active)[0]; return !win.svc.wifiOn ? "Off" : a ? "Connected to " + a.ssid : "Not connected"; }
                                    on: win.svc.wifiOn
                                    settings: "kcm_networkmanagement"
                                    onSwitched: win.svc.setWifi(!win.svc.wifiOn)
                                }
                                Text {
                                    visible: !win.svc.wifiOn || win.svc.wifiNetworks.length === 0
                                    x: 24; y: 120
                                    text: win.svc.wifiOn ? "Looking for networks…" : "Wi-Fi is off"
                                    color: Theme.ink2; font { family: Theme.font; pixelSize: 13 }
                                }
                                ListView {
                                    id: netList
                                    visible: win.svc.wifiOn
                                    x: 24; y: 106; width: 672
                                    height: win.joinSsid ? 120 : 178
                                    clip: true; spacing: 6
                                    boundsBehavior: Flickable.StopAtBounds
                                    model: win.svc.wifiNetworks
                                    delegate: QuickRow {
                                        required property var modelData
                                        width: netList.width
                                        icon: "wifi"
                                        iconOpacity: 0.35 + 0.65 * modelData.signal / 100
                                        title: modelData.ssid
                                        secure: modelData.secure
                                        active: modelData.active
                                        label: win.svc.wifiBusy === modelData.ssid ? "Connecting…"
                                             : win.svc.wifiError === modelData.ssid ? (modelData.secure ? "Wrong password?" : "Couldn't connect")
                                             : modelData.active ? (hovered ? "Disconnect" : "Connected")
                                             : modelData.saved ? "Saved" : ""
                                        warn: win.svc.wifiError === modelData.ssid
                                        onTapped: {
                                            if (modelData.active) win.svc.wifiDisconnect();
                                            else if (modelData.secure && (!modelData.saved || win.svc.wifiError === modelData.ssid)) { win.joinSsid = modelData.ssid; pw.text = ""; pw.forceActiveFocus(); }
                                            else win.svc.wifiConnect(modelData);
                                        }
                                    }
                                }
                                // password for a new secured network
                                Rectangle {
                                    visible: win.joinSsid !== ""
                                    x: 24; y: 236; width: 672; height: 44; radius: 14
                                    color: Theme.tile; border.color: pw.activeFocus ? Theme.alpha(Theme.accent, 0.5) : Theme.line
                                    Icon { x: 14; anchors.verticalCenter: parent.verticalCenter; name: "lock"; size: 14; color: Theme.accent }
                                    TextInput {
                                        id: pw
                                        x: 38; anchors.verticalCenter: parent.verticalCenter; width: 420
                                        echoMode: showPw.on ? TextInput.Normal : TextInput.Password
                                        passwordCharacter: "■"
                                        color: Theme.ink; selectionColor: Theme.alpha(Theme.accent, 0.4)
                                        font { family: Theme.font; pixelSize: 13 }
                                        onActiveFocusChanged: win.typing = activeFocus
                                        onAccepted: join()
                                        Keys.onEscapePressed: win.joinSsid = ""
                                        function join() {
                                            const n = win.svc.wifiNetworks.filter(x => x.ssid === win.joinSsid)[0];
                                            if (n && text.length) win.svc.wifiConnect(n, text);
                                            text = ""; win.joinSsid = ""; focus = false;
                                        }
                                        Text {
                                            visible: !pw.text.length
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: "Password for " + win.joinSsid
                                            color: Theme.ink2; font: pw.font
                                        }
                                    }
                                    Row {
                                        anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                                        spacing: 6
                                        SmallButton { id: showPw; property bool on: false; label: on ? "Hide" : "Show"; onClicked: on = !on }
                                        SmallButton { label: "Cancel"; onClicked: { pw.text = ""; win.joinSsid = ""; } }
                                        SmallButton { label: "Join"; primary: true; onClicked: pw.join() }
                                    }
                                }
                            }

                            // ---- Bluetooth page ----
                            Layer {
                                shown: win.sub === "bt"
                                PageHeader {
                                    title: "Bluetooth"
                                    sub: { const c = win.svc.btList.filter(d => d.connected).map(d => d.name); return !win.svc.btOn ? "Off" : c.length ? "Connected to " + c.join(", ") : "Looking for devices…"; }
                                    on: win.svc.btOn
                                    settings: "kcm_bluetooth"
                                    onSwitched: win.svc.setBt(!win.svc.btOn)
                                }
                                Text {
                                    visible: !win.svc.btOn || win.svc.btList.length === 0
                                    x: 24; y: 120
                                    text: win.svc.btOn ? "No devices yet. Put yours in pairing mode." : "Bluetooth is off"
                                    color: Theme.ink2; font { family: Theme.font; pixelSize: 13 }
                                }
                                ListView {
                                    id: btListView
                                    visible: win.svc.btOn
                                    x: 24; y: 106; width: 672; height: 178
                                    clip: true; spacing: 6
                                    boundsBehavior: Flickable.StopAtBounds
                                    model: win.svc.btList
                                    delegate: QuickRow {
                                        required property var modelData
                                        width: btListView.width
                                        icon: "bt"
                                        title: modelData.name
                                        active: modelData.connected
                                        label: win.svc.btBusy === modelData.mac ? (modelData.connected ? "Disconnecting…" : modelData.paired ? "Connecting…" : "Pairing…")
                                             : modelData.connected ? (hovered ? "Disconnect" : "Connected")
                                             : modelData.paired ? (hovered ? "Connect" : "Paired") : "Pair"
                                        onTapped: win.svc.btToggle(modelData)
                                    }
                                }
                            }

                            // ---- Keyboard page: the Redragon's lights (bin/neon-keyboard) ----
                            Layer {
                                id: kbPage
                                shown: win.sub === "keyboard"
                                onShownChanged: if (shown) win.svc.kbRefresh()
                                readonly property var kb: win.svc.kb
                                readonly property var effects: [["Steady", 1], ["Breathe", 2], ["Spectrum", 3], ["Circles", 17], ["Sine", 13],
                                    ["Ripple", 7], ["Reactive", 12], ["Stars", 8], ["Raindrops", 5], ["Snake", 10], ["Stream", 11],
                                    ["Waterfall", 16], ["Windmill", 15], ["Scan", 14], ["Storm", 18], ["Fade", 9], ["Flash", 4]]
                                // [shown on screen, sent to the LEDs (full saturation, so it does not wash out)]
                                readonly property var swatches: [["#ff4d4d", "#ff0000"], ["#ff8a3d", "#ff2a00"], ["#ffd23d", "#ff9000"],
                                    ["#4dff6a", "#00ff20"], ["#3dfff0", "#00ffd0"], ["#3d7bff", "#0030ff"], ["#a64dff", "#8000ff"],
                                    ["#ff4d9a", "#ff0060"], ["#ffffff", "#ffffff"]]
                                readonly property int effect: kb.effect > 0 && kb.effect <= 18 ? kb.effect : win.svc.kbLastEffect
                                function name(e) { const f = effects.filter(x => x[1] === e)[0]; return f ? f[0] : "Effect " + e; }
                                function set(extra) {           // the chosen effect with a change; ends a mirror first
                                    if (kb.mirror) win.svc.kbMirror(0);
                                    win.svc.kbRun(["effect", String(effect)].concat(extra));
                                }
                                PageHeader {
                                    title: "Keyboard"
                                    sub: !kbPage.kb.connected ? "Not connected · lights can be set over the USB cable"
                                       : kbPage.kb.mirror ? "Showing the " + (kbPage.kb.mirror === 1 ? "laptop" : "external") + " screen live"
                                       : kbPage.kb.live ? "Showing Spotify's cover · " + kbPage.name(kbPage.kb.effect) + " after"
                                       : kbPage.kb.effect === 0 ? "Off"
                                       : kbPage.name(kbPage.kb.effect) + (kbPage.kb.rainbow ? " · rainbow" : "")
                                    on: !!kbPage.kb.connected && kbPage.kb.effect > 0
                                    onSwitched: win.svc.kbRun(["effect", on ? "0" : String(win.svc.kbLastEffect)])
                                }
                                Text {
                                    visible: !kbPage.kb.connected
                                    x: 24; y: 120
                                    text: "Plug the keyboard in with its cable. On the 2.4G receiver or Bluetooth it keeps the last setting."
                                    color: Theme.ink2; font { family: Theme.font; pixelSize: 13 }
                                }
                                Item {
                                    visible: !!kbPage.kb.connected
                                    anchors.fill: parent
                                    // effects: one scrolling row
                                    Text { x: 24; y: 110; text: "EFFECT"; color: Theme.ink2; font { family: Theme.font; pixelSize: 10; weight: Font.Bold; letterSpacing: 1.5 } }
                                    ListView {
                                        id: fxList
                                        x: 100; y: 102; width: 596; height: 30
                                        orientation: ListView.Horizontal; spacing: 6; clip: true
                                        boundsBehavior: Flickable.StopAtBounds
                                        model: kbPage.effects
                                        delegate: Chip {
                                            required property var modelData
                                            label: modelData[0]
                                            on: !kbPage.kb.mirror && kbPage.kb.effect === modelData[1]
                                            onClicked: { if (kbPage.kb.mirror) win.svc.kbMirror(0); win.svc.kbRun(["effect", String(modelData[1])]); }
                                        }
                                        WheelHandler { onWheel: e => fxList.flick(e.angleDelta.y * 8, 0) }
                                    }
                                    // colours
                                    Text { x: 24; y: 154; text: "COLOUR"; color: Theme.ink2; font { family: Theme.font; pixelSize: 10; weight: Font.Bold; letterSpacing: 1.5 } }
                                    Row {
                                        x: 100; y: 146; spacing: 6
                                        Chip { label: "Accent"; dot: Theme.accent; on: false; onClicked: kbPage.set(["--color", "accent"]) }
                                        Chip { label: "Rainbow"; on: !kbPage.kb.mirror && kbPage.kb.rainbow; onClicked: kbPage.set(["--color", "rainbow"]) }
                                        Repeater {
                                            model: kbPage.swatches
                                            Rectangle {
                                                required property var modelData
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: 26; height: 26; radius: 13
                                                color: modelData[0]
                                                border.width: 2
                                                border.color: !kbPage.kb.rainbow && kbPage.kb.rgb === modelData[1] ? Theme.ink : swHover.hovered ? Qt.rgba(1, 1, 1, 0.5) : "transparent"
                                                HoverHandler { id: swHover; cursorShape: Qt.PointingHandCursor }
                                                TapHandler { onTapped: kbPage.set(["--color", modelData[1]]) }
                                            }
                                        }
                                    }
                                    // brightness and speed: 5 steps each (0-4)
                                    Column {
                                        x: 24; y: 192; width: 320; spacing: 8
                                        StatLabel { width: parent.width; label: "Brightness"; value: (kbPage.kb.bright || 0) + " / 4" }
                                        Slider { width: parent.width; value: (kbPage.kb.bright || 0) / 4; onMoved: v => { const n = Math.round(v * 4); if (n !== kbPage.kb.bright) { win.svc.kb = Object.assign({}, kbPage.kb, { bright: n }); kbPage.set(["--bright", String(n)]); } } }
                                    }
                                    Column {
                                        x: 376; y: 192; width: 320; spacing: 8
                                        StatLabel { width: parent.width; label: "Speed"; value: (kbPage.kb.speed || 0) + " / 4" }
                                        Slider { width: parent.width; value: (kbPage.kb.speed || 0) / 4; onMoved: v => { const n = Math.round(v * 4); if (n !== kbPage.kb.speed) { win.svc.kb = Object.assign({}, kbPage.kb, { speed: n }); kbPage.set(["--speed", String(n)]); } } }
                                    }
                                    // live modes: colours streamed from the computer, nothing saved on the keyboard
                                    Text { x: 24; y: 250; text: "LIVE"; color: Theme.ink2; font { family: Theme.font; pixelSize: 10; weight: Font.Bold; letterSpacing: 1.5 } }
                                    Row {
                                        x: 100; y: 242; spacing: 6
                                        Chip { label: "Spotify covers"; on: kbPage.kb.spotify !== false; onClicked: win.svc.kbRun(["spotify", on ? "off" : "on"]) }
                                        Chip { label: "Mirror laptop screen"; on: kbPage.kb.mirror === 1; onClicked: { if (kbPage.kb.mirror) win.svc.kbMirror(0); if (!on) win.svc.kbMirror(1); } }
                                        Chip { label: "Mirror external screen"; on: kbPage.kb.mirror === 2; onClicked: { if (kbPage.kb.mirror) win.svc.kbMirror(0); if (!on) win.svc.kbMirror(2); } }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ---- alerts: every notification, newest first ----
            Layer {
                shown: win.tab === "alerts"
                // built only while this tab is on screen (and while it fades), to keep the shell light
                Loader {
                    anchors.fill: parent
                    active: parent.visible
                    sourceComponent: Component {
                        Item {
                            Column {
                                visible: win.svc.notifications.length === 0
                                anchors { horizontalCenter: parent.horizontalCenter }
                                y: 128; spacing: 8
                                Icon { anchors.horizontalCenter: parent.horizontalCenter; name: "bell"; size: 26; color: Theme.ink2 }
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: win.svc.focus ? "No notifications · Focus is on" : "No notifications"
                                    color: Theme.ink2; font { family: Theme.font; pixelSize: 13 }
                                }
                            }
                            ListView {
                                id: noteList
                                x: 24; y: 64; width: 672; height: 218
                                clip: true; spacing: 8
                                boundsBehavior: Flickable.StopAtBounds
                                model: win.svc.notifications
                                delegate: NoteCard { width: noteList.width - 8 }
                                // a thin scrollbar once the list is longer than the space
                                Rectangle {
                                    visible: noteList.contentHeight > noteList.height
                                    x: noteList.width - 3; width: 3; radius: 2
                                    y: noteList.visibleArea.yPosition * noteList.height
                                    height: noteList.visibleArea.heightRatio * noteList.height
                                    color: Theme.alpha(Theme.accent, 0.6)
                                }
                            }
                        }
                    }
                }
            }

            // ---- walls: the live wallpaper catalog ----
            Layer {
                shown: win.tab === "walls"
                // built only while this tab is on screen (and while it fades), to keep the shell light
                Loader {
                    anchors.fill: parent
                    active: parent.visible
                    sourceComponent: Component {
                        Item {
                            // where a pick goes, skip, shuffle, add
                            Row {
                                x: 24; y: 64; spacing: 8
                                Rectangle {
                                    width: segRow.implicitWidth + 8; height: 30; radius: 10
                                    color: Theme.tile; border.color: Theme.line
                                    Row {
                                        id: segRow
                                        anchors.centerIn: parent; spacing: 2
                                        Repeater {
                                            model: [{ k: "desktop", t: "Desktop" }, { k: "lock", t: "Lock" }, { k: "both", t: "Both" }]
                                            Rectangle {
                                                required property var modelData
                                                readonly property bool on: win.wallTarget === modelData.k
                                                width: segText.implicitWidth + 18; height: 24; radius: 8
                                                color: on ? Theme.alpha(Theme.accent, 0.18) : segHover.containsMouse ? Qt.rgba(1, 1, 1, 0.06) : "transparent"
                                                Text { id: segText; anchors.centerIn: parent; text: modelData.t; color: parent.on ? Theme.accent : Theme.ink2; font { family: Theme.font; pixelSize: 11; weight: Font.DemiBold } }
                                                MouseArea { id: segHover; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: win.wallTarget = modelData.k }
                                            }
                                        }
                                    }
                                }
                                SmallButton { label: "Next ›"; onClicked: win.svc.nextWallpaper() }
                                SmallButton {
                                    label: win.svc.shuffleMinutes > 0 ? "Shuffle · " + win.svc.shuffleMinutes + " min" : "Shuffle off"
                                    primary: win.svc.shuffleMinutes > 0
                                    onClicked: win.svc.setShuffle(!(win.svc.shuffleMinutes > 0))
                                }
                                SmallButton {
                                    label: "Sort · " + win.svc.wallSorts[win.svc.wallSort]
                                    onClicked: { win.svc.wallSort = (win.svc.wallSort + 1) % 4; wallGrid.positionViewAtBeginning(); }
                                }
                            }
                            SmallButton {
                                x: 696 - width; y: 64
                                label: win.svc.addingWall ? "Adding…" : "+ Add video"
                                onClicked: win.svc.addWall()
                            }
                            Text {
                                visible: win.svc.catalog.length === 0
                                anchors.horizontalCenter: parent.horizontalCenter; y: 170
                                text: "No live wallpapers yet · + Add video"
                                color: Theme.ink2; font { family: Theme.font; pixelSize: 13 }
                            }
                            GridView {
                                id: wallGrid
                                x: 24; y: 104; width: 672; height: 182
                                clip: true
                                cellWidth: 168; cellHeight: 102
                                boundsBehavior: Flickable.StopAtBounds
                                model: win.svc.catalog
                                delegate: Item {
                                    id: wt
                                    required property var modelData
                                    readonly property bool onDesktop: modelData.url === win.svc.desktopWall
                                    readonly property bool onLock: modelData.url === win.svc.lockWall
                                    width: 160; height: 94
                                    HoverHandler { id: wtHover; cursorShape: Qt.PointingHandCursor }
                                    Rectangle {
                                        anchors.fill: parent; radius: 12; clip: true
                                        color: Theme.tile
                                        Image {
                                            anchors.fill: parent
                                            source: wt.modelData.still
                                            sourceSize: Qt.size(320, 188)
                                            fillMode: Image.PreserveAspectCrop
                                            asynchronous: true
                                        }
                                        Rectangle {     // name over a soft shade
                                            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                                            height: 26
                                            gradient: Gradient { GradientStop { position: 0; color: "transparent" } GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0.75) } }
                                            Text {
                                                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 6 }
                                                elide: Text.ElideRight
                                                text: wt.modelData.name
                                                color: Theme.ink; font { family: Theme.font; pixelSize: 10; weight: Font.DemiBold }
                                            }
                                        }
                                    }
                                    Rectangle {     // outline: accent when on a screen, softer on hover
                                        anchors.fill: parent; radius: 12; color: "transparent"
                                        border.width: wt.onDesktop || wt.onLock ? 2 : 1
                                        border.color: wt.onDesktop || wt.onLock ? Theme.accent : wtHover.hovered ? Theme.alpha(Theme.accent, 0.5) : Theme.line
                                    }
                                    Row {           // where it is showing now
                                        x: 6; y: 6; spacing: 4
                                        Repeater {
                                            model: (wt.onDesktop ? ["DESKTOP"] : []).concat(wt.onLock ? ["LOCK"] : [])
                                            Rectangle {
                                                required property string modelData
                                                width: badgeText.implicitWidth + 10; height: 16; radius: 5; color: Theme.accent
                                                Text { id: badgeText; anchors.centerIn: parent; text: modelData; color: "#0a0a0a"; font { family: Theme.font; pixelSize: 8; weight: Font.Bold; letterSpacing: 1 } }
                                            }
                                        }
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        onClicked: win.svc.setWall(wt.modelData.url, win.wallTarget)
                                    }
                                    Rectangle {     // to the Trash
                                        visible: wtHover.hovered
                                        x: parent.width - 28; y: 6; width: 22; height: 22; radius: 8
                                        color: wtX.containsMouse ? Theme.danger : Qt.rgba(0, 0, 0, 0.6)
                                        Icon { anchors.centerIn: parent; name: "x"; size: 11; color: Theme.ink }
                                        MouseArea { id: wtX; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: win.svc.removeWall(wt.modelData.url) }
                                    }
                                }
                                Rectangle {
                                    visible: wallGrid.contentHeight > wallGrid.height
                                    x: wallGrid.width - 3; width: 3; radius: 2
                                    y: wallGrid.visibleArea.yPosition * wallGrid.height
                                    height: wallGrid.visibleArea.heightRatio * wallGrid.height
                                    color: Theme.alpha(Theme.accent, 0.6)
                                }
                            }
                        }
                    }
                }
            }

            // ---- clipboard history: click to copy again ----
            Layer {
                shown: win.tab === "clipboard"
                // built only while this tab is on screen (and while it fades), to keep the shell light
                Loader {
                    anchors.fill: parent
                    active: parent.visible
                    sourceComponent: Component {
                        Item {
                            Column {
                                visible: win.svc.clips.length === 0
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: 128; spacing: 8
                                Icon { anchors.horizontalCenter: parent.horizontalCenter; name: "clip"; size: 26; color: Theme.ink2 }
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: "Nothing copied yet · Meta+V opens this"
                                    color: Theme.ink2; font { family: Theme.font; pixelSize: 13 }
                                }
                            }
                            ListView {
                                id: clipList
                                x: 24; y: 64; width: 672; height: 218
                                clip: true; spacing: 6
                                boundsBehavior: Flickable.StopAtBounds
                                model: win.svc.clips
                                currentIndex: win.clipSel
                                onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
                                delegate: Rectangle {
                                    id: cr
                                    required property var modelData
                                    required property int index
                                    width: clipList.width - 8; height: 50; radius: 14
                                    readonly property bool picked: cr.index === win.clipSel
                                    color: picked ? Theme.alpha(Theme.accent, 0.14) : crRow.hovered ? Theme.alpha(Theme.accent, 0.08) : Theme.tile
                                    HoverHandler { id: crRow }      // the whole row, × included, so the × stays while you reach it
                                    border.color: picked ? Theme.alpha(Theme.accent, 0.7) : cr.index === 0 ? Theme.alpha(Theme.accent, 0.4) : Theme.line
                                    Text {
                                        x: 14; anchors.verticalCenter: parent.verticalCenter
                                        width: parent.width - 14 - 110
                                        text: cr.modelData.text.replace(/\s+/g, " ")
                                        elide: Text.ElideRight; maximumLineCount: 2; wrapMode: Text.Wrap
                                        color: Theme.ink; font { family: Theme.font; pixelSize: 12 }
                                    }
                                    Text {
                                        anchors { right: parent.right; rightMargin: crRow.hovered ? 44 : 14; verticalCenter: parent.verticalCenter }
                                        text: cr.index === 0 ? "copied" : win.svc.ago(cr.modelData.time)
                                        color: cr.index === 0 ? Theme.accent : Theme.ink2; font { family: Theme.font; pixelSize: 10; weight: Font.Medium }
                                    }
                                    MouseArea {
                                        id: crHover
                                        width: parent.width - 40; height: parent.height
                                        hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onEntered: win.clipSel = cr.index
                                        onClicked: { win.svc.copyClip(cr.modelData.text); win.open = false; }
                                    }
                                    Rectangle {
                                        visible: crRow.hovered
                                        x: parent.width - 36; anchors.verticalCenter: parent.verticalCenter
                                        width: 26; height: 26; radius: 9
                                        color: crX.containsMouse ? Theme.danger : Qt.rgba(1, 1, 1, 0.08)
                                        Icon { anchors.centerIn: parent; name: "x"; size: 12; color: Theme.ink }
                                        MouseArea { id: crX; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: win.svc.removeClip(cr.modelData.text) }
                                    }
                                }
                                Rectangle {
                                    visible: clipList.contentHeight > clipList.height
                                    x: clipList.width - 3; width: 3; radius: 2
                                    y: clipList.visibleArea.yPosition * clipList.height
                                    height: clipList.visibleArea.heightRatio * clipList.height
                                    color: Theme.alpha(Theme.accent, 0.6)
                                }
                            }
                        }
                    }
                }
            }

            // ---- shelf ----
            Layer {
                shown: win.tab === "shelf"
                // built only while this tab is on screen (and while it fades), to keep the shell light
                Loader {
                    anchors.fill: parent
                    active: parent.visible
                    sourceComponent: Component {
                        Item {
                            Rectangle {
                                visible: win.svc.shelf.length === 0
                                x: 24; y: 64; width: 672; height: 212; radius: 20
                                color: Theme.alpha(Theme.accent, 0.04); border.color: Theme.alpha(Theme.accent, 0.3)
                                Column {
                                    anchors.centerIn: parent; spacing: 10
                                    Icon { anchors.horizontalCenter: parent.horizontalCenter; name: "folder"; size: 28; color: Theme.accent }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: "Drop files here to keep them handy"; color: Theme.ink; font { family: Theme.font; pixelSize: 14; weight: Font.Medium } }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: "Drag them out again into any app"; color: Theme.ink2; font { family: Theme.font; pixelSize: 12 } }
                                }
                            }
                            Flow {
                                x: 24; y: 64; width: 672
                                spacing: 14
                                Repeater {
                                    model: win.svc.shelf
                                    ShelfTile {}
                                }
                            }
                        }
                    }
                }
            }
        }

        // ================= album art, shared by rest and media =================
        // One picture that grows from the pill into the media tab instead of swapping.
        Item {
            id: artBox
            readonly property bool atOpen: win.mode === "open" && win.tab === "media"
            readonly property bool atRest: win.mode === "rest" && win.live
            x: atOpen ? 24 : 14
            y: atOpen ? 66 : 7
            width: atOpen ? 120 : 24
            height: width
            opacity: atOpen || atRest ? 1 : 0
            visible: opacity > 0
            Behavior on x { SpringAnimation { spring: 4; damping: 0.6; epsilon: 0.3 } }
            Behavior on y { SpringAnimation { spring: 4; damping: 0.6; epsilon: 0.3 } }
            Behavior on width { SpringAnimation { spring: 4; damping: 0.6; epsilon: 0.3 } }
            Behavior on opacity { NumberAnimation { duration: 180 } }
            readonly property real r: width * 0.18

            Rectangle {
                anchors.fill: parent; radius: artBox.r
                color: "#0d1a14"
                Icon { visible: art.status !== Image.Ready; anchors.centerIn: parent; name: "music"; size: parent.width * 0.4; color: Theme.accent }
            }
            Image {
                id: art
                anchors.fill: parent
                source: win.player ? win.player.trackArtUrl : ""
                sourceSize: Qt.size(240, 240)
                fillMode: Image.PreserveAspectCrop
                visible: false
            }
            Item {
                id: artMask
                anchors.fill: parent
                layer.enabled: true
                visible: false
                Rectangle { anchors.fill: parent; radius: artBox.r }
            }
            MultiEffect {
                anchors.fill: parent
                visible: art.status === Image.Ready
                source: art
                maskEnabled: true
                maskSource: artMask
                maskThresholdMin: 0.5
                maskSpreadAtMin: 1.0
            }
            // click the cover to bring the player's window up
            HoverHandler { enabled: artBox.atOpen; cursorShape: Qt.PointingHandCursor }
            TapHandler { enabled: artBox.atOpen && !!win.player && win.player.canRaise; onTapped: win.player.raise() }
        }
    }

    // ---------- small pieces ----------
    // A page of the island that fades and blurs in and out (no scaling: pixel text shimmers at in-between sizes).
    component Layer: Item {
        id: layerRoot
        property bool shown: false
        anchors.fill: parent
        opacity: shown ? 1 : 0
        visible: opacity > 0.01
        enabled: shown
        Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        layer.enabled: opacity < 0.99
        layer.effect: MultiEffect { blurEnabled: true; blurMax: 24; blur: 1 - layerRoot.opacity }
    }
    // back arrow, title and status line, a switch and a link to KDE's full settings
    // one notification in the Alerts tab: fixed height, click for its main action, × to remove it
    component NoteCard: Rectangle {
        id: nc
        required property var modelData
        readonly property bool urgent: modelData.urgency === NotificationUrgency.Critical
        height: 70; radius: 16
        color: ncHover.hovered ? Theme.alpha(Theme.accent, 0.06) : Theme.tile
        border.color: urgent ? Theme.alpha(Theme.danger, 0.5) : Theme.line
        Rectangle {
            x: 12; y: 13; width: 44; height: 44; radius: 12; clip: true
            color: Theme.alpha(Theme.accent, 0.12)
            Image {
                id: ncImg
                anchors.fill: parent
                source: win.svc.noteIcon(nc.modelData)
                sourceSize: Qt.size(88, 88)
                fillMode: Image.PreserveAspectCrop
                visible: status === Image.Ready
            }
            Icon { visible: ncImg.status !== Image.Ready; anchors.centerIn: parent; name: "bell"; size: 16; color: Theme.accent }
        }
        Column {
            x: 68; anchors.verticalCenter: parent.verticalCenter
            width: parent.width - 68 - 44; spacing: 2
            Text {
                width: parent.width; elide: Text.ElideRight
                text: (nc.modelData.appName || "Notification").toUpperCase() + "  ·  " + win.svc.noteAgo(nc.modelData)
                color: nc.urgent ? Theme.danger : Theme.accent
                font { family: Theme.font; pixelSize: 10; weight: Font.Bold; letterSpacing: 1 }
            }
            Text { width: parent.width; elide: Text.ElideRight; text: nc.modelData.summary || ""; color: Theme.ink; font { family: Theme.font; pixelSize: 13; weight: Font.DemiBold } }
            Text { visible: text !== ""; width: parent.width; elide: Text.ElideRight; text: (nc.modelData.body || "").replace(/\n/g, " "); color: Theme.ink2; font { family: Theme.font; pixelSize: 11 } }
        }
        HoverHandler { id: ncHover }
        MouseArea {
            width: parent.width - 44; height: parent.height
            cursorShape: Qt.PointingHandCursor
            onClicked: win.svc.openNote(nc.modelData)
        }
        Rectangle {
            visible: ncHover.hovered
            x: parent.width - 38; anchors.verticalCenter: parent.verticalCenter
            width: 26; height: 26; radius: 9
            color: ncX.containsMouse ? Theme.danger : Qt.rgba(1, 1, 1, 0.08)
            Icon { anchors.centerIn: parent; name: "x"; size: 12; color: Theme.ink }
            MouseArea { id: ncX; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: nc.modelData.dismiss() }
        }
    }
    // one event in a list: when, what; click for its details
    component EventRow: Rectangle {
        id: er
        required property var modelData
        property bool showDay: true
        height: 26; radius: 8
        color: erHover.containsMouse ? Qt.rgba(1, 1, 1, 0.07) : "transparent"
        Row {
            x: 6; anchors.verticalCenter: parent.verticalCenter; spacing: 10
            Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 6; height: 6; radius: 3; color: Theme.accent }
            Text {
                anchors.verticalCenter: parent.verticalCenter; width: er.showDay ? 118 : 74
                text: er.showDay ? win.svc.eventWhen(er.modelData)
                      : er.modelData.allDay ? "All day" : Qt.formatTime(new Date(er.modelData.start), "HH:mm")
                color: Theme.accent; font { family: Theme.font; pixelSize: 11; weight: Font.Bold }
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter; width: er.width - (er.showDay ? 150 : 106); elide: Text.ElideRight
                text: er.modelData.title
                color: Theme.ink; font { family: Theme.font; pixelSize: 12; weight: Font.Medium }
            }
        }
        MouseArea { id: erHover; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: win.calEvent = er.modelData }
    }
    component PageHeader: Item {
        id: ph
        property string title
        property string sub
        property bool on
        property string settings
        signal switched
        x: 24; y: 62; width: 672; height: 36
        Rectangle {
            width: 32; height: 32; radius: 10; anchors.verticalCenter: parent.verticalCenter
            color: backHover.hovered ? Theme.tile : "transparent"; border.color: Theme.line
            Text { anchors.centerIn: parent; text: "‹"; color: Theme.ink; font { family: Theme.font; pixelSize: 20; weight: Font.Bold } }
            HoverHandler { id: backHover; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: { win.sub = ""; win.joinSsid = ""; } }
        }
        Column {
            x: 44; anchors.verticalCenter: parent.verticalCenter; spacing: 1
            Text { text: ph.title; color: Theme.ink; font { family: Theme.font; pixelSize: 16; weight: Font.Bold } }
            Text { text: ph.sub; width: 420; elide: Text.ElideRight; color: Theme.ink2; font { family: Theme.font; pixelSize: 11 } }
        }
        Row {
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            spacing: 14
            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: ph.settings !== ""
                text: "More settings"; color: moreHover.hovered ? Theme.accent : Theme.ink2
                font { family: Theme.font; pixelSize: 12; weight: Font.Medium }
                HoverHandler { id: moreHover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: { win.open = false; Quickshell.execDetached(["kcmshell6", ph.settings]); } }
            }
            // switch
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 44; height: 24; radius: 12
                color: ph.on ? Theme.accent : Qt.rgba(1, 1, 1, 0.14)
                Behavior on color { ColorAnimation { duration: 150 } }
                Rectangle {
                    x: ph.on ? 23 : 3; y: 3; width: 18; height: 18; radius: 9
                    color: ph.on ? "#0a0a0a" : Theme.ink
                    Behavior on x { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                }
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: ph.switched() }
            }
        }
    }
    // one network or device: icon, name, a lock for secured networks, and a status on the right
    component QuickRow: Rectangle {
        id: qr
        property string icon
        property real iconOpacity: 1
        property string title
        property string label
        property bool secure: false
        property bool active: false
        property bool warn: false
        readonly property bool hovered: qrHover.hovered
        signal tapped
        height: 40; radius: 12
        color: active ? Theme.alpha(Theme.accent, 0.10) : qrHover.hovered ? Theme.tile : "transparent"
        border.color: active ? Theme.alpha(Theme.accent, 0.4) : qrHover.hovered ? Theme.line : "transparent"
        Row {
            x: 14; anchors.verticalCenter: parent.verticalCenter; spacing: 10
            Icon { anchors.verticalCenter: parent.verticalCenter; name: qr.icon; size: 15; color: qr.active ? Theme.accent : Theme.ink; opacity: qr.iconOpacity }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, 420); elide: Text.ElideRight
                text: qr.title; color: qr.active ? Theme.accent : Theme.ink
                font { family: Theme.font; pixelSize: 13; weight: qr.active ? Font.DemiBold : Font.Normal }
            }
            Icon { visible: qr.secure; anchors.verticalCenter: parent.verticalCenter; name: "lock"; size: 11; color: Theme.ink2 }
        }
        Text {
            anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
            text: qr.label
            color: qr.warn ? Theme.danger : qr.active ? Theme.accent : Theme.ink2
            font { family: Theme.font; pixelSize: 11; weight: Font.Medium }
        }
        HoverHandler { id: qrHover; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: qr.tapped() }
    }
    // a pill to pick one of several (effects, colours, live modes); dot: a colour shown before the label
    component Chip: Rectangle {
        id: ch
        property string label
        property bool on: false
        property color dot: "transparent"
        signal clicked
        width: chRow.implicitWidth + 24; height: 30; radius: 15
        color: on ? Theme.alpha(Theme.accent, 0.14) : chHover.hovered ? Theme.tile : "transparent"
        border.color: on ? Theme.alpha(Theme.accent, 0.5) : Theme.line
        Row {
            id: chRow
            anchors.centerIn: parent; spacing: 6
            Rectangle { visible: ch.dot.a > 0; anchors.verticalCenter: parent.verticalCenter; width: 8; height: 8; radius: 4; color: ch.dot }
            Text { anchors.verticalCenter: parent.verticalCenter; text: ch.label; color: ch.on ? Theme.accent : Theme.ink; font { family: Theme.font; pixelSize: 12; weight: Font.Medium } }
        }
        HoverHandler { id: chHover; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: ch.clicked() }
    }
    component SmallButton: Rectangle {
        id: sb
        property string label
        property bool primary: false
        signal clicked
        width: sbText.implicitWidth + 22; height: 30; radius: 10
        color: primary ? Theme.accent : sbHover.hovered ? Qt.rgba(1, 1, 1, 0.08) : "transparent"
        border.color: primary ? "transparent" : Theme.line
        Text { id: sbText; anchors.centerIn: parent; text: sb.label; color: sb.primary ? "#0a0a0a" : Theme.ink; font { family: Theme.font; pixelSize: 12; weight: Font.DemiBold } }
        HoverHandler { id: sbHover; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: sb.clicked() }
    }
    // battery outline with the charge drawn inside, and the percentage
    component Battery: Row {
        visible: win.svc.batteryPct >= 0
        spacing: 5
        Item {
            anchors.verticalCenter: parent.verticalCenter
            width: 20; height: 20
            Icon { anchors.fill: parent; name: "batt"; color: Theme.ink; opacity: 0.85; size: 20 }
            Rectangle {
                x: 3.5; y: 7.5; height: 5; radius: 1
                width: 10 * Math.max(0.08, win.svc.batteryPct / 100)
                color: win.svc.charging ? Theme.accent : (win.svc.batteryPct <= 15 ? Theme.danger : Theme.ink)
            }
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: win.svc.batteryPct + "%"
            color: Theme.ink2; font { family: Theme.font; pixelSize: 12; weight: Font.Medium }
        }
    }
    // a tab: just its icon (and a count) until it is the open one, which also shows its name
    component TabButton: Rectangle {
        id: tabRoot
        property string name
        property string label
        property string icon
        property var badge: ""
        readonly property bool on: win.tab === name
        width: tabRow.implicitWidth + 22; height: 34; radius: 17
        Behavior on width { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        color: on ? Theme.alpha(Theme.accent, 0.14) : tabHover.hovered ? Theme.tile : "transparent"
        border.color: on ? Theme.alpha(Theme.accent, 0.4) : "transparent"
        Behavior on color { ColorAnimation { duration: 150 } }
        Row {
            id: tabRow
            anchors.centerIn: parent; spacing: 7
            Icon { anchors.verticalCenter: parent.verticalCenter; name: tabRoot.icon; size: 14; color: tabRoot.on ? Theme.accent : Theme.ink }
            Text {
                visible: tabRoot.on || tabRoot.badge !== ""
                anchors.verticalCenter: parent.verticalCenter
                text: tabRoot.on ? tabRoot.label + (tabRoot.badge !== "" ? " " + tabRoot.badge : "") : String(tabRoot.badge)
                color: tabRoot.on ? Theme.accent : Theme.ink2; font { family: Theme.font; pixelSize: tabRoot.on ? 12 : 10; weight: Font.Medium }
            }
        }
        HoverHandler { id: tabHover; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: win.tab = tabRoot.name }
    }
    component ShelfTile: Rectangle {
        id: tile
        required property string modelData
        readonly property bool isImage: /\.(png|jpe?g|webp|gif|bmp|svg)$/i.test(modelData)
        width: 100; height: 100; radius: 16
        color: tileHover.hovered ? Theme.alpha(Theme.accent, 0.08) : Theme.tile
        border.color: tileHover.hovered ? Theme.alpha(Theme.accent, 0.4) : Theme.line
        Image {
            visible: tile.isImage
            x: 10; y: 10; width: 80; height: 56
            source: tile.isImage ? tile.modelData : ""
            sourceSize: Qt.size(160, 112)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
        }
        Icon { visible: !tile.isImage; x: 34; y: 18; name: "file"; size: 32; color: Theme.ink }
        Text {
            x: 8; y: 74; width: 84; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideMiddle
            text: win.fileName(tile.modelData)
            color: Theme.ink; font { family: Theme.font; pixelSize: 11 }
        }
        Rectangle {
            visible: tileHover.hovered
            x: 74; y: 6; width: 20; height: 20; radius: 10
            color: xHover.hovered ? Theme.danger : Qt.rgba(0, 0, 0, 0.6)
            Icon { anchors.centerIn: parent; name: "x"; size: 11; color: Theme.ink }
            HoverHandler { id: xHover; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: win.svc.shelfRemove(tile.modelData) }
        }
        HoverHandler { id: tileHover; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: Quickshell.execDetached(["xdg-open", tile.modelData]) }
        // drag out into any app; the file stays on the shelf
        Drag.dragType: Drag.Automatic
        Drag.supportedActions: Qt.CopyAction
        Drag.mimeData: ({ "text/uri-list": tile.modelData })
        Drag.active: tileDrag.active
        DragHandler {
            id: tileDrag
            target: null
            onActiveChanged: { win.dragging = active; if (!active && !hov.hovered) closeTimer.restart(); }
        }
    }
    component Slider: Item {
        id: sl
        property real value: 0
        signal moved(real v)
        height: 14
        Rectangle { y: 5; width: sl.width; height: 4; radius: 2; color: Qt.rgba(1, 1, 1, 0.15) }
        Rectangle { y: 5; width: sl.width * sl.value; height: 4; radius: 2; color: Theme.accent }
        Rectangle { x: sl.width * sl.value - 6; y: 1; width: 12; height: 12; radius: 6; color: "white" }
        MouseArea {
            anchors.fill: parent; anchors.margins: -6
            cursorShape: Qt.PointingHandCursor
            onPressed: m => sl.moved(Math.max(0, Math.min(1, (m.x - 6) / sl.width)))
            onPositionChanged: m => { if (pressed) sl.moved(Math.max(0, Math.min(1, (m.x - 6) / sl.width))); }
        }
    }
    component CtlButton: Item {
        id: ctl
        property string icon
        property bool on: false
        signal clicked
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        width: 22; height: 22
        Icon { anchors.centerIn: parent; name: ctl.icon; size: 20; color: ctl.on ? Theme.accent : Theme.ink; opacity: ctl.on || ctlHover.hovered ? 1 : 0.85 }
        HoverHandler { id: ctlHover; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: ctl.clicked() }
    }
    component StatLabel: Item {
        id: st
        property string label
        property string value
        height: 12
        Text { text: st.label; color: Theme.ink2; font { family: Theme.font; pixelSize: 11 } }
        Text { anchors.right: parent.right; text: st.value; color: Theme.ink; font { family: Theme.font; pixelSize: 11; weight: Font.Medium } }
    }
    component Meter: Column {
        id: m
        property string label
        property string value
        property real frac: 0
        spacing: 6
        StatLabel { width: m.width; label: m.label; value: m.value }
        Rectangle {
            width: m.width; height: 4; radius: 2; color: Qt.rgba(1, 1, 1, 0.12)
            Rectangle { width: parent.width * Math.max(0, Math.min(1, m.frac)); height: 4; radius: 2; color: Theme.accent; Behavior on width { NumberAnimation { duration: 500 } } }
        }
    }
    // Click switches it. Toggles with a page show a › that opens it in the island (right-click works too).
    component Toggle: Rectangle {
        id: tg
        property string label
        property string icon
        property bool on: false
        property string page: ""            // the island page with its details, e.g. "wifi"
        signal clicked
        function openSettings() { win.sub = tg.page; }
        width: 150; height: 40; radius: 14
        color: on ? Theme.alpha(Theme.accent, 0.12) : Theme.tile
        border.color: on ? Theme.alpha(Theme.accent, 0.45) : Theme.line
        Row {
            anchors { left: parent.left; leftMargin: 14; verticalCenter: parent.verticalCenter }
            spacing: 9
            Icon { anchors.verticalCenter: parent.verticalCenter; name: tg.icon; size: 15; color: tg.on ? Theme.accent : Theme.ink }
            Text { anchors.verticalCenter: parent.verticalCenter; text: tg.label; color: tg.on ? Theme.accent : Theme.ink; font { family: Theme.font; pixelSize: 12; weight: Font.Medium } }
        }
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        // one handler for the whole toggle, so a click on › never also switches it
        TapHandler { onTapped: (p) => { if (tg.page !== "" && p.position.x > tg.width - 36) tg.openSettings(); else tg.clicked(); } }
        TapHandler { acceptedButtons: Qt.RightButton; enabled: tg.page !== ""; onTapped: tg.openSettings() }
        Rectangle {
            visible: tg.page !== ""
            anchors { right: parent.right; rightMargin: 5; verticalCenter: parent.verticalCenter }
            width: 30; height: 34; radius: 10
            color: chevHover.hovered ? Qt.rgba(1, 1, 1, 0.08) : "transparent"
            Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 1; height: 18; color: tg.on ? Theme.alpha(Theme.accent, 0.3) : Theme.line }
            Text {
                anchors.centerIn: parent
                text: "›"; color: tg.on ? Theme.accent : Theme.ink
                font { family: Theme.font; pixelSize: 18; weight: Font.Bold }
            }
            HoverHandler { id: chevHover; cursorShape: Qt.PointingHandCursor }
        }
    }
}
