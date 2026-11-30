import QtQuick
import Nativ

// Reiter "Spiele" (Startseite im Stil der PS5): Kachelreihe (zuletzt gespielt vorne, gewählte Kachel links), großer
// Titel mit Infozeile, Spielen- und Optionen-Knopf, unten Karten. Controller-Zonen von oben nach unten:
// tiles -> actions (Spielen, Optionen) -> shelf (vier Karten). ↑ aus der Kachelreihe gibt den Fokus an die obere
// Leiste ab (key() liefert dann false). Tippen setzt dieselbe Zone, damit Touch und Controller sich nicht widersprechen.
Item {
    id: page
    property bool active: true            // Seite sichtbar und Fokus nicht in der oberen Leiste
    property real topInset: 0             // Höhe der oberen Leiste (die Seite füllt das Fenster)
    // Einflug beim Start (Main animiert 0 -> 1): Kacheln von rechts, Titelblock von unten, Karten zuletzt
    property real intro: 1
    function stage(from, len) { return Math.max(0, Math.min(1, (intro - from) / len)) }
    function ease(t) { return 1 - Math.pow(1 - t, 3) }
    // Rechteck der gewählten Kachel im Fenster (die Startanimation fliegt von dort zur Mitte)
    function tileRect() {
        const it = tiles.currentItem
        if (!it) return null
        const p = it.mapToItem(null, 0, 0)
        return { x: p.x, y: p.y, w: it.side, h: it.side }
    }
    property string zone: "tiles"
    property int idx: 0                   // Position in actions/shelf
    readonly property var current: homeGames.count >= 0 && tiles.currentIndex >= 0 ? homeGames.get(tiles.currentIndex) : ({})

    signal launchGame(string id)
    signal options(string id)
    signal saves(string id)
    signal settings()
    signal library()
    signal addInfo()

    readonly property var cards: [
        { title: "Bibliothek", sub: homeGames.count + (homeGames.count === 1 ? " Spiel" : " Spiele") },
        { title: "Spielstände", sub: page.current.title ? "von " + page.current.title : "sichern und laden" },
        { title: "Spiel hinzufügen", sub: "vom Laptop übertragen" },
        { title: "Einstellungen", sub: "Ton, WLAN, Controller" }
    ]
    function lit(z, i) { return active && zone === z && (i === undefined || idx === i) }
    function card(i) {
        if (i === 0) library()
        else if (i === 1) { if (current.gameId) saves(current.gameId) }
        else if (i === 2) addInfo()
        else settings()
    }
    function key(k) {
        if (k === Qt.Key_Menu) { if (current.gameId) options(current.gameId); return true }
        if (zone === "tiles") {
            if (k === Qt.Key_Left) { tiles.decrementCurrentIndex(); return true }
            if (k === Qt.Key_Right) { tiles.incrementCurrentIndex(); return true }
            if (k === Qt.Key_Down) { zone = "actions"; idx = 0; return true }
            if (k === Qt.Key_Return || k === Qt.Key_Enter) { if (current.gameId) launchGame(current.gameId); return true }
            return false   // ↑ -> obere Leiste, ○ -> Rückfrage (Main)
        }
        if (zone === "actions") {
            if (k === Qt.Key_Left || k === Qt.Key_Right) { idx = k === Qt.Key_Left ? 0 : 1; return true }
            if (k === Qt.Key_Up || k === Qt.Key_Escape || k === Qt.Key_Back) { zone = "tiles"; return true }
            if (k === Qt.Key_Down) { zone = "shelf"; idx = 0; return true }
            if (k === Qt.Key_Return || k === Qt.Key_Enter) {
                if (!current.gameId) return true
                if (idx === 0) launchGame(current.gameId); else options(current.gameId)
                return true
            }
            return false
        }
        // shelf
        if (k === Qt.Key_Left) { idx = Math.max(0, idx - 1); return true }
        if (k === Qt.Key_Right) { idx = Math.min(cards.length - 1, idx + 1); return true }
        if (k === Qt.Key_Up) { zone = "actions"; idx = 0; return true }
        if (k === Qt.Key_Escape || k === Qt.Key_Back) { zone = "tiles"; return true }
        if (k === Qt.Key_Return || k === Qt.Key_Enter) { card(idx); return true }
        return false
    }
    function selectId(id) { const r = homeGames.indexOf(id); if (r >= 0) tiles.currentIndex = r }

    ListView {
        id: tiles
        visible: probe.indexOf("notiles") < 0
        anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: page.topInset }
        height: Theme.tileSizeFocus + 56
        opacity: page.ease(page.stage(0.1, 0.5))
        transform: Translate { x: 260 * (1 - page.ease(page.stage(0.1, 0.5))) }
        leftMargin: Theme.rowIndent; rightMargin: Theme.margin
        orientation: ListView.Horizontal
        spacing: Theme.gap
        model: homeGames
        clip: false
        snapMode: ListView.SnapToItem
        highlightRangeMode: ListView.StrictlyEnforceRange
        preferredHighlightBegin: Theme.rowIndent
        preferredHighlightEnd: Theme.rowIndent + 1   // (die gewählte Kachel steht immer ganz links)
        highlightMoveDuration: Theme.normal
        flickDeceleration: 2600
        maximumFlickVelocity: 6000
        keyNavigationEnabled: false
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
            update: model.update
            focused: ListView.isCurrentItem
            framed: page.lit("tiles")
            // wie bei der PS5: Kacheln links der gewählten verschwinden (die gewählte steht immer vorne)
            opacity: index < tiles.currentIndex ? 0 : 1
            Behavior on opacity { NumberAnimation { duration: Theme.fast } }
            onActivated: {
                page.zone = "tiles"
                if (tiles.currentIndex === index) page.launchGame(model.gameId)   // gewählte Kachel erneut: starten
                else tiles.currentIndex = index
            }
            onHeld: { tiles.currentIndex = index; page.zone = "tiles"; page.options(model.gameId) }
        }
    }

    // Mitte links: großer Titel (bei der PS5 das Logo des Spiels), Infozeile, Spielen- und Optionen-Knopf
    Column {
        id: info
        anchors { left: parent.left; leftMargin: Theme.rowIndent; top: tiles.bottom; topMargin: 150 }
        spacing: 22
        opacity: page.ease(page.stage(0.3, 0.5))
        transform: Translate { y: 60 * (1 - page.ease(page.stage(0.3, 0.5))) }
        // beim Spielwechsel: Titel gleitet herein, Infozeile und Knöpfe folgen gestaffelt (PS5)
        Connections {
            target: page
            function onCurrentChanged() { metaIn.restart(); buttonsIn.restart() }
        }
        Text {
            id: title
            text: page.current.title || ""
            color: Theme.text
            width: page.width - Theme.rowIndent - Theme.margin
            fontSizeMode: Text.HorizontalFit      // (lange Titel werden kleiner statt über den Rand zu laufen)
            minimumPixelSize: 52
            elide: Text.ElideRight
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
            SequentialAnimation {
                id: metaIn
                PropertyAction { target: meta; property: "opacity"; value: 0 }
                PauseAnimation { duration: 90 }
                ParallelAnimation {
                    NumberAnimation { target: meta; property: "opacity"; to: 1; duration: Theme.normal; easing.type: Easing.OutCubic }
                    NumberAnimation { target: meta; property: "x"; from: 24; to: 0; duration: Theme.normal; easing.type: Easing.OutCubic }
                }
            }
            text: {
                const c = page.current
                if (!c.gameId) return homeGames.count ? "" : "Noch keine Spiele – auf dem Laptop: native32/vita-native.sh <spiel.vpk>"
                return [c.mode, "zuletzt gespielt: " + c.lastPlayed, c.playTime, c.version ? "v" + c.version : "",
                        c.update ? "Update verfügbar: v" + c.update.replace(/^0/, "") : "",
                        c.needsRebuild ? "Nachbauen nötig" : ""].filter(x => x).join("   ·   ")
            }
            color: Theme.textMuted
            font { family: Theme.font; pixelSize: Theme.fontBody; weight: Font.Light }
        }
        Row {
            id: buttons
            spacing: 24
            topPadding: 18
            SequentialAnimation {
                id: buttonsIn
                PropertyAction { target: buttons; property: "opacity"; value: 0 }
                PauseAnimation { duration: 160 }
                ParallelAnimation {
                    NumberAnimation { target: buttons; property: "opacity"; to: 1; duration: Theme.normal; easing.type: Easing.OutCubic }
                    NumberAnimation { target: buttons; property: "x"; from: 24; to: 0; duration: Theme.normal; easing.type: Easing.OutCubic }
                }
            }
            Rectangle {   // Spielen
                width: 360; height: 84; radius: 14
                color: playTap.pressed ? "#d8e2f5" : "white"
                scale: playTap.pressed ? 0.97 : 1.0
                Behavior on scale { NumberAnimation { duration: Theme.fast } }
                FocusFrame { shown: page.lit("actions", 0); gap: 6 }
                Text { anchors.centerIn: parent; text: "Spielen"; color: "#0a1430"; font { family: Theme.font; pixelSize: 30; weight: Font.DemiBold } }
                TapHandler { id: playTap; onTapped: { page.zone = "actions"; page.idx = 0; if (page.current.gameId) page.launchGame(page.current.gameId) } }
            }
            MoreButton {
                FocusFrame { shown: page.lit("actions", 1); gap: 6; baseRadius: 42 }
                onTapped: { page.zone = "actions"; page.idx = 1; if (page.current.gameId) page.options(page.current.gameId) }
            }
        }
    }

    // Untere Reihe: breite Karten (PS5: "Must see" / Aktivitäten)
    Column {
        anchors { left: parent.left; leftMargin: Theme.rowIndent; bottom: parent.bottom; bottomMargin: 70 }
        spacing: 16
        opacity: page.ease(page.stage(0.5, 0.5))
        transform: Translate { y: 80 * (1 - page.ease(page.stage(0.5, 0.5))) }
        Text { text: "Für dich"; color: Theme.text; font { family: Theme.font; pixelSize: 26 } }
        Row {
            spacing: 18
            Repeater {
                model: page.cards
                delegate: ShelfCard {
                    required property int index
                    required property var modelData
                    title: modelData.title
                    subtitle: modelData.sub
                    FocusFrame { shown: page.lit("shelf", index); gap: 6 }
                    // gewählte Karte hebt sich etwas an (PS5)
                    transform: Translate { y: page.lit("shelf", index) ? -10 : 0; Behavior on y { NumberAnimation { duration: Theme.normal; easing.type: Easing.OutBack } } }
                    onTapped: { page.zone = "shelf"; page.idx = index; page.card(index) }
                }
            }
        }
    }
}
