import QtQuick
import QtQuick.Effects
import QtQuick.Window
import Nativ

// Phase 1: Gerüst. Vollbild-Querformat, Hintergrund mit Unschärfe-Effekt, Kachelreihe mit Federanimation,
// Trägheit und Einrasten, obere Leiste. Platzhalter-Kacheln, die echte Bibliothek kommt in Phase 2.
Window {
    id: win
    visible: true
    visibility: Window.FullScreen
    width: 1920; height: 1200
    color: Theme.bgBottom
    title: "NATIV Home"

    // fps über die tatsächlich ausgegebenen Bilder
    property int frames: 0
    property real fps: 0
    onFrameSwapped: frames++
    Timer { interval: 1000; running: true; repeat: true; onTriggered: { win.fps = win.frames; win.frames = 0 } }

    // Hintergrund: Verlauf + Lichtflecken in einem Shader-Durchgang (shaders/background.frag)
    ShaderEffect {
        id: bg
        visible: probe.indexOf("nobg") < 0
        anchors.fill: parent
        // in halber Auflösung gerechnet (ein Viertel der Pixel) und hochskaliert: weiche Verläufe sehen gleich aus
        layer.enabled: true
        layer.textureSize: Qt.size(width / 2, height / 2)
        layer.smooth: true
        fragmentShader: "qrc:/shaders/background.frag.qsb"
        property color colTop: Theme.bgTop
        property color colBottom: Theme.bgBottom
        property color glow1: tiles.currentItem ? Qt.rgba(tiles.currentItem.tint.r, tiles.currentItem.tint.g, tiles.currentItem.tint.b, 0.55) : Theme.accent
        property color glow2: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.30)
        property real time: 0
        property real aspect: width / Math.max(1, height)
        Behavior on glow1 { ColorAnimation { duration: Theme.slow } }
        // die Lichtflecken wandern langsam: 15 Schritte pro Sekunde reichen, die Ebene wird nur dann neu gerechnet
        Timer { interval: 66; running: true; repeat: true; onTriggered: bg.time += 0.066 }
    }

    TopBar {
        id: topBar
        anchors { left: parent.left; right: parent.right; top: parent.top }
        fps: win.fps
    }

    // Platzhalter-Bibliothek (Phase 2: echtes Modell aus ~/vita/games)
    ListModel {
        id: demo
        ListElement { name: "osu!octave"; hue: "#c2185b" }
        ListElement { name: "Pingo"; hue: "#e65100" }
        ListElement { name: "Left Seat"; hue: "#1565c0" }
        ListElement { name: "Platz 4"; hue: "#2e7d32" }
        ListElement { name: "Platz 5"; hue: "#6a1b9a" }
        ListElement { name: "Platz 6"; hue: "#00838f" }
        ListElement { name: "Platz 7"; hue: "#4e342e" }
    }

    ListView {
        id: tiles
        visible: probe.indexOf("notiles") < 0
        anchors { left: parent.left; right: parent.right; top: topBar.bottom; topMargin: 70 }
        height: Theme.tileSizeFocus + 40
        leftMargin: Theme.margin; rightMargin: Theme.margin
        orientation: ListView.Horizontal
        spacing: Theme.gap
        model: demo
        focus: true
        clip: false
        snapMode: ListView.SnapToItem
        highlightRangeMode: ListView.StrictlyEnforceRange
        preferredHighlightBegin: Theme.margin
        preferredHighlightEnd: Theme.margin + Theme.tileSizeFocus
        highlightMoveDuration: Theme.normal
        flickDeceleration: 2600
        maximumFlickVelocity: 6000
        delegate: GameTile {
            required property int index
            required property string name
            required property color hue
            title: name
            tint: hue
            focused: ListView.isCurrentItem
            anchors.verticalCenter: parent ? parent.verticalCenter : undefined
            onActivated: tiles.currentIndex = index
        }
        Keys.onLeftPressed: decrementCurrentIndex()
        Keys.onRightPressed: incrementCurrentIndex()
    }

    // Infobereich des gewählten Spiels
    Column {
        anchors { left: parent.left; leftMargin: Theme.margin; top: tiles.bottom; topMargin: 60 }
        spacing: 18
        Text {
            id: title
            text: tiles.currentItem ? tiles.currentItem.title : ""
            color: Theme.text
            font { family: Theme.font; pixelSize: Theme.fontTitle; weight: Font.Bold }
            onTextChanged: titleFade.restart()
            NumberAnimation on opacity { id: titleFade; from: 0; to: 1; duration: Theme.normal; easing.type: Easing.OutCubic }
        }
        Text {
            text: "Phase 1 – Gerüst: wischen, tippen, Pfeiltasten"
            color: Theme.textMuted
            font { family: Theme.font; pixelSize: Theme.fontBody }
        }
        Rectangle {   // "Spielen"-Knopf (Phase 4 startet hier das Spiel)
            width: 320; height: 84; radius: 42
            color: playTap.pressed ? Qt.darker(Theme.accent, 1.2) : Theme.accent
            scale: playTap.pressed ? 0.96 : 1.0
            Behavior on scale { NumberAnimation { duration: Theme.fast } }
            Text { anchors.centerIn: parent; text: "Spielen"; color: "white"; font { family: Theme.font; pixelSize: 32; weight: Font.DemiBold } }
            TapHandler { id: playTap }
        }
    }

    Shortcut { sequences: ["Escape", "Back"]; onActivated: Qt.quit() }
}
