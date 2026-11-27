import QtQuick
import Quickshell
import Quickshell.Wayland
import NeonGlass.Blur

// The large pixel clock on the desktop, bottom-left, under windows, on a frosted glass card
// so it reads on any wallpaper.
PanelWindow {
    id: clockWin
    property bool lowPower: Theme.lowPower
    onLowPowerChanged: applyBlur()
    anchors { bottom: true; left: true }
    margins { bottom: 150; left: 80 }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Bottom
    WlrLayershell.namespace: "neon-glass-clock"
    color: "transparent"
    mask: Region {}
    implicitWidth: card.width
    implicitHeight: card.height

    SystemClock { id: clock; precision: SystemClock.Minutes }

    // KWin blurs the wallpaper behind the card (plugin/NeonGlass.Blur)
    readonly property var blurShape: [{ x: 0, y: 0, w: card.width, h: card.height, r: card.radius }]
    function applyBlur() { if (card.Window.window) Blur.set(card.Window.window, Theme.lowPower ? [] : blurShape); }
    onBlurShapeChanged: applyBlur()
    onBackingWindowVisibleChanged: applyBlur()     // the first shape can arrive before the window exists

    Rectangle {
        id: card
        width: col.implicitWidth + 72
        height: col.implicitHeight + 52
        radius: 36
        color: Theme.glass
        border.color: Theme.line

        Column {
            id: col
            x: 36; y: 22
            spacing: 10
            Text {
                text: Qt.formatTime(clock.date, "HH:mm")
                color: Theme.ink
                font { family: Theme.font; pixelSize: 176; weight: Font.Bold; letterSpacing: 2 }
            }
            Row {
                spacing: 12
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 7; height: 7; radius: 4
                    color: Theme.accent
                }
                Text {
                    text: Qt.formatDate(clock.date, "dddd, d MMMM").toUpperCase()
                    color: Theme.accent
                    font { family: Theme.font; pixelSize: 16; weight: Font.Bold; letterSpacing: 3 }
                }
            }
        }
    }
}
