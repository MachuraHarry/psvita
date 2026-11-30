import QtQuick
import Phoenix

// Selbst gezeichnete Linien-Symbole (keine fremden Icon-Grafiken), einheitlich auf einem 30er-Raster.
// Canvas statt Shape: Kurven von Shape werden auf dem Tablet als einzelne Striche gezeichnet. Bögen werden als
// Polylinie gelegt (die Bogenrichtung von Canvas weicht hier ab).
// Namen: search settings bell power home download speaker mute sun wifi gamepad bag grid dots user plus check close
//        info trash image clock save update puzzle play battery desktop moon restart
Canvas {
    id: g
    property string name: "search"
    property color color: Theme.text
    property real size: 30
    property real line: 2.2
    width: size; height: size
    antialiasing: true
    renderTarget: Canvas.Image
    renderStrategy: Canvas.Immediate
    onNameChanged: requestPaint()
    onColorChanged: requestPaint()
    onSizeChanged: requestPaint()
    Component.onCompleted: requestPaint()

    onPaint: {
        const c = getContext("2d")
        c.reset()
        c.clearRect(0, 0, width, height)
        c.save()
        c.scale(size / 30, size / 30)
        const col = "" + g.color
        c.strokeStyle = col
        c.fillStyle = col
        c.lineWidth = g.line * 30 / Math.max(16, size) * (size >= 30 ? 1 : 1.15)
        c.lineCap = "round"
        c.lineJoin = "round"
        function arc(cx, cy, r, a0, a1, move) {   // Winkel in Grad, 0 = rechts, im Uhrzeigersinn
            const n = Math.max(6, Math.ceil(Math.abs(a1 - a0) / 10))
            for (let i = 0; i <= n; i++) {
                const a = (a0 + (a1 - a0) * i / n) * Math.PI / 180
                const x = cx + r * Math.cos(a), y = cy + r * Math.sin(a)
                if (i === 0 && move) c.moveTo(x, y); else c.lineTo(x, y)
            }
        }
        function circle(cx, cy, r, fill) { c.beginPath(); arc(cx, cy, r, 0, 360, true); c.closePath(); if (fill) c.fill(); else c.stroke() }
        function line(pts) { c.beginPath(); c.moveTo(pts[0], pts[1]); for (let i = 2; i < pts.length; i += 2) c.lineTo(pts[i], pts[i + 1]); c.stroke() }
        function rrect(x, y, w, h, r) {
            c.beginPath()
            c.moveTo(x + r, y); c.lineTo(x + w - r, y); arc(x + w - r, y + r, r, -90, 0, false)
            c.lineTo(x + w, y + h - r); arc(x + w - r, y + h - r, r, 0, 90, false)
            c.lineTo(x + r, y + h); arc(x + r, y + h - r, r, 90, 180, false)
            c.lineTo(x, y + r); arc(x + r, y + r, r, 180, 270, false)
            c.closePath()
        }

        switch (g.name) {
        case "search":
            circle(13, 13, 8.5); line([19.5, 19.5, 26.5, 26.5]); break
        case "settings": {   // Zahnrad: acht Zähne, Loch in der Mitte
            c.beginPath()
            for (let i = 0; i < 8; i++) {
                const a = i * 45
                arc(15, 15, 11.2, a - 9, a + 9, i === 0)
                arc(15, 15, 8.6, a + 14, a + 31, false)
            }
            c.closePath(); c.stroke()
            circle(15, 15, 3.6)
            break
        }
        case "bell":
            c.beginPath(); c.moveTo(6, 22); c.lineTo(8, 19.5); c.lineTo(8, 13); arc(15, 13, 7, 180, 360, false)
            c.lineTo(22, 19.5); c.lineTo(24, 22); c.closePath(); c.stroke()
            line([12.5, 25.5, 17.5, 25.5]); break
        case "power":
            c.beginPath(); arc(15, 16.5, 9.5, -62, 242, true); c.stroke(); line([15, 3.5, 15, 15]); break
        case "home":
            line([4, 15, 15, 5, 26, 15]); line([7.5, 12.5, 7.5, 25, 13, 25, 13, 18.5, 17, 18.5, 17, 25, 22.5, 25, 22.5, 12.5]); break
        case "download":
            line([15, 4, 15, 19]); line([9, 13.5, 15, 19.5, 21, 13.5]); line([5, 21, 5, 25.5, 25, 25.5, 25, 21]); break
        case "speaker":
        case "mute":
            c.beginPath(); c.moveTo(4.5, 11.5); c.lineTo(9.5, 11.5); c.lineTo(15.5, 6); c.lineTo(15.5, 24); c.lineTo(9.5, 18.5)
            c.lineTo(4.5, 18.5); c.closePath(); c.stroke()
            if (g.name === "mute") { line([19.5, 11, 26.5, 19]); line([26.5, 11, 19.5, 19]) }
            else { c.beginPath(); arc(16, 15, 5.5, -45, 45, true); c.stroke(); c.beginPath(); arc(16, 15, 10, -50, 50, true); c.stroke() }
            break
        case "sun":
            circle(15, 15, 5.2)
            for (let i = 0; i < 8; i++) {
                const a = i * Math.PI / 4
                line([15 + 8.5 * Math.cos(a), 15 + 8.5 * Math.sin(a), 15 + 11.5 * Math.cos(a), 15 + 11.5 * Math.sin(a)])
            }
            break
        case "moon":
            c.beginPath(); arc(15, 15, 10, 60, 330, true); arc(19, 11.5, 7.5, 290, 85, false); c.stroke(); break
        case "wifi":
            c.beginPath(); arc(15, 24, 18, 225, 315, true); c.stroke()
            c.beginPath(); arc(15, 24, 12, 225, 315, true); c.stroke()
            c.beginPath(); arc(15, 24, 6, 225, 315, true); c.stroke()
            circle(15, 24, 1.8, true); break
        case "gamepad":
            c.beginPath(); c.moveTo(9, 9); c.lineTo(21, 9); arc(21, 15.5, 6.5, -90, 30, false); c.lineTo(25.5, 22)
            arc(23, 21.5, 3, 20, 140, false); c.lineTo(18.5, 19.5); c.lineTo(11.5, 19.5); c.lineTo(9.5, 22)
            arc(7, 21.5, 3, 40, 160, false); c.lineTo(3, 18.5); arc(9, 15.5, 6.5, 150, 270, false); c.closePath(); c.stroke()
            line([7, 14.5, 12, 14.5]); line([9.5, 12, 9.5, 17]); circle(20, 13.2, 1.3, true); circle(22.5, 16, 1.3, true); break
        case "bag":
            rrect(5, 10, 20, 16, 2.5); c.stroke()
            c.beginPath(); c.moveTo(10.5, 13); c.lineTo(10.5, 8.5); arc(15, 8.5, 4.5, 180, 360, false); c.lineTo(19.5, 13); c.stroke(); break
        case "grid":
            for (let y = 0; y < 3; y++) for (let x = 0; x < 3; x++) { rrect(4.5 + x * 7.5, 4.5 + y * 7.5, 5.5, 5.5, 1.2); c.fill() }
            break
        case "dots":
            for (let i = 0; i < 3; i++) circle(7 + i * 8, 15, 2.2, true); break
        case "user":
            circle(15, 10.5, 5.5); c.beginPath(); arc(15, 27, 10.5, 200, 340, true); c.stroke(); break
        case "plus":
            line([15, 6, 15, 24]); line([6, 15, 24, 15]); break
        case "check":
            line([6, 15.5, 12.5, 22, 24.5, 8.5]); break
        case "close":
            line([8, 8, 22, 22]); line([22, 8, 8, 22]); break
        case "info":
            circle(15, 15, 11); line([15, 13.5, 15, 21]); circle(15, 9.5, 1.4, true); break
        case "trash":
            line([5.5, 8, 24.5, 8]); line([12, 8, 12, 5, 18, 5, 18, 8])
            c.beginPath(); c.moveTo(7.5, 8); c.lineTo(9, 25.5); c.lineTo(21, 25.5); c.lineTo(22.5, 8); c.stroke()
            line([13, 12.5, 13, 21.5]); line([17, 12.5, 17, 21.5]); break
        case "image":
            rrect(4, 6, 22, 18, 2.5); c.stroke(); circle(11, 12, 2.2); line([5, 22, 12, 16, 16, 19.5, 20, 15.5, 25.5, 21]); break
        case "clock":
            circle(15, 15, 11); line([15, 8.5, 15, 15, 19.5, 18]); break
        case "save":
            rrect(5, 5, 20, 20, 2.5); c.stroke(); line([10, 5, 10, 11, 20, 11, 20, 5]); rrect(9, 16, 12, 9, 1); c.stroke(); break
        case "update":
        case "restart":
            c.beginPath(); arc(15, 15, 9.5, -60, 250, true); c.stroke(); line([18.5, 2.5, 20, 6.8, 15.6, 8.2]); break
        case "puzzle":
            c.beginPath(); c.moveTo(6, 9); c.lineTo(12, 9); arc(15, 8, 3, 150, 390, false); c.lineTo(24, 9); c.lineTo(24, 15)
            arc(25, 18, 3, 240, 480, false); c.lineTo(24, 25); c.lineTo(6, 25); c.closePath(); c.stroke(); break
        case "play":
            c.beginPath(); c.moveTo(9, 5.5); c.lineTo(24, 15); c.lineTo(9, 24.5); c.closePath(); c.fill(); break
        case "battery":
            rrect(3.5, 9, 21, 12, 2.2); c.stroke(); rrect(25.5, 12.5, 2.5, 5, 1); c.fill(); break
        case "desktop":
            rrect(3.5, 5, 23, 15.5, 2); c.stroke(); line([11, 25.5, 19, 25.5]); line([15, 20.5, 15, 25.5]); break
        }
        c.restore()
    }
}
