// Neon Glass Alt+Tab (a KWin window switcher layout; install.sh installs it and selects it).
// A glass row of live window previews: the app icon sits on each preview's corner and the title below.
// KWin does the switching (Alt+Tab, Alt+Shift+Tab, release to pick); here ←→, a click, or the × closes one.
// The accent is Plasma's accent colour, which neon-theme sets from the wallpaper.
import QtQuick
import org.kde.plasma.core as PlasmaCore
import org.kde.kwin 3.0 as KWin
import org.kde.kirigami 2.20 as Kirigami

KWin.TabBoxSwitcher {
    id: tabBox

    readonly property color accent: Kirigami.Theme.highlightColor
    readonly property string font: "Pixelify Sans"

    Instantiator {
        active: tabBox.visible
        delegate: PlasmaCore.Dialog {
            location: PlasmaCore.Types.Floating
            backgroundHints: PlasmaCore.Dialog.NoBackground
            visible: true
            flags: Qt.Popup | Qt.X11BypassWindowManagerHint
            x: tabBox.screenGeometry.x + (tabBox.screenGeometry.width - panel.width) / 2
            y: tabBox.screenGeometry.y + (tabBox.screenGeometry.height - panel.height) / 2

            mainItem: Rectangle {
                id: panel
                // previews keep the screen's shape; the row scrolls when it is wider than 90% of the screen
                readonly property real ratio: tabBox.screenGeometry.height / tabBox.screenGeometry.width
                readonly property int cardW: 232
                readonly property int thumbH: Math.round((cardW - 16) * ratio)
                width: Math.min(row.contentWidth, tabBox.screenGeometry.width * 0.9) + 28
                height: thumbH + 16 + 40 + 28
                radius: 28
                color: Qt.rgba(14 / 255, 14 / 255, 14 / 255, 0.9)    // no blur behind a switcher, so nearly solid
                border.color: Qt.rgba(1, 1, 1, 0.10)
                focus: true

                ListView {
                    id: row
                    x: 14; y: 14
                    width: parent.width - 28; height: parent.height - 28
                    orientation: ListView.Horizontal
                    spacing: 8
                    clip: true
                    model: tabBox.model
                    currentIndex: tabBox.currentIndex
                    highlightMoveDuration: 120
                    highlightFollowsCurrentItem: true
                    preferredHighlightBegin: width / 2 - panel.cardW / 2
                    preferredHighlightEnd: width / 2 + panel.cardW / 2
                    highlightRangeMode: ListView.ApplyRange
                    onCurrentIndexChanged: tabBox.currentIndex = currentIndex

                    delegate: MouseArea {
                        id: card
                        required property int index
                        required property var model
                        readonly property bool on: ListView.isCurrentItem
                        width: panel.cardW; height: row.height
                        hoverEnabled: true
                        onClicked: tabBox.model.activate(index)

                        Rectangle {
                            anchors.fill: parent
                            radius: 20
                            color: card.on ? Qt.rgba(tabBox.accent.r, tabBox.accent.g, tabBox.accent.b, 0.14)
                                 : card.containsMouse ? Qt.rgba(1, 1, 1, 0.06) : "transparent"
                            border.color: card.on ? Qt.rgba(tabBox.accent.r, tabBox.accent.g, tabBox.accent.b, 0.55) : "transparent"
                        }

                        Rectangle {          // the preview, in a dark well so small windows still look framed
                            id: well
                            x: 8; y: 8
                            width: parent.width - 16; height: panel.thumbH
                            radius: 13
                            color: Qt.rgba(1, 1, 1, 0.04)
                            clip: true
                            KWin.WindowThumbnail {
                                anchors.fill: parent
                                anchors.margins: 4
                                wId: card.model.windowId
                            }
                        }
                        Rectangle {          // app icon on the preview's corner
                            x: well.x + 8; y: well.y + well.height - 30
                            width: 38; height: 38; radius: 12
                            color: Qt.rgba(14 / 255, 14 / 255, 14 / 255, 0.92)
                            border.color: Qt.rgba(1, 1, 1, 0.12)
                            Kirigami.Icon { anchors.centerIn: parent; width: 26; height: 26; source: card.model.icon }
                        }
                        Text {
                            x: 56; y: well.y + well.height + 14
                            width: parent.width - 66
                            text: card.model.caption
                            elide: Text.ElideRight
                            textFormat: Text.PlainText
                            color: card.on ? tabBox.accent : Qt.rgba(1, 1, 1, 0.9)
                            font { family: tabBox.font; pixelSize: 13; weight: Font.DemiBold }
                        }
                        Rectangle {          // close
                            visible: card.model.closeable && typeof tabBox.model.close !== "undefined" && (card.containsMouse || card.on)
                            x: well.x + well.width - 30; y: well.y + 6
                            width: 24; height: 24; radius: 8
                            color: closeArea.containsMouse ? "#ff5a5a" : Qt.rgba(14 / 255, 14 / 255, 14 / 255, 0.85)
                            Text { anchors.centerIn: parent; text: "×"; color: "white"; font { family: tabBox.font; pixelSize: 16; weight: Font.Bold } }
                            MouseArea { id: closeArea; anchors.fill: parent; hoverEnabled: true; onClicked: tabBox.model.close(card.index) }
                        }
                    }
                }

                Text {
                    visible: row.count === 0
                    anchors.centerIn: parent
                    text: "No open windows"
                    color: Qt.rgba(1, 1, 1, 0.58)
                    font { family: tabBox.font; pixelSize: 14 }
                }

                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Left) row.decrementCurrentIndex();
                    else if (event.key === Qt.Key_Right) row.incrementCurrentIndex();
                    else return;
                    tabBox.currentIndex = row.currentIndex;
                }
            }
        }
    }
}
