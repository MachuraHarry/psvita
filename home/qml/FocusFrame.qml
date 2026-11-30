import QtQuick
import Phoenix

// Fokusrahmen wie bei der PS5: ruhiger weißer Rand mit etwas Abstand um das Elternelement, außen ein weicher heller
// Schein. Blendet zügig ein und aus und zieht sich dabei von außen an das Element heran.
Rectangle {
    id: f
    property bool shown: false
    property real gap: 5                 // Abstand zum Element
    property real baseRadius: Theme.radius
    property real grow: shown ? 0 : 4
    anchors.fill: parent
    anchors.margins: -gap - grow
    radius: baseRadius + gap + grow
    color: "transparent"
    border.width: 3
    border.color: "white"
    opacity: shown ? 1 : 0
    visible: opacity > 0
    Behavior on opacity { NumberAnimation { duration: Theme.fast; easing.type: Theme.ease } }
    Behavior on grow { NumberAnimation { duration: Theme.fast; easing.type: Theme.ease } }
    Rectangle {   // weicher Schein außen
        anchors.fill: parent
        anchors.margins: -4
        radius: parent.radius + 4
        color: "transparent"
        border.width: 4
        border.color: Qt.rgba(1, 1, 1, 0.16)
    }
}
