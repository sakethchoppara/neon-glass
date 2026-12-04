import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Mpris
import NeonGlass.Blur

// Spotify on the desktop, bottom-right, opposite the clock: cover, title, seek bar, controls and lyrics.
// It shows on a screen while no window fills that screen and Spotify is playing, and stays for a minute
// after a pause so you can resume from it. It sits under windows, like the clock.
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

    visible: shown || card.opacity > 0
    anchors { bottom: true; right: true }
    margins { bottom: 150; right: 80 }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Bottom
    WlrLayershell.namespace: "neon-glass-nowplaying"
    color: "transparent"
    implicitWidth: card.width
    implicitHeight: card.height

    // MPRIS does not push the position; read it 4 times a second while the card is up (lyrics need it)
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

    // KWin blurs the wallpaper behind the card (plugin/NeonGlass.Blur), as for the clock
    readonly property var blurShape: [{ x: 0, y: 0, w: card.width, h: card.height, r: card.radius }]
    function applyBlur() { if (card.Window.window) Blur.set(card.Window.window, Theme.lowPower ? [] : blurShape); }
    onBlurShapeChanged: applyBlur()
    onBackingWindowVisibleChanged: applyBlur()
    Connections { target: Theme; function onLowPowerChanged() { w.applyBlur(); } }

    Rectangle {
        id: card
        width: 460
        height: col.implicitHeight + 48
        radius: 32
        color: Theme.glass
        border.color: Theme.line
        opacity: w.shown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }

        Column {
            id: col
            x: 28; y: 24
            width: card.width - 56
            spacing: 18

            // cover, title, artist
            Row {
                width: parent.width
                spacing: 16
                Rectangle {
                    width: 64; height: 64; radius: 14
                    color: Theme.tile
                    clip: true
                    Image {
                        anchors.fill: parent
                        source: w.player ? w.player.trackArtUrl : ""
                        fillMode: Image.PreserveAspectCrop
                        sourceSize: Qt.size(128, 128)
                        layer.enabled: true
                    }
                    TapHandler { onTapped: if (w.player && w.player.canRaise) w.player.raise() }   // brings Spotify up
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 80
                    spacing: 4
                    Text {
                        width: parent.width; elide: Text.ElideRight
                        text: w.player ? w.player.trackTitle : ""
                        color: Theme.ink
                        font { family: Theme.font; pixelSize: 19; weight: Font.Bold }
                    }
                    Text {
                        width: parent.width; elide: Text.ElideRight
                        text: w.player ? w.player.trackArtist : ""
                        color: Theme.ink2
                        font { family: Theme.font; pixelSize: 13 }
                    }
                }
            }

            // lyrics: the sung line in the accent colour, centred, the others fading away from it
            Item {
                width: parent.width
                height: 176
                visible: w.lines.length > 0 || w.note !== ""
                Text {
                    anchors.centerIn: parent
                    visible: w.note !== ""
                    text: w.note
                    color: Theme.ink2
                    font { family: Theme.font; pixelSize: 14; letterSpacing: 1 }
                }
                ListView {
                    id: lyr
                    anchors.fill: parent
                    clip: true
                    interactive: false
                    model: w.lines
                    currentIndex: Math.max(0, w.cur)
                    highlightRangeMode: ListView.StrictlyEnforceRange
                    preferredHighlightBegin: height / 2 - 18
                    preferredHighlightEnd: height / 2 + 18
                    highlightMoveDuration: 450
                    spacing: 8
                    delegate: Text {
                        required property var modelData
                        required property int index
                        readonly property int dist: Math.abs(index - w.cur)
                        width: lyr.width
                        wrapMode: Text.WordWrap
                        horizontalAlignment: Text.AlignHCenter
                        text: modelData.s
                        color: index === w.cur ? Theme.accent : Theme.ink
                        opacity: index === w.cur ? 1 : Math.max(0.12, 0.55 - dist * 0.15)
                        font { family: Theme.font; pixelSize: index === w.cur ? 20 : 15; weight: index === w.cur ? Font.Bold : Font.Normal }
                        Behavior on opacity { NumberAnimation { duration: 300 } }
                        // click a synced line to jump there
                        TapHandler { onTapped: if (w.synced && w.player && w.player.canSeek) w.player.position = modelData.t }
                    }
                }
            }

            // seek bar: click or drag to seek
            Column {
                width: parent.width
                spacing: 6
                Item {
                    id: bar
                    width: parent.width; height: 14
                    property real dragFrac: -1
                    readonly property real frac: dragFrac >= 0 ? dragFrac : w.player && w.player.length > 0 ? Math.min(1, w.pos / w.player.length) : 0
                    Rectangle { y: 6; width: parent.width; height: 3; radius: 2; color: Theme.line }
                    Rectangle { y: 6; width: bar.frac * parent.width; height: 3; radius: 2; color: Theme.accent }
                    Rectangle {
                        x: bar.frac * parent.width - 5; y: 2; width: 10; height: 10; radius: 5
                        color: Theme.accent
                        visible: barArea.containsMouse || barArea.pressed
                    }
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
                    width: parent.width; height: 14
                    Text { text: w.svc.fmt(bar.frac * (w.player ? w.player.length : 0)); color: Theme.ink2; font { family: Theme.font; pixelSize: 11 } }
                    Text { anchors.right: parent.right; text: w.svc.fmt(w.player ? w.player.length : 0); color: Theme.ink2; font { family: Theme.font; pixelSize: 11 } }
                }
            }

            // controls
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 34
                height: 48
                Ctl { icon: "shuffle"; on: !!w.player && w.player.shuffle; onClicked: if (w.player && w.player.shuffleSupported) w.player.shuffle = !w.player.shuffle }
                Ctl { icon: "prev"; onClicked: if (w.player) w.player.previous() }
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 48; height: 48; radius: 24
                    color: Theme.accent
                    scale: ppTap.pressed ? 0.93 : 1
                    Behavior on scale { NumberAnimation { duration: 120 } }
                    Icon { anchors.centerIn: parent; name: w.isPlaying ? "pause" : "play"; size: 20; color: "#0a0a0a" }
                    TapHandler { id: ppTap; onTapped: if (w.player) w.player.togglePlaying() }
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                }
                Ctl { icon: "next"; onClicked: if (w.player) w.player.next() }
                Ctl {
                    icon: "repeat"
                    on: !!w.player && w.player.loopState !== 0
                    onClicked: if (w.player && w.player.loopSupported) w.player.loopState = (w.player.loopState + 1) % 3
                }
            }
        }
    }

    component Ctl: Item {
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
}
