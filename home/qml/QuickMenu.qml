import QtQuick
import Nativ

// Schnellmenü (Home/Guide, Select, Profil-Avatar, vom unteren Rand nach oben wischen): Panel von unten mit Status
// (Uhr, Akku, WLAN, Controller), Schiebern für Lautstärke und Helligkeit und Knöpfen. Controller: ↑/↓ wählt die
// Zeile (Lautstärke, Helligkeit, Knöpfe), ←/→ stellt ein bzw. wählt den Knopf, ✕ löst aus, ○/Home schließt.
Item {
    id: qm
    anchors.fill: parent
    z: 80
    property bool open: false
    property int row: 0                  // 0 Lautstärke, 1 Helligkeit, 2 Knöpfe
    property int col: 0
    signal settings()
    signal quitRequested()
    signal desktopRequested()

    readonly property var buttons: ["Bildschirm aus", "Einstellungen", "Zum Desktop", "Dashboard beenden"]
    function show() { row = 0; col = 0; consoleInfo.refresh(); audio.refresh(); display.refresh(); open = true }
    function close() { open = false }
    function press(i) {
        if (i === 0) { close(); display.screenOff() }
        else if (i === 1) { close(); settings() }
        else if (i === 2) { close(); desktopRequested() }
        else { close(); quitRequested() }
    }
    function adjust(dir) {
        if (row === 0) audio.setVolume(Math.max(0, Math.min(100, (audio.volume < 0 ? 50 : audio.volume) + dir * 5)))
        else if (row === 1 && display.maxBrightness > 0)
            display.setBrightness(Math.max(1, Math.min(display.maxBrightness, display.brightness + dir * Math.max(1, Math.round(display.maxBrightness / 20)))))
    }
    function key(k) {
        if (k === Qt.Key_Escape || k === Qt.Key_Back || k === Qt.Key_Home) { close(); return true }
        if (k === Qt.Key_Up) { row = Math.max(0, row - 1); return true }
        if (k === Qt.Key_Down) { row = Math.min(2, row + 1); return true }
        if (k === Qt.Key_Left || k === Qt.Key_Right) {
            const d = k === Qt.Key_Left ? -1 : 1
            if (row === 2) col = Math.max(0, Math.min(buttons.length - 1, col + d)); else adjust(d)
            return true
        }
        if (k === Qt.Key_Return || k === Qt.Key_Enter) { if (row === 2) press(col); else if (row === 0) audio.setMuted(!audio.muted); return true }
        return true
    }

    visible: shade.opacity > 0
    Rectangle {
        id: shade
        anchors.fill: parent
        color: "#9001040f"
        opacity: qm.open ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.normal } }
        TapHandler { onTapped: qm.close() }
    }

    Rectangle {
        id: panel
        anchors { left: parent.left; right: parent.right }
        height: 480
        y: qm.open ? parent.height - height : parent.height + 20
        Behavior on y { NumberAnimation { duration: Theme.normal; easing.type: Easing.OutCubic } }
        radius: 28
        color: "#0b1734"
        border.width: 1; border.color: Theme.tileBorder
        MouseArea { anchors.fill: parent }
        DragHandler {   // nach unten ziehen schließt
            target: null; yAxis.enabled: true; xAxis.enabled: false
            onActiveChanged: if (!active && centroid.position.y - centroid.pressPosition.y > 80) qm.close()
        }
        Rectangle { anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 14 } width: 80; height: 6; radius: 3; color: Qt.rgba(1, 1, 1, 0.25) }

        Item {
            anchors { fill: parent; margins: 44; leftMargin: Theme.rowIndent; rightMargin: Theme.rowIndent; topMargin: 40 }
            Row {   // Status
                id: status
                spacing: 54
                Text {
                    id: clock
                    color: Theme.text
                    font { family: Theme.font; pixelSize: 44; weight: Font.Light }
                    function update() { text = Qt.formatTime(new Date(), "HH:mm") }
                    Component.onCompleted: update()
                    Timer { interval: 5000; running: qm.open; repeat: true; triggeredOnStart: true; onTriggered: clock.update() }
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    Text { text: "Akku"; color: Theme.textMuted; font { family: Theme.font; pixelSize: 19 } }
                    Text { text: systemStatus.battery < 0 ? "…" : systemStatus.battery + "%" + (systemStatus.charging ? "  lädt" : ""); color: Theme.text; font { family: Theme.font; pixelSize: 26 } }
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    Text { text: "WLAN"; color: Theme.textMuted; font { family: Theme.font; pixelSize: 19 } }
                    Text { text: systemStatus.wifi ? (systemStatus.ip || "verbunden") : "nicht verbunden"; color: Theme.text; font { family: Theme.font; pixelSize: 26 } }
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    Text { text: "Controller"; color: Theme.textMuted; font { family: Theme.font; pixelSize: 19 } }
                    Text {
                        text: consoleInfo.pads.length ? consoleInfo.pads.map(p => p.name).join(", ") : "keiner"
                        width: 640; elide: Text.ElideRight
                        color: Theme.text; font { family: Theme.font; pixelSize: 26 }
                    }
                }
            }

            Column {
                anchors { left: parent.left; right: parent.right; top: status.bottom; topMargin: 34 }
                spacing: 22
                QuickSlider {
                    label: "Lautstärke" + (audio.muted ? "  (stumm)" : "")
                    value: audio.volume < 0 ? 0 : audio.volume / 100
                    lit: qm.row === 0
                    onMoved: (v) => { qm.row = 0; audio.setVolume(Math.round(v * 100)) }
                }
                QuickSlider {
                    label: "Helligkeit"
                    value: display.maxBrightness > 0 ? display.brightness / display.maxBrightness : 0
                    lit: qm.row === 1
                    onMoved: (v) => { qm.row = 1; display.setBrightness(Math.max(1, Math.round(v * display.maxBrightness))) }
                }
                Row {
                    spacing: 18
                    topPadding: 8
                    Repeater {
                        model: qm.buttons
                        delegate: Rectangle {
                            required property int index
                            required property string modelData
                            width: 300; height: 80; radius: 16
                            color: Qt.rgba(1, 1, 1, bTap.pressed ? 0.24 : (qm.row === 2 && qm.col === index ? 0.16 : 0.07))
                            FocusFrame { shown: qm.row === 2 && qm.col === index }
                            Text { anchors.centerIn: parent; text: modelData; color: index === 3 ? "#ffb4b4" : Theme.text; font { family: Theme.font; pixelSize: 25 } }
                            TapHandler { id: bTap; onTapped: { qm.row = 2; qm.col = index; qm.press(index) } }
                        }
                    }
                }
            }
        }
    }

    component QuickSlider: Item {
        id: s
        property string label: ""
        property real value: 0
        property bool lit: false
        signal moved(real v)
        width: parent.width
        height: 64
        Text { id: lab; anchors.verticalCenter: parent.verticalCenter; width: 300; text: s.label; color: s.lit ? Theme.text : Theme.textMuted; font { family: Theme.font; pixelSize: 26 } }
        Item {
            id: track
            anchors { left: lab.right; right: parent.right; verticalCenter: parent.verticalCenter }
            height: 56
            FocusFrame { shown: s.lit; baseRadius: 28 }
            Rectangle {
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 20; rightMargin: 20 }
                height: 8; radius: 4; color: "#16325f"
                Rectangle { width: Math.max(8, s.value * parent.width); height: parent.height; radius: 4; color: Theme.accent }
                Rectangle {
                    width: 30; height: 30; radius: 15; color: "white"
                    anchors.verticalCenter: parent.verticalCenter
                    x: s.value * (parent.width - width)
                }
            }
            MouseArea {
                anchors.fill: parent
                function at(mx) { return Math.max(0, Math.min(1, (mx - 20) / Math.max(1, width - 40))) }
                onPressed: (m) => s.moved(at(m.x))
                onPositionChanged: (m) => { if (pressed) s.moved(at(m.x)) }
            }
        }
    }
}
