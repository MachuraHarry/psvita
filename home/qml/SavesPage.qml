import QtQuick
import Phoenix

// Spielstände eines Spiels (aus dem Optionsmenü oder der Karte "Spielstände"): oben "Jetzt sichern", darunter der
// aktuelle Stand (nur Info) und die Sicherungen/älteren Kopien, neueste zuerst. Controller: ↑/↓ wählt, ✕ spielt die
// gewählte Sicherung zurück, □ löscht sie (beides mit Rückfrage), ○ schließt. Touch: Knöpfe je Zeile.
Item {
    id: sp
    anchors.fill: parent
    z: 70
    property bool open: false
    property var confirm: null           // ConfirmDialog aus Main
    property var game: ({})
    property var entries: []
    property int idx: 0                  // 0 = "Jetzt sichern", 1.. = entries

    function show(id) {
        game = games.byId(id)
        if (!game.gameId) return
        reload()
        idx = 0
        open = true
    }
    function reload() { entries = saves.list(game.gameId || ""); idx = Math.min(idx, entries.length) }
    function close() { open = false }
    function entry(i) { return i >= 1 && i <= entries.length ? entries[i - 1] : null }
    function restore(e) {
        if (!e || e.kind === "current" || saves.busy) return
        confirm.ask("Spielstand zurückspielen?",
                    "„" + e.title + "“ ersetzt den aktuellen Spielstand von " + game.title + ". Der aktuelle Stand wird vorher automatisch gesichert.",
                    "Zurückspielen", "Abbrechen", function() { saves.restore(game.gameId, e.path) })
    }
    function remove(e) {
        if (!e || e.kind === "current" || saves.busy) return
        confirm.ask("Sicherung löschen?", "„" + e.title + "“ wird endgültig gelöscht.", "Löschen", "Abbrechen",
                    function() { saves.remove(game.gameId, e.path) }, true)
    }
    function key(k) {
        if (k === Qt.Key_Up) { idx = Math.max(0, idx - 1); list.keep(); return true }
        if (k === Qt.Key_Down) { idx = Math.min(entries.length, idx + 1); list.keep(); return true }
        if (k === Qt.Key_Return || k === Qt.Key_Enter) { if (idx === 0) { if (!saves.busy) saves.backup(game.gameId) } else restore(entry(idx)); return true }
        if (k === Qt.Key_Space) { remove(entry(idx)); return true }
        if (k === Qt.Key_Escape || k === Qt.Key_Back) { close(); return true }
        return true
    }
    Connections { target: saves; function onListChanged(id) { if (id === sp.game.gameId) sp.reload() } }

    visible: opacity > 0
    opacity: open ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Theme.normal } }

    Rectangle { anchors.fill: parent; color: "#f7070201"; MouseArea { anchors.fill: parent } }

    Item {
        anchors { fill: parent; margins: 60; leftMargin: Theme.rowIndent; rightMargin: Theme.rowIndent }
        Row {
            id: head
            spacing: 30
            Rectangle {
                width: 120; height: 120; radius: Theme.radius; clip: true; color: Theme.tileTop
                Image { anchors.fill: parent; source: sp.game.icon || ""; fillMode: Image.PreserveAspectCrop; sourceSize: Qt.size(256, 256) }
            }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6
                Text { text: "Spielstände"; color: Theme.text; font { family: Theme.font; pixelSize: 48; weight: Font.Medium } }
                Text { text: sp.game.title || ""; color: Theme.textMuted; font { family: Theme.font; pixelSize: 26 } }
            }
        }
        Rectangle {
            anchors { right: parent.right; top: parent.top }
            width: 180; height: 68; radius: 14
            color: Qt.rgba(1, 1, 1, closeTap.pressed ? 0.2 : 0.08)
            Text { anchors.centerIn: parent; text: "Schließen"; color: Theme.text; font { family: Theme.font; pixelSize: 24 } }
            TapHandler { id: closeTap; onTapped: sp.close() }
        }
        Text {
            id: msg
            anchors { left: parent.left; top: head.bottom; topMargin: 24 }
            text: saves.busy ? saves.message : (saves.message || "Sicherungen liegen auf der Datenpartition (/data/vita/saves).")
            color: saves.busy ? Theme.accentSoft : Theme.textMuted
            font { family: Theme.font; pixelSize: 24 }
            SequentialAnimation on opacity { running: saves.busy; loops: Animation.Infinite; NumberAnimation { to: 0.4; duration: 500 } NumberAnimation { to: 1; duration: 500 } onStopped: msg.opacity = 1 }
        }

        Flickable {
            id: list
            anchors { left: parent.left; right: parent.right; top: msg.bottom; bottom: hint.top; topMargin: 26; bottomMargin: 20 }
            contentHeight: col.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            function keep() {   // (alle Zeilen sind 92 hoch, 12 Abstand)
                const y = sp.idx * 104
                if (y < contentY) contentY = y
                else if (y + 92 > contentY + height) contentY = y + 92 - height
            }
            Column {
                id: col
                width: list.width
                spacing: 12
                MenuButton {
                    label: saves.busy ? "Bitte warten …" : "Jetzt sichern"
                    detail: "den aktuellen Spielstand als neue Sicherung ablegen"
                    lit: sp.idx === 0
                    enabled: !saves.busy && sp.entries.length > 0 && sp.entries[0].kind === "current"
                    onClicked: { sp.idx = 0; saves.backup(sp.game.gameId) }
                }
                Repeater {
                    model: sp.entries
                    delegate: Item {
                        required property int index
                        required property var modelData
                        width: col.width
                        height: 92
                        MenuButton {
                            width: parent.width - (modelData.kind === "current" ? 0 : 480)
                            label: modelData.title
                            detail: modelData.detail
                            lit: sp.idx === index + 1
                            onClicked: { sp.idx = index + 1; sp.restore(modelData) }
                        }
                        Row {
                            visible: modelData.kind !== "current"
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            spacing: 12
                            Rectangle {
                                width: 260; height: 76; radius: 14; color: Qt.rgba(1, 1, 1, rTap.pressed ? 0.24 : 0.10)
                                Text { anchors.centerIn: parent; text: "✕ Zurückspielen"; color: Theme.text; font { family: Theme.font; pixelSize: 23 } }
                                TapHandler { id: rTap; onTapped: { sp.idx = index + 1; sp.restore(modelData) } }
                            }
                            Rectangle {
                                width: 196; height: 76; radius: 14; color: Qt.rgba(1, 0.4, 0.4, dTap.pressed ? 0.35 : 0.16)
                                Text { anchors.centerIn: parent; text: "□ Löschen"; color: "#ffc4c4"; font { family: Theme.font; pixelSize: 23 } }
                                TapHandler { id: dTap; onTapped: { sp.idx = index + 1; sp.remove(modelData) } }
                            }
                        }
                    }
                }
                Text {
                    visible: sp.entries.length === 0
                    text: "Dieses Spiel hat noch keinen Spielstand."
                    color: Theme.textMuted
                    font { family: Theme.font; pixelSize: 26 }
                }
            }
        }
        Text {
            id: hint
            anchors { left: parent.left; bottom: parent.bottom }
            text: "✕ zurückspielen   □ löschen   ○ schließen"
            color: Theme.textMuted
            font { family: Theme.font; pixelSize: 22 }
        }
    }
}
