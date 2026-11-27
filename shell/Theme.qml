pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Colours, fonts and shared numbers for the whole shell.
// The accent is read from ~/.local/share/neon-glass/theme.json when it exists
// (written by the wallpaper colour step); otherwise the default lime is used.
Singleton {
    id: t

    property color accent: themeJson.accent || "#c8ff2e"
    property color glowA: themeJson.glowA || "#0e3a34"
    property bool lowPower: false        // power saver: no blur, so the glass turns solid to stay readable
    readonly property color glassTint: themeJson.glass || Qt.rgba(14 / 255, 14 / 255, 14 / 255, 0.62)   // see-through: KWin blurs what is behind (plugin/NeonGlass.Blur)
    readonly property color glass: lowPower ? Qt.rgba(glassTint.r, glassTint.g, glassTint.b, 1) : glassTint

    readonly property color bg: "#0a0a0a"
    readonly property color ink: Qt.rgba(1, 1, 1, 0.96)
    readonly property color ink2: Qt.rgba(1, 1, 1, 0.58)
    readonly property color line: Qt.rgba(1, 1, 1, 0.10)
    readonly property color glassLight: Qt.rgba(1, 1, 1, 0.06)
    readonly property color tile: Qt.rgba(1, 1, 1, 0.05)
    readonly property color danger: "#ff5a5a"

    readonly property string font: "Pixelify Sans"
    readonly property string mono: "VT323"

    function alpha(c, a) { return Qt.rgba(c.r, c.g, c.b, a); }

    property var themeJson: ({})
    FileView {
        path: (Quickshell.env("XDG_DATA_HOME") || (Quickshell.env("HOME") + "/.local/share")) + "/neon-glass/theme.json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: { try { t.themeJson = JSON.parse(text()); } catch (e) { t.themeJson = {}; } }
        onLoadFailed: t.themeJson = {}
    }
}
