import QtQuick
import QtMultimedia
import Phoenix

// Reiter "Medien": Musik, Videos und Bilder aus ~/vita/media/{musik,videos,bilder}. Drei Reihen (Controller: ↑/↓ wählt
// die Reihe, ←/→ das Element, ✕ öffnet). Musik spielt mit einer Leiste unten weiter, auch beim Blättern (□ Pause);
// Videos und Bilder öffnen im Vollbild (○ schließt, ←/→ spult bzw. blättert, Wischen blättert Bilder).
// "playing" sagt Main, dass die Menümusik schweigen soll.
Item {
    id: page
    property bool active: true
    property real topInset: 0            // Höhe der oberen Leiste (die Seite füllt das Fenster)
    property int row: 0
    property var pos: [0, 0, 0]          // gewähltes Element je Reihe
    property string viewer: ""           // "" | "video" | "picture"
    readonly property bool playing: music.playbackState === MediaPlayer.PlayingState || viewer === "video"
    readonly property var rows: [
        { title: "Musik", items: media.music, sub: "musik" },
        { title: "Videos", items: media.videos, sub: "videos" },
        { title: "Bilder", items: media.pictures, sub: "bilder" }
    ]
    property int track: -1               // laufendes Musikstück (Index in media.music)

    function setPos(r, i) { const p = pos.slice(); p[r] = i; pos = p }
    function count(r) { return rows[r].items.length }
    function open(r, i) {
        if (r === 0) playTrack(i)
        else if (r === 1) { video.source = rows[1].items[i].url; viewer = "video"; video.play() }
        else { pictures.currentIndex = i; pictures.positionViewAtIndex(i, ListView.Beginning); viewer = "picture" }
    }
    function playTrack(i) {
        if (i < 0 || i >= media.music.length) return
        if (track === i && music.playbackState !== MediaPlayer.StoppedState) { togglePause(); return }
        track = i
        music.source = media.music[i].url
        music.play()
    }
    function togglePause() {
        if (track < 0) return
        if (music.playbackState === MediaPlayer.PlayingState) music.pause(); else music.play()
    }
    function closeViewer() { if (viewer === "video") { video.stop(); video.source = "" } viewer = "" }
    function fmt(ms) { const s = Math.max(0, Math.floor(ms / 1000)); return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0") }

    function key(k) {
        if (viewer === "video") {
            if (k === Qt.Key_Escape || k === Qt.Key_Back) { closeViewer(); return true }
            if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) { video.playbackState === MediaPlayer.PlayingState ? video.pause() : video.play(); return true }
            if (k === Qt.Key_Left) { video.setPosition(Math.max(0, video.position - 10000)); return true }
            if (k === Qt.Key_Right) { video.setPosition(Math.min(video.duration, video.position + 10000)); return true }
            return true
        }
        if (viewer === "picture") {
            if (k === Qt.Key_Escape || k === Qt.Key_Back || k === Qt.Key_Return || k === Qt.Key_Enter) { closeViewer(); return true }
            if (k === Qt.Key_Left) { pictures.decrementCurrentIndex(); return true }
            if (k === Qt.Key_Right) { pictures.incrementCurrentIndex(); return true }
            return true
        }
        if (k === Qt.Key_Space) { togglePause(); return true }
        if (k === Qt.Key_Up) { if (row === 0) return false; row--; return true }
        if (k === Qt.Key_Down) { row = Math.min(2, row + 1); return true }
        if (k === Qt.Key_Left) { setPos(row, Math.max(0, pos[row] - 1)); return true }
        if (k === Qt.Key_Right) { setPos(row, Math.min(Math.max(0, count(row) - 1), pos[row] + 1)); return true }
        if (k === Qt.Key_Return || k === Qt.Key_Enter) { if (count(row)) open(row, pos[row]); return true }
        return false
    }
    onVisibleChanged: if (!visible) closeViewer()

    MediaPlayer {
        id: music
        audioOutput: AudioOutput { volume: 1.0 }
        onMediaStatusChanged: if (mediaStatus === MediaPlayer.EndOfMedia) {   // nächstes Stück, am Ende von vorn
            if (media.music.length) page.playTrack((page.track + 1) % media.music.length)
        }
    }

    Flickable {
        id: flick
        anchors { fill: parent; topMargin: page.topInset; bottomMargin: bar.visible ? bar.height + 30 : 0 }
        contentHeight: col.implicitHeight + 40
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: col
            width: flick.width
            topPadding: 24
            spacing: 34
            Repeater {
                model: page.rows
                delegate: Column {
                    id: rowCol
                    required property int index
                    required property var modelData
                    readonly property int r: index
                    width: col.width
                    spacing: 16
                    Connections { target: page; function onRowChanged() { if (page.row === rowCol.r) flick.contentY = Math.max(0, Math.min(rowCol.y - 20, Math.max(0, flick.contentHeight - flick.height))) } }
                    Text {
                        x: Theme.rowIndent
                        text: rowCol.modelData.title + "   " + rowCol.modelData.items.length
                        color: page.row === rowCol.r && page.active ? Theme.text : Theme.textMuted
                        font { family: Theme.font; pixelSize: 32; weight: Font.Medium }
                    }
                    Text {
                        visible: rowCol.modelData.items.length === 0
                        x: Theme.rowIndent
                        text: "Leer – Dateien nach " + media.root + "/" + rowCol.modelData.sub + " kopieren (z. B. scp vom Laptop)."
                        color: Theme.textMuted
                        font { family: Theme.font; pixelSize: 22 }
                        Item { anchors.fill: parent; anchors.margins: -12; FocusFrame { shown: page.active && page.row === rowCol.r; baseRadius: 10 } }
                    }
                    ListView {
                        id: strip
                        visible: rowCol.modelData.items.length > 0
                        width: col.width
                        height: rowCol.r === 2 ? 220 : 170
                        orientation: ListView.Horizontal
                        leftMargin: Theme.rowIndent; rightMargin: Theme.margin
                        spacing: 18
                        clip: false
                        model: rowCol.modelData.items
                        currentIndex: page.pos[rowCol.r]
                        highlightFollowsCurrentItem: true
                        highlightRangeMode: ListView.ApplyRange
                        preferredHighlightBegin: Theme.rowIndent; preferredHighlightEnd: width - Theme.margin - 300
                        highlightMoveDuration: Theme.normal
                        keyNavigationEnabled: false
                        delegate: Rectangle {
                            id: mcard
                            required property int index
                            required property var modelData
                            readonly property bool sel: page.pos[rowCol.r] === index
                            width: rowCol.r === 2 ? 330 : 300; height: strip.height; radius: Theme.radius
                            clip: true
                            gradient: Gradient {
                                GradientStop { position: 0; color: Qt.lighter(Theme.tileTop, 1.15) }
                                GradientStop { position: 1; color: Theme.tileBottom }
                            }
                            border.width: 1; border.color: Theme.tileBorder
                            Image {   // Bilder: Vorschau
                                visible: rowCol.r === 2
                                anchors.fill: parent
                                source: rowCol.r === 2 ? mcard.modelData.url : ""
                                sourceSize: Qt.size(400, 260)
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                            }
                            Text {   // Musik/Video: Symbol
                                visible: rowCol.r !== 2
                                anchors { right: parent.right; top: parent.top; margins: 18 }
                                text: rowCol.r === 0 ? (page.track === mcard.index && page.playing ? "▮▮" : "♪") : "▶"
                                color: Qt.rgba(1, 1, 1, 0.6)
                                font { family: Theme.font; pixelSize: 40 }
                            }
                            Rectangle {   // Titel unten, mit Schatten-Verlauf für Bilder
                                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                                height: 70
                                gradient: Gradient {
                                    GradientStop { position: 0; color: "transparent" }
                                    GradientStop { position: 1; color: rowCol.r === 2 ? "#c0000000" : "transparent" }
                                }
                                Text {
                                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 18 }
                                    text: mcard.modelData.title
                                    elide: Text.ElideRight
                                    color: Theme.text
                                    font { family: Theme.font; pixelSize: 22; weight: page.track === mcard.index && rowCol.r === 0 ? Font.Medium : Font.Normal }
                                }
                            }
                            FocusFrame { shown: mcard.sel && page.active && page.row === rowCol.r && page.viewer === "" }
                            TapHandler { onTapped: { page.row = rowCol.r; page.setPos(rowCol.r, mcard.index); page.open(rowCol.r, mcard.index) } }
                        }
                    }
                }
            }
        }
    }

    // Musikleiste unten: Titel, Fortschritt, Pause
    Rectangle {
        id: bar
        visible: page.track >= 0 && music.playbackState !== MediaPlayer.StoppedState
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: Theme.rowIndent; rightMargin: Theme.margin; bottomMargin: 40 }
        height: 96; radius: 20
        color: "#cc1a0c08"; border.width: 1; border.color: Theme.tileBorder
        Text {
            id: ptxt
            anchors { left: parent.left; leftMargin: 28; top: parent.top; topMargin: 16; right: ctl.left; rightMargin: 20 }
            text: page.track >= 0 && page.track < media.music.length ? media.music[page.track].title : ""
            elide: Text.ElideRight
            color: Theme.text
            font { family: Theme.font; pixelSize: 26 }
        }
        Rectangle {
            anchors { left: ptxt.left; right: ptxt.right; bottom: parent.bottom; bottomMargin: 22 }
            height: 6; radius: 3; color: Qt.rgba(1, 1, 1, 0.16)
            Rectangle { width: music.duration > 0 ? parent.width * music.position / music.duration : 0; height: parent.height; radius: 3; color: Theme.accent }
            TapHandler { onTapped: (ev) => { if (music.duration > 0) music.setPosition(music.duration * ev.position.x / parent.width) } }
        }
        Row {
            id: ctl
            anchors { right: parent.right; rightMargin: 24; verticalCenter: parent.verticalCenter }
            spacing: 18
            Text { anchors.verticalCenter: parent.verticalCenter; text: page.fmt(music.position) + " / " + page.fmt(music.duration); color: Theme.textMuted; font { family: Theme.font; pixelSize: 22 } }
            Rectangle {
                width: 64; height: 64; radius: 32; color: Qt.rgba(1, 1, 1, ppTap.pressed ? 0.3 : 0.15)
                Text { anchors.centerIn: parent; text: music.playbackState === MediaPlayer.PlayingState ? "▮▮" : "▶"; color: Theme.text; font { family: Theme.font; pixelSize: 24 } }
                TapHandler { id: ppTap; onTapped: page.togglePause() }
            }
            Rectangle {
                width: 64; height: 64; radius: 32; color: Qt.rgba(1, 1, 1, stTap.pressed ? 0.3 : 0.15)
                Rectangle { anchors.centerIn: parent; width: 20; height: 20; radius: 3; color: Theme.text }
                TapHandler { id: stTap; onTapped: { music.stop(); page.track = -1 } }
            }
        }
        Text {
            anchors { right: parent.right; bottom: parent.top; bottomMargin: 8 }
            text: "□ Pause"
            color: Theme.textMuted
            font { family: Theme.font; pixelSize: 18 }
        }
    }

    // ---- Vollbild: Video ----
    Rectangle {
        visible: page.viewer === "video"
        anchors.fill: parent
        color: "black"
        z: 50
        MediaPlayer {
            id: video
            videoOutput: vout
            audioOutput: AudioOutput { volume: 1.0 }
            onMediaStatusChanged: if (mediaStatus === MediaPlayer.EndOfMedia) page.closeViewer()
        }
        VideoOutput {
            id: vout
            anchors.fill: parent
            fillMode: VideoOutput.PreserveAspectFit
        }
        TapHandler { onTapped: video.playbackState === MediaPlayer.PlayingState ? video.pause() : video.play() }
        Text {
            anchors { left: parent.left; bottom: parent.bottom; margins: 30 }
            text: page.fmt(video.position) + " / " + page.fmt(video.duration) + "     ✕ Pause   ←/→ 10 s   ○ schließen"
            color: Qt.rgba(1, 1, 1, 0.7)
            font { family: Theme.font; pixelSize: 22 }
            opacity: video.playbackState === MediaPlayer.PlayingState ? 0.0 : 1.0
            Behavior on opacity { NumberAnimation { duration: Theme.normal } }
        }
        Rectangle {
            anchors { right: parent.right; top: parent.top; margins: 28 }
            width: 72; height: 72; radius: 36; color: Qt.rgba(1, 1, 1, 0.15)
            Text { anchors.centerIn: parent; text: "✕"; color: "white"; font { family: Theme.font; pixelSize: 30 } }
            TapHandler { onTapped: page.closeViewer() }
        }
    }

    // ---- Vollbild: Bilder (Wischen blättert) ----
    Rectangle {
        visible: page.viewer === "picture"
        anchors.fill: parent
        color: "black"
        z: 50
        ListView {
            id: pictures
            anchors.fill: parent
            orientation: ListView.Horizontal
            snapMode: ListView.SnapOneItem
            highlightRangeMode: ListView.StrictlyEnforceRange
            highlightMoveDuration: Theme.normal
            keyNavigationEnabled: false
            model: page.viewer === "picture" ? media.pictures : []
            delegate: Image {
                required property var modelData
                width: pictures.width; height: pictures.height
                source: modelData.url
                sourceSize: Qt.size(1920, 1200)
                fillMode: Image.PreserveAspectFit
                asynchronous: true
            }
        }
        Text {
            anchors { left: parent.left; bottom: parent.bottom; margins: 30 }
            text: (pictures.currentIndex + 1) + " / " + media.pictures.length + "     ○ schließen"
            color: Qt.rgba(1, 1, 1, 0.7)
            font { family: Theme.font; pixelSize: 22 }
        }
        Rectangle {
            anchors { right: parent.right; top: parent.top; margins: 28 }
            width: 72; height: 72; radius: 36; color: Qt.rgba(1, 1, 1, 0.15)
            Text { anchors.centerIn: parent; text: "✕"; color: "white"; font { family: Theme.font; pixelSize: 30 } }
            TapHandler { onTapped: page.closeViewer() }
        }
    }
}
