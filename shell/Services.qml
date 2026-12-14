import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import Quickshell.Services.Notifications
import Qt.labs.folderlistmodel
import NeonGlass.Blur

// Live data shared by every part of the shell.
Scope {
    id: svc

    // ---------- system monitor (scripts/stats.sh) ----------
    property int cpu: 0
    property int memPct: 0
    property string memUsed: "0"
    property string memTotal: "0"
    property int temp: 0
    property var cpuHistory: []
    property bool statsWanted: false     // set by the island while its System tab is open
    Process {
        running: svc.statsWanted
        command: [Quickshell.shellPath("scripts/stats.sh")]
        stdout: SplitParser {
            onRead: line => {
                const p = line.trim().split(/\s+/);
                if (p.length < 5) return;
                svc.cpu = +p[0]; svc.memPct = +p[1]; svc.memUsed = p[2]; svc.memTotal = p[3]; svc.temp = +p[4];
                svc.cpuHistory = svc.cpuHistory.concat([svc.cpu]).slice(-24);
            }
        }
    }

    // ---------- media (MPRIS): prefer whatever is playing ----------
    readonly property var players: Mpris.players.values
    readonly property MprisPlayer player: {
        const ps = svc.players;
        for (let i = 0; i < ps.length; i++) if (ps[i].isPlaying) return ps[i];
        return ps.length ? ps[0] : null;
    }
    readonly property bool playing: !!player && player.isPlaying
    readonly property var lyrics: ({})  // lyrics cache shared by every screen's NowPlaying card
    // Spotify's queue for the NowPlaying card's Queue view, from the Web API (scripts/spotify-queue.py; MPRIS has none).
    // Read when the view opens, 1.5 s after a track change, after a skip, and every 20 s while a Queue view is
    // open on some screen (Spotify announces no queue changes, e.g. a song added in the app).
    property var spotifyCurrent: null       // { name, artists, art, uri, ms }
    property var spotifyQueue: []           // up to 20 items Spotify returns, next first
    property string spotifyContext: ""      // what it plays from: "Liked Songs", a playlist or album name
    property string spotifyQueueError: ""   // "login" until `spotify-queue.py login <client id>`; "premium", "offline", "http N"
    property int queueViews: 0              // Queue views open now (one per screen)
    property bool queueBusy: queueProc.running
    function refreshQueue() { queueSettle.restart(); }
    // play the queued track at index i: Spotify can only skip, so skip i + 1 times (as its own queue does)
    function playQueued(i) { if (!queueProc.running) { queueProc.args = ["skip", String(i + 1), (svc.spotifyQueue[i] || {}).uri || ""]; queueProc.running = true; } }
    Timer { id: queueSettle; interval: 1500; onTriggered: if (!queueProc.running) { queueProc.args = []; queueProc.running = true; } }
    Timer { running: svc.queueViews > 0; interval: 20000; repeat: true; onTriggered: svc.refreshQueue() }
    Process {
        id: queueProc
        property var args: []
        command: ["python3", "-I", Quickshell.shellPath("scripts/spotify-queue.py")].concat(args)
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const r = JSON.parse(text);
                    svc.spotifyQueueError = r.error || "";
                    if (r.error) return;
                    svc.spotifyCurrent = r.current; svc.spotifyQueue = r.queue || []; svc.spotifyContext = r.context || "";
                } catch (e) {}
            }
        }
    }
    // true when the player is the fullscreen app (a film in the browser): no music activity for it then
    readonly property bool playerIsFullscreen: {
        if (!covered || !player || !fullApp) return false;
        const names = [player.desktopEntry, player.identity].filter(s => s).map(s => s.toLowerCase());
        return names.some(n => n.indexOf(fullApp) >= 0 || fullApp.indexOf(n) >= 0);
    }
    // MPRIS does not push position updates; ask for them while playing
    Timer { running: svc.playing; interval: 1000; repeat: true; onTriggered: if (svc.player) svc.player.positionChanged() }

    // ---------- equaliser bars from cava, only while something plays and the bars are visible ----------
    property var bars: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    property bool barsWanted: false      // set by the island while its equaliser is on screen
    Process {
        running: svc.playing && svc.barsWanted && !svc.powerSaver
        command: ["cava", "-p", Quickshell.shellPath("scripts/cava.conf")]
        stdout: SplitParser { onRead: line => { const v = line.split(";").filter(s => s !== "").map(Number); if (v.length) svc.bars = v; } }
        onRunningChanged: if (!running) svc.bars = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    }

    // ---------- volume ----------
    readonly property var sink: Pipewire.defaultAudioSink
    PwObjectTracker { objects: [svc.sink] }
    readonly property real volume: sink && sink.audio ? sink.audio.volume : 0
    readonly property bool muted: sink && sink.audio ? sink.audio.muted : false
    function setVolume(v) { if (sink && sink.audio) { sink.audio.muted = false; sink.audio.volume = Math.max(0, Math.min(1, v)); } }

    // ---------- battery ----------
    readonly property var battery: UPower.displayDevice
    readonly property int batteryPct: battery && battery.isPresent ? Math.round(battery.percentage * 100) : -1
    readonly property bool charging: !UPower.onBattery
    readonly property real timeToEmpty: battery ? battery.timeToEmpty : 0

    // ---------- virtual desktops (KWin over D-Bus) ----------
    property int desktopCount: 1
    property int desktop: 1
    // (reported by kwin/covered.js on change: "neon-glass desktop=<n> count=<c>")
    function goToDesktop(n) { Bridge.call("org.kde.KWin", "/KWin", "org.kde.KWin", "setCurrentDesktop", [n]); svc.desktop = n; }

    // ---------- Wi-Fi and Bluetooth ----------
    property bool wifiOn: true
    property bool btOn: false
    Process {
        id: radioQuery
        command: ["sh", "-c", "nmcli -t -f WIFI g; bluetoothctl show 2>/dev/null | grep -q 'Powered: yes' && echo bt-on || echo bt-off"]
        stdout: StdioCollector { onStreamFinished: { svc.wifiOn = text.indexOf("enabled") >= 0; svc.btOn = text.indexOf("bt-on") >= 0; } }
    }
    // re-read on change instead of polling: NetworkManager and BlueZ announce their changes on the system bus
    Process {
        running: true
        command: ["sh", "-c", "gdbus monitor --system --dest org.freedesktop.NetworkManager --object-path /org/freedesktop/NetworkManager & exec gdbus monitor --system --dest org.bluez"]
        stdout: SplitParser { onRead: radioSettle.restart() }
    }
    Timer { id: radioSettle; interval: 400; onTriggered: { radioQuery.running = true; if (svc.btOn) btQuery.running = true; } }
    // ---------- Wi-Fi and Bluetooth pages in the island ----------
    // quickPage is "wifi" or "bt" while that page is open; the lists only refresh then.
    property string quickPage: ""

    property var wifiNetworks: []      // [{ ssid, signal, secure, active, saved }], connected first
    property string wifiBusy: ""       // network being joined
    property string wifiError: ""      // network that failed to join (wrong password, out of range)
    Process {
        id: wifiScan
        property bool rescan: false
        command: ["sh", "-c", "nmcli -t -f NAME,TYPE con show | sed -n 's/:802-11-wireless$//p' | sed 's/^/saved:/'; " +
                  "nmcli -t -f IN-USE,SIGNAL,SECURITY,SSID dev wifi list --rescan " + (rescan ? "yes" : "auto")]
        stdout: StdioCollector {
            onStreamFinished: {
                const saved = [], nets = {};
                for (const l of text.split("\n")) {
                    if (l.startsWith("saved:")) { saved.push(l.slice(6).replace(/\\:/g, ":")); continue; }
                    const m = l.match(/^([* ]?):(\d+):([^:]*):(.+)$/);
                    if (!m) continue;
                    const n = { ssid: m[4].replace(/\\:/g, ":"), signal: +m[2], secure: m[3] !== "" && m[3] !== "--", active: m[1] === "*" };
                    const o = nets[n.ssid];
                    if (!o || n.active || (!o.active && n.signal > o.signal)) nets[n.ssid] = n;
                }
                svc.wifiNetworks = Object.keys(nets).map(k => Object.assign(nets[k], { saved: saved.indexOf(k) >= 0 }))
                    .sort((a, b) => (b.active - a.active) || (b.saved - a.saved) || (b.signal - a.signal));
            }
        }
    }
    function wifiRefresh(rescan) { if (wifiScan.running) return; wifiScan.rescan = !!rescan; wifiScan.running = true; }
    Timer { running: svc.quickPage === "wifi" && svc.wifiOn; repeat: true; interval: 10000; triggeredOnStart: true; onTriggered: svc.wifiRefresh(true) }
    // joining: saved networks come up by name; new secured ones get the password on stdin, so it never shows in a process list
    Process {
        id: wifiJoin
        property string pw: ""
        stdinEnabled: true
        onStarted: if (pw) { write(pw + "\n"); pw = ""; }
        onExited: code => { if (code !== 0) svc.wifiError = svc.wifiBusy; svc.wifiBusy = ""; svc.wifiRefresh(false); radioQuery.running = true; }
    }
    function wifiConnect(n, pw) {
        if (wifiJoin.running) return;
        wifiBusy = n.ssid; wifiError = "";
        wifiJoin.pw = pw || "";
        wifiJoin.command = n.saved && !pw ? ["nmcli", "con", "up", "id", n.ssid]
            : ["nmcli"].concat(pw ? ["--ask"] : []).concat(["dev", "wifi", "connect", n.ssid]);
        wifiJoin.running = true;
    }
    function wifiDisconnect() {
        Quickshell.execDetached(["sh", "-c", "nmcli dev disconnect \"$(nmcli -t -f DEVICE,TYPE dev | sed -n 's/:wifi$//p' | head -1)\""]);
        wifiRetry.restart();
    }
    Timer { id: wifiRetry; interval: 1500; onTriggered: svc.wifiRefresh(false) }

    property var btList: []            // [{ mac, name, paired, connected }], connected first
    property string btBusy: ""         // device being connected, disconnected or paired
    Process {
        id: btListQuery
        command: ["sh", "-c", "bluetoothctl devices | sed 's/^/all /'; bluetoothctl devices Paired | sed 's/^/paired /'; bluetoothctl devices Connected | sed 's/^/conn /'"]
        stdout: StdioCollector {
            onStreamFinished: {
                const all = {}, paired = {}, conn = {};
                for (const l of text.split("\n")) {
                    const m = l.match(/^(all|paired|conn) Device (\S+) (.+)$/);
                    if (!m) continue;
                    if (m[1] === "all") all[m[2]] = m[3]; else if (m[1] === "paired") paired[m[2]] = true; else conn[m[2]] = true;
                }
                svc.btList = Object.keys(all)
                    .map(k => ({ mac: k, name: all[k], paired: !!paired[k], connected: !!conn[k] }))
                    .filter(d => d.paired || !/^([0-9A-F]{2}-){5}[0-9A-F]{2}$/i.test(d.name))   // unnamed strangers are noise
                    .sort((a, b) => (b.connected - a.connected) || (b.paired - a.paired) || a.name.localeCompare(b.name));
            }
        }
    }
    Timer { running: svc.quickPage === "bt" && svc.btOn; repeat: true; interval: 3000; triggeredOnStart: true; onTriggered: btListQuery.running = true }
    // look for new devices while the page is open
    Process {
        running: svc.quickPage === "bt" && svc.btOn
        command: ["bluetoothctl", "--timeout", "30", "scan", "on"]
    }
    Process {
        id: btAct
        onExited: { svc.btBusy = ""; btListQuery.running = true; }
    }
    function btToggle(d) {
        if (btAct.running) return;
        btBusy = d.mac;
        btAct.command = d.connected ? ["bluetoothctl", "disconnect", d.mac]
            : d.paired ? ["bluetoothctl", "connect", d.mac]
            : ["sh", "-c", "bluetoothctl pair \"$0\" && bluetoothctl trust \"$0\" && bluetoothctl connect \"$0\"", d.mac];
        btAct.running = true;
    }

    function setWifi(on) { svc.wifiOn = on; Quickshell.execDetached(["nmcli", "radio", "wifi", on ? "on" : "off"]); }
    function setBt(on) { svc.btOn = on; Quickshell.execDetached(["bluetoothctl", "power", on ? "on" : "off"]); }

    // ---------- auto-hide while a window fills the screen ----------
    // kwin/covered.js sends "neon-glass covered=0|1" over D-Bus (Bridge, below) when the active window
    // becomes (or stops being) fullscreen.
    // Each is per screen: a window on one screen leaves the other screen's island and wallpaper alone.
    property bool covered: false        // the active window is fullscreen (alerts and notifications hold back on every screen)
    property string fullApp: ""         // its window class, e.g. "firefox-esr"
    property string coveredScreen: ""   // the screen it is fullscreen on (output name, e.g. "HDMI-A-1")
    property var overlapScreens: []     // screens where some window sits in the island's spot
    property var filledScreens: []      // screens ("x,y" corners) a window fills, so their wallpaper cannot be seen

    // A screen's video wallpaper (plugin org.neonglass.video) pauses while nobody can see it; all pause in power saver.
    // Settled for a second first, so dragging a window across the screen does not flip it back and forth.
    property var playerScreens: []      // screens ("x,y") the full-screen NowPlaying player covers
    readonly property string wallPaused: powerSaver ? "all" : filledScreens.concat(playerScreens).join(" ")
    onWallPausedChanged: wallSettle.restart()
    Timer {
        id: wallSettle
        interval: 1000
        onTriggered: Bridge.call("org.kde.plasmashell", "/PlasmaShell", "org.kde.PlasmaShell", "evaluateScript", [
            "const f = " + JSON.stringify(svc.wallPaused.split(" ")) + "; " +
            "desktops().forEach(d => { if (d.wallpaperPlugin !== 'org.neonglass.video') return; " +
            "const g = d.screen < 0 ? null : screenGeometry(d.screen); " +
            "const p = f[0] === 'all' || !g || f.indexOf(g.x + ',' + g.y) >= 0; " +
            "d.currentConfigGroup = ['Wallpaper', 'org.neonglass.video', 'General']; d.writeConfig('Paused', p); d.reloadConfig(); });"])
    }
    property var windows: []            // open windows from kwin/covered.js: [{ id, cls, title, active, min, here }]

    // ---------- keyboard lights: the cover's colour while the Spotify background (NowPlaying) is up and playing ----------
    // neon-keyboard hold puts the keyboard in its per-key mode and streams the cover's colour live (RAM only, so
    // song changes wear nothing); on pause, or when windows cover the player everywhere, it stops and the
    // keyboard's saved effect comes back. Does nothing without the keyboard (or its udev rule).
    readonly property var spotify: players.find(p => [p.desktopEntry, p.identity].some(n => n && n.toLowerCase().indexOf("spotify") >= 0)) || null
    readonly property bool spotifyShown: playerScreens.length > 0 && !!spotify && spotify.isPlaying
    readonly property string spotifyArt: spotify ? (spotify.trackArtUrl || "") : ""
    // the island's Keyboard page: what the keys show (neon-keyboard state), and one command at a time
    property var kb: ({ connected: false })
    property int kbLastEffect: 17          // what the page's switch turns back on
    Process {
        id: kbQuery
        command: ["neon-keyboard", "state"]
        stdout: StdioCollector { onStreamFinished: { try { svc.kb = JSON.parse(text); if (svc.kb.effect > 0) svc.kbLastEffect = svc.kb.effect; } catch (e) { svc.kb = { connected: false }; } } }
    }
    function kbRefresh() { if (!kbQuery.running) kbQuery.running = true; }
    property var kbQueue: []
    Process {
        id: kbCmd
        onExited: { if (svc.kbQueue.length) { command = svc.kbQueue.shift(); running = true; } else { kbLater.interval = 300; kbLater.restart(); } }
    }
    Timer { id: kbLater; interval: 300; onTriggered: svc.kbRefresh() }
    function kbRun(args) {
        const c = ["neon-keyboard"].concat(args);
        if (kbCmd.running) kbQueue = [c];         // only the newest waiting command matters (a dragged slider)
        else { kbCmd.command = c; kbCmd.running = true; }
    }
    // a mirror runs on its own (it lasts until stopped), so it is started detached
    function kbMirror(screen) {
        if (screen) Quickshell.execDetached(["neon-keyboard", "mirror", String(screen)]);
        else kbRun(["mirror", "stop"]);
        kbLater.interval = 1500; kbLater.restart();
    }
    Process {
        id: keyLights
        command: ["neon-keyboard", "hold"]
        running: svc.spotifyShown && svc.kb.spotify !== false
        stdinEnabled: true
        onStarted: if (svc.spotifyArt) write(svc.spotifyArt + "\n")
    }
    onSpotifyArtChanged: if (keyLights.running && spotifyArt) keyLights.write(spotifyArt + "\n")
    function focusWindow(id) { Bridge.call("org.kde.KWin", "/WindowsRunner", "org.kde.krunner1", "Run", ["0_" + id, ""]); }
    // KWin window runner actions: 0 activate, 1 close, 2 minimise (checked on KWin 6.3)
    function closeWindow(id) { Bridge.call("org.kde.KWin", "/WindowsRunner", "org.kde.krunner1", "Run", ["1_" + id, ""]); }
    function minimizeWindow(id) { Bridge.call("org.kde.KWin", "/WindowsRunner", "org.kde.krunner1", "Run", ["2_" + id, ""]); }
    // kwin/covered.js calls Bridge (plugin/bridge.h) over D-Bus with each line; the bridge exists before the script is
    // (re)loaded, so its first report is not missed
    Component.onCompleted: {
        radioQuery.running = true;
        const k = ["org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting"];
        Bridge.call(k[0], k[1], k[2], "unloadScript", ["neon-glass-covered"]);
        Bridge.call(k[0], k[1], k[2], "loadScript", [Quickshell.shellPath("kwin/covered.js"), "neon-glass-covered"]);
        Bridge.call(k[0], k[1], k[2], "start");
    }
    // The script sometimes disappears from KWin while the shell runs (seen 2026-12-04, cause unknown), and the
    // island then never hears about windows again. loadScript does nothing while it is loaded (returns -1),
    // so asking again every 30 s brings it back without touching a running one.
    Timer {
        interval: 30000; repeat: true; running: true
        onTriggered: {
            Bridge.call("org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting", "loadScript", [Quickshell.shellPath("kwin/covered.js"), "neon-glass-covered"]);
            Bridge.call("org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting", "start");
        }
    }
    Connections {
        target: Bridge
        function onReceived(line) {
            const m = line.match(/neon-glass covered=(\d)(?: app=(\S*))?(?: screen=(\S*))?/);
            if (m) { svc.covered = m[1] === "1"; svc.fullApp = (m[2] || "").toLowerCase(); svc.coveredScreen = m[3] || ""; }
            const km = line.match(/neon-glass key=(\w+)/);
            if (km) { svc.shortcut(km[1]); return; }
            const fm = line.match(/neon-glass filled=(.*)$/);
            if (fm) { svc.filledScreens = fm[1].split(" ").filter(x => x); return; }
            const dm = line.match(/neon-glass desktop=(\d+) count=(\d+)/);
            if (dm) { svc.desktop = +dm[1]; svc.desktopCount = +dm[2]; return; }
            const wl = line.indexOf("neon-glass windows=");
            if (wl >= 0) { try { svc.windows = JSON.parse(line.slice(wl + 19)); } catch (e) {} return; }
            const o = line.match(/neon-glass overlap=(\S*)/);
            if (o) svc.overlapScreens = o[1].split(",").filter(x => x);
        }
    }
    // Hovering a screen edge (or the pills themselves) reveals that row; it hides again shortly after.
    property bool revealTop: false
    property bool revealBottom: false
    property int topHovers: 0
    property int bottomHovers: 0
    // the island on screen `name` gives way to a window in its spot there, or one fullscreen there
    function hideTop(name) { return (covered && coveredScreen === name || overlapScreens.indexOf(name) >= 0) && !revealTop; }
    readonly property bool hideBottom: !revealBottom    // the dock always waits for a hover
    function hoverTop(on) { topHovers = Math.max(0, topHovers + (on ? 1 : -1)); if (on) { revealTop = true; topHide.stop(); } else if (!topHovers) topHide.restart(); }
    function hoverBottom(on) { bottomHovers = Math.max(0, bottomHovers + (on ? 1 : -1)); if (on) { revealBottom = true; bottomHide.stop(); } else if (!bottomHovers) bottomHide.restart(); }
    Timer { id: topHide; interval: 700; onTriggered: if (!svc.topHovers) svc.revealTop = false }
    Timer { id: peekHide; interval: 3000; onTriggered: if (!svc.bottomHovers) svc.revealBottom = false }
    Timer { id: bottomHide; interval: 700; onTriggered: if (!svc.bottomHovers) svc.revealBottom = false }

    // qs ipc -c neon-glass call shell state   (debugging)
    IpcHandler {
        target: "shell"
        function powerSaver(on: bool): void { svc.setPowerSaver(on); }
        function clearNotifications(): void { svc.clearNotes(); }
        function nextWallpaper(): void { svc.nextWallpaper(); }
        function syncCalendar(): void { svc.syncCalendar(); }    // skip to another catalog video now
        function peekDock(): void { svc.revealBottom = true; peekHide.restart(); }   // shows the dock for 3 s (testing, or a key binding)
        function state(): string { return JSON.stringify({ filled: svc.filledScreens, wallPaused: svc.wallPaused, powerSaver: svc.powerSaver, lowPower: Theme.lowPower, glass: String(Theme.glass), desktop: svc.desktop, desktops: svc.desktopCount, wifi: svc.wifiOn, bt: svc.btOn, caps: svc.caps, cpu: svc.cpu, covered: svc.covered, coveredScreen: svc.coveredScreen, overlap: svc.overlapScreens, revealTop: svc.revealTop, revealBottom: svc.revealBottom, topHovers: svc.topHovers, bottomHovers: svc.bottomHovers }); }
    }

    // ---------- power saver ----------
    // On: KDE's power-saver profile, the screen at 60 Hz, and the shell drops its blur and equaliser.
    // Remembered across restarts in ~/.local/share/neon-glass/power-saver.
    property bool powerSaver: false
    FileView {
        id: psFile
        path: (Quickshell.env("XDG_DATA_HOME") || (Quickshell.env("HOME") + "/.local/share")) + "/neon-glass/power-saver"
        onLoaded: svc.powerSaver = text().trim() === "1"
    }
    function setPowerSaver(on) {
        powerSaver = on;
        psFile.setText(on ? "1" : "0");
        Quickshell.execDetached([Quickshell.shellPath("scripts/power-saver.sh"), on ? "on" : "off"]);
        say({ icon: "leaf", title: on ? "Power saver on" : "Power saver off", sub: on ? "60 Hz, no blur, quieter shell" : "", level: "user" });
    }

    // ---------- focus mode (used by notifications later) ----------
    property bool focus: false

    // ================= island alerts =================
    // Short pop-ups the island shows and then folds away: { icon, title, sub, value (0..1 or -1), image, open, level }.
    // level "user": you just pressed something (volume, brightness, Caps Lock, Focus): always shown.
    // level "critical": low battery: always shown.
    // anything else is news, which waits out fullscreen apps and Focus.
    // Changes in the first seconds after start are the shell reading the current state, not news.
    signal alert(var a)
    property bool ready: false
    Timer { running: true; interval: 3000; onTriggered: svc.ready = true }
    function say(a) {
        if (!svc.ready) return;
        if ((covered || focus) && a.level !== "user" && a.level !== "critical") return;
        svc.alert(a);
    }

    onVolumeChanged: say({ icon: muted ? "mute" : "vol", title: "Volume", value: volume, level: "user" })
    onMutedChanged: say({ icon: muted ? "mute" : "vol", title: muted ? "Muted" : "Volume", value: muted ? 0 : volume, level: "user" })
    onFocusChanged: say({ icon: "moon", title: focus ? "Focus on" : "Focus off", sub: focus ? "Only alerts you cause and low battery" : "", level: "user" })
    onChargingChanged: say({ icon: "plug", title: charging ? "Charging" : "On battery", sub: batteryPct + "%", value: batteryPct / 100 })
    property int lastPct: -1
    onBatteryPctChanged: {
        if (!charging && batteryPct >= 0 && lastPct > 0)
            for (const t of [20, 10, 5]) if (lastPct > t && batteryPct <= t) say({ icon: "batt", title: "Battery low", sub: batteryPct + "% left, plug in soon", value: batteryPct / 100, warn: true, level: "critical" });
        lastPct = batteryPct;
    }

    // screen brightness (KDE's brightness keys and slider)
    Process {
        running: true
        command: [Quickshell.shellPath("scripts/brightness.sh")]
        stdout: SplitParser { onRead: line => svc.say({ icon: "sun", title: "Brightness", value: (+line) / 100, level: "user" }) }
    }

    // Caps Lock, read from a keyboard LED in-process (the kernel keeps every keyboard's LED in step)
    property bool caps: false
    property string capsPath: ""
    Process {
        running: true
        command: ["sh", "-c", "ls -d /sys/class/leds/*::capslock 2>/dev/null | head -1"]
        stdout: StdioCollector { onStreamFinished: svc.capsPath = text.trim() ? text.trim() + "/brightness" : "" }
    }
    FileView {
        id: capsFile
        path: svc.capsPath
        onLoaded: {
            const on = /[1-9]/.test(text());
            if (on !== svc.caps) { svc.caps = on; svc.say({ icon: "caps", title: on ? "Caps Lock on" : "Caps Lock off", level: "user" }); }
        }
    }
    Timer { running: svc.capsPath !== ""; repeat: true; interval: 500; onTriggered: capsFile.reload() }   // ponytail: sysfs LEDs give no change events

    // Bluetooth devices connecting
    property var btDevices: []
    Process {
        id: btQuery
        command: ["bluetoothctl", "devices", "Connected"]
        stdout: StdioCollector {
            onStreamFinished: {
                const now = text.split("\n").map(l => l.match(/^Device \S+ (.+)$/)).filter(m => m).map(m => m[1]);
                for (const d of now) if (svc.btDevices.indexOf(d) < 0) svc.say({ icon: "bt", title: d, sub: "Connected" });
                svc.btDevices = now;
            }
        }
    }
    onBtOnChanged: if (btOn) btQuery.running = true

    // new screenshots in ~/Pictures/Screenshots (Spectacle's default folder)
    FolderListModel {
        id: shots
        folder: "file://" + Quickshell.env("HOME") + "/Pictures/Screenshots"
        nameFilters: ["*.png", "*.jpg", "*.jpeg", "*.webp"]
        sortField: FolderListModel.Time
        showDirs: false
        property int seen: -1
        onStatusChanged: if (status === FolderListModel.Ready && seen < 0) seen = count
        onCountChanged: {
            if (status !== FolderListModel.Ready || seen < 0) return;
            if (count > seen) { const f = get(0, "fileUrl"); svc.say({ icon: "image", title: "Screenshot saved", sub: get(0, "fileName"), image: f, open: f }); }
            seen = count;
        }
    }

    // microphone in use: any app recording from a real input (not cava listening to the speakers)
    PwObjectTracker { objects: Pipewire.nodes.values }   // binds the nodes so their properties can be read
    readonly property var micApps: Pipewire.nodes.values.filter(n => {
        if (!n.isStream || n.isSink || !n.audio) return false;
        const p = n.properties || {};
        return String(p["stream.capture.sink"]) !== "true" && n.name !== "cava";
    }).map(n => (n.properties || {})["application.name"] || n.name)
    readonly property bool micInUse: micApps.length > 0
    onMicInUseChanged: if (micInUse) say({ icon: "mic", title: "Microphone in use", sub: micApps.join(", ") })

    // screen being recorded or shared: KWin publishes a PipeWire video stream for every screencast
    // (Spectacle, OBS, browser screen sharing through the portal)
    readonly property bool recording: Pipewire.nodes.values.some(n => {
        const p = n.properties || {};
        return String(p["media.class"]).indexOf("Video/Source") === 0 && String(p["application.process.binary"]) === "kwin_wayland";
    })
    onRecordingChanged: if (recording) say({ icon: "rec", title: "Screen is being recorded or shared" })

    // ================= colours from the wallpaper =================
    // Plasma rewrites this file when the wallpaper changes; neon-theme (bin/) re-reads the wallpaper with
    // matugen and writes theme.json, which Theme.qml follows live. It does nothing if the wallpaper is the same.
    FileView {
        path: Quickshell.env("HOME") + "/.config/plasma-org.kde.plasma.desktop-appletsrc"
        watchChanges: true
        onFileChanged: { themeRun.running = true; reload(); }
        onLoaded: svc.desktopWall = svc.videoUrlIn(text(), "[Wallpaper][org.neonglass.video][General]")
    }
    Process { id: themeRun; running: true; command: ["neon-theme"] }

    // live wallpaper catalog (~/.local/share/neon-glass/wallpapers/live): a different random video on both
    // screens every shuffle-minutes minutes (neon-wallpaper --random does nothing while a
    // still picture is set, or while the catalog has fewer than two videos)
    // the interval lives in ~/.local/share/neon-glass/shuffle-minutes (default 10), shared with the lock screen
    property real shuffleMinutes: 10
    property real lastShuffleMinutes: 15                // what turning shuffle back on restores
    FileView {
        path: (Quickshell.env("XDG_DATA_HOME") || (Quickshell.env("HOME") + "/.local/share")) + "/neon-glass/shuffle-minutes"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            const m = parseFloat(text());
            if (!(m >= 0)) return;
            svc.shuffleMinutes = m;
            if (m > 0) { svc.lastShuffleMinutes = m; shuffle.interval = svc.shuffleGap(); shuffle.restart(); }
        }
    }
    function shuffleGap() { return shuffleMinutes * 60000; }
    Timer {
        id: shuffle
        running: svc.shuffleMinutes > 0             // 0 = shuffle off
        interval: svc.shuffleGap()
        onTriggered: { shuffleRun.running = true; interval = svc.shuffleGap(); start(); }
    }
    Process {
        id: shuffleRun; command: ["neon-wallpaper", "--random"]
        stderr: SplitParser { onRead: line => console.warn("wallpaper shuffle:", line) }   // e.g. a broken catalog file
    }
    function nextWallpaper() { shuffleRun.running = true; shuffle.interval = shuffleGap(); shuffle.restart(); }

    // ---------- the live catalog, for the island's Walls tab ----------
    property string desktopWall: ""     // file:// URL of the desktop's video, "" when it shows a picture
    property string lockWall: ""        // the same for the lock screen
    function videoUrlIn(text, group) {  // VideoUrl in the first matching group of an ini file
        const i = text.indexOf(group);
        if (i < 0) return "";
        const m = text.slice(i).match(/\nVideoUrl=(.*)/);
        return m ? m[1].trim() : "";
    }
    readonly property string liveDir: (Quickshell.env("XDG_DATA_HOME") || (Quickshell.env("HOME") + "/.local/share")) + "/neon-glass/wallpapers/live"
    property var catalog: []            // [{ url, still, name }] in wallSort order
    // Walls tab order: 0 A–Z, 1 Z–A, 2 newest first, 3 oldest first (not saved: a restart goes back to A–Z)
    property int wallSort: 0
    readonly property var wallSorts: ["A–Z", "Z–A", "Newest", "Oldest"]
    FolderListModel {
        id: liveFolder
        folder: "file://" + svc.liveDir
        nameFilters: ["*-loop.mp4"]
        showDirs: false
        sortField: svc.wallSort < 2 ? FolderListModel.Name : FolderListModel.Time   // Time is newest first
        sortReversed: svc.wallSort === 1 || svc.wallSort === 3
        property int order: svc.wallSort
        onOrderChanged: Qt.callLater(refresh)
        function refresh() {
            const out = [];
            for (let i = 0; i < count; i++) {
                const f = String(get(i, "fileUrl"));
                const n = String(get(i, "fileName")).replace(/-loop\.mp4$/, "").replace(/[-_]+/g, " ");
                out.push({ url: f, still: f.replace(/\.mp4$/, ".png"), name: n.charAt(0).toUpperCase() + n.slice(1) });
            }
            svc.catalog = out;
        }
        onCountChanged: refresh()
        onStatusChanged: if (status === FolderListModel.Ready) refresh()
    }
    // set one video on the desktop, the lock screen or both (neon-wallpaper uses catalog loops as they are)
    function setWall(url, target) {
        Quickshell.execDetached(["neon-wallpaper", url.replace(/^file:\/\//, ""), "--" + target]);
        shuffle.restart();                  // a fresh full interval before the next shuffle
    }
    // to the Trash (recoverable), with its still
    function removeWall(url) {
        const f = url.replace(/^file:\/\//, "");
        Quickshell.execDetached(["sh", "-c", "gio trash \"$0\" \"${0%.mp4}.png\"; neon-theme --lock --force >/dev/null 2>&1", f]);
    }
    // pick a video with a file dialog, then convert it into the catalog
    property bool addingWall: false
    Process {
        id: addWallRun
        command: ["sh", "-c", "f=$(kdialog --title 'Add a live wallpaper' --getopenfilename \"$HOME/Downloads\" 'video/mp4 video/webm video/x-matroska video/quicktime image/gif') || exit 0; neon-wallpaper \"$f\" --catalog && neon-theme --lock --force >/dev/null 2>&1"]
        onRunningChanged: svc.addingWall = running
    }
    function addWall() { if (!addWallRun.running) addWallRun.running = true; }
    function setShuffle(on) {
        const m = on ? lastShuffleMinutes : 0;
        Quickshell.execDetached(["sh", "-c", "printf '%s\\n' \"$0\" > \"$1\"; neon-theme --lock --force >/dev/null 2>&1", String(m),
            (Quickshell.env("XDG_DATA_HOME") || (Quickshell.env("HOME") + "/.local/share")) + "/neon-glass/shuffle-minutes"]);
    }

    // the lock screen (lockscreen/): recopy Plasma's package after a Plasma update, and take the lock screen's
    // colours from its own wallpaper whenever that changes
    Process {
        running: true
        command: ["sh", "-c", "d=$(readlink -f \"$0\"); exec \"$d/../lockscreen/install-lockscreen.sh\" --if-stale", Quickshell.shellPath(".")]
    }
    FileView {
        path: Quickshell.env("HOME") + "/.config/kscreenlockerrc"
        watchChanges: true
        onFileChanged: { lockThemeRun.running = true; reload(); }
        onLoaded: svc.lockWall = svc.videoUrlIn(text(), "[Greeter][Wallpaper][org.neonglass.video][General]")
    }
    Process { id: lockThemeRun; command: ["neon-theme", "--lock"] }

    // ================= notifications =================
    // The shell is the notification server (nothing else owns org.freedesktop.Notifications since Plasma's
    // panels went away). Each one pops up as a card in the island and stays in the island's Alerts tab.
    // Focus and fullscreen windows hold the cards back, except urgent ones; they still land in Alerts.
    signal note(var n)
    property int unread: 0
    property var noteTimes: ({})        // notification id -> when it arrived
    NotificationServer {
        id: notes
        keepOnReload: true
        persistenceSupported: true
        bodySupported: true
        bodyMarkupSupported: false
        actionsSupported: true
        imageSupported: true
        onNotification: n => {
            n.tracked = true;
            const t = Object.assign({}, svc.noteTimes); t[n.id] = Date.now(); svc.noteTimes = t;
            svc.unread++;
            if (n.urgency === NotificationUrgency.Critical || (!svc.focus && !svc.covered)) svc.note(n);
        }
    }
    readonly property var notifications: notes.trackedNotifications.values.slice().reverse()   // newest first
    // the picture for a notification: its image, else its app icon (a name from the icon theme or a path)
    function noteIcon(n) {
        if (!n) return "";
        if (n.image) return n.image;
        const i = n.appIcon || "";
        if (!i) return "";
        return i.startsWith("/") || i.startsWith("file:") || i.startsWith("image:") ? i : Quickshell.iconPath(i, true);
    }
    function noteAgo(n) {
        const t = n ? noteTimes[n.id] : 0;
        if (!t) return "now";
        const m = Math.floor((Date.now() - t) / 60000);
        return m < 1 ? "now" : m < 60 ? m + " min ago" : Math.floor(m / 60) + " h ago";
    }
    // the notification's main action (what clicking it means). Invoking an action already closes a
    // non-resident notification, so only one without a main action is dismissed here.
    function openNote(n) {
        if (!n) return;
        const a = n.actions.find(x => x.identifier === "default");
        if (a) a.invoke();
        else if (!n.resident) n.dismiss();
    }
    function clearNotes() { notes.trackedNotifications.values.slice().forEach(n => n.dismiss()); unread = 0; }

    // ================= calendar =================
    // scripts/calendar-sync.sh downloads the calendar links saved in KDE Wallet (Google's secret iCal addresses)
    // and iCloud (vdirsyncer), then writes events.json: the next two weeks. Every 15 minutes.
    property var events: []
    FileView {
        path: (Quickshell.env("XDG_DATA_HOME") || (Quickshell.env("HOME") + "/.local/share")) + "/neon-glass/events.json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: { try { svc.events = JSON.parse(text()); } catch (e) { svc.events = []; } }
    }
    Process { id: calSync; running: true; command: [Quickshell.shellPath("scripts/calendar-sync.sh")] }
    Timer { running: true; repeat: true; interval: 15 * 60000; onTriggered: calSync.running = true }
    function syncCalendar() { calSync.running = true; }
    SystemClock { id: minute; precision: SystemClock.Minutes }
    readonly property real now: minute.date.getTime()
    readonly property var upcoming: events.filter(e => e.end > now)
    readonly property var nextEvent: upcoming.find(e => !e.allDay && e.start > now - 60000) || null
    readonly property int nextIn: nextEvent ? Math.max(0, Math.round((nextEvent.start - now) / 60000)) : -1   // minutes
    readonly property var eventDays: {
        const m = {};
        for (const e of events) { const d = new Date(e.start); m[d.getFullYear() + "-" + (d.getMonth() + 1) + "-" + d.getDate()] = true; }
        return m;
    }
    // a heads-up 5 minutes before (once per event)
    property string warned: ""
    onNowChanged: {
        if (!nextEvent || nextIn > 5) return;
        const key = nextEvent.title + nextEvent.start;
        if (warned === key) return;
        warned = key;
        // "critical": a meeting reminder shows through Focus and fullscreen apps, like low battery
        say({ icon: "cal", title: nextEvent.title, sub: nextIn <= 0 ? "Starting now" : "In " + nextIn + " min · " + Qt.formatTime(new Date(nextEvent.start), "HH:mm"), level: "critical" });
    }
    // events that touch a given day (all-day and multi-day ones included)
    function eventsOn(day) {
        const a = new Date(day.getFullYear(), day.getMonth(), day.getDate()).getTime(), b = a + 864e5;
        return events.filter(e => e.start < b && e.end > a);
    }
    // "Tue 1 Dec · 11:00 – 11:30", "Tue 1 Dec · all day", "Tue 1 – Thu 3 Dec"
    function eventSpan(e) {
        const s = new Date(e.start), en = new Date(e.end - (e.allDay ? 1 : 0));
        const sameDay = s.toDateString() === en.toDateString();
        if (e.allDay) return sameDay ? Qt.formatDate(s, "ddd d MMM") + " · all day" : Qt.formatDate(s, "ddd d") + " – " + Qt.formatDate(en, "ddd d MMM");
        if (sameDay) return Qt.formatDate(s, "ddd d MMM") + " · " + Qt.formatTime(s, "HH:mm") + " – " + Qt.formatTime(en, "HH:mm");
        return Qt.formatDate(s, "ddd d MMM HH:mm") + " – " + Qt.formatDate(en, "ddd d MMM HH:mm");
    }
    function eventWhen(e) {
        const d = new Date(e.start), t = new Date(now);
        const days = Math.round((new Date(d.getFullYear(), d.getMonth(), d.getDate()) - new Date(t.getFullYear(), t.getMonth(), t.getDate())) / 864e5);
        const day = days === 0 ? "Today" : days === 1 ? "Tomorrow" : Qt.formatDate(d, "ddd d");
        return day + " · " + (e.allDay ? "all day" : Qt.formatTime(d, "HH:mm"));
    }

    // ================= clipboard history =================
    // wl-paste --watch runs only when the clipboard changes (KWin's data-control protocol). Text only, kept in
    // memory (never written to disk), and anything a password manager marks as sensitive is skipped.
    signal shortcut(string name)        // global shortcuts registered by kwin/covered.js (Meta+V: "clipboard")
    property var clips: []              // [{ text, time }], newest first
    Process {
        running: true
        command: ["sh", "-c", "command -v wl-paste >/dev/null || exit 0; exec wl-paste --type text --watch sh -c '[ \"$CLIPBOARD_STATE\" = data ] || exit 0; head -c 20000; printf \"\\036\"'"]
        stderr: SplitParser { onRead: line => console.warn("clipboard watcher:", line) }
        stdout: SplitParser {
            splitMarker: "\u001e"
            onRead: data => {
                const t = data.replace(/\s+$/, "");
                if (!t.trim()) return;
                svc.clips = [{ text: t, time: Date.now() }].concat(svc.clips.filter(c => c.text !== t)).slice(0, 50);
            }
        }
    }
    function copyClip(text) { Quickshell.execDetached(["wl-copy", "--", text]); }
    function removeClip(text) { clips = clips.filter(c => c.text !== text); }
    function clearClips() { clips = []; }
    function ago(t) {
        const m = Math.floor((Date.now() - t) / 60000);
        return m < 1 ? "now" : m < 60 ? m + " min ago" : m < 1440 ? Math.floor(m / 60) + " h ago" : Math.floor(m / 1440) + " d ago";
    }

    // ================= shelf: files dropped on the island =================
    property var shelf: []
    readonly property string shelfPath: (Quickshell.env("XDG_DATA_HOME") || (Quickshell.env("HOME") + "/.local/share")) + "/neon-glass/shelf.json"
    FileView {
        id: shelfFile
        path: svc.shelfPath
        onLoaded: { try { svc.shelf = JSON.parse(text()); } catch (e) { svc.shelf = []; } }
    }
    function shelfAdd(urls) {
        const add = urls.map(String).filter(u => u.startsWith("file://") && shelf.indexOf(u) < 0);
        if (!add.length) return;
        shelf = shelf.concat(add).slice(-12);
        shelfFile.setText(JSON.stringify(shelf));
    }
    function shelfRemove(u) { shelf = shelf.filter(x => x !== u); shelfFile.setText(JSON.stringify(shelf)); }
    function shelfClear() { shelf = []; shelfFile.setText("[]"); }

    function fmt(s) { s = Math.max(0, Math.floor(s || 0)); return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0"); }
    function isoWeek(d) {
        const t = new Date(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()));
        const wd = t.getUTCDay() || 7; t.setUTCDate(t.getUTCDate() + 4 - wd);
        return Math.ceil(((t - Date.UTC(t.getUTCFullYear(), 0, 1)) / 864e5 + 1) / 7);
    }
}
