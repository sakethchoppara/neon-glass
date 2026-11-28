import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import NeonGlass.Blur

// The power menu (Ctrl+Alt+Del, or "Power" in the launcher): lock, sleep, log out, restart, shut down.
// ←→ (or Tab) moves, Enter picks, Esc or a click outside closes. Log out, restart and shut down end the
// session, so they ask twice: the first press arms the tile, the second (within 4 s) does it.
PanelWindow {
    id: win
    required property var svc
    property bool open: false
    property int sel: 0
    property int armed: -1

    visible: open
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.namespace: "neon-glass-power"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

    function show() { sel = 0; armed = -1; open = true; keys.forceActiveFocus(); }
    function close() { open = false; armed = -1; }
    function toggle() { if (open) close(); else show(); }

    Connections { target: win.svc; function onShortcut(name) { if (name === "power") win.toggle(); } }
    IpcHandler { target: "power"; function toggle(): void { win.toggle(); } }   // qs ipc -c neon-glass call power toggle

    readonly property var actions: [
        { name: "Lock", icon: "lock", run: () => Quickshell.execDetached(["loginctl", "lock-session"]) },
        { name: "Sleep", icon: "moon", run: () => Quickshell.execDetached(["systemctl", "suspend"]) },
        { name: "Log out", icon: "logout", confirm: true, run: () => Bridge.call("org.kde.Shutdown", "/Shutdown", "org.kde.Shutdown", "logout") },
        { name: "Restart", icon: "restart", confirm: true, run: () => Bridge.call("org.kde.Shutdown", "/Shutdown", "org.kde.Shutdown", "logoutAndReboot") },
        { name: "Shut down", icon: "power", confirm: true, run: () => Bridge.call("org.kde.Shutdown", "/Shutdown", "org.kde.Shutdown", "logoutAndShutdown") }
    ]
    function pick(i) {
        const a = actions[i];
        if (a.confirm && armed !== i) { sel = i; armed = i; disarm.restart(); return; }
        close();
        a.run();
    }
    Timer { id: disarm; interval: 4000; onTriggered: win.armed = -1 }

    // ---------- the look: a dimmed screen and a frosted row ----------
    readonly property var blurShape: open ? [{ x: panel.x, y: panel.y, w: panel.width, h: panel.height, r: panel.radius }] : []
    function applyBlur() { if (panel.Window.window) Blur.set(panel.Window.window, svc.powerSaver ? [] : blurShape); }
    onBlurShapeChanged: applyBlur()
    onBackingWindowVisibleChanged: applyBlur()

    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.5)
        MouseArea { anchors.fill: parent; onClicked: win.close() }
    }

    Item {
        id: keys
        focus: true
        Keys.onPressed: e => {
            const n = win.actions.length;
            if (e.key === Qt.Key_Escape) win.close();
            else if (e.key === Qt.Key_Right || e.key === Qt.Key_Tab) { win.sel = (win.sel + 1) % n; win.armed = -1; }
            else if (e.key === Qt.Key_Left || e.key === Qt.Key_Backtab) { win.sel = (win.sel + n - 1) % n; win.armed = -1; }
            else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) win.pick(win.sel);
            else return;
            e.accepted = true;
        }
    }

    Rectangle {
        id: panel
        width: row.width + 32
        height: row.height + 32 + 34
        anchors.centerIn: parent
        radius: 30
        color: Theme.glass
        border.color: Theme.line
        MouseArea { anchors.fill: parent }        // clicks on the panel do not close it

        Row {
            id: row
            x: 16; y: 16; spacing: 10
            Repeater {
                model: win.actions
                Rectangle {
                    id: tile
                    required property var modelData
                    required property int index
                    readonly property bool on: index === win.sel
                    readonly property bool hot: index === win.armed
                    readonly property color tone: hot ? Theme.danger : Theme.accent
                    width: 118; height: 128; radius: 22
                    color: on ? Theme.alpha(tone, hot ? 0.18 : 0.12) : Theme.tile
                    border.color: on ? Theme.alpha(tone, 0.5) : "transparent"
                    Behavior on color { ColorAnimation { duration: 120 } }

                    Rectangle {
                        width: 52; height: 52; radius: 18
                        anchors.horizontalCenter: parent.horizontalCenter; y: 22
                        color: Theme.alpha(tile.on ? tile.tone : Qt.rgba(1, 1, 1, 1), tile.on ? 0.16 : 0.06)
                        Icon { anchors.centerIn: parent; name: tile.modelData.icon; size: 24; color: tile.on ? tile.tone : Theme.ink }
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter; y: 88
                        text: tile.hot ? "Press again" : tile.modelData.name
                        color: tile.on ? tile.tone : Theme.ink
                        font { family: Theme.font; pixelSize: 14; weight: Font.DemiBold }
                    }
                    MouseArea {
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onEntered: if (win.sel !== tile.index) { win.sel = tile.index; win.armed = -1; }
                        onClicked: win.pick(tile.index)
                    }
                }
            }
        }

        Text {
            anchors { bottom: parent.bottom; bottomMargin: 14; horizontalCenter: parent.horizontalCenter }
            text: win.armed >= 0 ? win.actions[win.armed].name.toUpperCase() + " · PRESS AGAIN TO CONFIRM"
                                 : "←→  SELECT    ·    ENTER  PICK    ·    ESC  CLOSE"
            color: win.armed >= 0 ? Theme.danger : Qt.rgba(1, 1, 1, 0.35)
            font { family: Theme.font; pixelSize: 10; weight: Font.Bold; letterSpacing: 1 }
        }
    }
}
