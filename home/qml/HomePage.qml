import QtQuick
import Phoenix

// Reiter "Spiele" (Startseite wie bei der PS5): oben die Kachelreihe (Store, Spiele zuletzt gespielt zuerst,
// Spielbibliothek). Die gewählte Kachel steht links, ihr Name daneben. Darunter großer Titel, Infozeile und Knöpfe,
// ganz unten lugen die Karten des Spiel-Hubs hervor. ↓ unter den Knöpfen scrollt die ganze Seite in den Hub
// (Aktivitäten, Spielinfo, Medien), das Motiv dunkelt dabei ab (Main liest scrollPos).
// Controller-Zonen: tiles -> actions -> hub (Reihen). ↑ aus der Kachelreihe gibt den Fokus an die obere Leiste ab
// (key() liefert dann false). Tippen setzt dieselbe Zone, damit Touch und Controller sich nicht widersprechen.
Item {
    id: page
    property bool active: true            // Seite sichtbar und Fokus nicht in der oberen Leiste
    property real topInset: 0             // Höhe der oberen Leiste (die Seite füllt das Fenster)
    // Einflug beim Start (Main animiert 0 -> 1): Kacheln von rechts, Titelblock von unten, Karten zuletzt
    property real intro: 1
    function stage(from, len) { return Math.max(0, Math.min(1, (intro - from) / len)) }
    function ease(t) { return 1 - Math.pow(1 - t, 3) }
    // Rechteck der gewählten Kachel im Fenster (Spielstart und App-Öffnen fliegen von dort zur Mitte)
    function tileRect() {
        const it = tiles.currentItem
        if (!it) return null
        const p = it.mapToItem(Window.contentItem, 0, 0)   // (Bühnenkoordinaten: das contentItem ist bei hochkant stehendem X gedreht, Main.qml)
        return { x: p.x, y: p.y, w: it.side, h: it.side }
    }

    property string zone: "tiles"         // tiles, actions, hub
    property int idx: 0                   // Knopf in actions
    property int hubRow: 0
    property int hubIdx: 0
    property int viewer: -1               // Vollbild-Bild aus "Medien" (-1 = zu)
    property real scrollPos: zone === "hub" ? 1 : 0
    Behavior on scrollPos { NumberAnimation { duration: Theme.app; easing.type: Theme.easeStrong } }

    readonly property var current: homeRow.count >= 0 && tiles.currentIndex >= 0 ? homeRow.get(tiles.currentIndex) : ({})
    readonly property string kind: current.kind || "game"
    // Store-Kachel: wechselndes Motiv aus dem Store (alle 8 s, solange die Kachel gewählt ist)
    property int featureIdx: 0
    readonly property var storeArt: {
        store.revision
        const list = []
        for (let i = 0; i < store.count; i++) { const e = store.get(i); if (e.background && ("" + e.background) !== "") list.push(e) }
        return list
    }
    readonly property var storeFeature: storeArt.length ? storeArt[featureIdx % storeArt.length] : ({})
    Timer { interval: 8000; repeat: true; running: page.active && page.kind === "store" && page.storeArt.length > 1; onTriggered: page.featureIdx++ }
    // Motiv für den Hintergrund (Main)
    readonly property var hero: kind === "store" ? { background: storeFeature.background || "", icon: storeFeature.icon || "" }
                              : kind === "library" ? ({}) : current
    // Store-Eintrag des gewählten Spiels (Größe, Erweiterungen), {} wenn es nicht im Store liegt
    readonly property var storeById: {
        store.revision
        const m = {}
        for (let i = 0; i < store.count; i++) { const e = store.get(i); m[e.id] = e }
        return m
    }
    readonly property var storeInfo: storeById[calm.gameId || ""] || ({})

    // Die beruhigte Auswahl: folgt `current` erst, wenn der Wechsel ausgelaufen ist. Alles unter dem Falz (Hub-Karten,
    // Medien, Store-Angaben) hängt daran statt an `current` -- der Neuaufbau kostete sonst bei jedem Tastendruck
    // 60-100 ms mitten in der Animation (gemessen 2026-12-03). Beim schnellen Durchblättern entsteht so gar nichts.
    property var calm: ({})
    readonly property string calmKind: calm.kind || "game"
    function settle() { const t = Date.now(); calmTimer.stop(); calm = current; warmTimer.restart(); if (probe.indexOf("fpslog") >= 0) console.log("taste: beruhigt", Date.now() - t, "ms") }
    Timer { id: calmTimer; interval: Theme.heroFade + 80; onTriggered: page.settle() }
    onZoneChanged: if (zone !== "tiles" && calmTimer.running) settle()
    function downloading(id) { return !!id && store.busy && store.activeId === id && (store.operation === "install" || store.operation === "install-dlc") }

    signal launchGame(string id)
    signal options(string id)
    signal saves(string id)
    signal openStore(string id)            // "" = Store-Startseite, sonst Produktseite
    signal openLibrary()

    // ---- Knöpfe ----
    function buttonCount() { return kind === "game" ? 2 : 1 }
    function primaryLabel() {
        if (kind === "store") return "Store öffnen"
        if (kind === "library") return "Öffnen"
        if (downloading(current.gameId)) return "Wird geladen " + Math.round(store.progress * 100) + " %"
        return "Spielen"
    }
    function primary() {
        if (kind === "store") openStore("")
        else if (kind === "library") openLibrary()
        else if (current.gameId) launchGame(current.gameId)
    }

    // ---- Spiel-Hub: Reihen aus Karten (Store-Kachel: Spiele aus dem Store) ----
    readonly property var media: probe.indexOf("nomedia") >= 0 ? [] : calmKind === "game" && calm.gameId ? games.media(calm.gameId) : []
    readonly property var hubRows: {
        const c = calm, rows = []
        if (probe.indexOf("nohub") >= 0) return rows
        if (calmKind === "game" && c.gameId) {
            const act = [{ title: c.lastPlayedTs ? "Weiterspielen" : "Jetzt spielen", sub: c.lastPlayedTs ? "zuletzt " + c.lastPlayed : "noch nicht gespielt",
                           image: c.background || c.icon || "", act: "play" },
                         { title: "Spielstände", sub: "sichern und laden", glyph: "save", act: "saves" }]
            const d = storeInfo.dlcs || []
            if (d.length) {
                const have = d.filter(x => x.installed).length
                act.push({ title: "Erweiterungen", sub: have + " von " + d.length + " installiert", glyph: "puzzle", act: "store" })
            }
            if (c.update) act.push({ title: "Update verfügbar", sub: "Version " + c.update.replace(/^0/, ""), glyph: "update", act: "options" })
            act.push({ title: "Spielinfo und Optionen", sub: [c.mode, c.version ? "v" + c.version : ""].filter(x => x).join(" · "), glyph: "info", act: "options" })
            rows.push({ title: "Aktivitäten", cards: act, w: 340, h: 192 })
            // Medien liegen unter dem Falz. Erst laden, wenn der Hub offen ist, sonst decodiert jeder Kachelwechsel bis zu acht Bilder
            if (page.zone === "hub" && media.length) rows.push({ title: "Medien", cards: media.map((u, i) => ({ image: u, act: "view", n: i })), w: 340, h: 192 })
        } else if (calmKind === "store") {
            const cards = []
            for (let i = 0; i < store.count && cards.length < 8; i++) {
                const e = store.get(i)
                cards.push({ title: e.title || e.id, sub: e.installed ? "Installiert" : sizeOf(e.bytes), image: e.background || e.icon || "", act: "product", id: e.id })
            }
            if (cards.length) rows.push({ title: "Im Store", cards: cards, w: 340, h: 192 })
        }
        return rows
    }
    function sizeOf(n) {
        if (!n) return ""
        if (n >= 1073741824) return (n / 1073741824).toFixed(1).replace(".", ",") + " GB"
        return Math.max(1, Math.round(n / 1048576)) + " MB"
    }
    function hubAct(card) {
        if (!card || calmTimer.running) return   // (die Karten zeigen noch das vorige Spiel)
        if (card.act === "play") launchGame(current.gameId)
        else if (card.act === "saves") saves(current.gameId)
        else if (card.act === "options") options(current.gameId)
        else if (card.act === "store") openStore(current.gameId)
        else if (card.act === "product") openStore(card.id)
        else if (card.act === "view") viewer = card.n
    }

    function lit(z, i) { return active && zone === z && (i === undefined || idx === i) }
    function key(k) {
        if (viewer >= 0) {
            if (k === Qt.Key_Left) viewer = Math.max(0, viewer - 1)
            else if (k === Qt.Key_Right) viewer = Math.min(media.length - 1, viewer + 1)
            else if (k === Qt.Key_Escape || k === Qt.Key_Back || k === Qt.Key_Return || k === Qt.Key_Enter) viewer = -1
            return true
        }
        if (k === Qt.Key_Menu) { if (kind === "game" && current.gameId) options(current.gameId); return true }
        if (zone === "tiles") {
            if (k === Qt.Key_Left) { tiles.decrementCurrentIndex(); return true }
            if (k === Qt.Key_Right) { tiles.incrementCurrentIndex(); return true }
            if (k === Qt.Key_Down) { zone = "actions"; idx = 0; return true }
            if (k === Qt.Key_Return || k === Qt.Key_Enter) { primary(); return true }
            return false   // ↑ -> obere Leiste, ○ -> Rückfrage (Main)
        }
        if (zone === "actions") {
            if (k === Qt.Key_Left) { idx = Math.max(0, idx - 1); return true }
            if (k === Qt.Key_Right) { idx = Math.min(buttonCount() - 1, idx + 1); return true }
            if (k === Qt.Key_Up || k === Qt.Key_Escape || k === Qt.Key_Back) { zone = "tiles"; return true }
            if (k === Qt.Key_Down) { if (hubRows.length) { zone = "hub"; hubRow = 0; hubIdx = 0 } return true }
            if (k === Qt.Key_Return || k === Qt.Key_Enter) {
                if (idx === 0) primary(); else if (current.gameId) options(current.gameId)
                return true
            }
            return false
        }
        // hub
        const row = hubRows[hubRow]
        if (!row) { zone = "actions"; return true }
        if (k === Qt.Key_Left) { hubIdx = Math.max(0, hubIdx - 1); return true }
        if (k === Qt.Key_Right) { hubIdx = Math.min(row.cards.length - 1, hubIdx + 1); return true }
        if (k === Qt.Key_Up) { if (hubRow > 0) { hubRow--; hubIdx = Math.min(hubIdx, hubRows[hubRow].cards.length - 1) } else { zone = "actions"; idx = 0 } return true }
        if (k === Qt.Key_Down) { if (hubRow < hubRows.length - 1) { hubRow++; hubIdx = Math.min(hubIdx, hubRows[hubRow].cards.length - 1) } return true }
        if (k === Qt.Key_Escape || k === Qt.Key_Back) { zone = "tiles"; return true }
        if (k === Qt.Key_Return || k === Qt.Key_Enter) { hubAct(row.cards[hubIdx]); return true }
        return false
    }
    // erstes Spiel wählen (die Store-Kachel steht davor), beim Start und wenn die Reihe neu gefüllt wird
    function selectFirstGame() { tiles.currentIndex = homeRow.count > 2 ? 1 : 0 }
    function selectId(id) { const r = homeRow.indexOf(id); if (r >= 0) tiles.currentIndex = r }
    Component.onCompleted: { selectFirstGame(); settle() }
    Connections {
        target: homeRow
        function onCountChanged() { page.selectFirstGame() }
    }
    // Nachbar-Motive schon decodieren, gleiche Größe wie HeroBackground, damit der nächste Wechsel aus dem Cache kommt
    function neighborArt(delta) {
        const row = homeRow.get(tiles.currentIndex + delta)
        return row && row.kind === "game" && row.background ? row.background : ""
    }
    // Hub-Bilder einzeln und erst nach dem Wechsel, nicht alle im selben Frame
    property var warmQueue: []
    property url warmOne: ""
    Timer {
        id: warmTimer
        interval: 400
        onTriggered: page.warmQueue = page.calmKind === "game" ? page.media.slice() : []
    }
    Timer {
        interval: 160
        repeat: true
        running: page.warmQueue.length > 0
        onTriggered: { page.warmOne = page.warmQueue[0]; page.warmQueue = page.warmQueue.slice(1) }
    }
    Image { source: page.warmOne; asynchronous: true; cache: true; sourceSize.width: 425; visible: false }
    onCurrentChanged: {
        if (zone === "hub") zone = "actions"
        hubRow = 0; hubIdx = 0
        if (idx >= buttonCount()) idx = 0
        warmQueue = []; warmOne = ""
        warmTimer.stop()
        calmTimer.restart()
    }

    // ---- Inhalt: scrollt beim Wechsel in den Hub als Ganzes nach oben ----
    Item {
        id: content
        width: parent.width
        height: parent.height
        y: -page.scrollPos * Math.max(0, hub.y - page.topInset - 30)

        ListView {
            id: tiles
            visible: probe.indexOf("notiles") < 0
            anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: page.topInset }
            height: Theme.tileSizeFocus
            opacity: page.ease(page.stage(0.1, 0.5)) * (1 - page.scrollPos)
            transform: Translate { x: 260 * (1 - page.ease(page.stage(0.1, 0.5))) }
            orientation: ListView.Horizontal
            spacing: Theme.gap
            model: homeRow
            clip: false
            highlightRangeMode: ListView.StrictlyEnforceRange
            // die gewählte Kachel steht vorne; beim ersten Spiel bleibt die Store-Kachel links davor sichtbar (PS5)
            readonly property real lead: currentIndex === 1 ? Theme.tileSize + Theme.gap : 0
            preferredHighlightBegin: Theme.rowIndent + lead
            preferredHighlightEnd: Theme.rowIndent + lead + 1
            highlightMoveDuration: Theme.tileMove
            highlightMoveVelocity: -1
            highlightResizeDuration: 0
            flickDeceleration: 2600
            maximumFlickVelocity: 6000
            keyNavigationEnabled: false
            cacheBuffer: probe.indexOf("nocache") >= 0 ? 320 : 6000   // alle Kacheln der Reihe bleiben angelegt: beim Wechsel entsteht nichts neu
            delegate: GameTile {
                required property int index
                required property var model
                kind: model.kind
                title: model.title
                icon: model.icon || ""
                progress: page.downloading(model.gameId) ? store.progress : -1
                focused: ListView.isCurrentItem
                framed: page.lit("tiles")
                // Kacheln links der gewählten verschwinden (Ausnahme: die Store-Kachel vor dem ersten Spiel)
                opacity: index < tiles.currentIndex && !(index === 0 && tiles.currentIndex === 1) ? 0 : 1
                Behavior on opacity { NumberAnimation { duration: Theme.fast } }
                onActivated: {
                    page.zone = "tiles"
                    if (tiles.currentIndex === index) page.primary()   // gewählte Kachel erneut: starten/öffnen
                    else tiles.currentIndex = index
                }
                onHeld: { tiles.currentIndex = index; page.zone = "tiles"; if (model.kind === "game") page.options(model.gameId) }
            }
        }

        // Mitte links: großer Titel (bei der PS5 das Logo des Spiels), Infozeile, Knöpfe
        Column {
            id: info
            anchors { left: parent.left; leftMargin: Theme.rowIndent; top: tiles.bottom; topMargin: 190 }
            spacing: 18
            opacity: page.ease(page.stage(0.3, 0.5)) * (1 - page.scrollPos)
            transform: Translate { y: 60 * (1 - page.ease(page.stage(0.3, 0.5))) }
            // beim Wechsel: Titel gleitet herein, Infozeile und Knöpfe folgen gestaffelt (PS5)
            Connections {
                target: page
                function onCurrentChanged() { titleIn.restart(); metaIn.restart(); buttonsIn.restart() }
            }
            Text {
                id: title
                text: page.kind === "store" ? "Store" : page.kind === "library" ? "Spielbibliothek" : (page.current.title || "")
                color: Theme.text
                width: page.width - Theme.rowIndent - Theme.margin
                fontSizeMode: Text.HorizontalFit      // (lange Titel werden kleiner statt über den Rand zu laufen)
                minimumPixelSize: 52
                elide: Text.ElideRight
                font { family: Theme.font; pixelSize: 92; weight: Font.Bold }
                ParallelAnimation {
                    id: titleIn
                    NumberAnimation { target: title; property: "opacity"; from: 0; to: 1; duration: Theme.heroText; easing.type: Theme.ease }
                    NumberAnimation { target: title; property: "x"; from: 30; to: 0; duration: Theme.heroText; easing.type: Theme.ease }
                }
            }
            Text {
                id: meta
                SequentialAnimation {
                    id: metaIn
                    PropertyAction { target: meta; property: "opacity"; value: 0 }
                    PauseAnimation { duration: 110 }
                    ParallelAnimation {
                        NumberAnimation { target: meta; property: "opacity"; to: 1; duration: Theme.heroText; easing.type: Theme.ease }
                        NumberAnimation { target: meta; property: "x"; from: 24; to: 0; duration: Theme.heroText; easing.type: Theme.ease }
                    }
                }
                text: {
                    const c = page.current
                    if (page.kind === "store") {
                        const n = store.count
                        if (!n) return store.error ? "Store nicht erreichbar" : "Spiele aus dem Heimnetz"
                        const f = page.storeFeature
                        return (n === 1 ? "1 Spiel" : n + " Spiele") + (f.title ? "   ·   Entdecken: " + f.title : "")
                    }
                    if (page.kind === "library") return homeRow.games === 1 ? "1 Spiel auf dem Tablet" : homeRow.games + " Spiele auf dem Tablet"
                    if (!c.gameId) return ""
                    return [c.lastPlayedTs ? "Zuletzt gespielt: " + c.lastPlayed : "Noch nicht gespielt", c.playTime,
                            c.update ? "Update verfügbar" : "", c.needsRebuild ? "Nachbauen nötig" : ""].filter(x => x).join("   ·   ")
                }
                color: Theme.textMuted
                font { family: Theme.font; pixelSize: Theme.fontBody; weight: Font.Light }
            }
            Row {
                id: buttons
                spacing: 22
                topPadding: 22
                SequentialAnimation {
                    id: buttonsIn
                    PropertyAction { target: buttons; property: "opacity"; value: 0 }
                    PauseAnimation { duration: 200 }
                    ParallelAnimation {
                        NumberAnimation { target: buttons; property: "opacity"; to: 1; duration: Theme.heroText; easing.type: Theme.ease }
                        NumberAnimation { target: buttons; property: "x"; from: 24; to: 0; duration: Theme.heroText; easing.type: Theme.ease }
                    }
                }
                PsButton {
                    text: page.primaryLabel()
                    minWidth: 320
                    focused: page.lit("actions", 0)
                    progress: page.kind === "game" && page.downloading(page.current.gameId) ? store.progress : -1
                    onTapped: { page.zone = "actions"; page.idx = 0; page.primary() }
                }
                MoreButton {
                    visible: page.kind === "game"
                    focused: page.lit("actions", 1)
                    onTapped: { page.zone = "actions"; page.idx = 1; if (page.current.gameId) page.options(page.current.gameId) }
                }
            }
        }

        // Spiel-Hub: die erste Reihe lugt unten hervor, ↓ holt den Hub nach oben
        Column {
            id: hub
            x: Theme.rowIndent
            y: page.height - 300
            width: page.width - Theme.rowIndent
            spacing: 44
            opacity: page.ease(page.stage(0.5, 0.5))
            transform: Translate { y: 80 * (1 - page.ease(page.stage(0.5, 0.5))) }
            Repeater {
                // Zahl statt Liste als Modell: wechselt das Spiel, bleiben Reihen und Karten bestehen und bekommen nur
                // neue Inhalte. Mit der Liste als Modell entstand bei jedem Wechsel alles neu (~100 ms Stillstand).
                model: page.hubRows.length
                delegate: Column {
                    id: hubRowItem
                    required property int index
                    readonly property var modelData: page.hubRows[index] || ({ title: "", cards: [], w: 340, h: 192 })
                    spacing: 18
                    Text {
                        text: hubRowItem.modelData.title
                        color: Theme.text
                        font { family: Theme.font; pixelSize: 28; weight: Font.Medium }
                    }
                    Row {
                        spacing: 20
                        Repeater {
                            model: hubRowItem.modelData.cards.length
                            delegate: PsCard {
                                required property int index
                                readonly property var modelData: hubRowItem.modelData.cards[index] || ({})
                                artWidth: hubRowItem.modelData.w
                                artHeight: hubRowItem.modelData.h
                                image: modelData.image || ""
                                glyph: modelData.glyph || ""
                                title: modelData.title || ""
                                subtitle: modelData.sub || ""
                                progress: modelData.act === "product" && page.downloading(modelData.id) ? store.progress : -1
                                focused: page.active && page.zone === "hub" && page.hubRow === hubRowItem.index && page.hubIdx === index
                                onTapped: {
                                    page.zone = "hub"; page.hubRow = hubRowItem.index; page.hubIdx = index
                                    page.hubAct(modelData)
                                }
                            }
                        }
                    }
                }
            }
            // Spielinfo: Zahlen auf einen Blick (nicht wählbar)
            Column {
                visible: page.kind === "game" && !!page.current.gameId
                spacing: 18
                Text { text: "Spielinfo"; color: Theme.text; font { family: Theme.font; pixelSize: 28; weight: Font.Medium } }
                Row {
                    spacing: 20
                    Repeater {
                        model: [
                            { k: "Spielzeit", v: page.current.playTime || "–" },
                            { k: "Zuletzt gespielt", v: page.current.lastPlayedTs ? page.current.lastPlayed : "–" },
                            { k: "Version", v: page.current.version || "–" },
                            { k: "Modus", v: page.current.mode || "–" },
                            { k: "Größe", v: page.sizeOf(page.storeInfo.bytes) || "–" },
                            { k: "Titel-ID", v: page.current.gameId || "" }
                        ]
                        delegate: Rectangle {
                            required property var modelData
                            width: 236; height: 120; radius: Theme.radius
                            color: Theme.panel
                            Column {
                                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 22 }
                                spacing: 6
                                Text { text: modelData.k; color: Theme.textMuted; font { family: Theme.font; pixelSize: 19 } }
                                Text { width: parent.width; text: modelData.v; elide: Text.ElideRight; color: Theme.text; font { family: Theme.font; pixelSize: 28; weight: Font.Medium } }
                            }
                        }
                    }
                }
            }
        }
    }

    // Bild aus "Medien" im Vollbild
    Rectangle {
        anchors.fill: parent
        z: 10
        color: "black"
        opacity: page.viewer >= 0 ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Theme.normal } }
        Image {
            anchors.fill: parent
            anchors.margins: 40
            fillMode: Image.PreserveAspectFit
            source: page.viewer >= 0 ? page.media[page.viewer] : ""
            asynchronous: true
            smooth: true
        }
        Text {
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 30 }
            text: (page.viewer + 1) + " / " + page.media.length
            color: Theme.textMuted
            font { family: Theme.font; pixelSize: 22 }
        }
        TapHandler { onTapped: page.viewer = -1 }
    }

    // Nach der Kachelreihe: der Cache-Schlüssel muss zur Hero-Größe passen, sonst decodiert der Wechsel trotzdem neu
    Image { source: page.neighborArt(-1); asynchronous: true; cache: true; sourceSize: Qt.size(1280, 800); visible: false }
    Image { source: page.neighborArt(1); asynchronous: true; cache: true; sourceSize: Qt.size(1280, 800); visible: false }
    Image { source: page.warmOne; asynchronous: true; cache: true; sourceSize.width: 425; visible: false }
}
