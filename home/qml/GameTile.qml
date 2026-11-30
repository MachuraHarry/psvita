import QtQuick
import QtQuick.Effects
import Nativ

// Spielkachel wie bei der PS5: klein, dicht an dicht, oben ausgerichtet. Die gewählte ist größer, hat einen dünnen
// hellen Rahmen, und ihr Name steht klein darunter (linksbündig).
Item {
    id: tile
    property bool focused: false     // gewählte Kachel (groß, Name darunter)
    property bool framed: focused    // Fokusrahmen (Controller-Fokus liegt auf der Reihe)
    property string title: ""
    property url icon: ""
    property url background: ""      // (für den Hintergrund und die Infozeile der Startseite)
    property string mode: ""
    property string lastPlayed: ""
    property string playTime: ""
    property string version: ""
    property string update: ""       // neuere Version auf Sonys Server ("" = aktuell)
    signal activated()               // angetippt
    signal held()                    // lange gedrückt: Optionen

    readonly property real side: focused ? Theme.tileSizeFocus : Theme.tileSize
    width: side
    height: Theme.tileSizeFocus + 56          // Platz für den Namen unter der gewählten Kachel
    // die gewählte Kachel wächst mit leichtem Nachfedern (PS5)
    Behavior on width { NumberAnimation { duration: 280; easing.type: Easing.OutBack; easing.overshoot: 1.6 } }

    Item {
        id: box
        width: tile.side; height: width       // oben ausgerichtet (y = 0), wie bei der PS5
        Behavior on width { NumberAnimation { duration: 280; easing.type: Easing.OutBack; easing.overshoot: 1.6 } }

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

        Item {   // dünner heller Rahmen der gewählten Kachel, wenn der Fokus auf der Reihe liegt
            anchors.fill: card
            FocusFrame { shown: tile.focused && tile.framed }
        }
    }

    Text {   // Name unter der gewählten Kachel: blendet ein und gleitet dabei leicht nach oben
        anchors { left: box.left; top: box.bottom; topMargin: tile.focused ? 14 : 26 }
        text: tile.title
        color: Theme.text
        opacity: tile.focused ? 1 : 0
        font { family: Theme.font; pixelSize: 26; weight: Font.Normal }
        Behavior on opacity { NumberAnimation { duration: Theme.normal; easing.type: Easing.OutCubic } }
        Behavior on anchors.topMargin { NumberAnimation { duration: Theme.normal; easing.type: Easing.OutCubic } }
    }

    TapHandler { onTapped: tile.activated(); onLongPressed: tile.held() }
}
