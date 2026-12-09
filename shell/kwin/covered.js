// KWin script for the Neon Glass shell: reports whether the active window is fullscreen, and which
// app it is, and whether any window overlaps the island's spot at the top centre ("neon-glass overlap=0|1"). Maximised windows do not count: they fit between the pills and the dock.
// KWin 6.3 does not share window state with other shells, so this sends these lines to the shell over D-Bus
// (plugin/bridge.h: "neon-glass covered=0|1 app=<window class>"); nothing is written to the journal.
function send(line) { callDBus("org.neonglass.Shell", "/Shell", "org.neonglass.Shell", "event", line); }
let last = null;
const watched = new Set();

function covers(w) {
    return !!w && !w.minimized && w.normalWindow && w.fullScreen;
}

function report() {
    const w = workspace.activeWindow;
    const line = covers(w) ? "neon-glass covered=1 app=" + (w.resourceClass || "") + " screen=" + (w.output ? w.output.name : "")
                          : "neon-glass covered=0 app= screen=";
    if (line !== last) {
        last = line;
        send(line);
    }
}

function watch(w) {
    if (!w || watched.has(w.internalId.toString())) return;
    watched.add(w.internalId.toString());
    w.frameGeometryChanged.connect(report);
    w.fullScreenChanged.connect(report);
    w.minimizedChanged.connect(report);
    w.closed.connect(() => { watched.delete(w.internalId.toString()); report(); });
}

// ---- does any window sit where the island rests (top centre)? ----
// The island at rest is at most ~380 x 52 logical px at the top centre of each screen.
const ISLAND_HALF_WIDTH = 190, ISLAND_BOTTOM = 58;
let lastOverlap = null;
function onCurrentDesktop(w) {
    return w.onAllDesktops || w.desktops.some(d => d.id === workspace.currentDesktop.id);   // desktop objects are not ===
}
// The screens (output names) whose island spot window w covers; each screen's island hides on its own.
function overlaps(w) {
    if (!w || w.minimized || w.hidden || w.hiddenByShowDesktop || !w.normalWindow && !w.dialog || !onCurrentDesktop(w)) return [];
    if (w.resourceClass === "quickshell" || w.resourceClass === "plasmashell") return [];   // the shell's own surfaces
    const g = w.frameGeometry;
    return workspace.screens.filter(o => {
        const s = o.geometry, cx = s.x + s.width / 2;
        return g.x < cx + ISLAND_HALF_WIDTH && g.x + g.width > cx - ISLAND_HALF_WIDTH &&
               g.y < s.y + ISLAND_BOTTOM && g.y + g.height > s.y;
    }).map(o => o.name);
}
function reportOverlap() {
    const screens = new Set(), by = [];
    workspace.windowList().forEach(w => { const o = overlaps(w); if (o.length) { by.push(w.resourceClass); o.forEach(n => screens.add(n)); } });
    // "neon-glass overlap=eDP-1,HDMI-A-1 by=konsole" (by is for debugging); empty list = every spot is free
    const line = "neon-glass overlap=" + [...screens].sort().join(",") + " by=" + by.join(",");
    if (line !== lastOverlap) {
        lastOverlap = line;
        send(line);
    }
}
const watchedOverlap = new Set();
function watchOverlap(w) {
    if (!w || watchedOverlap.has(w.internalId.toString())) return;
    watchedOverlap.add(w.internalId.toString());
    w.frameGeometryChanged.connect(reportOverlap);
    w.minimizedChanged.connect(reportOverlap);
    w.desktopsChanged.connect(reportOverlap);
    w.closed.connect(() => { watchedOverlap.delete(w.internalId.toString()); reportOverlap(); });
}
workspace.windowList().forEach(watchOverlap);
workspace.windowAdded.connect(w => { watchOverlap(w); reportOverlap(); });
workspace.windowRemoved.connect(reportOverlap);
workspace.currentDesktopChanged.connect(reportOverlap);
workspace.screensChanged.connect(reportOverlap);
if (workspace.showingDesktopChanged) workspace.showingDesktopChanged.connect(reportOverlap);   // not in every KWin version
reportOverlap();

