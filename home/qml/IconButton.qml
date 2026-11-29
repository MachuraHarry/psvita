import QtQuick
import QtQuick.Shapes
import Nativ

// Kleines Linien-Symbol (Suche, Einstellungen), selbst gezeichnet: keine fremden Icon-Grafiken.
Item {
    id: b
    property string glyph: "search"
    signal tapped()
    width: 52; height: 52

    Rectangle {   // Fokus-/Druck-Hintergrund
        anchors.fill: parent; radius: width / 2
        color: Qt.rgba(1, 1, 1, tap.pressed ? 0.18 : 0.0)
        Behavior on color { ColorAnimation { duration: Theme.fast } }
    }

    Shape {
        anchors.centerIn: parent
        width: 30; height: 30
        preferredRendererType: Shape.CurveRenderer
        // Lupe
        ShapePath {
            strokeColor: Theme.text; strokeWidth: b.glyph === "search" ? 3 : 0; fillColor: "transparent"; capStyle: ShapePath.RoundCap
            PathAngleArc { centerX: 12; centerY: 12; radiusX: 9; radiusY: 9; startAngle: 0; sweepAngle: 360 }
            PathMove { x: 19; y: 19 }
            PathLine { x: 28; y: 28 }
        }
        // Zahnrad (vereinfacht: Kreis mit Speichen)
        ShapePath {
            strokeColor: Theme.text; strokeWidth: b.glyph === "settings" ? 3 : 0; fillColor: "transparent"; capStyle: ShapePath.RoundCap
            PathAngleArc { centerX: 15; centerY: 15; radiusX: 7; radiusY: 7; startAngle: 0; sweepAngle: 360 }
            PathMove { x: 15; y: 1 }  PathLine { x: 15; y: 5 }
            PathMove { x: 15; y: 25 } PathLine { x: 15; y: 29 }
            PathMove { x: 1; y: 15 }  PathLine { x: 5; y: 15 }
            PathMove { x: 25; y: 15 } PathLine { x: 29; y: 15 }
            PathMove { x: 5; y: 5 }   PathLine { x: 8; y: 8 }
            PathMove { x: 22; y: 22 } PathLine { x: 25; y: 25 }
            PathMove { x: 25; y: 5 }  PathLine { x: 22; y: 8 }
            PathMove { x: 5; y: 25 }  PathLine { x: 8; y: 22 }
        }
    }
    TapHandler { id: tap; onTapped: b.tapped() }
}
