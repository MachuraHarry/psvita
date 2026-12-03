import QtQuick
import Phoenix

// Benachrichtigungszentrale (Glocke in der oberen Leiste): Panel von rechts mit dem Verlauf des Dienstes phoenix-notify,
// neueste oben, ungelesene mit orangem Punkt. Öffnen markiert alles als gelesen. Controller: ↑/↓ wählt, □ entfernt die
// gewählte, △ leert alles (Rückfrage), ○ schließt. Touch: Wischen nach rechts entfernt, Knopf "Alle löschen".
Item {
    id: nc
    anchors.fill: parent
    z: 65
    property bool open: false
    property var confirm: null
    property int idx: 0
    property var unreadAtOpen: ({})      // (welche beim Öffnen neu waren: der Punkt bleibt bis zum Schließen)

    function show() {
        const m = {}
        for (const it of notifications.items) if (!it.read) m[it.id] = true
        unreadAtOpen = m
        idx = 0
        open = true
        notifications.markAllRead()
    }
    function close() { open = false }
    function removeAt(i) {
        const it = notifications.items[i]
        if (!it) return
        notifications.remove(it.id)
        idx = Math.max(0, Math.min(idx, notifications.items.length - 2))
    }
    function clearAll() {
        if (!notifications.items.length) return
        confirm.ask("Alle Benachrichtigungen löschen?", "", "Löschen", "Abbrechen", function() { notifications.clear(); nc.idx = 0 }, true)
    }
    function key(k) {
        const n = notifications.items.length
        if (k === Qt.Key_Escape || k === Qt.Key_Back) { close(); return true }
        if (k === Qt.Key_Up) { idx = Math.max(0, idx - 1); list.positionViewAtIndex(idx, ListView.Contain); return true }
        if (k === Qt.Key_Down) { idx = Math.min(Math.max(0, n - 1), idx + 1); list.positionViewAtIndex(idx, ListView.Contain); return true }
        if (k === Qt.Key_Space) { removeAt(idx); return true }
        if (k === Qt.Key_Menu) { clearAll(); return true }
        return true
    }

    visible: shade.opacity > 0
    Rectangle {
        id: shade
        anchors.fill: parent
        color: Theme.scrim
        opacity: nc.open ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.normal } }
        TapHandler { onTapped: nc.close() }
    }

    Rectangle {
        id: panel
        width: 760
        anchors { top: parent.top; bottom: parent.bottom }
        x: nc.open ? parent.width - width : parent.width + 20
        Behavior on x { NumberAnimation { duration: Theme.normal; easing.type: Easing.OutCubic } }
        color: Theme.menu
        border.width: 1; border.color: Theme.tileBorder
        MouseArea { anchors.fill: parent }

        Row {
            id: head
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 44 }
            Text {
                width: parent.width - clearBtn.width
                anchors.verticalCenter: parent.verticalCenter
                text: "Benachrichtigungen"
                color: Theme.text
                font { family: Theme.font; pixelSize: 40; weight: Font.Medium }
            }
            Rectangle {
                id: clearBtn
                visible: notifications.items.length > 0
                width: 200; height: 60; radius: 30
                color: Qt.rgba(1, 1, 1, clrTap.pressed ? 0.22 : 0.08)
                Text { anchors.centerIn: parent; text: "Alle löschen"; color: Theme.text; font { family: Theme.font; pixelSize: 22 } }
                TapHandler { id: clrTap; onTapped: nc.clearAll() }
            }
        }

        ListView {
            id: list
            anchors { left: parent.left; right: parent.right; top: head.bottom; bottom: hint.top; margins: 30; topMargin: 30 }
            spacing: 12
            clip: true
            model: notifications.items
            boundsBehavior: Flickable.StopAtBounds
            add: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Theme.normal } }
            remove: Transition { NumberAnimation { property: "x"; to: 400; duration: Theme.normal; easing.type: Easing.InCubic } }
            displaced: Transition { NumberAnimation { property: "y"; duration: Theme.normal; easing.type: Easing.OutCubic } }
            delegate: Item {
                id: row
                required property int index
                required property var modelData
                width: list.width
                height: 118
                Rectangle {
                    id: card
                    width: parent.width; height: parent.height
                    radius: 16
                    color: nc.idx === row.index ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(1, 1, 1, 0.05)
                    FocusFrame { shown: nc.open && nc.idx === row.index; gap: 3 }
                    Rectangle {   // Symbol
                        id: ic
                        x: 18; anchors.verticalCenter: parent.verticalCenter
                        width: 76; height: 76; radius: 12; clip: true
                        gradient: Gradient {
                            GradientStop { position: 0; color: Theme.accentSoft }
                            GradientStop { position: 1; color: Theme.accent }
                        }
                        Text {
                            visible: row.modelData.icon === ""
                            anchors.centerIn: parent
                            text: (row.modelData.app || row.modelData.title || "N").charAt(0).toUpperCase()
                            color: "white"; font { family: Theme.font; pixelSize: 34; weight: Font.Medium }
                        }
                        Image { anchors.fill: parent; source: row.modelData.icon; fillMode: Image.PreserveAspectCrop; sourceSize: Qt.size(128, 128); visible: source != "" }
                    }
                    Column {
                        anchors { left: ic.right; right: dot.left; leftMargin: 20; rightMargin: 12; verticalCenter: parent.verticalCenter }
                        spacing: 3
                        Text { width: parent.width; elide: Text.ElideRight; text: (row.modelData.app || "Phoenix System") + "  ·  " + row.modelData.when; color: Theme.textMuted; font { family: Theme.font; pixelSize: 18 } }
                        Text { width: parent.width; elide: Text.ElideRight; text: row.modelData.title; color: Theme.text; font { family: Theme.font; pixelSize: 25; weight: Font.Medium } }
                        Text { width: parent.width; elide: Text.ElideRight; maximumLineCount: 1; text: row.modelData.body; color: Qt.rgba(1, 1, 1, 0.8); font { family: Theme.font; pixelSize: 21 } }
                    }
                    Rectangle {   // neu: blauer Punkt
                        id: dot
                        anchors { right: parent.right; rightMargin: 20; verticalCenter: parent.verticalCenter }
                        width: 14; height: 14; radius: 7
                        color: Theme.accent
                        opacity: nc.unreadAtOpen[row.modelData.id] ? 1 : 0
                    }
                    DragHandler {   // nach rechts wischen: entfernen
                        target: card; yAxis.enabled: false
                        xAxis.minimum: 0
                        onActiveChanged: if (!active) { if (card.x > 180) { nc.idx = row.index; nc.removeAt(row.index) } else card.x = 0 }
                    }
                    TapHandler { onTapped: nc.idx = row.index }
                }
            }
        }
        Column {
            visible: notifications.items.length === 0
            anchors.centerIn: list
            spacing: 14
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: "Keine Benachrichtigungen"; color: Theme.text; font { family: Theme.font; pixelSize: 30 } }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: "Meldungen von Spielen, Controllern und dem Handy erscheinen hier."; color: Theme.textMuted; font { family: Theme.font; pixelSize: 21 } }
        }
        Text {
            id: hint
            anchors { left: parent.left; bottom: parent.bottom; margins: 44 }
            text: "□ entfernen   △ alle löschen   ○ schließen"
            color: Theme.textMuted
            font { family: Theme.font; pixelSize: 20 }
        }
    }
}
