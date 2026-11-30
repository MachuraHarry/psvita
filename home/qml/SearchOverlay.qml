import QtQuick
import Phoenix

// Suche (Lupe in der oberen Leiste oder im Store): Eingabezeile mit Bildschirmtastatur, filtert live ein Ziel mit den
// Eigenschaften filter und count (Bibliothek: libraryView, Store: die Store-App). "Fertig" oder ○ schließt; der Filter
// bleibt stehen und lässt sich dort aufheben.
Item {
    id: so
    anchors.fill: parent
    z: 75
    property bool open: false
    property var target: libraryView
    property string hint: "Titel oder Titel-ID"
    property bool shift: false
    signal finished()

    function showFor(t, h) { target = t; hint = h || "Titel oder Titel-ID"; show() }
    function show() { shift = false; kb.r = 1; kb.c = 0; open = true }
    function close() { open = false; finished() }
    function key(k) {
        if (k === Qt.Key_Escape || k === Qt.Key_Back) { close(); return true }
        if (kb.key(k)) return true
        return true
    }

    visible: opacity > 0
    opacity: open ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Theme.fast } }
    Rectangle { anchors.fill: parent; color: "#f2070201"; MouseArea { anchors.fill: parent } }

    Column {
        anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 120 }
        spacing: 26
        Text { text: "Suchen"; color: Theme.text; font { family: Theme.font; pixelSize: 48; weight: Font.Medium } }
        Rectangle {
            width: 1100; height: 84; radius: 16
            color: Theme.panelHi; border.width: 2; border.color: "white"
            Text {
                anchors { left: parent.left; leftMargin: 26; verticalCenter: parent.verticalCenter }
                text: so.target.filter ? so.target.filter + "▏" : so.hint
                color: so.target.filter ? Theme.text : Theme.textMuted
                font { family: Theme.font; pixelSize: 32 }
            }
            Text {
                anchors { right: parent.right; rightMargin: 26; verticalCenter: parent.verticalCenter }
                text: so.target.count + " Treffer"
                color: Theme.textMuted
                font { family: Theme.font; pixelSize: 24 }
            }
        }
        OnScreenKeyboard {
            id: kb
            shift: so.shift
            onTyped: (ch) => { so.target.filter = so.target.filter + (so.shift ? ch.toUpperCase() : ch); so.shift = false }
            onErase: so.target.filter = so.target.filter.slice(0, -1)
            onShiftToggled: so.shift = !so.shift
            onDone: so.close()
        }
        Text { text: "✕ Taste   □ löschen   ○ schließen"; color: Theme.textMuted; font { family: Theme.font; pixelSize: 22 } }
    }
}
