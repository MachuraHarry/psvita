import QtQuick
import QtQuick.Effects
import Phoenix

// Breite Karte für die untere Reihe (PS5: "Must see" / Aktivitäten): Titel unten links, dezenter Glas-Verlauf.
Rectangle {
    id: c
    property string title: ""
    property string subtitle: ""
    signal tapped()
    width: 300; height: 170; radius: Theme.radius
    gradient: Gradient {
        GradientStop { position: 0; color: Qt.lighter(Theme.tileTop, 1.15) }
        GradientStop { position: 1; color: Theme.tileBottom }
    }
    border.width: 1; border.color: Theme.tileBorder
    scale: tap.pressed ? 0.97 : 1.0
    Behavior on scale { NumberAnimation { duration: Theme.fast } }
    Column {
        anchors { left: parent.left; bottom: parent.bottom; margins: 20 }
        spacing: 4
        Text { text: c.title; color: Theme.text; font { family: Theme.font; pixelSize: 26; weight: Font.Medium } }
        Text { text: c.subtitle; color: Theme.textMuted; font { family: Theme.font; pixelSize: 20 } }
    }
    TapHandler { id: tap; onTapped: c.tapped() }
}
