import QtQuick

// Month grid, Monday first, today in neon; ‹ › page through months.
Column {
    id: cal
    property date today: new Date()
    property int offset: 0
    property var marks: ({})        // "yyyy-m-d" -> true: days that have events get a dot
    property var selected: null     // the picked day (a Date), outlined
    signal picked(date day)         // a day of the shown month was clicked
    // a day picked elsewhere (or from another month) brings its month into view
    onSelectedChanged: if (selected) offset = (selected.getFullYear() - today.getFullYear()) * 12 + selected.getMonth() - today.getMonth()
    readonly property date shown: new Date(today.getFullYear(), today.getMonth() + offset, 1)
    spacing: 4

    Item {
        width: cal.width; height: 24
        Text {
            anchors.centerIn: parent
            text: Qt.formatDate(cal.shown, "MMMM yyyy").toUpperCase()
            color: Theme.ink; font { family: Theme.font; pixelSize: 13; weight: Font.Bold; letterSpacing: 1.5 }
        }
        Repeater {
            model: [{ t: "‹", d: -1, a: Qt.AlignLeft }, { t: "›", d: 1, a: Qt.AlignRight }]
            Text {
                required property var modelData
                anchors { left: modelData.d < 0 ? parent.left : undefined; right: modelData.d > 0 ? parent.right : undefined; verticalCenter: parent.verticalCenter }
                width: 24; horizontalAlignment: Text.AlignHCenter
                text: modelData.t; color: ma.containsMouse ? Theme.accent : Theme.ink2
                font { family: Theme.font; pixelSize: 18; weight: Font.Bold }
                MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: cal.offset += modelData.d }
            }
        }
    }

    Grid {
        columns: 7
        readonly property real cell: cal.width / 7
        Repeater {
            model: ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]
            Text {
                required property string modelData
                width: parent.cell; height: 20
                horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                text: modelData; color: Theme.ink2; font { family: Theme.font; pixelSize: 10 }
            }
        }
        Repeater {
            model: {
                const m = cal.shown, lead = (m.getDay() + 6) % 7;
                const days = new Date(m.getFullYear(), m.getMonth() + 1, 0).getDate();
                const prev = new Date(m.getFullYear(), m.getMonth(), 0).getDate();
                const out = [];
                for (let i = lead; i > 0; i--) out.push({ n: prev - i + 1, out: true });
                for (let n = 1; n <= days; n++)
                    out.push({ n: n, out: false, today: cal.offset === 0 && n === cal.today.getDate(), y: m.getFullYear(), m: m.getMonth(),
                               sel: !!cal.selected && cal.selected.getFullYear() === m.getFullYear() && cal.selected.getMonth() === m.getMonth() && cal.selected.getDate() === n,
                               mark: !!cal.marks[m.getFullYear() + "-" + (m.getMonth() + 1) + "-" + n] });
                while (out.length % 7) out.push({ n: out.length - lead - days + 1, out: true });
                return out;
            }
            Rectangle {
                required property var modelData
                width: parent.cell; height: 22; radius: 7
                color: modelData.today ? Theme.accent : dayHover.containsMouse && !modelData.out ? Qt.rgba(1, 1, 1, 0.08) : "transparent"
                border.color: modelData.sel ? Theme.accent : "transparent"
                MouseArea {
                    id: dayHover
                    anchors.fill: parent
                    enabled: !modelData.out
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: cal.picked(new Date(modelData.y, modelData.m, modelData.n))
                }
                Text {
                    anchors.centerIn: parent
                    text: modelData.n
                    color: modelData.today ? "#0a0a0a" : modelData.out ? Qt.rgba(1, 1, 1, 0.2) : Theme.ink
                    font { family: Theme.font; pixelSize: 12; weight: modelData.today ? Font.Bold : Font.Medium }
                }
                Rectangle {
                    visible: !!modelData.mark
                    anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 1 }
                    width: 3; height: 3; radius: 1.5
                    color: modelData.today ? "#0a0a0a" : Theme.accent
                }
            }
        }
    }
}
