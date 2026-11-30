import QtQuick
import Phoenix

// App "Spielbibliothek" (letzte Kachel der Startseite, wie bei der PS5): alle Spiele als Raster, sortierbar (zuletzt
// gespielt / Name / Spielzeit) und per Suche gefiltert (libraryView.filter). Controller-Zonen: head (Sortierung,
// Suchen, Spiel hinzufügen, Suche aufheben) -> grid. □ wechselt die Sortierung überall, △ öffnet die Optionen des
// gewählten Spiels, ✕ startet es. ○ gibt key() zurück (false): Main schließt die App.
Item {
    id: page
    property bool active: true
    property real topInset: 0
    property string zone: "grid"
    property int idx: 0
    readonly property var current: libraryView.count >= 0 && grid.currentIndex >= 0 ? libraryView.get(grid.currentIndex) : ({})
    readonly property var sorts: [{ key: "recent", label: "Zuletzt gespielt" }, { key: "name", label: "Name" }, { key: "time", label: "Spielzeit" }]

    signal launchGame(string id)
    signal options(string id)
    signal search()
    signal addInfo()

    function sortLabel() { for (const s of sorts) if (s.key === libraryView.sortKey) return s.label; return "" }
    function cycleSort() {
        let i = sorts.findIndex(s => s.key === libraryView.sortKey)
        libraryView.sortKey = sorts[(i + 1) % sorts.length].key
        grid.currentIndex = 0
    }
    function headCount() { return libraryView.filter ? 4 : 3 }   // Sortierung, Suchen, Spiel hinzufügen, (Suche aufheben)
    function head(i) {
        if (i === 0) cycleSort()
        else if (i === 1) search()
        else if (i === 2) addInfo()
        else { libraryView.filter = ""; grid.currentIndex = 0 }
    }
    function lit(z, i) { return active && zone === z && (i === undefined || idx === i) }
    function key(k) {
        if (k === Qt.Key_Space) { cycleSort(); return true }
        if (zone === "head") {
            if (k === Qt.Key_Left) { idx = Math.max(0, idx - 1); return true }
            if (k === Qt.Key_Right) { idx = Math.min(headCount() - 1, idx + 1); return true }
            if (k === Qt.Key_Down || k === Qt.Key_Escape || k === Qt.Key_Back) { if (libraryView.count) zone = "grid"; return k === Qt.Key_Down || libraryView.count > 0 }
            if (k === Qt.Key_Return || k === Qt.Key_Enter) { head(idx); return true }
            if (k === Qt.Key_Up) return true
            return false   // ○ -> App schließen
        }
        if (k === Qt.Key_Menu) { if (current.gameId) options(current.gameId); return true }
        if (k === Qt.Key_Return || k === Qt.Key_Enter) { if (current.gameId) launchGame(current.gameId); return true }
        if (k === Qt.Key_Left) { grid.moveCurrentIndexLeft(); return true }
        if (k === Qt.Key_Right) { grid.moveCurrentIndexRight(); return true }
        if (k === Qt.Key_Down) { grid.moveCurrentIndexDown(); return true }
        if (k === Qt.Key_Up) {
            if (grid.currentIndex >= grid.columns) { grid.moveCurrentIndexUp(); return true }
            zone = "head"; idx = 0; return true
        }
        return false
    }
    onActiveChanged: if (active && !libraryView.count) zone = "head"
    Connections { target: libraryView; function onCountChanged() { if (!libraryView.count) page.zone = "head" } }

    // Kopf: Überschrift, Anzahl, Sortierung, Suche
    Row {
        id: headRow
        anchors { left: parent.left; leftMargin: Theme.rowIndent; top: parent.top; topMargin: page.topInset + 24 }
        spacing: 22
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: "Spielbibliothek"
            color: Theme.text
            font { family: Theme.font; pixelSize: 52; weight: Font.Medium }
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: libraryView.count + (libraryView.count === 1 ? " Spiel" : " Spiele")
            color: Theme.textMuted
            font { family: Theme.font; pixelSize: 26 }
            rightPadding: 30
        }
        Repeater {
            model: page.headCount()
            delegate: Rectangle {
                required property int index
                readonly property bool lit: page.lit("head", index)
                anchors.verticalCenter: parent.verticalCenter
                width: chip.implicitWidth + 48; height: 60; radius: 30
                color: lit ? "white" : Qt.rgba(1, 1, 1, chipTap.pressed ? 0.24 : 0.12)
                scale: lit ? 1.04 : 1.0
                Behavior on color { ColorAnimation { duration: Theme.fast } }
                Behavior on scale { NumberAnimation { duration: Theme.fast; easing.type: Theme.ease } }
                Text {
                    id: chip
                    anchors.centerIn: parent
                    text: index === 0 ? "Sortierung: " + page.sortLabel()
                        : index === 1 ? "Suchen"
                        : index === 2 ? "Spiel hinzufügen"
                        : "Suche: „" + libraryView.filter + "“  ✕"
                    color: parent.lit ? Theme.textOnLight : Theme.text
                    font { family: Theme.font; pixelSize: 23; weight: Font.Medium }
                }
                TapHandler { id: chipTap; onTapped: { page.zone = "head"; page.idx = index; page.head(index) } }
            }
        }
    }

    GridView {
        id: grid
        anchors { left: parent.left; right: parent.right; top: headRow.bottom; bottom: parent.bottom; topMargin: 36; leftMargin: Theme.rowIndent - 16; rightMargin: Theme.margin }
        readonly property int columns: Math.max(1, Math.floor(width / cellWidth))
        cellWidth: 264; cellHeight: 340
        model: libraryView
        clip: true
        keyNavigationEnabled: false
        highlightFollowsCurrentItem: false
        preferredHighlightBegin: 20; preferredHighlightEnd: height - 40
        highlightRangeMode: GridView.ApplyRange
        boundsBehavior: Flickable.StopAtBounds
        delegate: Item {
            id: cell
            required property int index
            required property var model
            width: grid.cellWidth; height: grid.cellHeight
            readonly property bool sel: GridView.isCurrentItem
            Item {
                id: art
                x: 16; y: 16
                width: 228; height: 228
                scale: cell.sel && page.lit("grid") ? 1.04 : 1.0
                Behavior on scale { NumberAnimation { duration: Theme.fast; easing.type: Theme.ease } }
                Rectangle {
                    anchors.fill: parent
                    radius: Theme.radius
                    clip: true
                    gradient: Gradient {
                        GradientStop { position: 0; color: Theme.tileTop }
                        GradientStop { position: 1; color: Theme.tileBottom }
                    }
                    Image {
                        anchors.fill: parent
                        source: cell.model.icon
                        fillMode: Image.PreserveAspectCrop
                        sourceSize: Qt.size(256, 256)
                        smooth: true; mipmap: true
                        asynchronous: true
                    }
                    Text {
                        visible: cell.model.icon == ""
                        anchors.centerIn: parent
                        text: cell.model.title.length ? cell.model.title.charAt(0).toUpperCase() : ""
                        color: Qt.rgba(1, 1, 1, 0.55)
                        font { family: Theme.font; pixelSize: 96; weight: Font.Light }
                    }
                    Rectangle {   // Update-/Nachbau-Hinweis oben rechts
                        visible: cell.model.update !== "" || cell.model.needsRebuild
                        anchors { right: parent.right; top: parent.top; margins: 10 }
                        width: badge.implicitWidth + 20; height: 32; radius: 16
                        color: cell.model.needsRebuild ? Theme.warn : Theme.accent
                        Text { id: badge; anchors.centerIn: parent; text: cell.model.needsRebuild ? "Nachbauen" : "Update"; color: "white"; font { family: Theme.font; pixelSize: 17; weight: Font.Medium } }
                    }
                }
                FocusFrame { shown: cell.sel && page.lit("grid") }
            }
            Column {
                anchors { left: art.left; right: art.right; top: art.bottom; topMargin: 16 }
                spacing: 2
                Text { width: parent.width; text: cell.model.title; elide: Text.ElideRight; color: Theme.text; font { family: Theme.font; pixelSize: 23; weight: cell.sel ? Font.Medium : Font.Normal } }
                Text {
                    width: parent.width; elide: Text.ElideRight; color: Theme.textMuted
                    text: libraryView.sortKey === "time" ? (cell.model.playTime || "noch nicht gespielt") : cell.model.lastPlayed
                    font { family: Theme.font; pixelSize: 19 }
                }
            }
            TapHandler {
                onTapped: {
                    page.zone = "grid"
                    if (grid.currentIndex === cell.index) page.launchGame(cell.model.gameId)
                    else grid.currentIndex = cell.index
                }
                onLongPressed: { grid.currentIndex = cell.index; page.zone = "grid"; page.options(cell.model.gameId) }
            }
        }
    }

    Text {
        visible: libraryView.count === 0
        anchors { left: parent.left; leftMargin: Theme.rowIndent; top: headRow.bottom; topMargin: 60 }
        text: libraryView.filter ? "Kein Spiel passt zu „" + libraryView.filter + "“." : "Noch keine Spiele – auf dem Laptop: native32/vita-native.sh <spiel.vpk>"
        color: Theme.textMuted
        font { family: Theme.font; pixelSize: 28 }
    }
}
