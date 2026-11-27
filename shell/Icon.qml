import QtQuick
import "Icons.js" as Icons

// A line icon from Icons.js, drawn in any colour.
// SVG needs #rrggbb plus a separate opacity, so the colour is split here.
Image {
    property string name
    property color color: "white"
    property real strokeWidth: 1.6
    property int size: 16
    readonly property string hex: "#" + [color.r, color.g, color.b].map(v => Math.round(v * 255).toString(16).padStart(2, "0")).join("")
    width: size
    height: size
    sourceSize: Qt.size(size * 2, size * 2)
    smooth: true
    opacity: color.a
    source: Icons.svg(name, hex, strokeWidth)
}
