import QtQuick
import Phoenix

// Runder Symbol-Knopf (obere Leiste, Kontrollzentrum): ohne Fokus nur das weiße Symbol, mit Fokus ein weißer Kreis
// mit dunklem Symbol (PS5). Die Symbole zeichnet Glyph.qml.
Item {
    id: b
    property string glyph: "search"
    property bool focused: false
    property bool interactive: true
    property real size: 56
    property real glyphSize: 30
    signal tapped()
    width: size; height: size
    scale: tap.pressed ? 0.92 : 1.0
    Behavior on scale { NumberAnimation { duration: Theme.fast } }

    Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: b.focused ? "white" : Qt.rgba(1, 1, 1, tap.pressed ? 0.18 : 0.0)
        scale: b.focused ? 1.0 : 0.85
        Behavior on color { ColorAnimation { duration: Theme.fast } }
        Behavior on scale { NumberAnimation { duration: Theme.fast; easing.type: Theme.ease } }
    }
    Glyph {
        anchors.centerIn: parent
        name: b.glyph
        size: b.glyphSize
        color: b.focused ? Theme.textOnLight : Theme.text
    }
    TapHandler { id: tap; enabled: b.interactive; onTapped: b.tapped() }
}
