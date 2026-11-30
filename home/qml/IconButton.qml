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
    // Glocke. Canvas statt Shape: die Bögen werden auf diesem Tablet sonst als einzelne Striche gezeichnet.
    Canvas {
        anchors.centerIn: parent
        width: 30; height: 30
        visible: b.glyph === "bell"
        antialiasing: true
        renderTarget: Canvas.Image
        renderStrategy: Canvas.Immediate
        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            ctx.clearRect(0, 0, width, height)
            ctx.strokeStyle = "#f2f6ff"
            ctx.fillStyle = "#f2f6ff"
            ctx.lineWidth = 2.2
            ctx.lineCap = "round"
            ctx.lineJoin = "round"
            // Punkte statt arc: die Bogenrichtung von Canvas ist hier andersherum
            const cx = 15, cy = 13.5, r = 7
            ctx.beginPath()
            ctx.moveTo(5.5, 21.5)
            ctx.lineTo(cx - r, cy)
            for (let i = 1; i <= 12; i++) {
                const a = Math.PI + Math.PI * i / 12
                ctx.lineTo(cx + r * Math.cos(a), cy + r * Math.sin(a))
            }
            ctx.lineTo(24.5, 21.5)
            ctx.stroke()
            ctx.beginPath()
            ctx.moveTo(5.5, 21.5)
            ctx.lineTo(24.5, 21.5)
            ctx.stroke()
            ctx.beginPath()
            const cr = 2.1, ccy = 25.4
            for (let i = 0; i <= 10; i++) {
                const a = Math.PI * 2 * i / 10
                const x = cx + cr * Math.cos(a), y = ccy + cr * Math.sin(a)
                if (i === 0) ctx.moveTo(x, y)
                else ctx.lineTo(x, y)
            }
            ctx.closePath()
            ctx.fill()
        }
        Component.onCompleted: requestPaint()
    }
    // Strom: Kreis mit Strich nach oben. Canvas statt Shape: die Kurven von Shape werden auf
    // diesem Tablet als einzelne Striche gezeichnet.
    Canvas {
        anchors.centerIn: parent
        width: 30; height: 30
        visible: b.glyph === "power"
        antialiasing: true
        renderTarget: Canvas.Image
        renderStrategy: Canvas.Immediate
        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            ctx.clearRect(0, 0, width, height)
            ctx.strokeStyle = "#f2f6ff"
            ctx.lineWidth = 2.2
            ctx.lineCap = "round"
            const cx = 15, cy = 16.5, r = 9
            const top = -Math.PI / 2, gap = 0.95
            ctx.beginPath()
            ctx.arc(cx, cy, r, top + gap / 2, top + Math.PI * 2 - gap / 2, false)
            ctx.stroke()
            ctx.beginPath()
            ctx.moveTo(cx, 3.5)
            ctx.lineTo(cx, cy - 1)
            ctx.stroke()
        }
        Component.onCompleted: requestPaint()
    }
    TapHandler { id: tap; onTapped: b.tapped() }
}
