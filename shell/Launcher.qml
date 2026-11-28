import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import NeonGlass.Blur

// The launcher (Alt+Space, Alt+F2, or the dock's grid button): one search for apps, commands, maths and the web.
//   apps       fuzzy match on name, generic name, keywords and description; the ones you open most come first
//   commands   lock, sleep, log out, restart, shut down, Wi-Fi, Bluetooth, Focus, power saver, wallpaper, ...
//   maths      "12*7+3" shows the answer; Enter copies it
//   web        the last row searches the web for what you typed
// ↑↓ (or Tab) moves, Enter opens, Esc or a click outside closes. Typing goes here only while it is open.
PanelWindow {
    id: win
    required property var svc
    property bool open: false
    property int sel: 0

    visible: open
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.namespace: "neon-glass-launcher"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

    function show() { query.text = ""; sel = 0; open = true; query.forceActiveFocus(); }
    function close() { open = false; }
    function toggle() { if (open) close(); else show(); }
    function exec(cmd) { Quickshell.execDetached(cmd); }

    Connections { target: win.svc; function onShortcut(name) { if (name === "launcher") win.toggle(); } }
    IpcHandler { target: "launcher"; function toggle(): void { win.toggle(); } }   // qs ipc -c neon-glass call launcher toggle

    // ---------- how often each thing was opened, so favourites rise ----------
    property var usage: ({})
    FileView {
        id: usageFile
        path: (Quickshell.env("XDG_DATA_HOME") || (Quickshell.env("HOME") + "/.local/share")) + "/neon-glass/launcher.json"
        onLoaded: { try { win.usage = JSON.parse(text()); } catch (e) { win.usage = {}; } }
    }
    function bump(key) {
        const u = Object.assign({}, usage);
        u[key] = (u[key] || 0) + 1;
        usage = u;
        usageFile.setText(JSON.stringify(u));
    }

    // ---------- what can be found ----------
    readonly property var apps: DesktopEntries.applications.values.filter(e => !e.noDisplay)
    readonly property var commands: [
        { key: "cmd:lock", name: "Lock screen", sub: "Lock the session now", icon: "lock", words: "lock away", run: () => exec(["loginctl", "lock-session"]) },
        { key: "cmd:sleep", name: "Sleep", sub: "Suspend the laptop", icon: "moon", words: "suspend sleep", run: () => exec(["systemctl", "suspend"]) },
        { key: "cmd:logout", name: "Log out", sub: "End this session", icon: "x", words: "logout sign out exit", run: () => Bridge.call("org.kde.Shutdown", "/Shutdown", "org.kde.Shutdown", "logout") },
        { key: "cmd:restart", name: "Restart", sub: "Reboot the computer", icon: "repeat", words: "reboot restart", run: () => Bridge.call("org.kde.Shutdown", "/Shutdown", "org.kde.Shutdown", "logoutAndReboot") },
        { key: "cmd:shutdown", name: "Shut down", sub: "Power off", icon: "x", words: "shutdown power off poweroff halt", run: () => Bridge.call("org.kde.Shutdown", "/Shutdown", "org.kde.Shutdown", "logoutAndShutdown") },
        { key: "cmd:powermenu", name: "Power menu", sub: "Lock, sleep, log out, restart, shut down (Ctrl+Alt+Del)", icon: "power", words: "power menu session leave", run: () => svc.shortcut("power") },
        { key: "cmd:wifi", name: "Wi-Fi " + (svc.wifiOn ? "off" : "on"), sub: "Turn Wi-Fi " + (svc.wifiOn ? "off" : "on"), icon: "wifi", words: "wifi wireless network internet", run: () => svc.setWifi(!svc.wifiOn) },
        { key: "cmd:bt", name: "Bluetooth " + (svc.btOn ? "off" : "on"), sub: "Turn Bluetooth " + (svc.btOn ? "off" : "on"), icon: "bt", words: "bluetooth headphones", run: () => svc.setBt(!svc.btOn) },
        { key: "cmd:focus", name: "Focus " + (svc.focus ? "off" : "on"), sub: "Silence notifications", icon: "moon", words: "focus do not disturb dnd quiet", run: () => svc.focus = !svc.focus },
        { key: "cmd:power", name: "Power saver " + (svc.powerSaver ? "off" : "on"), sub: "60 Hz, no blur, quieter shell", icon: "leaf", words: "power saver battery save", run: () => svc.setPowerSaver(!svc.powerSaver) },
        { key: "cmd:wall", name: "Next wallpaper", sub: "Another live wallpaper from the catalog", icon: "image", words: "wallpaper background shuffle next video", run: () => svc.nextWallpaper() },
        { key: "cmd:clip", name: "Clipboard history", sub: "What you copied (Alt+V)", icon: "clip", words: "clipboard copy paste history", run: () => svc.shortcut("clipboard") },
        { key: "cmd:cal", name: "Calendar", sub: "Today and what is coming up", icon: "cal", words: "calendar events meetings agenda", run: () => exec(["qs", "ipc", "-c", "neon-glass", "call", "island", "tab", "calendar"]) },
        { key: "cmd:shot", name: "Screenshot", sub: "Take a screenshot with Spectacle", icon: "image", words: "screenshot capture screen grab print", run: () => exec(["spectacle"]) }
    ]

    // a fuzzy score for one text: exact > starts with > a word starts with > contains > letters in order
    function score(text, q) {
        if (!text) return 0;
        const t = String(text).toLowerCase();
        if (t === q) return 100;
        if (t.startsWith(q)) return 80;
        if ((" " + t.replace(/[-_.]/g, " ")).indexOf(" " + q) >= 0) return 65;
        if (t.indexOf(q) >= 0) return 45;
        let i = 0;
        for (const c of t) if (c === q[i]) i++;
        return i === q.length ? 20 : 0;
    }

    readonly property var results: {
        const q = query.text.trim().toLowerCase();
        const out = [];
        if (!q) {   // nothing typed: what you open most, then a few commands
            const ranked = apps.map(e => ({ e: e, n: win.usage["app:" + e.id] || 0 })).filter(x => x.n > 0)
                .sort((a, b) => b.n - a.n).slice(0, 6).map(x => appItem(x.e));
            return ranked.length ? ranked : apps.slice().sort((a, b) => a.name.localeCompare(b.name)).slice(0, 6).map(appItem);
        }
        // maths: digits and operators only (so nothing else can run)
        if (/^[\d\s+\-*/().,%^]+$/.test(q) && /\d\s*[+\-*/%^]\s*[\d(]/.test(q)) {
            try {
                const r = Function("\"use strict\"; return (" + q.replace(/\^/g, "**").replace(/,/g, "") + ");")();
                if (typeof r === "number" && isFinite(r)) {
                    const v = Math.round(r * 1e10) / 1e10;
                    out.push({ kind: "calc", name: "= " + v.toLocaleString(Qt.locale(), "f", v % 1 ? Math.min(10, String(v).split(".")[1].length) : 0), sub: q + "   ·   Enter copies the answer", icon: "sliders", tag: "Maths", run: () => win.exec(["wl-copy", "--", String(v)]) });
                }
            } catch (e) {}
        }
        const found = [];
        for (const e of apps) {
            const s = Math.max(score(e.name, q), 0.75 * score(e.genericName, q), 0.6 * score((e.keywords || []).join(" "), q), 0.4 * score(e.comment, q));
            if (s > 0) found.push({ s: s + Math.min(20, 2 * (win.usage["app:" + e.id] || 0)), item: appItem(e) });
        }
        for (const c of commands) {
            const s = Math.max(score(c.name, q), 0.7 * score(c.words, q));
            if (s > 0) found.push({ s: s + Math.min(20, 2 * (win.usage[c.key] || 0)), item: { kind: "cmd", key: c.key, name: c.name, sub: c.sub, icon: c.icon, tag: "Command", run: c.run } });
        }
        found.sort((a, b) => b.s - a.s);
        // with a clear match, loose "letters in order" matches are noise
        const top = found.length ? found[0].s : 0;
        for (const f of found.filter(f => f.s >= top * 0.45).slice(0, 7)) out.push(f.item);
        out.push({ kind: "web", name: "Search the web for “" + query.text.trim() + "”", sub: "DuckDuckGo", icon: "globe", tag: "Web",
                   run: () => win.exec(["xdg-open", "https://duckduckgo.com/?q=" + encodeURIComponent(query.text.trim())]) });
        return out;
    }
    function appItem(e) {
        return { kind: "app", key: "app:" + e.id, name: e.name, sub: e.genericName || e.comment || "", themed: e.icon, tag: "App", run: () => e.execute() };
    }
    onResultsChanged: sel = 0

    function activate(i) {
        const r = results[i];
        if (!r) return;
        if (r.key) bump(r.key);
        close();
        r.run();
    }

    // ---------- the look: a dimmed screen and a frosted panel ----------
    readonly property var blurShape: open ? [{ x: panel.x, y: panel.y, w: panel.width, h: panel.height, r: panel.radius }] : []
    function applyBlur() { if (panel.Window.window) Blur.set(panel.Window.window, svc.powerSaver ? [] : blurShape); }
    onBlurShapeChanged: applyBlur()
    onBackingWindowVisibleChanged: applyBlur()

    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.38)
        MouseArea { anchors.fill: parent; onClicked: win.close() }
    }

    Rectangle {
        id: panel
        width: 720
        height: 66 + 1 + list.height + 36
        x: (win.width - width) / 2
        y: Math.round(win.height * 0.2)
        radius: 26
        color: Theme.glass
        border.color: Theme.line
        MouseArea { anchors.fill: parent }        // clicks on the panel do not close it

        // search
        Item {
            width: parent.width; height: 66
            Icon { x: 24; anchors.verticalCenter: parent.verticalCenter; name: "search"; size: 24; color: Theme.accent }
            TextInput {
                id: query
                x: 62; width: parent.width - 86
                anchors.verticalCenter: parent.verticalCenter
                color: Theme.ink; selectionColor: Theme.alpha(Theme.accent, 0.4)
                font { family: Theme.font; pixelSize: 26; weight: Font.Bold }
                focus: true
                Text {
                    visible: !query.text
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Search apps, commands, maths…"
                    color: Qt.rgba(1, 1, 1, 0.32); font: query.font
                }
                Keys.onPressed: e => {
                    if (e.key === Qt.Key_Escape) { win.close(); e.accepted = true; }
                    else if (e.key === Qt.Key_Down || e.key === Qt.Key_Tab) { win.sel = Math.min(win.results.length - 1, win.sel + 1); list.positionViewAtIndex(win.sel, ListView.Contain); e.accepted = true; }
                    else if (e.key === Qt.Key_Up || e.key === Qt.Key_Backtab) { win.sel = Math.max(0, win.sel - 1); list.positionViewAtIndex(win.sel, ListView.Contain); e.accepted = true; }
                    else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { win.activate(win.sel); e.accepted = true; }
                }
            }
        }
        Rectangle { y: 66; width: parent.width; height: 1; color: Theme.line }

        // results
        ListView {
            id: list
            x: 12; y: 75; width: parent.width - 24
            height: Math.min(count, 7) * 54
            clip: true; spacing: 4
            boundsBehavior: Flickable.StopAtBounds
            model: win.results
            delegate: Rectangle {
                id: row
                required property var modelData
                required property int index
                readonly property bool on: index === win.sel
                width: list.width; height: 50; radius: 14
                color: on ? Theme.alpha(Theme.accent, 0.12) : "transparent"
                border.color: on ? Theme.alpha(Theme.accent, 0.4) : "transparent"
                Item {
                    x: 12; width: 32; height: 32; anchors.verticalCenter: parent.verticalCenter
                    Image {
                        visible: row.modelData.kind === "app"
                        anchors.fill: parent
                        source: row.modelData.kind === "app" ? Quickshell.iconPath(row.modelData.themed || "", "application-x-executable") : ""
                        sourceSize: Qt.size(64, 64)
                        asynchronous: true
                    }
                    Rectangle {
                        visible: row.modelData.kind !== "app"
                        anchors.fill: parent; radius: 10
                        color: Theme.alpha(Theme.accent, 0.14)
                        Icon { anchors.centerIn: parent; name: row.modelData.icon || "grid"; size: 16; color: Theme.accent }
                    }
                }
                Column {
                    x: 56; anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 56 - 100; spacing: 2
                    Text { width: parent.width; elide: Text.ElideRight; text: row.modelData.name; color: row.on ? Theme.accent : Theme.ink; font { family: Theme.font; pixelSize: 14; weight: Font.DemiBold } }
                    Text { visible: text !== ""; width: parent.width; elide: Text.ElideRight; text: row.modelData.sub || ""; color: Theme.ink2; font { family: Theme.font; pixelSize: 11 } }
                }
                Text {
                    anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                    text: row.on ? "Enter ↵" : row.modelData.tag
                    color: row.on ? Theme.accent : Theme.ink2
                    font { family: Theme.font; pixelSize: 10; weight: Font.Bold; letterSpacing: 1 }
                }
                MouseArea {
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onEntered: win.sel = row.index
                    onClicked: win.activate(row.index)
                }
            }
        }

        Text {
            anchors { bottom: parent.bottom; bottomMargin: 12; horizontalCenter: parent.horizontalCenter }
            text: "↑↓  SELECT    ·    ENTER  OPEN    ·    ESC  CLOSE"
            color: Qt.rgba(1, 1, 1, 0.35)
            font { family: Theme.font; pixelSize: 10; weight: Font.Bold; letterSpacing: 1 }
        }
    }
}
