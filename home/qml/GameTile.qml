import QtQuick
import QtQuick.Effects
import Nativ

// Eine Spielkachel im Stil der PS5: die gewählte ist größer, hat einen weißen Rahmen mit sanftem Schein, und rechts
// neben ihr steht der Spielname. Die übrigen Kacheln rücken dafür zur Seite (die Breite wächst um den Namen).
Item {
    id: tile
    property bool focused: false
    property string title: ""
    property url icon: ""
    signal activated()

    readonly property real side: focused ? Theme.tileSizeFocus : Theme.tileSize
    width: side + (focused ? label.implicitWidth + 44 : 0)
    height: Theme.tileSizeFocus
    Behavior on width { SpringAnimation { spring: 3.0; damping: 0.32; epsilon: 0.25 } }

    Item {
        id: box
        width: tile.side; height: width
        anchors.verticalCenter: parent.verticalCenter
        Behavior on width { SpringAnimation { spring: 3.0; damping: 0.32; epsilon: 0.25 } }

        RectangularShadow {   // weicher heller Schein um die gewählte Kachel (analytisch, ohne Unschärfe-Durchgang)
            visible: tile.focused && probe.indexOf("noshadow") < 0
            anchors.fill: card
            radius: Theme.radius
            blur: 36
            color: Qt.rgba(0.45, 0.7, 1.0, 0.35)
        }

        Rectangle {
            id: card
            anchors.fill: parent
            radius: Theme.radius
            clip: true
            gradient: Gradient {
                GradientStop { position: 0; color: Theme.tileTop }
                GradientStop { position: 1; color: Theme.tileBottom }
            }
            border.width: 1
            border.color: Theme.tileBorder

            Image {   // Spiel-Icon (Phase 2); bis dahin bleibt der Glas-Verlauf sichtbar
                anchors.fill: parent
                source: tile.icon
                fillMode: Image.PreserveAspectCrop
                smooth: true; mipmap: true
                visible: status === Image.Ready
            }
            Text {   // ohne Icon: der Name in der Kachel
                visible: tile.icon == ""
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 18 }
                text: tile.title
                elide: Text.ElideRight
                color: Theme.text
                font { family: Theme.font; pixelSize: Theme.fontSmall; weight: Font.Medium }
            }
        }

        Rectangle {   // weißer Fokusrahmen, leicht abgesetzt
            anchors.fill: card
            anchors.margins: -7
            radius: Theme.radius + 7
            color: "transparent"
            border.width: 4
            border.color: "white"
            opacity: tile.focused ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.fast } }
        }
    }

    Text {   // Spielname rechts neben der gewählten Kachel
        id: label
        x: box.width + 44
        anchors.verticalCenter: parent.verticalCenter
        text: tile.title
        color: Theme.text
        opacity: tile.focused ? 1 : 0
        font { family: Theme.font; pixelSize: 36; weight: Font.Normal }
        Behavior on opacity { NumberAnimation { duration: Theme.normal; easing.type: Easing.OutCubic } }
    }

    TapHandler { onTapped: tile.activated() }
}
