import QtQuick
import QtQuick.Effects
import Nativ

// Eine Spielkachel: wächst mit Federanimation, wenn sie den Fokus hat; leuchtender Rand.
Item {
    id: tile
    property bool focused: false
    property string title: ""
    property color tint: Theme.tile
    signal activated()

    width: focused ? Theme.tileSizeFocus : Theme.tileSize
    height: width
    Behavior on width { SpringAnimation { spring: 3.2; damping: 0.28; epsilon: 0.25 } }

    RectangularShadow {
        visible: tile.focused && probe.indexOf("noshadow") < 0   // (nur die gewählte Kachel: Schatten kosten Füllrate)   // weicher Schatten ohne Unschärfe-Durchgang (Qt 6.9+: analytisch im Shader)
        anchors.fill: card
        offset.y: tile.focused ? 22 : 12
        radius: Theme.radius
        blur: tile.focused ? 48 : 24
        spread: 0
        color: Qt.rgba(0.07, 0.35, 1.0, tile.focused ? 0.45 : 0.2)   // blauer Schein statt schwarzem Schatten
        Behavior on offset.y { NumberAnimation { duration: Theme.normal } }
    }

    Rectangle {
        id: card
        anchors.fill: parent
        radius: Theme.radius
        gradient: Gradient {
            GradientStop { position: 0; color: tile.focused ? Qt.lighter(Theme.tileTop, 1.25) : Theme.tileTop }
            GradientStop { position: 1; color: Theme.tileBottom }
        }
        border.width: tile.focused ? 4 : 1
        border.color: tile.focused ? Theme.accentSoft : Theme.tileBorder
        Behavior on border.width { NumberAnimation { duration: Theme.fast } }

        Text {
            anchors { left: parent.left; bottom: parent.bottom; margins: 22 }
            text: tile.title
            color: Theme.text
            font { family: Theme.font; pixelSize: Theme.fontBody; weight: Font.Medium }
        }
    }

    TapHandler { onTapped: tile.activated() }
}
