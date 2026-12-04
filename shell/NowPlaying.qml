import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Mpris

// Spotify full screen on the desktop, in the manner of Apple Music's player: the cover's colours blurred and slowly
// turning behind everything; cover, title, seek bar and controls on the left; big lyrics (or the queue) on the right.
// It covers a screen while no window fills that screen and Spotify is playing, and stays for a minute after a
// pause so you can resume from it. It sits under windows, like the clock (which, with the wallpaper, rests meanwhile).
// Lyrics come from LRCLIB (lrclib.net: free, no key). Each new track's title, artist, album and length are sent
// there. Synced lyrics follow the song line by line; plain ones are paced evenly over the track.
PanelWindow {
    id: w
    required property var svc
    readonly property MprisPlayer player: {
        const ps = svc.players;
        for (let i = 0; i < ps.length; i++)
            if ([ps[i].desktopEntry, ps[i].identity].some(s => s && s.toLowerCase().indexOf("spotify") >= 0)) return ps[i];
        return null;
    }
    readonly property bool isPlaying: !!player && player.isPlaying
    readonly property bool free: !!screen && svc.filledScreens.indexOf(screen.x + "," + screen.y) < 0
    property bool recent: false          // paused less than a minute ago
    onIsPlayingChanged: { if (isPlaying) { recent = false; pauseGrace.stop(); } else { recent = true; pauseGrace.restart(); } }
    Timer { id: pauseGrace; interval: 60000; onTriggered: w.recent = false }
    readonly property bool shown: !!player && !!player.trackTitle && (isPlaying || recent) && free

    visible: shown || stage.opacity > 0
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Bottom
    WlrLayershell.namespace: "neon-glass-nowplaying"
    color: "transparent"

    // nobody sees this screen's wallpaper while the player covers it: pause it (Services.wallPaused)
    readonly property string screenKey: screen ? screen.x + "," + screen.y : ""
    readonly property bool covering: shown && stage.opacity === 1
    onCoveringChanged: {
        const others = svc.playerScreens.filter(k => k !== screenKey);
        svc.playerScreens = covering ? others.concat([screenKey]) : others;
    }
    Component.onDestruction: {
        svc.playerScreens = svc.playerScreens.filter(k => k !== screenKey);
        if (queueOpen) svc.queueViews -= 1;
    }

    // MPRIS does not push the position; read it 4 times a second while the player is up (lyrics need it)
    property real pos: 0
    Timer { running: w.visible && !!w.player; interval: 250; repeat: true; triggeredOnStart: true; onTriggered: w.pos = w.player.position }

    // ---------- lyrics ----------
    property var lines: []               // [{ t: seconds or -1, s: text }]
    property bool synced: false
    property string note: ""             // shown instead of lyrics: searching, instrumental, none found
    // one cache for every screen (svc.lyrics): { key: parsed } once found, { key: [callbacks] } while asking
    readonly property var cache: svc.lyrics
    readonly property string trackKey: player && player.trackTitle ? player.trackArtist + " — " + player.trackTitle : ""
    property string fetchedKey: ""
    readonly property string wantKey: shown ? trackKey : fetchedKey      // ask only while the card is up
    onWantKeyChanged: if (wantKey !== fetchedKey) fetchLyrics()
    // Lyrics or the queue on the right (Apple Music's Lyrics / Up Next buttons). The queue (svc.spotifyQueue)
    // is read only while it is open.
    property string view: "lyrics"
    readonly property bool queueOpen: shown && view === "queue"
    onQueueOpenChanged: { svc.queueViews += queueOpen ? 1 : -1; if (queueOpen) svc.refreshQueue(); }
    onTrackKeyChanged: if (queueOpen) svc.refreshQueue()

    function get(url, cb) {
        const x = new XMLHttpRequest();
        x.onreadystatechange = () => {
            if (x.readyState !== XMLHttpRequest.DONE) return;
            let r = null;
            try { if (x.status === 200) r = JSON.parse(x.responseText); } catch (e) {}
            cb(r, x.status);
        };
        x.open("GET", url);
        x.send();
    }
    function parse(r) {
        if (r && r.instrumental) return { lines: [], synced: false, note: "♪  Instrumental" };
        if (r && r.syncedLyrics) {
            const out = [];
            for (const l of r.syncedLyrics.split("\n")) {
                const text = l.replace(/\[[^\]]*\]/g, "").trim() || "♪";
                const re = /\[(\d+):(\d+(?:\.\d+)?)\]/g;     // a line can carry several times
                for (let m = re.exec(l); m; m = re.exec(l)) out.push({ t: +m[1] * 60 + +m[2], s: text });
            }
            out.sort((a, b) => a.t - b.t);
            if (out.length) return { lines: out, synced: true, note: "" };
        }
        if (r && r.plainLyrics) return { lines: r.plainLyrics.split("\n").filter(s => s.trim()).map(s => ({ t: -1, s: s.trim() })), synced: false, note: "" };
        return { lines: [], synced: false, note: "No lyrics found" };
    }
    function apply(p) { lines = p.lines; synced = p.synced; note = p.note; }
    function fetchLyrics() {
        const key = fetchedKey = trackKey;
        if (!key) return apply({ lines: [], synced: false, note: "" });
        const hit = cache[key];
        if (hit && !Array.isArray(hit)) return apply(hit);
        apply({ lines: [], synced: false, note: "Finding lyrics…" });
        const me = parsed => { if (key === fetchedKey) apply(parsed); };
        if (hit) return hit.push(me);                                 // another screen is already asking
        cache[key] = [me];
        const p = player;
        const q = "track_name=" + encodeURIComponent(p.trackTitle) + "&artist_name=" + encodeURIComponent(p.trackArtist);
        const done = (r, ok) => {
            const parsed = ok ? parse(r) : { lines: [], synced: false, note: "Lyrics unavailable (offline?)" };
            const waiting = cache[key];
            if (ok) cache[key] = parsed; else delete cache[key];      // network errors are retried next time
            waiting.forEach(f => f(parsed));
        };
        // exact match first (title, artist, album, length within 2 s), then a looser search
        get("https://lrclib.net/api/get?" + q + "&album_name=" + encodeURIComponent(p.trackAlbum || "") + "&duration=" + Math.round(p.length), (r, st) => {
            if (r) return done(r, true);
            if (st !== 404) return done(null, false);
            get("https://lrclib.net/api/search?" + q, (list, st2) =>
                done(list && (list.find(x => x.syncedLyrics) || list.find(x => x.plainLyrics || x.instrumental)), st2 === 200));
        });
    }
    // the line being sung
    readonly property int cur: {
        if (!lines.length || !player) return -1;
        if (!synced) return Math.min(lines.length - 1, Math.floor(pos / Math.max(1, player.length) * lines.length));
        let i = -1;
        for (let k = 0; k < lines.length && lines[k].t <= pos + 0.25; k++) i = k;
        return i;
    }

    // sizes follow the screen
    readonly property real u: Math.min(width / 1920, height / 1080)
    readonly property string artUrl: player ? player.trackArtUrl : ""

    Item {
        id: stage
        anchors.fill: parent
        opacity: w.shown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 600; easing.type: Easing.InOutQuad } }

        // ---------- background: the cover, blurred, its colours slowly turning ----------
        // Drawn small (160 px wide) and blurred there, then stretched: soft, and cheap for the GPU.
        Rectangle { anchors.fill: parent; color: "#0a0a0a" }
        Item {
            id: bgSmall
            width: 160; height: Math.max(1, Math.round(160 * w.height / Math.max(1, w.width)))
            visible: false
            layer.enabled: true
            Image {
                id: blobA
                anchors.centerIn: parent
                width: parent.width * 1.5; height: width
                source: w.artUrl; sourceSize: Qt.size(64, 64); fillMode: Image.PreserveAspectCrop
                RotationAnimation on rotation { from: 0; to: 360; duration: 90000; loops: Animation.Infinite; running: w.visible && !Theme.lowPower }
            }
            Image {
                x: -parent.width * 0.25; y: parent.height * 0.1
                width: parent.width * 0.9; height: width
                source: w.artUrl; sourceSize: Qt.size(64, 64); fillMode: Image.PreserveAspectCrop
                mirror: true; opacity: 0.75
                RotationAnimation on rotation { from: 360; to: 0; duration: 65000; loops: Animation.Infinite; running: w.visible && !Theme.lowPower }
            }
            Image {
                x: parent.width * 0.45; y: -parent.height * 0.4
                width: parent.width * 0.8; height: width
                source: w.artUrl; sourceSize: Qt.size(64, 64); fillMode: Image.PreserveAspectCrop
                opacity: 0.6
                RotationAnimation on rotation { from: 90; to: 450; duration: 75000; loops: Animation.Infinite; running: w.visible && !Theme.lowPower }
            }
        }
        MultiEffect {
            source: bgSmall
            width: bgSmall.width; height: bgSmall.height
            transformOrigin: Item.TopLeft
            scale: w.width / bgSmall.width
            blurEnabled: true; blur: 1; blurMax: 32
            saturation: 0.25; brightness: -0.12
        }
        Rectangle { anchors.fill: parent; color: Qt.rgba(0, 0, 0, 0.32) }

        // ---------- left: cover, title, seek bar, controls ----------
        Column {
            id: left
            readonly property real art: Math.min(w.width * 0.30, w.height * 0.50)
            x: w.width * 0.10
            anchors.verticalCenter: parent.verticalCenter
            width: art

            Item {
                width: left.art; height: left.art
                Rectangle {
                    id: cover
                    anchors.fill: parent
                    radius: 18 * w.u
                    color: Theme.tile
                    clip: true
                    scale: w.isPlaying ? 1 : 0.86          // the cover sits back while paused, as in Apple Music
                    Behavior on scale { SpringAnimation { spring: 3; damping: 0.35 } }
                    Image { anchors.fill: parent; source: w.artUrl; sourceSize: Qt.size(640, 640); fillMode: Image.PreserveAspectCrop }
                    layer.enabled: true
                    layer.effect: MultiEffect { shadowEnabled: true; shadowBlur: 1; shadowOpacity: 0.55; shadowVerticalOffset: 14 * w.u }
                    TapHandler { onTapped: if (w.player && w.player.canRaise) w.player.raise() }   // brings Spotify up
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                }
            }
            Item { width: 1; height: 34 * w.u }
            Text {
                width: parent.width; elide: Text.ElideRight
                text: w.player ? w.player.trackTitle : ""
                color: Theme.ink
                font { family: Theme.font; pixelSize: Math.round(30 * w.u); weight: Font.Bold }
            }
            Text {
                width: parent.width; elide: Text.ElideRight
                text: w.player ? w.player.trackArtist : ""
                color: Qt.rgba(1, 1, 1, 0.65)
                font { family: Theme.font; pixelSize: Math.round(20 * w.u) }
            }
            Item { width: 1; height: 26 * w.u }

            // seek bar: click or drag to seek
            Item {
                id: bar
                width: parent.width; height: 16
                property real dragFrac: -1
                readonly property real frac: dragFrac >= 0 ? dragFrac : w.player && w.player.length > 0 ? Math.min(1, w.pos / w.player.length) : 0
                readonly property bool hot: barArea.containsMouse || barArea.pressed
                Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: bar.hot ? 7 : 5; radius: height / 2; color: Qt.rgba(1, 1, 1, 0.22) }
                Rectangle { anchors.verticalCenter: parent.verticalCenter; width: bar.frac * parent.width; height: bar.hot ? 7 : 5; radius: height / 2; color: Qt.rgba(1, 1, 1, 0.9) }
                MouseArea {
                    id: barArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    function at(mx) { return Math.max(0, Math.min(1, mx / width)); }
                    onPressed: m => bar.dragFrac = at(m.x)
                    onPositionChanged: m => { if (pressed) bar.dragFrac = at(m.x); }
                    onReleased: { if (w.player && w.player.canSeek) { w.player.position = bar.dragFrac * w.player.length; w.pos = w.player.position; } bar.dragFrac = -1; }
                }
            }
            Item {
                width: parent.width; height: 22 * w.u
                Text { y: 4; text: w.svc.fmt(bar.frac * (w.player ? w.player.length : 0)); color: Qt.rgba(1, 1, 1, 0.6); font { family: Theme.font; pixelSize: Math.round(13 * w.u) } }
                Text { y: 4; anchors.right: parent.right; text: "-" + w.svc.fmt((1 - bar.frac) * (w.player ? w.player.length : 0)); color: Qt.rgba(1, 1, 1, 0.6); font { family: Theme.font; pixelSize: Math.round(13 * w.u) } }
            }
            Item { width: 1; height: 20 * w.u }

            // controls
            Item {
                width: parent.width; height: 72 * w.u
                Row {
                    anchors.centerIn: parent
                    spacing: 44 * w.u
                    Ctl { icon: "shuffle"; size: 24 * w.u; on: !!w.player && w.player.shuffle; onClicked: if (w.player && w.player.shuffleSupported) w.player.shuffle = !w.player.shuffle }
                    Ctl { icon: "prev"; size: 34 * w.u; onClicked: if (w.player) w.player.previous() }
                    Ctl { icon: w.isPlaying ? "pause" : "play"; size: 46 * w.u; onClicked: if (w.player) w.player.togglePlaying() }
                    Ctl { icon: "next"; size: 34 * w.u; onClicked: if (w.player) w.player.next() }
                    Ctl {
                        icon: "repeat"; size: 24 * w.u
                        on: !!w.player && w.player.loopState !== 0
                        onClicked: if (w.player && w.player.loopSupported) w.player.loopState = (w.player.loopState + 1) % 3
                    }
                }
            }
            Item { width: 1; height: 26 * w.u }

            // Lyrics | Up Next
            Item {
                width: parent.width; height: 36 * w.u
                Row {
                    anchors.centerIn: parent
                    spacing: 12 * w.u
                    Pill { label: "Lyrics"; on: w.view === "lyrics"; onClicked: w.view = "lyrics" }
                    Pill { label: "Up Next"; on: w.view === "queue"; onClicked: w.view = "queue" }
                }
            }
        }

        // ---------- right: lyrics or the queue ----------
        Item {
            id: right
            x: w.width * 0.50
            width: w.width * 0.42
            height: w.height * 0.82
            anchors.verticalCenter: parent.verticalCenter

            // lyrics: big lines, the sung one bright, the rest dim; it scrolls to keep the sung line a third down,
            // and the wheel or touchpad scrolls it by hand
            Item {
                anchors.fill: parent
                visible: w.view === "lyrics"
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    visible: w.note !== ""
                    text: w.note
                    wrapMode: Text.WordWrap
                    color: Qt.rgba(1, 1, 1, 0.55)
                    font { family: Theme.font; pixelSize: Math.round(30 * w.u); weight: Font.Bold }
                }
                ListView {
                    id: lyr
                    anchors.fill: parent
                    clip: true
                    interactive: false          // scrolled by the WheelHandler below, so the sung line keeps currentIndex
                    model: w.lines
                    currentIndex: Math.max(0, w.cur)
                    // scrolling (wheel or touchpad) lets you read freely; 3 s after the last scroll it follows the song again
                    property bool browsing: false
                    Timer { id: resume; interval: 3000; onTriggered: lyr.browsing = false }
                    WheelHandler {
                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                        onWheel: event => {
                            lyr.browsing = true;
                            resume.restart();
                            const d = event.pixelDelta.y !== 0 ? event.pixelDelta.y : event.angleDelta.y / 120 * 90 * w.u;
                            lyr.contentY = Math.max(lyr.originY - lyr.height * 0.3,
                                Math.min(lyr.originY + lyr.contentHeight - lyr.height * 0.5, lyr.contentY - d));
                        }
                    }
                    highlightRangeMode: browsing ? ListView.NoHighlightRange : ListView.StrictlyEnforceRange
                    preferredHighlightBegin: height * 0.3
                    preferredHighlightEnd: height * 0.3 + 60 * w.u
                    highlightMoveDuration: 550
                    spacing: 26 * w.u
                    delegate: Text {
                        id: line
                        required property var modelData
                        required property int index
                        width: lyr.width
                        wrapMode: Text.WordWrap
                        text: modelData.s
                        color: Theme.ink
                        // the sung line bright, the rest dim; all fade out towards the top and bottom edges
                        property real base: index === w.cur ? 1 : lyr.browsing ? 0.55 : 0.28
                        Behavior on base { NumberAnimation { duration: 400 } }
                        readonly property real mid: y - lyr.contentY + height / 2
                        opacity: base * Math.max(0, Math.min(1, mid / (lyr.height * 0.14), (lyr.height - mid) / (lyr.height * 0.22)))
                        scale: index === w.cur ? 1 : 0.97
                        transformOrigin: Item.Left
                        font { family: Theme.font; pixelSize: Math.round(40 * w.u); weight: Font.Bold }
                        Behavior on scale { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
                        // click a synced line to jump there
                        TapHandler { onTapped: if (w.synced && w.player && w.player.canSeek) w.player.position = modelData.t }
                        HoverHandler { cursorShape: w.synced ? Qt.PointingHandCursor : Qt.ArrowCursor }
                    }
                }
            }

            // the queue, as in Spotify: now playing, then everything up next (scroll); click a song to play it
            Item {
                anchors.fill: parent
                visible: w.view === "queue"
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    visible: !!w.svc.spotifyQueueError
                    wrapMode: Text.WordWrap
                    lineHeight: 1.3
                    text: w.svc.spotifyQueueError === "login" ? "Sign in to Spotify once to see the queue:\n~/workspace/neon-glass/shell/scripts/spotify-queue.py login <client id>"
                        : w.svc.spotifyQueueError === "offline" ? "Queue unavailable (offline?)"
                        : w.svc.spotifyQueueError === "premium" ? "Spotify refused the request (403).\nIts Web API needs Premium for apps in Development Mode."
                        : "Queue unavailable (" + w.svc.spotifyQueueError + ")"
                    color: Qt.rgba(1, 1, 1, 0.6)
                    font { family: Theme.font; pixelSize: Math.round(18 * w.u) }
                }
                // now playing and the heading stay put; only the songs up next scroll
                Column {
                    id: qTop
                    width: parent.width
                    visible: !w.svc.spotifyQueueError
                    spacing: 10 * w.u
                    QHead { text: "Now Playing" }
                    QRow { width: parent.width; d: w.svc.spotifyCurrent; now: true; visible: !!w.svc.spotifyCurrent }
                    Item { width: 1; height: 10 * w.u }
                    QHead { text: "Up Next" + (w.svc.spotifyContext ? "  ·  from " + w.svc.spotifyContext : "") }
                    Text {
                        visible: w.svc.spotifyQueue.length === 0
                        text: w.svc.queueBusy ? "Loading…" : "Nothing queued"
                        color: Qt.rgba(1, 1, 1, 0.6)
                        font { family: Theme.font; pixelSize: Math.round(16 * w.u) }
                    }
                }
                ListView {
                    id: q
                    anchors { top: qTop.bottom; topMargin: 8 * w.u; bottom: parent.bottom; left: parent.left; right: parent.right }
                    visible: !w.svc.spotifyQueueError
                    opacity: w.svc.queueBusy ? 0.6 : 1
                    Behavior on opacity { NumberAnimation { duration: 200 } }
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    spacing: 4 * w.u
                    model: w.svc.spotifyQueue
                    delegate: QRow {
                        required property var modelData
                        required property int index
                        width: q.width
                        d: modelData
                        onPicked: w.svc.playQueued(index)
                    }
                }
            }
        }
    }

    component QHead: Text {
        width: parent ? parent.width : 0
        elide: Text.ElideRight
        color: Theme.ink
        font { family: Theme.font; pixelSize: Math.round(22 * w.u); weight: Font.Bold }
    }
    // one song in the queue: cover, title, artist, length; hover shows a play mark, click plays it
    component QRow: Item {
        id: qr
        property var d: null
        property bool now: false
        signal picked
        height: 68 * w.u
        Rectangle { anchors.fill: parent; radius: 14 * w.u; color: Qt.rgba(1, 1, 1, 0.08); opacity: qrHover.hovered && !qr.now ? 1 : 0 }
        Rectangle {
            id: qrArt
            x: 8 * w.u; anchors.verticalCenter: parent.verticalCenter
            width: 52 * w.u; height: width; radius: 8 * w.u
            color: Theme.tile
            clip: true
            Image { anchors.fill: parent; source: qr.d ? qr.d.art : ""; fillMode: Image.PreserveAspectCrop; sourceSize: Qt.size(104, 104) }
            Rectangle {
                anchors.fill: parent
                color: Qt.rgba(0, 0, 0, 0.55)
                visible: qrHover.hovered && !qr.now
                Icon { anchors.centerIn: parent; name: "play"; size: 18 * w.u; color: Theme.ink }
            }
        }
        Column {
            anchors { left: qrArt.right; leftMargin: 16 * w.u; right: qrLen.left; rightMargin: 12 * w.u; verticalCenter: parent.verticalCenter }
            spacing: 3
            Text { width: parent.width; elide: Text.ElideRight; text: qr.d ? qr.d.name : ""; color: Theme.ink; font { family: Theme.font; pixelSize: Math.round(17 * w.u); weight: Font.DemiBold } }
            Text { width: parent.width; elide: Text.ElideRight; text: qr.d ? qr.d.artists : ""; color: Qt.rgba(1, 1, 1, 0.6); font { family: Theme.font; pixelSize: Math.round(14 * w.u) } }
        }
        Text {
            id: qrLen
            anchors { right: parent.right; rightMargin: 12 * w.u; verticalCenter: parent.verticalCenter }
            text: qr.d && qr.d.ms ? w.svc.fmt(qr.d.ms / 1000) : ""
            color: Qt.rgba(1, 1, 1, 0.6)
            font { family: Theme.font; pixelSize: Math.round(14 * w.u) }
        }
        HoverHandler { id: qrHover; cursorShape: qr.now ? Qt.ArrowCursor : Qt.PointingHandCursor }
        TapHandler { enabled: !qr.now && !w.svc.queueBusy; onTapped: qr.picked() }
    }
    component Ctl: Item {
        id: ctl
        property string icon
        property real size: 24
        property bool on: false
        signal clicked
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        width: size + 8; height: size + 8
        Icon {
            anchors.centerIn: parent; name: ctl.icon; size: Math.round(ctl.size); strokeWidth: 2
            color: ctl.on ? Theme.accent : Theme.ink
            opacity: ctl.on || ctlHover.hovered ? 1 : 0.85
            scale: ctlTap.pressed ? 0.88 : 1
            Behavior on scale { NumberAnimation { duration: 110 } }
        }
        HoverHandler { id: ctlHover; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: ctlTap; onTapped: ctl.clicked() }
    }
    component Pill: Rectangle {
        id: pill
        property string label
        property bool on: false
        signal clicked
        width: pillText.implicitWidth + 32 * w.u; height: 34 * w.u; radius: height / 2
        color: on ? Qt.rgba(1, 1, 1, 0.92) : pillHover.hovered ? Qt.rgba(1, 1, 1, 0.16) : Qt.rgba(1, 1, 1, 0.08)
        Text { id: pillText; anchors.centerIn: parent; text: pill.label; color: pill.on ? "#0a0a0a" : Theme.ink; font { family: Theme.font; pixelSize: Math.round(14 * w.u); weight: Font.DemiBold } }
        HoverHandler { id: pillHover; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: pill.clicked() }
    }
}
