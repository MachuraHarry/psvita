import QtQuick
import Nativ

// Strom, im Stil der PS5: drei große Kacheln über dem abgedunkelten Dashboard.
// Controller: ←/→ wählt, ✕ löst aus, ○ schließt. Neustart und Ausschalten fragen nach.
Item {
    id: menu
    anchors.fill: parent
    z: 120
    property bool open: false
    property int idx: 0
    signal screenOff()
    signal restart()
    signal shutdown()

    readonly property var choices: [
        { title: "Bildschirm aus", sub: "Standby. Eine Taste weckt.", kind: "screen" },
        { title: "Neustarten", sub: "Die Konsole startet neu.", kind: "restart" },
        { title: "Ausschalten", sub: "Die Konsole fährt herunter.", kind: "off" }
    ]

    function show() { idx = 0; open = true }
    function close() { open = false }
    function press(i) {
        idx = i
        const kind = choices[i].kind
        close()
        if (kind === "screen") screenOff()
        else if (kind === "restart") restart()
        else shutdown()
    }
    function key(k) {
        if (k === Qt.Key_Escape || k === Qt.Key_Back) { close(); return true }
        if (k === Qt.Key_Left) { idx = Math.max(0, idx - 1); return true }
        if (k === Qt.Key_Right) { idx = Math.min(choices.length - 1, idx + 1); return true }
        if (k === Qt.Key_Return || k === Qt.Key_Enter) { press(idx); return true }
        return true
    }

    visible: shade.opacity > 0
    Rectangle {
        id: shade
        anchors.fill: parent
        color: "#c001040f"
        opacity: menu.open ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.normal } }
        TapHandler { onTapped: menu.close() }
    }

    Rectangle {
        id: card
        width: 1180; height: 480; radius: 32
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: menu.open ? 0 : 36
        opacity: menu.open ? 1 : 0
        color: "#0c1a3a"
        border.width: 1; border.color: Theme.tileBorder
        Behavior on opacity { NumberAnimation { duration: Theme.normal } }
        Behavior on anchors.verticalCenterOffset { NumberAnimation { duration: Theme.normal; easing.type: Easing.OutCubic } }
        MouseArea { anchors.fill: parent }

        Text {
            id: heading
            anchors { top: parent.top; left: parent.left; topMargin: 36; leftMargin: 44 }
            text: "Strom"
            color: Theme.text
            font { family: Theme.font; pixelSize: 40; weight: Font.Medium }
        }
        Text {
            anchors { verticalCenter: heading.verticalCenter; left: heading.right; leftMargin: 18 }
            text: "Standby, Neustart oder Ausschalten"
            color: Theme.textMuted
            font { family: Theme.font; pixelSize: 22 }
        }

        Row {
            id: tiles
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 36; rightMargin: 36; bottomMargin: 36 }
            spacing: 20
            readonly property real tileW: (width - spacing * 2) / 3
            Repeater {
                model: menu.choices
                delegate: Rectangle {
                    required property int index
                    required property var modelData
                    readonly property bool danger: modelData.kind === "off"
                    readonly property bool lit: menu.idx === index
                    width: tiles.tileW; height: 300; radius: 22
                    color: danger ? Qt.rgba(1, 0.35, 0.42, lit ? 0.22 : 0.09) : Qt.rgba(1, 1, 1, lit ? 0.14 : 0.06)
                    border.width: 1
                    border.color: lit ? Theme.accentSoft : Theme.tileBorder
                    scale: lit ? 1.035 : 1
                    Behavior on scale { NumberAnimation { duration: Theme.fast; easing.type: Easing.OutCubic } }
                    FocusFrame { shown: lit; baseRadius: 22 }

                    Column {
                        anchors.centerIn: parent
                        spacing: 18
                        width: parent.width - 28
                        Canvas {
                            width: 84; height: 84
                            anchors.horizontalCenter: parent.horizontalCenter
                            antialiasing: true
                            renderTarget: Canvas.Image
                            renderStrategy: Canvas.Immediate
                            onPaint: {
                                const ctx = getContext("2d")
                                ctx.reset()
                                ctx.clearRect(0, 0, width, height)
                                ctx.strokeStyle = danger ? "#ffb4b4" : "#f2f6ff"
                                ctx.fillStyle = ctx.strokeStyle
                                ctx.lineWidth = 4
                                ctx.lineCap = "round"
                                ctx.lineJoin = "round"
                                if (modelData.kind === "screen") {
                                    const x = 14, y = 12, w = 56, h = 38, r = 6
                                    ctx.beginPath()
                                    ctx.moveTo(x + r, y)
                                    ctx.arcTo(x + w, y, x + w, y + h, r)
                                    ctx.arcTo(x + w, y + h, x, y + h, r)
                                    ctx.arcTo(x, y + h, x, y, r)
                                    ctx.arcTo(x, y, x + w, y, r)
                                    ctx.closePath()
                                    ctx.stroke()
                                    ctx.beginPath()
                                    ctx.moveTo(42, 50)
                                    ctx.lineTo(42, 64)
                                    ctx.moveTo(28, 64)
                                    ctx.lineTo(56, 64)
                                    ctx.stroke()
                                } else if (modelData.kind === "restart") {
                                    const cx = 42, cy = 44, rad = 22
                                    const start = 0.85, end = -0.25
                                    ctx.beginPath()
                                    ctx.arc(cx, cy, rad, start, end, false)
                                    ctx.stroke()
                                    const ex = cx + rad * Math.cos(end), ey = cy + rad * Math.sin(end)
                                    const tx = -Math.sin(end), ty = Math.cos(end)
                                    const px = -ty, py = tx
                                    ctx.beginPath()
                                    ctx.moveTo(ex + tx * 2, ey + ty * 2)
                                    ctx.lineTo(ex - tx * 14 + px * 8, ey - ty * 14 + py * 8)
                                    ctx.lineTo(ex - tx * 14 - px * 8, ey - ty * 14 - py * 8)
                                    ctx.closePath()
                                    ctx.fill()
                                } else {
                                    const cx = 42, cy = 48, rad = 22
                                    const top = -Math.PI / 2, gap = 1.0
                                    ctx.beginPath()
                                    ctx.arc(cx, cy, rad, top + gap / 2, top + Math.PI * 2 - gap / 2, false)
                                    ctx.stroke()
                                    ctx.beginPath()
                                    ctx.moveTo(cx, 14)
                                    ctx.lineTo(cx, cy - 2)
                                    ctx.stroke()
                                }
                            }
                            Component.onCompleted: requestPaint()
                        }
                        Text {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            text: modelData.title
                            color: danger ? "#ffb4b4" : Theme.text
                            font { family: Theme.font; pixelSize: 30; weight: Font.Medium }
                        }
                        Text {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap
                            text: modelData.sub
                            color: Theme.textMuted
                            font { family: Theme.font; pixelSize: 20 }
                        }
                    }
                    TapHandler { onTapped: menu.press(index) }
                }
            }
        }
    }
}
