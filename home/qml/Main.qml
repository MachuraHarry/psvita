import QtQuick
import QtQuick.Effects
import QtQuick.Window
import QtMultimedia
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
        visible: probe.indexOf("nobg") < 0 && !hero.covered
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

    HeroBackground {
        id: hero
        anchors.fill: parent
        source: tiles.currentItem ? tiles.currentItem.background : ""
        fallbackIcon: tiles.currentItem ? tiles.currentItem.icon : ""
        Timer { id: heroFade; interval: 700 }          // (während der Überblendung bleibt der Grund sichtbar)
        onSourceChanged: heroFade.restart()
    }

    TopBar {
        id: topBar
        anchors { left: parent.left; right: parent.right; top: parent.top }
        fps: win.fps
    }

    ListView {
        id: tiles
        visible: probe.indexOf("notiles") < 0
        anchors { left: parent.left; right: parent.right; top: topBar.bottom; topMargin: 0 }
        height: Theme.tileSizeFocus + 56
        leftMargin: Theme.rowIndent; rightMargin: Theme.margin
        orientation: ListView.Horizontal
        spacing: Theme.gap
        model: games
        focus: true
        clip: false
        snapMode: ListView.SnapToItem
        highlightRangeMode: ListView.StrictlyEnforceRange
        preferredHighlightBegin: Theme.rowIndent
        preferredHighlightEnd: Theme.rowIndent + 1   // (die gewählte Kachel steht immer ganz links)
        highlightMoveDuration: Theme.normal
        flickDeceleration: 2600
        maximumFlickVelocity: 6000
        delegate: GameTile {
            required property int index
            required property var model
            title: model.title
            icon: model.icon
            background: model.background
            mode: model.mode
            lastPlayed: model.lastPlayed
            playTime: model.playTime
            version: model.version
            focused: ListView.isCurrentItem
            // wie bei der PS5: Kacheln links der gewählten verschwinden (die gewählte steht immer vorne)
            opacity: index < tiles.currentIndex ? 0 : 1
            Behavior on opacity { NumberAnimation { duration: Theme.fast } }
            onActivated: tiles.currentIndex = index
        }
        Keys.onLeftPressed: decrementCurrentIndex()
        Keys.onRightPressed: incrementCurrentIndex()
    }

    // Mitte links: großer Titel (bei der PS5 das Logo des Spiels), darunter Spielen- und Optionen-Knopf
    Column {
        id: info
        anchors { left: parent.left; leftMargin: Theme.rowIndent; top: tiles.bottom; topMargin: 150 }
        spacing: 22
        Text {
            id: title
            text: tiles.currentItem ? tiles.currentItem.title : ""
            color: Theme.text
            font { family: Theme.font; pixelSize: 96; weight: Font.Bold }
            onTextChanged: titleIn.restart()
            ParallelAnimation {
                id: titleIn
                NumberAnimation { target: title; property: "opacity"; from: 0; to: 1; duration: Theme.normal; easing.type: Easing.OutCubic }
                NumberAnimation { target: title; property: "x"; from: 30; to: 0; duration: Theme.normal; easing.type: Easing.OutCubic }
            }
        }
        Text {
            id: meta
            text: {
                const c = tiles.currentItem
                if (!c) return games.count ? "" : "Noch keine Spiele – auf dem Laptop: native32/vita-native.sh <spiel.vpk>"
                return [c.mode, "zuletzt gespielt: " + c.lastPlayed, c.playTime, c.version ? "v" + c.version : ""].filter(x => x).join("   ·   ")
            }
            color: Theme.textMuted
            font { family: Theme.font; pixelSize: Theme.fontBody; weight: Font.Light }
        }
        Row {
            spacing: 20
            topPadding: 18
            Rectangle {   // "Spielen" (Phase 4 startet hier das Spiel)
                width: 360; height: 84; radius: 14
                color: playTap.pressed ? "#d8e2f5" : "white"
                scale: playTap.pressed ? 0.97 : 1.0
                Behavior on scale { NumberAnimation { duration: Theme.fast } }
                Text { anchors.centerIn: parent; text: "Spielen"; color: "#0a1430"; font { family: Theme.font; pixelSize: 30; weight: Font.DemiBold } }
                TapHandler { id: playTap }
            }
            MoreButton { }
        }
    }

    // Untere Reihe: breite Karten (PS5: "Must see" / Aktivitäten)
    Column {
        anchors { left: parent.left; leftMargin: Theme.rowIndent; bottom: parent.bottom; bottomMargin: 70 }
        spacing: 16
        Text { text: "Für dich"; color: Theme.text; font { family: Theme.font; pixelSize: 26 } }
        Row {
            spacing: 18
            ShelfCard { title: "Bibliothek"; subtitle: games.count + (games.count === 1 ? " Spiel" : " Spiele") }
            ShelfCard { title: "Spielstände"; subtitle: "sichern und laden" }
            ShelfCard { title: "Spiel hinzufügen"; subtitle: "vom Laptop übertragen" }
            ShelfCard { title: "Einstellungen"; subtitle: "Ton, WLAN, Controller" }
        }
    }

    // Hintergrundmusik: Endlosschleife, sanft eingeblendet. (Phase 4: beim Spielstart ausblenden, in den Einstellungen abschaltbar)
    MediaPlayer {
        id: music
        source: menuMusic
        loops: MediaPlayer.Infinite
        audioOutput: AudioOutput { id: musicOut; volume: 0.0 }
        Component.onCompleted: if (source != "") play()
        onErrorOccurred: (error, text) => console.log("Musik:", text)
    }
    NumberAnimation { target: musicOut; property: "volume"; from: 0.0; to: 0.35; duration: 2500; easing.type: Easing.InOutQuad; running: music.playbackState === MediaPlayer.PlayingState }

    Shortcut { sequences: ["Escape", "Back"]; onActivated: Qt.quit() }
}
