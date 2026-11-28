import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import NeonGlass.Blur

// Floating glass dock: pinned apps as line icons, then any other app with open windows,
// and dots for the virtual desktops when there is more than one.
// Hidden until the pointer touches the bottom edge right where the dock sits; it slides up just
// above the edge and drops away again shortly after the pointer leaves. Windows get the full height.
//
//   click        no window: launch. Otherwise bring the app's window up; click again to cycle through
//                its windows (one window: minimise it).
//   hover        after a moment, a list of the app's windows: click one to focus it, × to close it.
//   right-click  the same list with New window and Close all, even when nothing is open.
// The window list comes from kwin/covered.js (KWin 6.3 shares no window list with other shells).
PanelWindow {
    id: win
    required property var svc
    readonly property int gap: 6            // space between the dock and the screen edge
    readonly property int popRoom: 320      // room above the dock for the window list
    anchors { bottom: true }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.namespace: "neon-glass"
    WlrLayershell.layer: WlrLayer.Overlay
    implicitWidth: Math.max(dock.width, 400) + 40
    // only as tall as what shows (everything sits on the bottom edge, so a resize moves nothing): the 3 px edge strip
    // once the dock has slid away, the dock while it is up, and the window list's room only while that is open
    readonly property bool tucked: svc.hideBottom && dock.y >= dockArea.height + 9 && !pop.visible
    implicitHeight: tucked ? 3 : dock.height + gap + 8 + (popShown || pop.visible ? popRoom : 0)
    // Input: a 3px strip under the dock while hidden; the dock (and its open window list) while shown.
    // (one item that changes size: Region does not follow a switch to a different item)
    mask: Region { item: inputArea }
    // one hover signal for the whole dock: the strip, the dock (and the gap under it) and the window list
    readonly property bool anyHover: stripHover.hovered || dockHover.hovered || popHover.hovered
    onAnyHoverChanged: svc.hoverBottom(anyHover)

    // name, line icon, .desktop id, window classes (lower case)
    readonly property var pinned: [
        { name: "Launcher", icon: "grid", desktop: "", cls: [], launcher: true },
        { name: "Files", icon: "folder", desktop: "org.kde.dolphin", cls: ["org.kde.dolphin", "dolphin"] },
        { name: "Firefox", icon: "globe", desktop: "firefox-esr", cls: ["firefox-esr", "firefox"] },
        { name: "Chrome", icon: "chrome", desktop: "google-chrome", cls: ["google-chrome", "chrome"] },
        { name: "Konsole", icon: "term", desktop: "org.kde.konsole", cls: ["org.kde.konsole", "konsole"] },
        { name: "Spotify", icon: "music", desktop: "spotify", cls: ["spotify"] },
        { name: "Settings", icon: "sliders", desktop: "systemsettings", cls: ["systemsettings"] }
    ]
    // apps that have windows but are not pinned, with their own themed icon. Only replaced when the set
    // of apps changes (not on every title change), so the icons are not rebuilt under the pointer.
    property var extras: []
    property string extrasKey: ""
    function updateExtras() {
        const seen = {}, out = [];
        for (const w of svc.windows) {
            const c = w.cls.toLowerCase();
            if (seen[c] || pinned.some(a => a.cls.indexOf(c) >= 0)) continue;
            seen[c] = true;
            const e = DesktopEntries.heuristicLookup(w.cls);
            out.push({ name: e ? e.name : w.cls, themed: e ? e.icon : "", desktop: e ? e.id : "", cls: [c], extra: true });
        }
        const key = out.map(a => a.cls[0]).join(",");
        if (key !== extrasKey) { extrasKey = key; extras = out; }
    }
    Connections { target: win.svc; function onWindowsChanged() { win.updateExtras(); } }
    Component.onCompleted: updateExtras()
    readonly property var apps: pinned.concat(extras)

    // real glass: KWin blurs exactly the dock and the open window list behind them (plugin/NeonGlass.Blur)
    readonly property var blurShape: {
        const out = [];
        const dy = dockArea.y + dock.y;      // follows the slide frame by frame
        if (dy < height) out.push({ x: dockArea.x, y: dy, w: dock.width, h: Math.min(dock.height, height - dy), r: dock.radius });
        if (pop.visible && pop.opacity > 0.5) out.push({ x: pop.x, y: pop.y, w: pop.width, h: pop.height, r: pop.radius });
        return out;
    }
    function applyBlur() { if (dock.Window.window) Blur.set(dock.Window.window, svc.powerSaver ? [] : blurShape); }
    Connections { target: svc; function onPowerSaverChanged() { applyBlur(); } }
    onBlurShapeChanged: applyBlur()
    onBackingWindowVisibleChanged: applyBlur()     // the first shape can arrive before the window exists

    function windowsOf(app) { return app ? svc.windows.filter(w => app.cls.indexOf(w.cls.toLowerCase()) >= 0) : []; }

    function launch(app) {
        if (app.launcher) svc.shortcut("launcher");          // the Neon Glass launcher (Alt+Space)
        else if (app.extra) { const e = DesktopEntries.byId(app.desktop); if (e) e.execute(); }
        else Quickshell.execDetached(["gtk-launch", app.desktop]);
    }
    function activate(app) {
        const ws = windowsOf(app);
        if (app.launcher || !ws.length) return launch(app);
        const i = ws.findIndex(w => w.active);
        if (i < 0) svc.focusWindow((ws.find(w => !w.min) || ws[0]).id);      // bring the app up
        else if (ws.length > 1) svc.focusWindow(ws[(i + 1) % ws.length].id);  // next of its windows
        else svc.minimizeWindow(ws[0].id);                                    // its only window is in front: put it away
    }

    // ---------- the window list above an icon ----------
    property int popIndex: -1               // app whose list is showing
    property bool popMenu: false            // opened by right-click: shows actions even with no windows
    property real popX: 0                   // centre of that app's icon
    property int hoverIndex: -1
    readonly property var popApp: popIndex >= 0 ? apps[popIndex] : null
    readonly property var popWindows: windowsOf(popApp)
    readonly property bool popShown: !!popApp && !popApp.launcher && (popMenu || popWindows.length > 0) && !svc.hideBottom
    function showPop(index, x, menu) { popIndex = index; popX = x; popMenu = menu; popClose.stop(); }
    Timer { id: popOpen; interval: 400; property int index: -1; property real x: 0; onTriggered: win.showPop(index, x, false) }
    Timer { id: popClose; interval: 350; onTriggered: { if (!popHover.hovered && win.hoverIndex < 0) win.popIndex = -1; } }
    Connections { target: win.svc; function onHideBottomChanged() { if (win.svc.hideBottom) win.popIndex = -1; } }

    // while shown: the dock, plus the window list (and the gap down to it) when that is open
    Item {
        id: inputArea
        x: win.svc.hideBottom ? strip.x : win.popShown ? Math.min(dockArea.x, pop.x) : dockArea.x
        y: win.svc.hideBottom ? strip.y : win.popShown ? pop.y : dockArea.y
        width: (win.svc.hideBottom ? strip.x + strip.width : win.popShown ? Math.max(dockArea.x + dockArea.width, pop.x + pop.width) : dockArea.x + dockArea.width) - x
        height: win.height - y
    }
    Item {
        id: strip
        x: dockArea.x; width: dockArea.width
        y: win.height - 3; height: 3
        HoverHandler { id: stripHover }
    }


    Rectangle {
        id: pop
        width: 340
        height: popCol.implicitHeight + 20
        x: Math.max(8, Math.min(win.width - width - 8, win.popX - width / 2))
        y: dockArea.y + dock.y - height - 10
        radius: 20
        color: Theme.glass
        border.color: Theme.line
        opacity: win.popShown ? 1 : 0
        visible: opacity > 0
        scale: win.popShown ? 1 : 0.96
        transformOrigin: Item.Bottom
        Behavior on opacity { NumberAnimation { duration: 160 } }
        Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
        HoverHandler {
            id: popHover
            enabled: win.popShown
            onHoveredChanged: { if (!hovered) popClose.restart(); else popClose.stop(); }
        }

        Column {
            id: popCol
            x: 10; y: 10; width: parent.width - 20
            spacing: 4

            // app name + New window
            Item {
                width: parent.width; height: 34
                Text {
                    x: 8; anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 130; elide: Text.ElideRight
                    text: win.popApp ? win.popApp.name : ""
                    color: Theme.ink; font { family: Theme.font; pixelSize: 14; weight: Font.Bold }
                }
                Text {
                    anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    text: "+ New window"
                    color: newHover.hovered ? Theme.accent : Theme.ink2
                    font { family: Theme.font; pixelSize: 12; weight: Font.Medium }
                    HoverHandler { id: newHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: { win.launch(win.popApp); win.popIndex = -1; } }
                }
            }

            Text {
                visible: win.popWindows.length === 0
                x: 8; height: 30; verticalAlignment: Text.AlignVCenter
                text: "No open windows"
                color: Theme.ink2; font { family: Theme.font; pixelSize: 12 }
            }

            // the windows (scrolls past 6)
            ListView {
                id: winList
                width: parent.width
                height: Math.min(contentHeight, 6 * 40)
                visible: win.popWindows.length > 0
                clip: true; spacing: 4
                boundsBehavior: Flickable.StopAtBounds
                model: win.popWindows
                delegate: Rectangle {
                    id: wrow
                    required property var modelData
                    width: winList.width; height: 36; radius: 12
                    color: modelData.active ? Theme.alpha(Theme.accent, 0.10) : rowHover.hovered ? Theme.tile : "transparent"
                    border.color: modelData.active ? Theme.alpha(Theme.accent, 0.35) : "transparent"
                    Rectangle {
                        x: 10; anchors.verticalCenter: parent.verticalCenter
                        width: 6; height: 6; radius: 3
                        color: wrow.modelData.active ? Theme.accent : wrow.modelData.min ? "transparent" : Theme.ink2
                        border.color: Theme.ink2; border.width: wrow.modelData.min ? 1 : 0
                    }
                    Text {
                        x: 24; anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 24 - 40; elide: Text.ElideRight
                        text: wrow.modelData.title || win.popApp.name
                        color: wrow.modelData.active ? Theme.accent : wrow.modelData.min ? Theme.ink2 : Theme.ink
                        font { family: Theme.font; pixelSize: 12; weight: wrow.modelData.active ? Font.DemiBold : Font.Normal }
                    }
                    Rectangle {
                        visible: rowHover.hovered
                        anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                        width: 24; height: 24; radius: 8
                        color: xHover.hovered ? Theme.danger : Qt.rgba(1, 1, 1, 0.08)
                        Icon { anchors.centerIn: parent; name: "x"; size: 12; color: Theme.ink }
                        HoverHandler { id: xHover; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: win.svc.closeWindow(wrow.modelData.id) }
                    }
                    HoverHandler { id: rowHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler {
                        onTapped: p => { if (!(rowHover.hovered && p.position.x > wrow.width - 34)) { win.svc.focusWindow(wrow.modelData.id); win.popIndex = -1; } }
                    }
                }
            }

            // Close all
            Item {
                visible: win.popWindows.length > 1 || (win.popMenu && win.popWindows.length > 0)
                width: parent.width; height: 30
                Text {
                    x: 8; anchors.verticalCenter: parent.verticalCenter
                    text: win.popWindows.length > 1 ? "Close all " + win.popWindows.length + " windows" : "Close window"
                    color: closeAllHover.hovered ? Theme.danger : Theme.ink2
                    font { family: Theme.font; pixelSize: 12; weight: Font.Medium }
                    HoverHandler { id: closeAllHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: { win.popWindows.forEach(w => win.svc.closeWindow(w.id)); win.popIndex = -1; } }
                }
            }
        }
    }

    // The dock plus the gap under it. Its HoverHandler is an ancestor of the icons, so hovering an icon
    // still counts as hovering the dock (a sibling underneath would lose the hover to the icons).
    Item {
        id: dockArea
        x: (win.width - dock.width) / 2; width: dock.width
        y: win.height - dock.height - win.gap; height: dock.height + win.gap
        HoverHandler { id: dockHover }

        Rectangle {
            id: dock
            y: win.svc.hideBottom ? dockArea.height + 10 : 0
            Behavior on y { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }   // quick, so the first click lands on an icon
            width: row.implicitWidth + 20
            height: 66
            radius: 22
            color: Theme.glass
            border.color: Theme.line

            Row {
                id: row
                anchors { top: parent.top; topMargin: 8; horizontalCenter: parent.horizontalCenter }
                spacing: 6
                Repeater {
                    model: win.apps
                    Item {
                        id: tile
                        required property var modelData
                        required property int index
                        readonly property var wins: win.windowsOf(modelData)
                        readonly property bool frontmost: wins.some(w => w.active)
                        width: 48; height: 54
                        // a divider before the first unpinned app
                        Rectangle {
                            visible: !!tile.modelData.extra && tile.index === win.pinned.length
                            x: -4; y: 4; width: 1; height: 40
                            color: Theme.line
                        }
                        Rectangle {
                            width: 48; height: 48; radius: 14
                            color: hover.hovered ? Qt.rgba(1, 1, 1, 0.07) : "transparent"
                            y: hover.hovered ? -4 : 0
                            scale: hover.hovered ? 1.08 : 1
                            Behavior on y { NumberAnimation { duration: 180; easing.type: Easing.OutBack } }
                            Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutBack } }
                            Icon {
                                visible: !tile.modelData.extra
                                anchors.centerIn: parent
                                size: 24
                                name: tile.modelData.icon || ""
                                color: tile.modelData.launcher ? Theme.accent : Theme.ink
                                opacity: tile.modelData.launcher || hover.hovered ? 1 : 0.8
                            }
                            Image {
                                visible: !!tile.modelData.extra
                                anchors.centerIn: parent
                                width: 26; height: 26
                                source: tile.modelData.extra ? Quickshell.iconPath(tile.modelData.themed || tile.modelData.cls[0], "application-x-executable") : ""
                                sourceSize: Qt.size(52, 52)
                            }
                            HoverHandler {
                                id: hover
                                cursorShape: Qt.PointingHandCursor
                                onHoveredChanged: {
                                    const cx = tile.mapToItem(win.contentItem, tile.width / 2, 0).x;
                                    if (hovered) {
                                        win.hoverIndex = tile.index;
                                        if (win.popIndex >= 0 && !win.popMenu) win.showPop(tile.index, cx, false);   // list already open: follow the pointer
                                        else { popOpen.index = tile.index; popOpen.x = cx; popOpen.restart(); }
                                    } else {
                                        if (win.hoverIndex === tile.index) win.hoverIndex = -1;
                                        popOpen.stop(); popClose.restart();
                                    }
                                }
                            }
                            TapHandler { onTapped: { popOpen.stop(); win.popIndex = -1; win.activate(tile.modelData); } }
                            TapHandler {
                                acceptedButtons: Qt.RightButton
                                onTapped: { popOpen.stop(); if (!tile.modelData.launcher) win.showPop(tile.index, tile.mapToItem(win.contentItem, tile.width / 2, 0).x, true); }
                            }
                        }
                        // running: a bar, longer with more than one window, brighter for the app in front
                        Rectangle {
                            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 1 }
                            width: tile.wins.length > 1 ? 22 : 14; height: 3; radius: 2
                            color: Theme.accent
                            opacity: tile.frontmost ? 1 : 0.55
                            visible: tile.wins.length > 0
                            Behavior on width { NumberAnimation { duration: 200 } }
                        }
                        // separator after the launcher
                        Rectangle {
                            visible: tile.index === 0
                            x: 52; y: 4; width: 1; height: 40
                            color: Theme.line
                        }
                    }
                }

                // virtual desktops: a dot each, the current one stretched; only when there is more than one.
                // Click a dot or scroll here to switch.
                Item {
                    visible: win.svc.desktopCount > 1
                    width: desks.implicitWidth + 26; height: 48
                    Rectangle { x: 3; y: 4; width: 1; height: 40; color: Theme.line }
                    Row {
                        id: desks
                        x: 17; anchors.verticalCenter: parent.verticalCenter
                        spacing: 8
                        Repeater {
                            model: Math.max(1, win.svc.desktopCount)
                            Rectangle {
                                required property int index
                                readonly property bool current: index + 1 === win.svc.desktop
                                anchors.verticalCenter: parent.verticalCenter
                                width: current ? 22 : 6; height: 6; radius: 3
                                color: current ? Theme.accent : Qt.rgba(1, 1, 1, 0.28)
                                Behavior on width { NumberAnimation { duration: 250; easing.type: Easing.OutCubic } }
                                Behavior on color { ColorAnimation { duration: 250 } }
                                Rectangle {
                                    visible: parent.current
                                    anchors.centerIn: parent
                                    width: parent.width + 10; height: parent.height + 10; radius: height / 2
                                    color: Theme.alpha(Theme.accent, 0.25)
                                    z: -1
                                }
                                MouseArea {
                                    anchors.fill: parent; anchors.margins: -8
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: win.svc.goToDesktop(index + 1)
                                }
                            }
                        }
                    }
                    WheelHandler {
                        onWheel: e => {
                            const n = win.svc.desktop + (e.angleDelta.y < 0 ? 1 : -1);
                            if (n >= 1 && n <= win.svc.desktopCount) win.svc.goToDesktop(n);
                        }
                    }
                }
            }
        }
    }

    // qs ipc -c neon-glass call dock list <app index>   (shows that app's window list; for testing)
    IpcHandler {
        target: "dock"
        function list(i: int): void { win.showPop(i, win.width / 2, true); }   // run "call shell peekDock" first
    }
}
