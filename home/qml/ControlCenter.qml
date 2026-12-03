import QtQuick
import QtQuick.Effects
import Phoenix

// Kontrollzentrum im Stil der PS5 (Home/Guide, Select, Profil-Avatar, vom unteren Rand nach oben wischen):
// unten eine dunkle Leiste mit runden Symbolen (Startseite, Benachrichtigungen, Downloads, Ton, Anzeige, WLAN,
// Controller, Strom), rechts Uhr und Akku. Darüber Karten: zuletzt gespieltes Spiel, laufender Download, neueste
// Meldung. ✕ auf einem Symbol öffnet seine Karte über der Leiste (Schieber und Knöpfe).
// Controller: ←/→ wählt, ↑/↓ wechselt zwischen Karten und Leiste bzw. innerhalb der geöffneten Karte, ✕ löst aus,
// ○ schließt die Karte bzw. das Kontrollzentrum, Home schließt sofort.
Item {
    id: cc
    anchors.fill: parent
    z: 80
    property bool open: false
    property string zone: "bar"          // cards, bar, pop
    property int barIdx: 0
    property int cardIdx: 0
    property int pop: -1                 // geöffnete Karte (Index des Symbols), -1 = keine
    property int popIdx: 0

    signal settings()
    signal quitRequested()
    signal desktopRequested()
    signal homeRequested()
    signal downloadsRequested()
    signal notificationsRequested()
    signal launchGame(string id)
    signal screenOff()
    signal restart()
    signal shutdown()

    readonly property var icons: [
        { glyph: "home", label: "Startseite" },
        { glyph: "bell", label: "Benachrichtigungen" },
        { glyph: "download", label: "Downloads" },
        { glyph: "speaker", label: "Ton" },
        { glyph: "sun", label: "Anzeige" },
        { glyph: "wifi", label: "WLAN" },
        { glyph: "gamepad", label: "Controller" },
        { glyph: "power", label: "Strom" }
    ]

    // Karten oben: zuletzt gespielt, Download, neueste Meldung
    readonly property var lastGame: homeGames.count > 0 ? homeGames.get(0) : ({})
    readonly property var cards: {
        const c = []
        if (lastGame.gameId) c.push({ kind: "game", title: lastGame.title, sub: lastGame.lastPlayedTs ? "Zuletzt gespielt " + lastGame.lastPlayed : "Spielen", image: lastGame.background || lastGame.icon || "" })
        if (store.busy || store.queue.length) {
            const e = store.byId(store.activeId || (store.queue[0] || {}).id || "")
            c.push({ kind: "download", title: e.title || "Downloads", sub: store.busy ? Math.round(store.progress * 100) + " % geladen" : "wartet", image: e.background || e.icon || "", progress: store.busy ? store.progress : 0 })
        }
        const n = notifications.items[0]
        if (n) c.push({ kind: "note", title: n.title, sub: (n.app || "Phoenix System") + " · " + n.when, image: n.icon || "", glyph: "bell" })
        return c
    }

    function show() {
        consoleInfo.refresh(); audio.refresh(); display.refresh(); wifi.refresh()
        pop = -1; popIdx = 0; barIdx = 0; cardIdx = 0
        zone = cards.length ? "cards" : "bar"
        open = true
    }
    function close() { open = false; pop = -1 }

    // ---- Inhalt der Karten über den Symbolen ----
    // Einträge: { t: "slider", label, get(): 0..1, set(dir) } | { t: "button", label, act() } | { t: "info", label, value }
    function popItems(i) {
        switch (i) {
        case 1: {
            const it = notifications.items.slice(0, 3).map(n => ({ t: "note", label: n.title, value: n.body, icon: n.icon || "", when: n.when }))
            if (!it.length) it.push({ t: "info", label: "Keine Benachrichtigungen", value: "" })
            it.push({ t: "button", label: "Alle Benachrichtigungen", act: () => { close(); notificationsRequested() } })
            return it
        }
        case 2: {
            const it = []
            if (store.busy) {
                const e = store.byId(store.activeId)
                it.push({ t: "progress", label: e.title || store.activeId, value: store.progress })
            }
            for (const q of store.queue) it.push({ t: "info", label: q.title, value: "wartet" })
            if (!it.length) it.push({ t: "info", label: "Keine Downloads", value: "" })
            it.push({ t: "button", label: "Zu den Downloads", act: () => { close(); downloadsRequested() } })
            return it
        }
        case 3: return [
            { t: "slider", label: "Lautstärke" + (audio.muted ? " (stumm)" : ""), get: () => audio.volume < 0 ? 0 : audio.volume / 100,
              set: (d) => audio.setVolume(Math.max(0, Math.min(100, (audio.volume < 0 ? 50 : audio.volume) + d * 5))),
              to: (v) => audio.setVolume(Math.round(v * 100)) },
            { t: "slider", label: "Menümusik", get: () => audio.musicVolume, set: (d) => audio.setMusicVolume(Math.max(0, Math.min(1, audio.musicVolume + d * 0.05))),
              to: (v) => audio.setMusicVolume(v) },
            { t: "button", label: audio.muted ? "Ton einschalten" : "Stumm schalten", act: () => audio.setMuted(!audio.muted) }
        ]
        case 4: return [
            { t: "slider", label: "Helligkeit", get: () => display.maxBrightness > 0 ? display.brightness / display.maxBrightness : 0,
              set: (d) => { if (display.maxBrightness > 0) display.setBrightness(Math.max(1, Math.min(display.maxBrightness, display.brightness + d * Math.max(1, Math.round(display.maxBrightness / 20))))) },
              to: (v) => display.setBrightness(Math.max(1, Math.round(v * display.maxBrightness))) },
            { t: "button", label: "Bildschirm aus", act: () => { close(); screenOff() } }
        ]
        case 5: return [
            { t: "info", label: wifi.active ? wifi.active : (systemStatus.wifi ? "Verbunden" : "Nicht verbunden"), value: systemStatus.ip || "" },
            { t: "button", label: "WLAN-Einstellungen", act: () => { close(); settings() } }
        ]
        case 6: {
            const it = consoleInfo.pads.map(p => ({ t: "info", label: p.name, value: "verbunden" }))
            if (!it.length) it.push({ t: "info", label: "Kein Controller", value: "" })
            if (systemStatus.battery >= 0) it.push({ t: "info", label: "Akku des Tablets", value: systemStatus.battery + " %" + (systemStatus.charging ? ", lädt" : "") })
            it.push({ t: "button", label: "Controller-Einstellungen", act: () => { close(); settings() } })
            return it
        }
        case 7: {
            const it = [
                { t: "button", label: "Bildschirm aus", act: () => { close(); screenOff() } },
                { t: "button", label: "Neustarten", act: () => { close(); restart() } },
                { t: "button", label: "Ausschalten", act: () => { close(); shutdown() } }
            ]
            if (consoleInfo.devMode) {   // (Entwicklermodus: Einstellungen > System, 7x auf die Systemsoftware)
                it.push({ t: "button", label: "Zum Desktop", act: () => { close(); desktopRequested() } })
                it.push({ t: "button", label: "Dashboard beenden", act: () => { close(); quitRequested() } })
            }
            return it
        }
        }
        return []
    }
    property var items: []               // Einträge der offenen Karte (neu bei jedem Öffnen und bei Änderungen)
    function refreshItems() { items = pop >= 0 ? popItems(pop) : [] }
    onPopChanged: refreshItems()
    Connections { target: audio; function onChanged() { if (cc.pop === 3) cc.refreshItems() } }
    Connections { target: display; function onChanged() { if (cc.pop === 4) cc.refreshItems() } }
    Connections { target: store; function onStateChanged() { if (cc.pop === 2) cc.refreshItems() } }
    Connections { target: notifications; function onChanged() { if (cc.pop === 1) cc.refreshItems() } }
    function selectable(it) { return it.t === "slider" || it.t === "button" }
    function firstSel() { for (let i = 0; i < items.length; i++) if (selectable(items[i])) return i; return 0 }
    function moveSel(d) {
        let i = popIdx + d
        while (i >= 0 && i < items.length && !selectable(items[i])) i += d
        if (i >= 0 && i < items.length) popIdx = i
    }

    function activateIcon(i) {
        if (i === 0) { close(); homeRequested(); return }
        pop = i
        popIdx = firstSel()
        zone = "pop"
    }
    function activateCard(i) {
        const c = cards[i]
        if (!c) return
        close()
        if (c.kind === "game") launchGame(lastGame.gameId)
        else if (c.kind === "download") downloadsRequested()
        else notificationsRequested()
    }
    function key(k) {
        if (k === Qt.Key_Home) { close(); return true }
        if (zone === "pop") {
            const it = items[popIdx]
            if (k === Qt.Key_Escape || k === Qt.Key_Back) { pop = -1; zone = "bar"; return true }
            if (k === Qt.Key_Up) { moveSel(-1); return true }
            if (k === Qt.Key_Down) { moveSel(1); return true }
            if ((k === Qt.Key_Left || k === Qt.Key_Right) && it && it.t === "slider") { it.set(k === Qt.Key_Left ? -1 : 1); refreshItems(); return true }
            if (k === Qt.Key_Left || k === Qt.Key_Right) {   // zur Nachbarkarte
                const n = Math.max(1, Math.min(icons.length - 1, pop + (k === Qt.Key_Left ? -1 : 1)))
                barIdx = n; pop = n; popIdx = firstSel()
                return true
            }
            if ((k === Qt.Key_Return || k === Qt.Key_Enter) && it && it.t === "button") { it.act(); return true }
            return true
        }
        if (k === Qt.Key_Escape || k === Qt.Key_Back) { close(); return true }
        if (zone === "cards") {
            if (k === Qt.Key_Left) { cardIdx = Math.max(0, cardIdx - 1); return true }
            if (k === Qt.Key_Right) { cardIdx = Math.min(cards.length - 1, cardIdx + 1); return true }
            if (k === Qt.Key_Down) { zone = "bar"; return true }
            if (k === Qt.Key_Return || k === Qt.Key_Enter) { activateCard(cardIdx); return true }
            return true
        }
        if (k === Qt.Key_Left) { barIdx = Math.max(0, barIdx - 1); return true }
        if (k === Qt.Key_Right) { barIdx = Math.min(icons.length - 1, barIdx + 1); return true }
        if (k === Qt.Key_Up) { if (cards.length) { zone = "cards"; cardIdx = Math.min(cardIdx, cards.length - 1) } return true }
        if (k === Qt.Key_Return || k === Qt.Key_Enter) { activateIcon(barIdx); return true }
        return true
    }

    visible: shade.opacity > 0
    Rectangle {   // Abdunkeln (ohne Unschärfe: auf der Mali-G71 zu teuer)
        id: shade
        anchors.fill: parent
        color: "#000000"
        opacity: cc.open ? 0.55 : 0
        Behavior on opacity { NumberAnimation { duration: 250; easing.type: Theme.ease } }
        TapHandler { onTapped: cc.close() }
    }

    // ---- Karten über der Leiste ----
    Row {
        id: cardRow
        x: Theme.rowIndent
        anchors.bottom: bar.top
        anchors.bottomMargin: cc.pop >= 0 ? 60 + popCard.height : 48
        spacing: 22
        opacity: cc.open ? (cc.pop >= 0 ? 0.35 : 1) : 0
        transform: Translate { y: cc.open ? 0 : 40; Behavior on y { NumberAnimation { duration: 320; easing.type: Theme.easeStrong } } }
        Behavior on opacity { NumberAnimation { duration: 260; easing.type: Theme.ease } }
        Behavior on anchors.bottomMargin { NumberAnimation { duration: Theme.normal; easing.type: Theme.ease } }
        Repeater {
            model: cc.cards
            delegate: PsCard {
                required property int index
                required property var modelData
                artWidth: 380; artHeight: 214
                image: modelData.image || ""
                glyph: modelData.glyph || (modelData.kind === "download" ? "download" : "")
                title: modelData.title || ""
                subtitle: modelData.sub || ""
                progress: modelData.kind === "download" ? (modelData.progress || 0) : -1
                focused: cc.open && cc.zone === "cards" && cc.cardIdx === index
                onTapped: cc.activateCard(index)
            }
        }
    }

    // ---- Karte des gewählten Symbols ----
    Rectangle {
        id: popCard
        visible: opacity > 0
        opacity: cc.pop >= 0 && cc.open ? 1 : 0
        readonly property Item anchorIcon: cc.pop >= 0 ? iconRep.itemAt(cc.pop) : null
        readonly property real cx: anchorIcon ? anchorIcon.mapToItem(cc, anchorIcon.width / 2, 0).x : cc.width / 2
        x: Math.max(Theme.margin, Math.min(cc.width - width - Theme.margin, cx - width / 2))
        anchors.bottom: bar.top
        anchors.bottomMargin: cc.pop >= 0 ? 24 : 0
        width: 680
        height: popCol.implicitHeight + 56
        radius: 24
        color: Theme.menu
        border.width: 1; border.color: Theme.panelLine
        Behavior on opacity { NumberAnimation { duration: 200 } }
        Behavior on anchors.bottomMargin { NumberAnimation { duration: 240; easing.type: Theme.easeStrong } }
        MouseArea { anchors.fill: parent }
        Column {
            id: popCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 28 }
            spacing: 10
            Text {
                text: cc.pop >= 0 ? cc.icons[cc.pop].label : ""
                color: Theme.text
                bottomPadding: 8
                font { family: Theme.font; pixelSize: 30; weight: Font.Medium }
            }
            Repeater {
                model: cc.items
                delegate: Item {
                    id: entry
                    required property int index
                    required property var modelData
                    readonly property bool lit: cc.zone === "pop" && cc.popIdx === index
                    width: popCol.width
                    height: modelData.t === "slider" ? 92 : modelData.t === "note" ? 84 : modelData.t === "progress" ? 80 : 64
                    // Knopf: mit Fokus weiß
                    Rectangle {
                        visible: entry.modelData.t === "button"
                        anchors.fill: parent
                        radius: 14
                        color: entry.lit ? "white" : Qt.rgba(1, 1, 1, bTap.pressed ? 0.2 : 0.08)
                        Behavior on color { ColorAnimation { duration: Theme.fast } }
                        Text {
                            anchors { left: parent.left; leftMargin: 24; verticalCenter: parent.verticalCenter }
                            text: entry.modelData.label
                            color: entry.lit ? Theme.textOnLight : Theme.text
                            font { family: Theme.font; pixelSize: 25 }
                        }
                        TapHandler { id: bTap; onTapped: { cc.zone = "pop"; cc.popIdx = entry.index; entry.modelData.act() } }
                    }
                    // Info-Zeile
                    Row {
                        visible: entry.modelData.t === "info"
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 16
                        Text { text: entry.modelData.label || ""; color: Theme.text; font { family: Theme.font; pixelSize: 24 } }
                        Text { text: entry.modelData.value || ""; color: Theme.textMuted; font { family: Theme.font; pixelSize: 22 } }
                    }
                    // Meldung
                    Row {
                        visible: entry.modelData.t === "note"
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 16
                        Rectangle {
                            width: 60; height: 60; radius: 10; clip: true
                            color: Theme.tileTop
                            Image { anchors.fill: parent; source: entry.modelData.icon || ""; fillMode: Image.PreserveAspectCrop; sourceSize: Qt.size(96, 96); visible: source != "" }
                            Glyph { anchors.centerIn: parent; visible: !entry.modelData.icon; name: "bell"; size: 28 }
                        }
                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            Text { width: 520; elide: Text.ElideRight; text: entry.modelData.label || ""; color: Theme.text; font { family: Theme.font; pixelSize: 23; weight: Font.Medium } }
                            Text { width: 520; elide: Text.ElideRight; text: (entry.modelData.when ? entry.modelData.when + " · " : "") + (entry.modelData.value || ""); color: Theme.textMuted; font { family: Theme.font; pixelSize: 19 } }
                        }
                    }
                    // Download
                    Column {
                        visible: entry.modelData.t === "progress"
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width
                        spacing: 10
                        Text { width: parent.width; elide: Text.ElideRight; text: (entry.modelData.label || "") + "  ·  " + Math.round((entry.modelData.value || 0) * 100) + " %"; color: Theme.text; font { family: Theme.font; pixelSize: 23 } }
                        Rectangle {
                            width: parent.width; height: 8; radius: 4; color: Qt.rgba(1, 1, 1, 0.15)
                            Rectangle { width: parent.width * (entry.modelData.value || 0); height: parent.height; radius: 4; color: Theme.accent }
                        }
                    }
                    // Schieber
                    Item {
                        visible: entry.modelData.t === "slider"
                        anchors.fill: parent
                        Text {
                            id: sLabel
                            y: 4
                            text: entry.modelData.label || ""
                            color: entry.lit ? Theme.text : Theme.textMuted
                            font { family: Theme.font; pixelSize: 22 }
                        }
                        Text {
                            anchors { right: parent.right; top: sLabel.top }
                            text: entry.modelData.t === "slider" ? Math.round(entry.modelData.get() * 100) + " %" : ""
                            color: Theme.textMuted
                            font { family: Theme.font; pixelSize: 20 }
                        }
                        Rectangle {
                            id: track
                            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; bottomMargin: 18 }
                            height: entry.lit ? 10 : 8; radius: height / 2
                            color: Qt.rgba(1, 1, 1, 0.16)
                            readonly property real v: entry.modelData.t === "slider" ? entry.modelData.get() : 0
                            Rectangle { width: Math.max(height, track.v * parent.width); height: parent.height; radius: height / 2; color: entry.lit ? "white" : Theme.accent }
                            Rectangle {
                                width: 28; height: 28; radius: 14; color: "white"
                                visible: entry.lit
                                anchors.verticalCenter: parent.verticalCenter
                                x: track.v * (parent.width - width)
                            }
                        }
                        MouseArea {
                            anchors { left: parent.left; right: parent.right; top: track.top; bottom: parent.bottom; topMargin: -20 }
                            function at(mx) { return Math.max(0, Math.min(1, mx / Math.max(1, width))) }
                            onPressed: (m) => { cc.zone = "pop"; cc.popIdx = entry.index; entry.modelData.to(at(m.x)); cc.refreshItems() }
                            onPositionChanged: (m) => { if (pressed) { entry.modelData.to(at(m.x)); cc.refreshItems() } }
                        }
                    }
                }
            }
        }
    }

    // ---- Leiste unten ----
    Rectangle {
        id: bar
        anchors { left: parent.left; right: parent.right }
        height: 190
        y: cc.open ? parent.height - height : parent.height + 10
        Behavior on y { NumberAnimation { duration: 250; easing.type: Theme.easeStrong } }
        color: "#fb100a08"
        MouseArea { anchors.fill: parent }
        DragHandler {   // nach unten ziehen schließt
            target: null; xAxis.enabled: false
            onActiveChanged: if (!active && centroid.position.y - centroid.pressPosition.y > 60) cc.close()
        }
        Row {
            id: iconRow
            x: Theme.rowIndent - 20
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: 14
            spacing: 26
            Repeater {
                id: iconRep
                model: cc.icons
                delegate: Item {
                    id: ic
                    required property int index
                    required property var modelData
                    readonly property bool lit: cc.open && (cc.zone === "bar" || cc.zone === "pop") && cc.barIdx === index
                    width: 92; height: 92
                    Text {   // Name über dem gewählten Symbol (PS5)
                        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.top; bottomMargin: 10 }
                        text: ic.modelData.label
                        color: Theme.text
                        opacity: ic.lit && cc.zone === "bar" ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: Theme.fast } }
                        font { family: Theme.font; pixelSize: 21 }
                    }
                    IconButton {
                        anchors.centerIn: parent
                        size: 84; glyphSize: 38
                        glyph: ic.index === 3 && audio.muted ? "mute" : ic.modelData.glyph
                        focused: ic.lit
                        onTapped: { cc.barIdx = ic.index; cc.activateIcon(ic.index) }
                    }
                    Rectangle {   // Zähler: ungelesene Meldungen, Downloads
                        readonly property int n: ic.index === 1 ? notifications.unread : ic.index === 2 ? (store.busy ? 1 : 0) + store.queue.length : 0
                        visible: n > 0
                        anchors { right: parent.right; top: parent.top; rightMargin: 4; topMargin: 4 }
                        width: Math.max(28, nTxt.implicitWidth + 12); height: 28; radius: 14
                        color: Theme.accent
                        border.width: 2; border.color: "#100a08"
                        Text { id: nTxt; anchors.centerIn: parent; text: parent.n > 9 ? "9+" : parent.n; color: "white"; font { family: Theme.font; pixelSize: 15; weight: Font.Medium } }
                    }
                }
            }
        }
        Row {
            anchors { right: parent.right; rightMargin: Theme.margin; verticalCenter: parent.verticalCenter; verticalCenterOffset: 14 }
            spacing: 26
            Row {
                visible: systemStatus.battery >= 0
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8
                Glyph { anchors.verticalCenter: parent.verticalCenter; name: "battery"; size: 32; color: Theme.textMuted }
                Text { anchors.verticalCenter: parent.verticalCenter; text: systemStatus.battery + " %"; color: Theme.textMuted; font { family: Theme.font; pixelSize: 24 } }
            }
            Text {
                id: ccClock
                anchors.verticalCenter: parent.verticalCenter
                color: Theme.text
                font { family: Theme.font; pixelSize: 44; weight: Font.Light }
                function update() { text = Qt.formatTime(new Date(), "HH:mm") }
                Component.onCompleted: update()
                Timer { interval: 5000; running: cc.open; repeat: true; triggeredOnStart: true; onTriggered: ccClock.update() }
            }
        }
    }
}
