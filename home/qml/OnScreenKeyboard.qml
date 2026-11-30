import QtQuick
import Phoenix

// Bildschirmtastatur (die Konsole hat keine echte): Tippen oder Controller (Pfeile wählen die Taste, ✕ drückt sie).
// Meldet Zeichen klein (typed); die Großschreibung wendet der Empfänger an (shift zeigt sie nur an).
// Mit "actions" gibt es eine letzte Reihe Groß / Leerzeichen / Löschen / Fertig.
Column {
    id: kb
    property bool shift: false
    property bool actions: true
    property bool lit: true              // Controller-Fokus liegt auf der Tastatur
    property int r: 0
    property int c: 0
    readonly property var rows: ["1234567890", "qwertzuiop", "asdfghjkl", "yxcvbnm.,-_"]
    readonly property var actionKeys: ["Groß", "Leerzeichen", "Löschen", "Fertig"]
    signal typed(string ch)
    signal erase()
    signal shiftToggled()
    signal done()
    spacing: 8

    function rowLen(i) { return i < rows.length ? rows[i].length : actionKeys.length }
    function rowCount() { return rows.length + (actions ? 1 : 0) }
    function pressAt(i, j) {
        if (i < rows.length) typed(rows[i][j])
        else if (j === 0) shiftToggled()
        else if (j === 1) typed(" ")
        else if (j === 2) erase()
        else done()
    }
    function key(k) {
        if (k === Qt.Key_Left) { c = (c - 1 + rowLen(r)) % rowLen(r); return true }
        if (k === Qt.Key_Right) { c = (c + 1) % rowLen(r); return true }
        if (k === Qt.Key_Up) { if (r === 0) return false; r--; c = Math.min(c, rowLen(r) - 1); return true }
        if (k === Qt.Key_Down) { if (r >= rowCount() - 1) return false; r++; c = Math.min(c, rowLen(r) - 1); return true }
        if (k === Qt.Key_Return || k === Qt.Key_Enter) { pressAt(r, c); return true }
        if (k === Qt.Key_Space) { erase(); return true }   // □ löscht
        return false
    }

    Repeater {
        model: kb.rows
        delegate: Row {
            id: krow
            required property int index
            required property string modelData
            spacing: 8
            Repeater {
                model: krow.modelData.split("")
                delegate: Rectangle {
                    required property int index
                    required property string modelData
                    width: 84; height: 70; radius: 10
                    color: keyTap.pressed ? Theme.accent : Theme.tileTop
                    FocusFrame { shown: kb.lit && kb.r === krow.index && kb.c === index; gap: 3; baseRadius: 10 }
                    Text { anchors.centerIn: parent; text: kb.shift ? modelData.toUpperCase() : modelData; color: Theme.text; font { family: Theme.font; pixelSize: 28 } }
                    TapHandler { id: keyTap; onTapped: { kb.r = krow.index; kb.c = index; kb.typed(modelData) } }
                }
            }
        }
    }
    Row {
        visible: kb.actions
        spacing: 8
        topPadding: 6
        Repeater {
            model: kb.actionKeys
            delegate: Rectangle {
                required property int index
                required property string modelData
                width: index === 1 ? 360 : 200; height: 70; radius: 10
                color: aTap.pressed ? Theme.accent : (index === 3 ? Qt.rgba(1, 1, 1, 0.9) : (index === 0 && kb.shift ? Theme.accent : Theme.tileBottom))
                border.width: 1; border.color: Theme.tileBorder
                FocusFrame { shown: kb.lit && kb.r === kb.rows.length && kb.c === index; gap: 3; baseRadius: 10 }
                Text { anchors.centerIn: parent; text: modelData; color: index === 3 ? Theme.textOnLight : Theme.text; font { family: Theme.font; pixelSize: 25; weight: index === 3 ? Font.Medium : Font.Normal } }
                TapHandler { id: aTap; onTapped: { kb.r = kb.rows.length; kb.c = index; kb.pressAt(kb.r, index) } }
            }
        }
    }
}
