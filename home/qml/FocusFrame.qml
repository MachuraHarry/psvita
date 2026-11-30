import QtQuick
import Nativ

// Fokusrahmen für Controller-Bedienung: dünner heller Rand mit etwas Abstand um das Elternelement (wie die gewählte
// Kachel der PS5). Ein Element hat den Fokus, wenn "shown" gesetzt ist; der Rahmen blendet weich ein und aus.
Rectangle {
    property bool shown: false
    property real gap: 4                 // Abstand zum Element
    property real baseRadius: Theme.radius
    anchors.fill: parent
    anchors.margins: -gap
    radius: baseRadius + gap
    color: "transparent"
    border.width: 2
    border.color: Qt.rgba(1, 1, 1, glow)
    opacity: shown ? 1 : 0
    visible: opacity > 0
    Behavior on opacity { NumberAnimation { duration: Theme.fast } }
    // leichtes "Atmen" des Rahmens, solange er den Fokus zeigt (PS5)
    property real glow: 0.95
    SequentialAnimation on glow {
        running: shown
        loops: Animation.Infinite
        NumberAnimation { to: 0.55; duration: 1100; easing.type: Easing.InOutSine }
        NumberAnimation { to: 0.95; duration: 1100; easing.type: Easing.InOutSine }
    }
    Rectangle {   // weicher Schein außen
        anchors.fill: parent
        anchors.margins: -3
        radius: parent.radius + 3
        color: "transparent"
        border.width: 3
        border.color: Qt.rgba(0.55, 0.75, 1.0, 0.18 * parent.glow)
    }
}
