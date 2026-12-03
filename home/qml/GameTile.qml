import QtQuick
import QtQuick.Effects
import Phoenix

// Kachel der Startseite wie bei der PS5: klein, dicht an dicht, oben ausgerichtet. Die gewählte ist größer, und ihr
// Name steht rechts neben ihr; die folgenden Kacheln rücken dafür nach rechts. kind: "game", "store" (orange Kachel
// mit Tüte, erste der Reihe) oder "library" (Raster, letzte der Reihe). progress >= 0: Download läuft (Balken unten).
Item {
    id: tile
    property string kind: "game"
    property bool focused: false     // gewählte Kachel (groß, Name daneben)
    property bool framed: focused    // Fokusrahmen (Controller-Fokus liegt auf der Reihe)
    property string title: ""
    property url icon: ""
    property real progress: -1
    signal activated()               // angetippt
    signal held()                    // lange gedrückt: Optionen

    readonly property real side: focused ? Theme.tileSizeFocus : Theme.tileSize
    property real nameWidth: focused ? Math.min(560, name.implicitWidth) + 30 : 0
    width: box.width + nameWidth
    height: Theme.tileSizeFocus
    Behavior on nameWidth { NumberAnimation { duration: Theme.tileGrow; easing.type: Theme.ease } }

    Item {
        id: box
        width: tile.side; height: width       // oben ausgerichtet (y = 0), wie bei der PS5
        Behavior on width { NumberAnimation { duration: Theme.tileGrow; easing.type: Theme.ease } }

        RectangularShadow {
            visible: tile.focused && probe.indexOf("noshadow") < 0
            anchors.fill: card
            radius: Theme.radius
            offset.y: 8
            blur: 28
            color: Qt.rgba(0.0, 0.0, 0.0, 0.5)
        }

        Rectangle {
            id: card
            anchors.fill: parent
            radius: Theme.radius
            clip: true
            gradient: Gradient {
                GradientStop { position: 0; color: tile.kind === "store" ? Theme.fireRed : Theme.tileTop }
                GradientStop { position: 1; color: tile.kind === "store" ? Theme.fireOrange : Theme.tileBottom }
            }
            Image {
                anchors.fill: parent
                source: tile.kind === "game" ? tile.icon : ""
                fillMode: Image.PreserveAspectCrop
                smooth: true; mipmap: true
                asynchronous: true   // nie im Bild-Takt dekodieren: neue Kacheln am Rand hielten sonst den Wechsel an
                sourceSize: Qt.size(Theme.tileSizeFocus * 1.5, Theme.tileSizeFocus * 1.5)
                visible: status === Image.Ready
            }
            Glyph {
                visible: tile.kind !== "game"
                anchors.centerIn: parent
                name: tile.kind === "store" ? "bag" : "grid"
                size: tile.side * 0.42
                line: 2.0
            }
            Text {   // Spiel ohne Icon: Anfangsbuchstabe als Platzhalter
                visible: tile.kind === "game" && tile.icon == ""
                anchors.centerIn: parent
                text: tile.title.length ? tile.title.charAt(0).toUpperCase() : ""
                color: Qt.rgba(1, 1, 1, 0.5)
                font { family: Theme.font; pixelSize: tile.side * 0.42; weight: Font.Light }
            }
            Rectangle {   // Download läuft
                visible: tile.progress >= 0
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 10 }
                height: 6; radius: 3
                color: Qt.rgba(0, 0, 0, 0.55)
                Rectangle {
                    width: parent.width * Math.max(0, Math.min(1, tile.progress)); height: parent.height; radius: 3
                    color: Theme.accent
                }
            }
        }

        FocusFrame { shown: tile.focused && tile.framed }
    }

    Text {   // Name rechts neben der gewählten Kachel: blendet ein und gleitet dabei leicht von links herein
        id: name
        x: box.width + 30 - (tile.focused ? 0 : 16)
        anchors.verticalCenter: box.verticalCenter
        width: Math.min(560, implicitWidth)
        elide: Text.ElideRight
        text: tile.title
        color: Theme.text
        opacity: tile.focused ? 1 : 0
        font { family: Theme.font; pixelSize: 30; weight: Font.Normal }
        Behavior on opacity { NumberAnimation { duration: Theme.normal; easing.type: Theme.ease } }
        Behavior on x { NumberAnimation { duration: Theme.normal; easing.type: Theme.ease } }
    }

    TapHandler { onTapped: tile.activated(); onLongPressed: tile.held() }
}
