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
    // Glocke (Benachrichtigungen)
    Shape {
        anchors.centerIn: parent
        width: 30; height: 30
        visible: b.glyph === "bell"
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: Theme.text; strokeWidth: 3; fillColor: "transparent"; capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin
            startX: 7; startY: 21
            PathLine { x: 7; y: 13 }
            PathArc { x: 23; y: 13; radiusX: 8; radiusY: 8 }
            PathLine { x: 23; y: 21 }
            PathLine { x: 26; y: 24 }
            PathLine { x: 4; y: 24 }
            PathLine { x: 7; y: 21 }
            PathMove { x: 12; y: 27 }
            PathArc { x: 18; y: 27; radiusX: 3; radiusY: 3; direction: PathArc.Counterclockwise }
        }
    }
    TapHandler { id: tap; onTapped: b.tapped() }
}