// ---- the open windows, for the dock (it has no other way to see them on KWin 6.3) ----
// One JSON line per change: [{ id, cls, title, active, min }]. The dock focuses or closes a window
// through KWin's window runner on D-Bus ("0_<id>" activates, "2_<id>" closes).
let lastWindows = null;
function reportWindows() {
    const list = workspace.windowList()
        .filter(w => w.normalWindow && !w.skipTaskbar && w.resourceClass !== "quickshell")
        .map(w => ({ id: w.internalId.toString(), cls: String(w.resourceClass), title: String(w.caption),
                     active: w === workspace.activeWindow, min: !!w.minimized, here: onCurrentDesktop(w) }));
    const line = JSON.stringify(list);
    if (line !== lastWindows) {
        lastWindows = line;
        send("neon-glass windows=" + line);
    }
}
const watchedList = new Set();
function watchList(w) {
    if (!w || watchedList.has(w.internalId.toString())) return;
    watchedList.add(w.internalId.toString());
    w.captionChanged.connect(reportWindows);
    w.minimizedChanged.connect(reportWindows);
    w.desktopsChanged.connect(reportWindows);
    w.closed.connect(() => { watchedList.delete(w.internalId.toString()); reportWindows(); });
}
workspace.windowList().forEach(watchList);
workspace.windowAdded.connect(w => { watchList(w); reportWindows(); });
workspace.windowRemoved.connect(reportWindows);
workspace.windowActivated.connect(reportWindows);
workspace.currentDesktopChanged.connect(reportWindows);
reportWindows();

// ---- is the desktop hidden: some window on this desktop fills its screen (maximised or fullscreen)? ----
// The shell pauses that screen's video wallpaper then, since nobody can see it. Screens are sent as "x,y"
// (their top-left corner), which is how Plasma's desktop scripting can tell its desktops apart.
let lastFilled = null;
function fills(w) {
    if (!w || w.minimized || w.hidden || !w.normalWindow || !onCurrentDesktop(w)) return false;
    if (w.resourceClass === "quickshell") return false;   // the shell's own surfaces, e.g. the full-screen player
    if (w.fullScreen) return true;
    const a = workspace.clientArea(KWin.MaximizeArea, w), g = w.frameGeometry;
    return g.width >= a.width - 4 && g.height >= a.height - 4;
}
function reportFilled() {
    const f = new Set(workspace.windowList().filter(w => fills(w) && w.output).map(w => w.output.geometry.x + "," + w.output.geometry.y));
    const line = "neon-glass filled=" + [...f].sort().join(" ");
    if (line !== lastFilled) { lastFilled = line; send(line); }
}
workspace.windowList().forEach(w => { w.frameGeometryChanged.connect(reportFilled); w.minimizedChanged.connect(reportFilled); w.fullScreenChanged.connect(reportFilled); });
workspace.windowAdded.connect(w => { w.frameGeometryChanged.connect(reportFilled); w.minimizedChanged.connect(reportFilled); w.fullScreenChanged.connect(reportFilled); reportFilled(); });
workspace.windowRemoved.connect(reportFilled);
workspace.currentDesktopChanged.connect(reportFilled);
workspace.screensChanged.connect(reportFilled);
reportFilled();

// ---- the current virtual desktop and how many there are (so the shell need not poll) ----
let lastDesk = null;
function reportDesktops() {
    const ds = workspace.desktops, cur = workspace.currentDesktop;
    const line = "neon-glass desktop=" + (ds.findIndex(d => d.id === cur.id) + 1) + " count=" + ds.length;
    if (line !== lastDesk) { lastDesk = line; send(line); }
}
workspace.currentDesktopChanged.connect(reportDesktops);
workspace.desktopsChanged.connect(reportDesktops);
reportDesktops();

// ---- shortcuts for the shell: KWin owns global shortcuts, so they are registered here and reported ----
registerShortcut("NeonGlassClipboard", "Neon Glass: clipboard history", "Meta+V", () => send("neon-glass key=clipboard"));
registerShortcut("NeonGlassLauncher", "Neon Glass: launcher", "Alt+Space", () => send("neon-glass key=launcher"));
registerShortcut("NeonGlassLauncherF2", "Neon Glass: launcher (Alt+F2)", "Alt+F2", () => send("neon-glass key=launcher"));
registerShortcut("NeonGlassPower", "Neon Glass: power menu", "Ctrl+Alt+Del", () => send("neon-glass key=power"));
registerShortcut("NeonGlassClipboardAlt", "Neon Glass: clipboard history (Alt+V)", "Alt+V", () => send("neon-glass key=clipboard"));

workspace.windowList().forEach(watch);
workspace.windowAdded.connect(watch);
workspace.windowActivated.connect(w => { watch(w); report(); });
workspace.currentDesktopChanged.connect(report);
workspace.windowList().forEach(w => w.outputChanged && w.outputChanged.connect(report));   // fullscreen window moved to another screen
report();

// The island shows volume and brightness itself, so Plasma's own pop-up is made invisible.
// (restore.sh unloads this script and restarts plasmashell, which brings the pop-up back.)
function hideOsd(w) { if (w && w.onScreenDisplay) w.opacity = 0; }
workspace.windowList().forEach(hideOsd);
workspace.windowAdded.connect(hideOsd);
