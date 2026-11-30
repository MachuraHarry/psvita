import QtQuick
import Phoenix

// Einstellungen im Stil der PS5: zuerst die Liste der Kategorien (Symbol und Name, mittig), ✕ öffnet eine Kategorie mit
// ihren Unterpunkten links und dem Inhalt rechts -- Schalter, Schieber, Wertzeilen (←/→ ändern), Listen (WLAN-Netze,
// Bluetooth-Geräte), Speicherbalken. Fokus wie überall: weiße Fläche, dunkle Schrift. ○ geht eine Ebene zurück,
// □ ist die Zweitfunktion (Gerät entfernen). Tippen geht überall direkt; Schieber lassen sich ziehen.
//
// Die Zeilen einer Seite kommen aus rowsFor(): ihre Struktur hängt nur an Listen (Netze, Geräte, Controller) und am
// Entwicklermodus; Werte (Lautstärke, Helligkeit, an/aus) liest jede Zeile selbst über kleine Funktionen -- so baut ein
// gezogener Schieber nicht die ganze Seite neu.
Item {
    id: page
    anchors.fill: parent
    visible: open || shown.opacity > 0
    focus: open
    z: 20

    property bool open: false
    signal closed()
    signal keySound(int key)   // (Main.qml spielt die Klänge der Navigation)

    // ---- Kategorien und Unterpunkte ----
    readonly property var categories: [
        { id: "network", title: "Netzwerk", glyph: "wifi", subs: [ { id: "status", title: "Verbindungsstatus" }, { id: "wifi", title: "WLAN" } ] },
        { id: "accessories", title: "Zubehör", glyph: "gamepad", subs: [ { id: "pads", title: "Controller" }, { id: "bt", title: "Bluetooth" } ] },
        { id: "sound", title: "Sound", glyph: "speaker", subs: [ { id: "volume", title: "Lautstärke" }, { id: "levels", title: "Musik und Spiele" } ] },
        { id: "screen", title: "Bildschirm", glyph: "sun", subs: [ { id: "display", title: "Bildschirm" } ] },
        { id: "power", title: "Akku und Energie", glyph: "battery", subs: [ { id: "battery", title: "Akku" }, { id: "temps", title: "Temperatur" } ] },
        { id: "storage", title: "Speicher", glyph: "save", subs: [ { id: "space", title: "Speicherplatz" } ] },
        { id: "system", title: "System", glyph: "settings", subs: consoleInfo.devMode
              ? [ { id: "software", title: "Systemsoftware" }, { id: "console", title: "Konsole" }, { id: "dev", title: "Entwickleroptionen" } ]
              : [ { id: "software", title: "Systemsoftware" }, { id: "console", title: "Konsole" } ] }
    ]
    readonly property var rotations: [
        { id: "landscape", label: "Automatisch (quer)" },
        { id: "left", label: "Immer links" },
        { id: "right", label: "Immer rechts" }
    ]

    property int level: 0          // 0 Kategorien, 1 eine Kategorie
    property int cat: 0
    property int sub: 0
    property string zone: "nav"    // Ebene 1: "nav" (Unterpunkte) oder "content"
    property int row: 0
    property bool desktopArmed: false
    readonly property var catNow: categories[cat]
    readonly property var subNow: catNow.subs[Math.min(sub, catNow.subs.length - 1)]
    readonly property var rows: rowsFor(catNow.id, subNow.id)

    // ---- Texteingabe (WLAN-Passwort, Konsolenname) mit der Bildschirmtastatur ----
    property string entry: ""      // "", "wifi", "name"
    property string entryTitle: ""
    property string entryText: ""
    property bool entryHidden: false
    property bool entryShow: false
    property bool shiftOn: false
    property string pendingSsid: ""
    function startEntry(kind, title, text, hidden) {
        entry = kind; entryTitle = title; entryText = text; entryHidden = hidden; entryShow = false; shiftOn = false
        kb.r = 1; kb.c = 0
    }
    function finishEntry() {
        if (entry === "wifi" && entryText.length) wifi.connectNetwork(pendingSsid, entryText)
        else if (entry === "name" && entryText.trim().length) consoleInfo.setConsoleName(entryText)
        entry = ""
    }

    // ---- Entwicklermodus: 7x auf die Systemsoftware (Android-Geste) ----
    property int versionTaps: 0
    Timer { id: tapReset; interval: 2000; onTriggered: page.versionTaps = 0 }
    function versionTap() {
        versionTaps++
        tapReset.restart()
        if (versionTaps < 7) return
        versionTaps = 0
        consoleInfo.setDevMode(!consoleInfo.devMode)
        notifications.send("Entwicklermodus", consoleInfo.devMode ? "Eingeschaltet: Einstellungen > System > Entwickleroptionen."
                                                                  : "Ausgeschaltet.", "Einstellungen")
    }

    onOpenChanged: if (open) {
        level = 0; cat = 0; sub = 0; zone = "nav"; row = 0; entry = ""; desktopArmed = false
        display.refresh(); audio.refresh(); wifi.refresh(); bluetooth.refresh(); consoleInfo.refresh()
        forceActiveFocus()
    }
    onSubChanged: { row = firstRow(); desktopArmed = false; contentFlick.contentY = 0 }
    onCatChanged: { sub = 0; row = firstRow(); contentFlick.contentY = 0 }

    function gb(b) { return b < 0 ? "–" : (b / (1024 * 1024 * 1024)).toFixed(1).replace(".", ",") + " GB" }
    function pct(v) { return Math.round(v * 100) + " %" }
    function ev(x) { return typeof x === "function" ? x() : x }
    function rotIndex() { for (let i = 0; i < rotations.length; i++) if (rotations[i].id === display.rotation) return i; return 0 }
    function cycleRotation(dir) { display.setRotation(rotations[(rotIndex() + dir + rotations.length) % rotations.length].id) }
    function joinNetwork(net) {
        if (!net) return
        if (net.active) return   // (die Zeilen darunter: trennen, vergessen)
        const openNet = !net.security || net.security === "--"
        if (net.saved || openNet) wifi.connectNetwork(net.ssid, "")
        else { pendingSsid = net.ssid; startEntry("wifi", "Passwort für „" + net.ssid + "“", "", true) }
    }
    function useDevice(dev) {
        if (!dev) return
        if (dev.connected) bluetooth.disconnectDevice(dev.address)
        else if (dev.paired) bluetooth.connectDevice(dev.address)
        else bluetooth.pair(dev.address)
    }

    // Zeilen einer Seite. Typen: header, note, info, toggle, slider, value, action, item, bar.
    // Werte als Funktionen (get/value/label), damit die Zeile sie selbst liest (siehe oben).
    function rowsFor(c, s) {
        const r = []
        if (c === "network" && s === "status") {
            r.push({ t: "info", label: "WLAN", value: () => wifi.enabled ? "Ein" : "Aus" })
            r.push({ t: "info", label: "Verbunden mit", value: () => wifi.active || "Nicht verbunden" })
            r.push({ t: "info", label: "IP-Adresse", value: () => systemStatus.ip || "–" })
            r.push({ t: "note", text: "Das Handy wird zum Controller unter der Adresse dieses Geräts, Port 8080 (Zubehör > Controller)." })
        } else if (c === "network" && s === "wifi") {
            r.push({ t: "toggle", label: "WLAN", get: () => wifi.enabled, act: () => wifi.setEnabled(!wifi.enabled) })
            r.push({ t: "action", label: () => wifi.busy ? "Wird gesucht …" : "Netzwerke suchen", act: () => wifi.scan() })
            if (wifi.active) {
                r.push({ t: "header", label: "Verbunden" })
                r.push({ t: "item", glyph: "wifi", label: wifi.active, value: "Verbunden", act: () => {} })
                r.push({ t: "action", label: "Trennen", act: () => wifi.disconnectNetwork() })
                r.push({ t: "action", label: "Dieses Netzwerk vergessen", act: () => wifi.forget(wifi.active) })
            }
            const others = wifi.networks.filter(n => !n.active)
            if (others.length) r.push({ t: "header", label: "Verfügbare Netzwerke" })
            for (const n of others)
                r.push({ t: "item", glyph: "wifi", label: n.ssid, signal: n.signal,
                         value: n.saved ? "Gespeichert" : (!n.security || n.security === "--") ? "Offen" : "Gesichert",
                         act: () => page.joinNetwork(n) })
            if (!others.length && !wifi.active) r.push({ t: "note", text: "Keine Netzwerke gefunden. „Netzwerke suchen“ versucht es noch einmal." })
        } else if (c === "accessories" && s === "pads") {
            if (consoleInfo.pads.length) r.push({ t: "header", label: "Verbundene Controller" })
            for (const p of consoleInfo.pads) r.push({ t: "item", glyph: "gamepad", label: p.name, value: "Verbunden", act: () => {} })
            if (!consoleInfo.pads.length) r.push({ t: "note", text: "Kein Controller verbunden. Bluetooth-Controller koppeln: Zubehör > Bluetooth." })
            r.push({ t: "header", label: "Handy als Controller" })
            r.push({ t: "info", label: "Adresse im Browser", value: () => systemStatus.ip ? "http://" + systemStatus.ip + ":8080" : "Wartet auf WLAN" })
            r.push({ t: "note", text: "Die Seite im Handy-Browser öffnen, das Handy quer halten und „Vollbild“ antippen." })
        } else if (c === "accessories" && s === "bt") {
            r.push({ t: "toggle", label: "Bluetooth", get: () => bluetooth.powered, act: () => bluetooth.setPowered(!bluetooth.powered) })
            r.push({ t: "toggle", label: "Für andere Geräte sichtbar", get: () => bluetooth.discoverable, act: () => bluetooth.setDiscoverable(!bluetooth.discoverable) })
            r.push({ t: "action", label: () => bluetooth.scanning || bluetooth.busy ? "Wird gesucht …" : "Geräte suchen", act: () => bluetooth.scan() })
            if (bluetooth.devices.length) r.push({ t: "header", label: "Geräte" })
            for (const d of bluetooth.devices)
                r.push({ t: "item", glyph: "gamepad", label: d.name, value: d.connected ? "Verbunden" : d.paired ? "Gekoppelt" : "Nicht gekoppelt",
                         act: () => page.useDevice(d), alt: () => bluetooth.removeDevice(d.address), altLabel: "Entfernen" })
            if (!bluetooth.devices.length) r.push({ t: "note", text: "Noch kein Gerät. „Geräte suchen“, dann den Controller in den Kopplungsmodus versetzen und hier auswählen." })
        } else if (c === "sound" && s === "volume") {
            r.push({ t: "slider", label: "Lautstärke", get: () => audio.volume < 0 ? 0 : audio.volume / 100,
                     text: () => audio.volume < 0 ? "–" : audio.volume + " %", set: v => audio.setVolume(Math.round(v * 100)), step: 0.04 })
            r.push({ t: "toggle", label: "Stummschalten", get: () => audio.muted, act: () => audio.setMuted(!audio.muted) })
            r.push({ t: "note", text: "Die Lautstärketasten am Gerät ändern denselben Wert, auch im Spiel." })
        } else if (c === "sound" && s === "levels") {
            r.push({ t: "slider", label: "Musik im Menü", get: () => audio.musicVolume, text: () => page.pct(audio.musicVolume), set: v => audio.setMusicVolume(v), step: 0.05 })
            r.push({ t: "slider", label: "Spiele", get: () => audio.gameVolume, text: () => page.pct(audio.gameVolume), set: v => audio.setGameVolume(v), step: 0.05 })
            r.push({ t: "note", text: "Die Lautstärke der Spiele gilt ab dem nächsten Spielstart." })
        } else if (c === "screen" && s === "display") {
            r.push({ t: "slider", label: "Helligkeit", get: () => display.maxBrightness > 0 ? display.brightness / display.maxBrightness : 0,
                     text: () => display.maxBrightness > 0 ? Math.round(display.brightness * 100 / display.maxBrightness) + " %" : "–",
                     set: v => display.setBrightness(Math.max(1, Math.round(v * Math.max(1, display.maxBrightness)))), step: 0.04 })
            r.push({ t: "value", label: "Ausrichtung", value: () => page.rotations[page.rotIndex()].label, adjust: d => page.cycleRotation(d), act: () => page.cycleRotation(1) })
            r.push({ t: "action", label: "Bildschirm ausschalten", sub: "Eine beliebige Taste oder die Power-Taste schaltet ihn wieder ein.", act: () => display.screenOff() })
        } else if (c === "power" && s === "battery") {
            r.push({ t: "bar", label: "Akku", used: () => Math.max(0, systemStatus.battery) / 100,
                     value: () => (systemStatus.battery < 0 ? "–" : systemStatus.battery + " %") + (systemStatus.charging ? "  ·  wird geladen" : ""),
                     warn: () => systemStatus.battery >= 0 && systemStatus.battery <= 15 && !systemStatus.charging })
            r.push({ t: "info", label: "Akku-Temperatur", value: () => consoleInfo.batteryTemp < 0 ? "–" : consoleInfo.batteryTemp + " °C" })
            r.push({ t: "note", text: "Die Power-Taste schaltet den Bildschirm aus und wieder an. Ausschalten und Neustart: Kontrollzentrum > Strom." })
        } else if (c === "power" && s === "temps") {
            r.push({ t: "info", label: "Prozessor", value: () => consoleInfo.cpuTemp < 0 ? "–" : consoleInfo.cpuTemp + " °C" })
            r.push({ t: "info", label: "Grafik", value: () => consoleInfo.gpuTemp < 0 ? "–" : consoleInfo.gpuTemp + " °C" })
            r.push({ t: "info", label: "Akku", value: () => consoleInfo.batteryTemp < 0 ? "–" : consoleInfo.batteryTemp + " °C" })
        } else if (c === "storage" && s === "space") {
            r.push({ t: "bar", label: "Spiele und Apps", used: () => consoleInfo.dataTotal > 0 ? 1 - consoleInfo.dataFree / consoleInfo.dataTotal : 0,
                     value: () => page.gb(consoleInfo.dataFree) + " frei von " + page.gb(consoleInfo.dataTotal), warn: () => false })
            r.push({ t: "bar", label: "Systemsoftware", used: () => consoleInfo.rootTotal > 0 ? 1 - consoleInfo.rootFree / consoleInfo.rootTotal : 0,
                     value: () => page.gb(consoleInfo.rootFree) + " frei von " + page.gb(consoleInfo.rootTotal), warn: () => consoleInfo.rootLow })
            if (consoleInfo.rootLow) r.push({ t: "note", warn: true, text: "Für die Systemsoftware ist nur noch wenig Platz frei. Spiele liegen im eigenen Speicher und sind nicht betroffen." })
        } else if (c === "system" && s === "software") {
            r.push({ t: "info", label: "Systemsoftware", value: () => consoleInfo.systemVersion, act: () => page.versionTap(), sub: () => consoleInfo.devMode ? "Entwicklermodus ist an" : "" })
            r.push({ t: "note", text: "Neue Systemsoftware und Spiele-Updates kommen über den Store." })
        } else if (c === "system" && s === "console") {
            r.push({ t: "value", label: "Konsolenname", value: () => consoleInfo.consoleName, act: () => page.startEntry("name", "Konsolenname", consoleInfo.consoleName, false) })
            r.push({ t: "info", label: "Controller", value: () => consoleInfo.pads.length ? consoleInfo.pads.length + " verbunden" : "Keiner verbunden" })
        } else if (c === "system" && s === "dev") {
            r.push({ t: "toggle", label: "Leistungsanzeige", sub: "Bildrate, CPU, GPU, Takte, Speicher und Shader -- im Dashboard und im Spiel",
                     get: () => consoleInfo.perfOverlay, act: () => consoleInfo.setPerfOverlay(!consoleInfo.perfOverlay) })
            r.push({ t: "header", label: "Gerät" })
            r.push({ t: "info", label: "Hostname", value: () => consoleInfo.hostname })
            r.push({ t: "info", label: "Betriebssystem", value: () => consoleInfo.os })
            r.push({ t: "info", label: "Kernel", value: () => consoleInfo.kernel })
            r.push({ t: "header", label: "Desktop" })
            r.push({ t: "action", label: () => page.desktopArmed ? "Noch einmal: zum Desktop wechseln" : "Zum Desktop wechseln",
                     sub: "Der Anmeldebildschirm erscheint, dort lässt sich XFCE wählen. Zurück: abmelden oder neu starten.",
                     act: () => { if (!page.desktopArmed) page.desktopArmed = true; else consoleInfo.toDesktop() } })
            r.push({ t: "toggle", label: "Entwicklermodus", get: () => consoleInfo.devMode, act: () => { consoleInfo.setDevMode(false); page.sub = 0 } })
        }
        return r
    }
    function focusable(i) { return i >= 0 && i < rows.length && rows[i].t !== "header" && rows[i].t !== "note" && (rows[i].t !== "info" || !!rows[i].act) }
    function firstRow() { const rr = rowsFor(catNow.id, subNow.id); for (let i = 0; i < rr.length; i++) { const t = rr[i].t; if (t !== "header" && t !== "note" && (t !== "info" || rr[i].act)) return i } return 0 }
    function hasFocusable() { for (let i = 0; i < rows.length; i++) if (focusable(i)) return true; return false }
    function moveRow(d) {
        let i = row
        do { i += d } while (i >= 0 && i < rows.length && !focusable(i))
        if (i >= 0 && i < rows.length) { row = i; keepVisible(); return true }
        return false
    }
    function keepVisible() {
        const it = rowRepeater.itemAt(row)
        if (!it) return
        if (it.y < contentFlick.contentY) contentFlick.contentY = Math.max(0, it.y - 20)
        else if (it.y + it.height > contentFlick.contentY + contentFlick.height) contentFlick.contentY = it.y + it.height - contentFlick.height + 20
    }
    Connections { target: wifi; function onChanged() { if (!page.focusable(page.row)) page.row = page.firstRow() } }
    Connections { target: bluetooth; function onChanged() { if (!page.focusable(page.row)) page.row = page.firstRow() } }

    // ---- Tasten (Gamepad über gamepad_input: Pfeile, ✕ = Enter, ○ = Escape, □ = Leertaste, △ = Menü) ----
    function key(k) {
        if (display.brightness === 0 && display.maxBrightness > 0) { display.screenWake(); return true }
        if (entry) {
            if (k === Qt.Key_Escape || k === Qt.Key_Back) { entry = ""; return true }
            if (k === Qt.Key_Menu) { shiftOn = !shiftOn; return true }          // △: groß/klein
            return kb.key(k)
        }
        if (k === Qt.Key_Home) { closed(); return true }
        if (level === 0) {
            if (k === Qt.Key_Up) { cat = Math.max(0, cat - 1); catList.keep(); return true }
            if (k === Qt.Key_Down) { cat = Math.min(categories.length - 1, cat + 1); catList.keep(); return true }
            if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Right) { level = 1; zone = "nav"; sub = 0; return true }
            if (k === Qt.Key_Escape || k === Qt.Key_Back) { closed(); return true }
            return true
        }
        if (zone === "nav") {
            if (k === Qt.Key_Up) { sub = Math.max(0, sub - 1); return true }
            if (k === Qt.Key_Down) { sub = Math.min(catNow.subs.length - 1, sub + 1); return true }
            if ((k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Right) && hasFocusable()) { zone = "content"; row = firstRow(); keepVisible(); return true }
            if (k === Qt.Key_Escape || k === Qt.Key_Back || k === Qt.Key_Left) { level = 0; return true }
            return true
        }
        const it = rows[row] || {}
        if (k === Qt.Key_Up) { moveRow(-1); return true }
        if (k === Qt.Key_Down) { moveRow(1); return true }
        if (k === Qt.Key_Left || k === Qt.Key_Right) {
            const d = k === Qt.Key_Left ? -1 : 1
            if (it.t === "slider") { it.set(Math.max(0, Math.min(1, it.get() + d * it.step))); return true }
            if (it.t === "value" && it.adjust) { it.adjust(d); return true }
            if (d < 0) zone = "nav"
            return true
        }
        if (k === Qt.Key_Return || k === Qt.Key_Enter) { if (it.act) it.act(); else if (it.t === "slider") it.set(it.get() > 0 ? 0 : 0.5); return true }
        if (k === Qt.Key_Space) { if (it.alt) it.alt(); return true }
        if (k === Qt.Key_Escape || k === Qt.Key_Back) { zone = "nav"; desktopArmed = false; return true }
        return true
    }
    Keys.onPressed: (e) => {
        if (!open) return
        if (entry && e.text.length === 1 && e.key !== Qt.Key_Return && e.key !== Qt.Key_Enter && e.key !== Qt.Key_Escape && e.key !== Qt.Key_Space && e.text.charCodeAt(0) >= 32) {
            entryText += e.text; e.accepted = true; return   // (eine echte Tastatur tippt direkt)
        }
        if (entry && e.key === Qt.Key_Backspace) { entryText = entryText.slice(0, -1); e.accepted = true; return }
        e.accepted = key(e.key)
        if (e.accepted) keySound(e.key)
    }

    // ================= Darstellung =================
    Item {
        id: shown
        anchors.fill: parent
        opacity: page.open ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.normal; easing.type: Theme.ease } }
        MouseArea { anchors.fill: parent; enabled: page.open }   // (nichts darunter anfassen)

        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0.0; color: Theme.bgTop }
                GradientStop { position: 0.55; color: Theme.bgBottom }
            }
        }

        // ---- Ebene 0: Kategorien ----
        Item {
            id: levelCats
            anchors.fill: parent
            opacity: page.level === 0 ? 1 : 0
            visible: opacity > 0
            transform: Translate { x: page.level === 0 ? 0 : -80; Behavior on x { NumberAnimation { duration: Theme.app; easing.type: Theme.easeStrong } } }
            Behavior on opacity { NumberAnimation { duration: Theme.normal; easing.type: Theme.ease } }

            Row {
                x: Theme.margin; y: 70
                spacing: 18
                Glyph { name: "settings"; size: 44; anchors.verticalCenter: parent.verticalCenter }
                Text { text: "Einstellungen"; color: Theme.text; font { family: Theme.font; pixelSize: 46; weight: Font.Light } }
            }
            Flickable {
                id: catList
                anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 190; bottom: parent.bottom; bottomMargin: 60 }
                width: 1000
                contentHeight: catCol.implicitHeight
                clip: true
                function keep() {
                    const y = page.cat * 104
                    if (y < contentY) contentY = y
                    else if (y + 96 > contentY + height) contentY = y + 96 - height
                }
                Column {
                    id: catCol
                    width: parent.width
                    spacing: 8
                    Repeater {
                        model: page.categories
                        delegate: Rectangle {
                            required property int index
                            required property var modelData
                            readonly property bool lit: page.level === 0 && page.cat === index
                            width: catCol.width; height: 96; radius: 18
                            color: lit ? "white" : catTap.pressed ? Theme.panelHi : "transparent"
                            Glyph {
                                x: 34; anchors.verticalCenter: parent.verticalCenter
                                name: modelData.glyph; size: 40
                                color: parent.lit ? Theme.textOnLight : Theme.text
                            }
                            Text {
                                x: 104; anchors.verticalCenter: parent.verticalCenter
                                text: modelData.title
                                color: parent.lit ? Theme.textOnLight : Theme.text
                                font { family: Theme.font; pixelSize: 32; weight: parent.lit ? Font.Medium : Font.Normal }
                            }
                            TapHandler { id: catTap; onTapped: { page.cat = index; page.level = 1; page.zone = "nav"; page.sub = 0; page.forceActiveFocus() } }
                        }
                    }
                }
            }
        }

        // ---- Ebene 1: eine Kategorie ----
        Item {
            id: levelCat
            anchors.fill: parent
            opacity: page.level === 1 ? 1 : 0
            visible: opacity > 0
            transform: Translate { x: page.level === 1 ? 0 : 80; Behavior on x { NumberAnimation { duration: Theme.app; easing.type: Theme.easeStrong } } }
            Behavior on opacity { NumberAnimation { duration: Theme.normal; easing.type: Theme.ease } }

            Row {   // Kopf: Symbol und Name der Kategorie
                x: Theme.margin; y: 70
                spacing: 18
                Glyph { name: page.catNow.glyph; size: 44; anchors.verticalCenter: parent.verticalCenter }
                Text { text: page.catNow.title; color: Theme.text; font { family: Theme.font; pixelSize: 46; weight: Font.Light } }
            }
            Text {   // Meldungen der Systemdienste (verbunden, Fehler)
                x: Theme.margin + 560; y: 92
                width: parent.width - x - Theme.margin
                elide: Text.ElideRight
                font { family: Theme.font; pixelSize: 24 }
                readonly property string err: page.catNow.id === "network" ? wifi.error : page.catNow.id === "accessories" ? bluetooth.error
                                            : page.catNow.id === "sound" ? audio.error : page.catNow.id === "screen" ? display.error : ""
                readonly property string msg: page.catNow.id === "network" ? wifi.message : page.catNow.id === "accessories" ? bluetooth.message : ""
                text: err || msg
                color: err ? Theme.danger : Theme.accentSoft
            }

            // links: Unterpunkte
            Column {
                x: Theme.margin; y: 190
                width: 500
                spacing: 6
                Repeater {
                    model: page.catNow.subs
                    delegate: Rectangle {
                        required property int index
                        required property var modelData
                        readonly property bool sel: page.sub === index
                        readonly property bool lit: sel && page.zone === "nav"
                        width: 500; height: 78; radius: 16
                        color: lit ? "white" : sel ? Theme.panelHi : subTap.pressed ? Theme.panel : "transparent"
                        Text {
                            x: 30; anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 60; elide: Text.ElideRight
                            text: modelData.title
                            color: parent.lit ? Theme.textOnLight : parent.sel ? Theme.text : Theme.textMuted
                            font { family: Theme.font; pixelSize: 28; weight: parent.sel ? Font.Medium : Font.Normal }
                        }
                        TapHandler { id: subTap; onTapped: { page.sub = index; page.zone = "nav"; page.forceActiveFocus() } }
                    }
                }
            }
            Rectangle { x: Theme.margin + 530; y: 190; width: 1; height: parent.height - 250; color: Theme.panelLine }

            // rechts: Inhalt
            Flickable {
                id: contentFlick
                x: Theme.margin + 560; y: 180
                width: parent.width - x - Theme.margin
                height: parent.height - y - 40
                contentHeight: rowCol.implicitHeight + 40
                clip: true
                Behavior on contentY { NumberAnimation { duration: Theme.fast; easing.type: Theme.ease } }
                Column {
                    id: rowCol
                    width: parent.width
                    spacing: 6
                    topPadding: 10
                    Repeater {
                        id: rowRepeater
                        model: page.rows
                        delegate: SettingRow {
                            required property int index
                            required property var modelData
                            width: rowCol.width
                            spec: modelData
                            lit: page.level === 1 && page.zone === "content" && page.row === index
                            onActivated: { page.zone = "content"; page.row = index; if (modelData.act) modelData.act(); page.forceActiveFocus() }
                            onSlid: (v) => { page.zone = "content"; page.row = index; modelData.set(v) }
                        }
                    }
                }
            }
        }

        // Zurück/Schließen für Touch (oben rechts)
        Rectangle {
            anchors { right: parent.right; top: parent.top; rightMargin: Theme.margin; topMargin: 62 }
            width: 64; height: 64; radius: 32
            color: backTap.pressed ? Theme.panelHi : Theme.panel
            Glyph { anchors.centerIn: parent; name: "close"; size: 28 }
            TapHandler { id: backTap; onTapped: { if (page.level === 1) page.level = 0; else page.closed() } }
        }

        // ---- Texteingabe mit der Bildschirmtastatur ----
        Rectangle {
            anchors.fill: parent
            visible: page.entry !== ""
            color: Theme.scrim
            MouseArea { anchors.fill: parent }
            Rectangle {
                anchors.centerIn: parent
                width: entryCol.implicitWidth + 96; height: entryCol.implicitHeight + 88; radius: 28
                color: Theme.menuSolid; border.width: 1; border.color: Theme.panelLine
                Column {
                    id: entryCol
                    anchors.centerIn: parent
                    spacing: 22
                    Text { text: page.entryTitle; color: Theme.text; font { family: Theme.font; pixelSize: 36; weight: Font.Medium } }
                    Rectangle {
                        width: kb.width; height: 76; radius: 14
                        color: Qt.rgba(1, 1, 1, 0.06); border.width: 2; border.color: Theme.accent
                        Text {
                            anchors { left: parent.left; leftMargin: 24; right: showBtn.left; rightMargin: 16; verticalCenter: parent.verticalCenter }
                            elide: Text.ElideLeft
                            text: page.entryText.length ? (page.entryHidden && !page.entryShow ? "•".repeat(page.entryText.length) : page.entryText)
                                                        : (page.entry === "wifi" ? "Passwort" : "Name")
                            color: page.entryText.length ? Theme.text : Theme.textDim
                            font { family: Theme.font; pixelSize: 30 }
                        }
                        Rectangle {
                            id: showBtn
                            visible: page.entryHidden
                            anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                            width: 150; height: 52; radius: 12
                            color: showTap.pressed ? Theme.panelHi : Theme.panel
                            Text { anchors.centerIn: parent; text: page.entryShow ? "Verbergen" : "Zeigen"; color: Theme.text; font { family: Theme.font; pixelSize: 22 } }
                            TapHandler { id: showTap; onTapped: page.entryShow = !page.entryShow }
                        }
                    }
                    OnScreenKeyboard {
                        id: kb
                        actions: true
                        lit: page.entry !== ""
                        shift: page.shiftOn
                        onTyped: (ch) => page.entryText += page.shiftOn ? ch.toUpperCase() : ch
                        onErase: page.entryText = page.entryText.slice(0, -1)
                        onShiftToggled: page.shiftOn = !page.shiftOn
                        onDone: page.finishEntry()
                    }
                    Text {
                        text: "✕ Taste   □ Löschen   △ Groß/klein   ○ Abbrechen   „Fertig“ übernimmt"
                        color: Theme.textDim
                        font { family: Theme.font; pixelSize: 20 }
                    }
                }
            }
        }
    }

    // ================= eine Zeile des Inhalts =================
    component SettingRow: Item {
        id: sr
        property var spec: ({})
        property bool lit: false
        signal activated()
        signal slid(real v)
        readonly property string type: spec.t || "info"
        readonly property string label: page.ev(spec.label) || ""
        readonly property string subText: page.ev(spec.sub) || ""
        readonly property color ink: lit ? Theme.textOnLight : Theme.text
        readonly property color inkMuted: lit ? Qt.rgba(0.06, 0.07, 0.09, 0.62) : Theme.textMuted
        height: type === "header" ? 64 : type === "note" ? noteText.implicitHeight + 16 : type === "bar" ? 122 : subText ? 112 : 92

        Rectangle {   // Fläche: weiß mit Fokus, sonst nur beim Drücken
            anchors.fill: parent
            visible: sr.type !== "header" && sr.type !== "note"
            radius: 18
            color: sr.lit ? "white" : rowTap.pressed && sr.spec.act ? Theme.panelHi : "transparent"   // (ohne Blende: Schrift und Fläche wechseln zugleich)
        }
        Rectangle {   // feine Trennlinie wie in den PS5-Listen (nicht unter der gewählten Zeile)
            visible: sr.type !== "header" && sr.type !== "note" && !sr.lit
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 28; rightMargin: 28 }
            height: 1; color: Qt.rgba(1, 1, 1, 0.06)
        }

        // Kopfzeile eines Abschnitts
        Text {
            visible: sr.type === "header"
            x: 28; anchors.bottom: parent.bottom; anchors.bottomMargin: 10
            text: sr.label
            color: Theme.textMuted
            font { family: Theme.font; pixelSize: 24; weight: Font.Medium }
        }
        // Hinweistext
        Text {
            id: noteText
            visible: sr.type === "note"
            x: 28; y: 8; width: parent.width - 56
            wrapMode: Text.WordWrap
            text: sr.spec.text || ""
            color: sr.spec.warn ? Theme.warn : Theme.textDim
            font { family: Theme.font; pixelSize: 22 }
        }

        // links: Symbol (Listen), Name, Untertitel
        Glyph {
            id: rowGlyph
            visible: sr.type === "item" && !!sr.spec.glyph
            x: 28; anchors.verticalCenter: parent.verticalCenter
            name: sr.spec.glyph || "info"; size: 34; color: sr.ink
        }
        Column {
            visible: sr.type !== "header" && sr.type !== "note"
            x: rowGlyph.visible ? 84 : 28
            y: sr.type === "bar" ? 18 : (sr.height - implicitHeight) / 2
            width: sr.type === "slider" ? parent.width * 0.38 : parent.width - x - 440
            spacing: 4
            Text {
                width: parent.width; elide: Text.ElideRight
                text: sr.label
                color: sr.ink
                font { family: Theme.font; pixelSize: 29; weight: sr.lit ? Font.Medium : Font.Normal }
            }
            Text {
                visible: sr.subText.length > 0 && sr.type !== "bar"
                width: sr.width - parent.x - (sr.type === "toggle" ? 150 : 60); elide: Text.ElideRight
                text: sr.subText
                color: sr.inkMuted
                font { family: Theme.font; pixelSize: 21 }
            }
        }

        // rechts: Wert / Schalter / Pfeile / Signal
        Row {
            visible: sr.type === "info" || sr.type === "value" || sr.type === "item" || sr.type === "action"
            anchors { right: parent.right; rightMargin: 32; verticalCenter: parent.verticalCenter }
            spacing: 16
            Text {   // (Wertzeile: ‹ wenn fokussiert)
                visible: sr.type === "value" && sr.lit && !!sr.spec.adjust
                text: "‹"; color: sr.ink; font { family: Theme.font; pixelSize: 34 }
                anchors.verticalCenter: parent.verticalCenter
            }
            Row {   // WLAN-Signal: vier Balken
                visible: sr.type === "item" && sr.spec.signal !== undefined
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4
                Repeater {
                    model: 4
                    delegate: Rectangle {
                        required property int index
                        width: 7; height: 8 + index * 6; radius: 2
                        anchors.bottom: parent.bottom
                        color: (sr.spec.signal || 0) > index * 25 ? sr.ink : Qt.rgba(sr.ink.r, sr.ink.g, sr.ink.b, 0.25)
                    }
                }
            }
            Text {
                visible: text.length > 0
                text: sr.type === "action" ? "" : (page.ev(sr.spec.value) || "")
                color: sr.type === "value" ? sr.ink : sr.inkMuted
                font { family: Theme.font; pixelSize: 27 }
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                visible: sr.type === "value" && sr.lit && !!sr.spec.adjust
                text: "›"; color: sr.ink; font { family: Theme.font; pixelSize: 34 }
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {   // Zweitfunktion (□)
                visible: sr.lit && !!sr.spec.alt
                text: "□ " + (sr.spec.altLabel || "")
                color: sr.inkMuted
                font { family: Theme.font; pixelSize: 22 }
                anchors.verticalCenter: parent.verticalCenter
            }
        }

        // Schalter (PS5: Pille, an = Akzentfarbe)
        Rectangle {
            id: sw
            visible: sr.type === "toggle"
            readonly property bool on: sr.type === "toggle" && !!sr.spec.get && sr.spec.get()
            anchors { right: parent.right; rightMargin: 32; verticalCenter: parent.verticalCenter }
            width: 84; height: 44; radius: 22
            color: on ? Theme.accent : sr.lit ? "#c9c9cc" : Qt.rgba(1, 1, 1, 0.22)
            Behavior on color { ColorAnimation { duration: Theme.fast } }
            Rectangle {
                width: 36; height: 36; radius: 18; color: "white"
                anchors.verticalCenter: parent.verticalCenter
                x: sw.on ? parent.width - width - 4 : 4
                Behavior on x { NumberAnimation { duration: Theme.fast; easing.type: Theme.ease } }
            }
        }

        // Schieber (Lautstärke, Helligkeit): rechts neben dem Namen, Wert dahinter
        Item {
            id: slider
            visible: sr.type === "slider"
            readonly property real v: sr.type === "slider" && sr.spec.get ? Math.max(0, Math.min(1, sr.spec.get())) : 0
            anchors { right: valText.left; rightMargin: 28; verticalCenter: parent.verticalCenter }
            width: Math.min(560, parent.width * 0.42); height: 56
            Rectangle {
                id: track
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width; height: 8; radius: 4
                color: sr.lit ? Qt.rgba(0, 0, 0, 0.14) : Qt.rgba(1, 1, 1, 0.18)
                Rectangle { width: Math.max(height, slider.v * parent.width); height: parent.height; radius: 4; color: sr.lit ? Theme.textOnLight : "white" }
            }
            Rectangle {
                width: 30; height: 30; radius: 15
                color: sr.lit ? Theme.textOnLight : "white"
                anchors.verticalCenter: parent.verticalCenter
                x: slider.v * (parent.width - width)
            }
            MouseArea {
                anchors.fill: parent
                anchors.margins: -12
                preventStealing: true
                function at(mx) { return Math.max(0, Math.min(1, (mx - 12) / Math.max(1, slider.width))) }
                onPressed: (m) => sr.slid(at(m.x))
                onPositionChanged: (m) => { if (pressed) sr.slid(at(m.x)) }
            }
        }
        Text {
            id: valText
            visible: sr.type === "slider"
            anchors { right: parent.right; rightMargin: 32; verticalCenter: parent.verticalCenter }
            width: 96; horizontalAlignment: Text.AlignRight
            text: sr.type === "slider" && sr.spec.text ? sr.spec.text() : ""
            color: sr.ink
            font { family: Theme.font; pixelSize: 27 }
        }

        // Balken (Speicher, Akku)
        Item {
            visible: sr.type === "bar"
            anchors { left: parent.left; right: parent.right; leftMargin: 28; rightMargin: 32; bottom: parent.bottom; bottomMargin: 22 }
            height: 34
            readonly property real u: sr.type === "bar" && sr.spec.used ? Math.max(0, Math.min(1, sr.spec.used())) : 0
            readonly property bool warn: sr.type === "bar" && sr.spec.warn ? sr.spec.warn() : false
            Rectangle {
                anchors { left: parent.left; right: barValue.left; rightMargin: 28; verticalCenter: parent.verticalCenter }
                height: 12; radius: 6
                color: sr.lit ? Qt.rgba(0, 0, 0, 0.12) : Qt.rgba(1, 1, 1, 0.14)
                Rectangle { width: Math.max(parent.height, parent.parent.u * parent.width); height: parent.height; radius: 6; color: parent.parent.warn ? Theme.danger : Theme.accent }
            }
            Text {
                id: barValue
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                text: sr.type === "bar" ? page.ev(sr.spec.value) : ""
                color: sr.inkMuted
                font { family: Theme.font; pixelSize: 24 }
            }
        }

        TapHandler {
            id: rowTap
            enabled: sr.type !== "header" && sr.type !== "note" && sr.type !== "slider"
            onTapped: sr.activated()
        }
    }
}
