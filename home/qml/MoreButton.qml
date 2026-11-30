import QtQuick
import QtQuick.Effects
import Phoenix

// Runder Optionen-Knopf "…" wie bei der PS5: ohne Fokus durchscheinend grau, mit Fokus weiß mit dunklen Punkten.
// Die drei Punkte sind gezeichnet (Text sitzt nie ganz mittig).
Item {
    id: b
    property bool focused: false
    property real size: Theme.buttonHeight
    signal tapped()
    width: size; height: size
    scale: tap.pressed ? 0.94 : focused ? 1.06 : 1.0
    Behavior on scale { NumberAnimation { duration: Theme.fast; easing.type: Theme.ease } }
    RectangularShadow {
        anchors.fill: face
        visible: b.focused && probe.indexOf("noshadow") < 0
        radius: face.radius
        blur: 26
        spread: 2
        color: Qt.rgba(1, 1, 1, 0.22)
    }
    Rectangle {
        id: face
        anchors.fill: parent
        radius: width / 2
        color: b.focused ? "white" : Qt.rgba(1, 1, 1, tap.pressed ? 0.26 : 0.16)
        Behavior on color { ColorAnimation { duration: Theme.fast } }
        Row {
            anchors.centerIn: parent
            spacing: b.size * 0.1
            Repeater {
                model: 3
                Rectangle {
                    width: b.size * 0.1; height: width; radius: width / 2
                    color: b.focused ? Theme.textOnLight : Theme.text
                }
            }
        }
    }
    TapHandler { id: tap; onTapped: b.tapped() }
}
