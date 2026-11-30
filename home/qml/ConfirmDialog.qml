import QtQuick
import Phoenix

// Rückfrage / Hinweis über allem: Titel, Text, ein oder zwei Knöpfe. Controller: ←/→ wählt, ✕ bestätigt, ○ bricht ab.
//   confirm.ask("Dashboard beenden?", "…", "Beenden", "Abbrechen", function() { Qt.quit() })
//   confirm.ask("Spiel hinzufügen", "…", "OK", "")          (nur ein Knopf: Hinweis)
Item {
    id: dlg
    anchors.fill: parent
    z: 100
    property bool open: false
    property string title: ""
    property string text: ""
    property string okText: "OK"
    property string cancelText: "Abbrechen"
    property bool danger: false
    property int idx: 0                 // 0 = Abbrechen (sicherer Vorgabewert), 1 = OK; ohne Abbrechen nur OK
    property var onOk: null

    function ask(t, body, ok, cancel, cb, isDanger) {
        title = t; text = body || ""; okText = ok || "OK"; cancelText = cancel === undefined ? "Abbrechen" : cancel
        onOk = cb || null; danger = !!isDanger
        idx = cancelText ? 0 : 1
        open = true
    }
    function finish(accept) {
        open = false
        const cb = onOk; onOk = null
        if (accept && cb) cb()
    }
    function key(k) {
        if (k === Qt.Key_Left || k === Qt.Key_Right) { if (cancelText) idx = 1 - idx; return true }
        if (k === Qt.Key_Return || k === Qt.Key_Enter) { finish(idx === 1); return true }
        if (k === Qt.Key_Escape || k === Qt.Key_Back) { finish(!cancelText); return true }
        return true   // (alles andere schlucken: der Dialog ist modal)
    }

    visible: opacity > 0
    opacity: open ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Theme.fast } }

    Rectangle { anchors.fill: parent; color: Theme.scrim; TapHandler { onTapped: if (!dlg.cancelText) dlg.finish(true) } }
    Rectangle {
        anchors.centerIn: parent
        width: 1000; height: col.implicitHeight + 88; radius: 24
        color: Theme.menuSolid; border.width: 1; border.color: Theme.panelLine
        scale: dlg.open ? 1 : 0.96
        Behavior on scale { NumberAnimation { duration: Theme.fast; easing.type: Theme.ease } }
        MouseArea { anchors.fill: parent }   // (Tippen in den Dialog geht nicht an den Hintergrund)
        Column {
            id: col
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 44 }
            spacing: 22
            Text { width: parent.width; text: dlg.title; wrapMode: Text.WordWrap; color: Theme.text; font { family: Theme.font; pixelSize: 40; weight: Font.Medium } }
            Text { visible: dlg.text !== ""; width: parent.width; text: dlg.text; wrapMode: Text.WordWrap; color: Theme.textMuted; font { family: Theme.font; pixelSize: 26 } }
            Row {
                topPadding: 12
                spacing: 20
                Repeater {
                    model: dlg.cancelText ? [dlg.cancelText, dlg.okText] : [dlg.okText]
                    delegate: PsButton {
                        required property int index
                        required property string modelData
                        readonly property int which: dlg.cancelText ? index : 1
                        text: modelData
                        minWidth: 300
                        focused: dlg.idx === which
                        onTapped: dlg.finish(which === 1)
                    }
                }
            }
        }
    }
}
