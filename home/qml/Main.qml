import QtQuick
import QtQuick.Effects
import QtQuick.Window
import Nativ

// Startbildschirm im Stil der PS5: obere Leiste mit Bereichen, Kachelreihe (gewählte Kachel links, Name daneben),
// unten links Titel mit Spielen- und Optionen-Knopf. Platzhalter-Kacheln, die echte Bibliothek kommt in Phase 2.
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
        property color glow1: Qt.rgba(Theme.glowDeep.r, Theme.glowDeep.g, Theme.glowDeep.b, 0.85)
        property color glow2: Qt.rgba(Theme.glowBright.r, Theme.glowBright.g, Theme.glowBright.b, 0.32)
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
        ListElement { name: "osu!octave" }
        ListElement { name: "Pingo" }
        ListElement { name: "Left Seat" }
        ListElement { name: "Platz 4" }
        ListElement { name: "Platz 5" }
        ListElement { name: "Platz 6" }
        ListElement { name: "Platz 7" }
    }

    ListView {
        id: tiles
        visible: probe.indexOf("notiles") < 0
        anchors { left: parent.left; right: parent.right; top: topBar.bottom; topMargin: 24 }
        height: Theme.tileSizeFocus + 30
        leftMargin: Theme.margin; rightMargin: Theme.margin
        orientation: ListView.Horizontal
        spacing: Theme.gap
        model: demo
        focus: true
        clip: false
        snapMode: ListView.SnapToItem
        highlightRangeMode: ListView.StrictlyEnforceRange
        preferredHighlightBegin: Theme.margin
        preferredHighlightEnd: Theme.margin + 1   // (die gewählte Kachel steht immer ganz links)
        highlightMoveDuration: Theme.normal
        flickDeceleration: 2600
        maximumFlickVelocity: 6000
        delegate: GameTile {
            required property int index
            required property string name
            title: name
            focused: ListView.isCurrentItem
            anchors.verticalCenter: parent ? parent.verticalCenter : undefined
            onActivated: tiles.currentIndex = index
        }
        Keys.onLeftPressed: decrementCurrentIndex()
        Keys.onRightPressed: incrementCurrentIndex()
    }

    // Infobereich unten links: Titel, Zusatzzeile, Spielen-Knopf (weiß) und Optionen-Knopf (rund)
    Column {
        id: info
        anchors { left: parent.left; leftMargin: Theme.margin; bottom: parent.bottom; bottomMargin: 150 }
        spacing: 26
        Text {
            id: title
            text: tiles.currentItem ? tiles.currentItem.title : ""
            color: Theme.text
            font { family: Theme.font; pixelSize: 76; weight: Font.Medium }
            onTextChanged: titleIn.restart()
            ParallelAnimation {
                id: titleIn
                NumberAnimation { target: title; property: "opacity"; from: 0; to: 1; duration: Theme.normal; easing.type: Easing.OutCubic }
                NumberAnimation { target: title; property: "x"; from: 24; to: 0; duration: Theme.normal; easing.type: Easing.OutCubic }
            }
        }
        Text {
            text: "Direkt  ·  zuletzt gespielt: heute"
            color: Theme.textMuted
            font { family: Theme.font; pixelSize: Theme.fontBody; weight: Font.Light }
        }
        Row {
            spacing: 22
            topPadding: 14
            Rectangle {   // "Spielen" (Phase 4 startet hier das Spiel)
                width: 380; height: 88; radius: 16
                color: playTap.pressed ? "#d8e2f5" : "white"
                scale: playTap.pressed ? 0.97 : 1.0
                Behavior on scale { NumberAnimation { duration: Theme.fast } }
                Text { anchors.centerIn: parent; text: "Spielen"; color: "#0a1430"; font { family: Theme.font; pixelSize: 32; weight: Font.DemiBold } }
                TapHandler { id: playTap }
            }
            Rectangle {   // Optionen
                width: 88; height: 88; radius: 44
                color: Qt.rgba(1, 1, 1, optTap.pressed ? 0.28 : 0.14)
                border.width: 2; border.color: Qt.rgba(1, 1, 1, 0.35)
                Text { anchors.centerIn: parent; anchors.verticalCenterOffset: -8; text: "···"; color: Theme.text; font { family: Theme.font; pixelSize: 40; weight: Font.Bold } }
                TapHandler { id: optTap }
            }
        }
    }

    Shortcut { sequences: ["Escape", "Back"]; onActivated: Qt.quit() }
}
