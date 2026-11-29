import QtQuick
import Nativ

// Runder Optionen-Knopf mit drei exakt zentrierten Punkten (gezeichnet, nicht als Text: Text sitzt nie ganz mittig).
Rectangle {
    id: b
    signal tapped()
    width: 84; height: 84; radius: 42
    color: Qt.rgba(1, 1, 1, tap.pressed ? 0.30 : 0.16)
    border.width: 2; border.color: Qt.rgba(1, 1, 1, 0.30)
    scale: tap.pressed ? 0.95 : 1.0
    Behavior on scale { NumberAnimation { duration: Theme.fast } }
    Row {
        anchors.centerIn: parent
        spacing: 9
        Repeater { model: 3; Rectangle { width: 9; height: 9; radius: 4.5; color: Theme.text } }
    }
    TapHandler { id: tap; onTapped: b.tapped() }
}
