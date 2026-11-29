import QtQuick
import QtQuick.Layouts
import Nativ

// Obere Leiste: Name links, rechts WLAN, Akku, Uhrzeit (und in Phase 1 der fps-Zähler).
Item {
    id: bar
    property real fps: 0
    height: 96

    Text {
        anchors { left: parent.left; leftMargin: Theme.margin; verticalCenter: parent.verticalCenter }
        text: "NATIV"
        color: Theme.text
        font { family: Theme.font; pixelSize: 34; weight: Font.DemiBold; letterSpacing: 6 }
    }

    RowLayout {
        anchors { right: parent.right; rightMargin: Theme.margin; verticalCenter: parent.verticalCenter }
        spacing: 36

        Text {   // Phase 1: Messwert, kommt später weg
            text: Math.round(bar.fps) + " fps"
            color: Theme.textMuted   // (Qt zeichnet nur bei Bewegung neu: im Ruhezustand ist der Wert niedrig, das ist kein Ruckeln)
            font { family: Theme.font; pixelSize: Theme.fontSmall }
        }
        Text {
            text: systemStatus.wifi ? "WLAN" : "offline"
            color: systemStatus.wifi ? Theme.textMuted : "#ff8a80"
            font { family: Theme.font; pixelSize: Theme.fontSmall; letterSpacing: 2 }
        }
        Text {
            visible: systemStatus.battery >= 0
            text: (systemStatus.charging ? "⚡ " : "") + systemStatus.battery + " %"
            color: systemStatus.battery <= 15 && !systemStatus.charging ? "#ff6b6b" : Theme.text
            font { family: Theme.font; pixelSize: Theme.fontBody }
        }
        Text {
            id: clock
            color: Theme.text
            font { family: Theme.font; pixelSize: Theme.fontBody; weight: Font.Medium }
            function update() { text = Qt.formatTime(new Date(), "HH:mm") }
            Component.onCompleted: update()
            Timer { interval: 1000; running: true; repeat: true; onTriggered: clock.update() }
        }
    }
}
