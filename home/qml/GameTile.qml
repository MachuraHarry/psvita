import QtQuick
import QtQuick.Effects
import Nativ

// Spielkachel wie bei der PS5: klein, dicht an dicht, oben ausgerichtet. Die gewählte ist größer, hat einen dünnen
// hellen Rahmen, und ihr Name steht klein darunter (linksbündig).
Item {
    id: tile
    property bool focused: false
    property string title: ""
    property url icon: ""
    property url background: ""      // (für den Hintergrund und die Infozeile der Startseite)
    property string mode: ""
    property string lastPlayed: ""
    property string playTime: ""
    property string version: ""
    property string update: ""       // neuere Version auf Sonys Server ("" = aktuell)
    signal activated()

    readonly property real side: focused ? Theme.tileSizeFocus : Theme.tileSize
    width: side
    height: Theme.tileSizeFocus + 56          // Platz für den Namen unter der gewählten Kachel
    Behavior on width { NumberAnimation { duration: Theme.fast; easing.type: Easing.OutCubic } }

    Item {
        id: box
        width: tile.side; height: width       // oben ausgerichtet (y = 0), wie bei der PS5
        Behavior on width { NumberAnimation { duration: Theme.fast; easing.type: Easing.OutCubic } }

        RectangularShadow {
            visible: tile.focused && probe.indexOf("noshadow") < 0
            anchors.fill: card
            radius: Theme.radius
            blur: 28
            color: Qt.rgba(0.0, 0.0, 0.0, 0.45)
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
            Image {
                anchors.fill: parent
                source: tile.icon
                fillMode: Image.PreserveAspectCrop
                smooth: true; mipmap: true
                visible: status === Image.Ready
            }
            Text {   // ohne Icon: Anfangsbuchstabe als Platzhalter
                visible: tile.icon == ""
                anchors.centerIn: parent
                text: tile.title.length ? tile.title.charAt(0).toUpperCase() : ""
                color: Qt.rgba(1, 1, 1, 0.55)
                font { family: Theme.font; pixelSize: tile.side * 0.42; weight: Font.Light }
            }
        }

        Rectangle {   // dünner heller Rahmen der gewählten Kachel
            anchors.fill: card
            anchors.margins: -4
            radius: Theme.radius + 4
            color: "transparent"
            border.width: 2
            border.color: Qt.rgba(1, 1, 1, 0.85)
            opacity: tile.focused ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.fast } }
        }
    }

    Text {   // Name unter der gewählten Kachel
        anchors { left: box.left; top: box.bottom; topMargin: 14 }
        text: tile.title
        color: Theme.text
        opacity: tile.focused ? 1 : 0
        font { family: Theme.font; pixelSize: 26; weight: Font.Normal }
        Behavior on opacity { NumberAnimation { duration: Theme.normal; easing.type: Easing.OutCubic } }
    }

    TapHandler { onTapped: tile.activated() }
}
