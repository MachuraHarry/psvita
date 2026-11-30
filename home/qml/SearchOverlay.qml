import QtQuick
import Nativ

// Suche (Lupe in der oberen Leiste): Eingabezeile mit Bildschirmtastatur, filtert die Bibliothek live
// (libraryView.filter). "Fertig" oder ○ schließt; der Filter bleibt in der Bibliothek stehen und lässt sich dort aufheben.
Item {
    id: so
    anchors.fill: parent
    z: 75
    property bool open: false
    property bool shift: false
    signal finished()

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
    Rectangle { anchors.fill: parent; color: "#f201040f"; MouseArea { anchors.fill: parent } }

    Column {
        anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 120 }
        spacing: 26
        Text { text: "Suchen"; color: Theme.text; font { family: Theme.font; pixelSize: 48; weight: Font.Medium } }
        Rectangle {
            width: 1100; height: 84; radius: 16
            color: Theme.tileBottom; border.width: 1; border.color: Theme.accent
            Text {
                anchors { left: parent.left; leftMargin: 26; verticalCenter: parent.verticalCenter }
                text: libraryView.filter ? libraryView.filter + "▏" : "Titel oder Titel-ID"
                color: libraryView.filter ? Theme.text : Theme.textMuted
                font { family: Theme.font; pixelSize: 32 }
            }
            Text {
                anchors { right: parent.right; rightMargin: 26; verticalCenter: parent.verticalCenter }
                text: libraryView.count + " Treffer"
                color: Theme.textMuted
                font { family: Theme.font; pixelSize: 24 }
            }
        }
        OnScreenKeyboard {
            id: kb
            shift: so.shift
            onTyped: (ch) => { libraryView.filter = libraryView.filter + (so.shift ? ch.toUpperCase() : ch); so.shift = false }
            onErase: libraryView.filter = libraryView.filter.slice(0, -1)
            onShiftToggled: so.shift = !so.shift
            onDone: so.close()
        }
        Text { text: "✕ Taste   □ löschen   ○ schließen"; color: Theme.textMuted; font { family: Theme.font; pixelSize: 22 } }
    }
}
