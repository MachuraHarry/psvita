import QtQuick
import Phoenix

// Optionsmenü eines Spiels (△, "…"-Knopf, lange drücken): Panel von rechts mit Infos (Version, Update, Modus,
// Spielzeit, zuletzt gespielt) und Einträgen Spielen / Spielstände / Protokoll des letzten Laufs / Schließen.
// Das Protokoll ersetzt die Einträge durch das Ende von last-game.log (↑/↓ blättert, ○ zurück).
Item {
    id: opt
    anchors.fill: parent
    z: 60
    property bool open: false
    property var game: ({})
    property int idx: 0
    property bool showLog: false
    property string log: ""

    signal launchGame(string id)
    signal saves(string id)

    function show(id) {
        game = games.byId(id)
        if (!game.gameId) return
        log = games.lastLog(id, 60)
        idx = 0; showLog = false
        open = true
    }
    function close() { open = false; showLog = false }
    readonly property var entries: [
        { label: "Spielen", detail: "" },
        { label: "Spielstände verwalten", detail: "sichern, zurückspielen, löschen" },
        { label: "Protokoll des letzten Laufs", detail: opt.log ? "die letzten Zeilen" : "kein Protokoll zu diesem Spiel" },
        { label: "Schließen", detail: "" }
    ]
    function activate(i) {
        if (i === 0) { close(); launchGame(game.gameId) }
        else if (i === 1) { close(); saves(game.gameId) }
        else if (i === 2) { if (log) showLog = true }
        else close()
    }
    function key(k) {
        if (showLog) {
            if (k === Qt.Key_Up) { logView.contentY = Math.max(0, logView.contentY - 160); return true }
            if (k === Qt.Key_Down) { logView.contentY = Math.min(Math.max(0, logView.contentHeight - logView.height), logView.contentY + 160); return true }
            if (k === Qt.Key_Escape || k === Qt.Key_Back || k === Qt.Key_Return || k === Qt.Key_Enter) { showLog = false; return true }
            return true
        }
        if (k === Qt.Key_Up) { idx = Math.max(0, idx - 1); return true }
        if (k === Qt.Key_Down) { idx = Math.min(entries.length - 1, idx + 1); return true }
        if (k === Qt.Key_Return || k === Qt.Key_Enter) { activate(idx); return true }
        if (k === Qt.Key_Escape || k === Qt.Key_Back || k === Qt.Key_Menu) { close(); return true }
        return true
    }

    visible: shade.opacity > 0
    Rectangle {
        id: shade
        anchors.fill: parent
        color: Theme.scrim
        opacity: opt.open ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.normal } }
        TapHandler { onTapped: opt.close() }
    }

    Rectangle {
        id: panel
        width: 760
        anchors { top: parent.top; bottom: parent.bottom }
        x: opt.open ? parent.width - width : parent.width + 20
        Behavior on x { NumberAnimation { duration: Theme.normal; easing.type: Easing.OutCubic } }
        color: Theme.menu
        border.width: 1; border.color: Theme.tileBorder
        MouseArea { anchors.fill: parent }   // (Tippen ins Panel schließt nicht: fängt den Druck vor dem Schatten ab)

        Column {
            id: head
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 48 }
            spacing: 18
            Row {
                spacing: 28
                Rectangle {
                    width: 150; height: 150; radius: Theme.radius; clip: true
                    color: Theme.tileTop
                    Image { anchors.fill: parent; source: opt.game.icon || ""; fillMode: Image.PreserveAspectCrop; sourceSize: Qt.size(256, 256) }
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 480
                    spacing: 8
                    Text { width: parent.width; text: opt.game.title || ""; wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight; color: Theme.text; font { family: Theme.font; pixelSize: 38; weight: Font.Medium } }
                    Text { text: (opt.game.gameId || "") + (opt.game.version ? "   ·   v" + opt.game.version : ""); color: Theme.textMuted; font { family: Theme.font; pixelSize: 22 } }
                }
            }
            Grid {
                columns: 2
                columnSpacing: 30; rowSpacing: 8
                topPadding: 10
                Text { text: "Modus"; color: Theme.textMuted; font { family: Theme.font; pixelSize: 22 } }
                Text { text: opt.game.mode || ""; color: Theme.text; font { family: Theme.font; pixelSize: 22 } }
                Text { text: "Zuletzt gespielt"; color: Theme.textMuted; font { family: Theme.font; pixelSize: 22 } }
                Text { text: opt.game.lastPlayed || ""; color: Theme.text; font { family: Theme.font; pixelSize: 22 } }
                Text { text: "Spielzeit"; color: Theme.textMuted; font { family: Theme.font; pixelSize: 22 } }
                Text { text: opt.game.playTime || "unter einer Minute"; color: Theme.text; font { family: Theme.font; pixelSize: 22 } }
                Text { visible: !!opt.game.update; text: "Update"; color: Theme.textMuted; font { family: Theme.font; pixelSize: 22 } }
                Text { visible: !!opt.game.update; text: "v" + (opt.game.update || "").replace(/^0/, "") + " verfügbar (Laptop: scripts/vita-update.py)"; color: Theme.accentSoft; font { family: Theme.font; pixelSize: 22 } }
                Text { visible: !!opt.game.needsRebuild; text: "Hinweis"; color: Theme.textMuted; font { family: Theme.font; pixelSize: 22 } }
                Text { visible: !!opt.game.needsRebuild; text: "Fehlende Funktionen gefunden: nachbauen"; color: Theme.warn; font { family: Theme.font; pixelSize: 22 } }
            }
        }

        Column {
            visible: !opt.showLog
            anchors { left: parent.left; right: parent.right; top: head.bottom; margins: 48; topMargin: 40 }
            spacing: 12
            Repeater {
                model: opt.entries
                delegate: MenuButton {
                    required property int index
                    required property var modelData
                    label: modelData.label
                    detail: modelData.detail
                    lit: opt.idx === index
                    enabled: index !== 2 || opt.log !== ""
                    onClicked: { opt.idx = index; opt.activate(index) }
                }
            }
        }

        Flickable {
            id: logView
            visible: opt.showLog
            anchors { left: parent.left; right: parent.right; top: head.bottom; bottom: hint.top; margins: 48; topMargin: 30 }
            contentHeight: logText.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            onVisibleChanged: if (visible) contentY = Math.max(0, contentHeight - height)   // (das Ende zuerst)
            Text {
                id: logText
                width: logView.width
                text: opt.log
                wrapMode: Text.WrapAnywhere
                color: Theme.textMuted
                font { family: "monospace"; pixelSize: 17 }
            }
        }
        Text {
            id: hint
            anchors { left: parent.left; bottom: parent.bottom; margins: 48 }
            text: opt.showLog ? "↑/↓ blättern   ○ zurück" : "✕ auswählen   ○ schließen"
            color: Theme.textMuted
            font { family: Theme.font; pixelSize: 20 }
        }
    }
}
