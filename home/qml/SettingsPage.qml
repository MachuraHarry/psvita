import QtQuick
import Phoenix

// Einstellungen wie auf der PS5.
//   Startseite: großer Titel oben links, darunter die Kategorien als lange Liste (Symbol und Name), linksbündig in der
//   Bildmitte über dem Lichtverlauf des Startbildschirms. Fokus: weiße Fläche mit leichtem Schein, dunkle Schrift.
//   Kategorie: Titel oben links, Unterpunkte links, rechts die Einträge -- Name groß, Erklärung klein darunter, rechts der
//   Wert mit ›, ein Schalter oder ein Schieber. Auswahlwerte öffnen eine Liste mit Häkchen (✕ wählt, ○ schließt).
//   ○ geht eine Ebene zurück, □ ist die Zweitfunktion (Gerät entfernen). Touch: Tippen überall, Schieber ziehen.
//
// Die Einträge einer Seite kommen aus rowsFor(). Ihre Struktur hängt nur an Listen (Netze, Geräte, Controller) und am
// Entwicklermodus; Werte liest jeder Eintrag selbst über kleine Funktionen -- ein gezogener Schieber baut nichts neu.
Item {
    id: page
    anchors.fill: parent
    visible: open || shown.opacity > 0
    focus: open
    z: 20

    property bool open: false
    signal closed()
    signal keySound(int key)   // (Main.qml spielt die Klänge der Navigation)

    // ---- Kategorien (Reihenfolge und Namen wie bei der PS5) ----
    readonly property var categories: [
        { id: "games", title: "Spiele", glyph: "play",
          subs: [ { id: "gfx", title: "Grafik" }, { id: "perf", title: "Leistung" }, { id: "controls", title: "Steuerung" },
                  { id: "misc", title: "Ton, Sprache, Speichern" } ] },
        { id: "network", title: "Netzwerk", glyph: "wifi",
          subs: [ { id: "status", title: "Verbindungsstatus" }, { id: "wifi", title: "Einstellungen" } ] },
        { id: "system", title: "System", glyph: "settings",
          subs: [ { id: "software", title: "Systemsoftware" }, { id: "console", title: "Konsoleninformationen" },
                  { id: "language", title: "Sprache" }, { id: "datetime", title: "Datum und Uhrzeit" } ]
                .concat(consoleInfo.devMode ? [ { id: "dev", title: "Entwickleroptionen" } ] : []) },
        { id: "storage", title: "Speicher", glyph: "save", subs: [ { id: "space", title: "Konsolenspeicher" } ] },
        { id: "sound", title: "Sound", glyph: "speaker", subs: [ { id: "volume", title: "Audioausgabe" }, { id: "levels", title: "Musik und Spiele" } ] },
        { id: "screen", title: "Bildschirm und Video", glyph: "sun", subs: [ { id: "display", title: "Bildschirm" }, { id: "dashboard", title: "Startbildschirm" } ] },
        { id: "accessories", title: "Zubehör", glyph: "gamepad", subs: [ { id: "pads", title: "Controller" }, { id: "bt", title: "Bluetooth-Zubehör" } ] },
        { id: "power", title: "Akku und Energiesparen", glyph: "battery", subs: [ { id: "battery", title: "Akku" }, { id: "temps", title: "Temperatur" } ] }
    ]
    readonly property var rotations: [
        { id: "landscape", label: "Automatisch (quer)" }, { id: "left", label: "Immer links" }, { id: "right", label: "Immer rechts" }
    ]
    readonly property var languages: [
        { id: "auto", label: "Automatisch (Englisch)" }, { id: "german", label: "Deutsch" }, { id: "english_us", label: "Englisch (USA)" },
        { id: "english_gb", label: "Englisch (Großbritannien)" }, { id: "french", label: "Französisch" }, { id: "spanish", label: "Spanisch" },
        { id: "italian", label: "Italienisch" }, { id: "dutch", label: "Niederländisch" }, { id: "portuguese_pt", label: "Portugiesisch" },
        { id: "russian", label: "Russisch" }, { id: "japanese", label: "Japanisch" }
    ]
    readonly property var aspects: [
        { id: "fit", label: "Original (mit Rändern)" }, { id: "fill", label: "Bildschirm füllen" }, { id: "stretch", label: "Strecken" }
    ]
    readonly property var shoulders: [
        { id: "bumpers", label: "Schultertasten (L1/R1)" }, { id: "triggers", label: "Trigger (L2/R2)" }
    ]

    // ---- Spiele: Wertelisten (Schlüssel der settings.ini, die die Runtime jedes Spiels beim Start liest) ----
    readonly property var scales: [ { id: "1", label: "Original (960 × 544)" }, { id: "2", label: "Doppelt (1920 × 1088)" } ]
    readonly property var anisos: [ { id: "1", label: "Aus" }, { id: "2", label: "2×" }, { id: "4", label: "4×" }, { id: "8", label: "8×" }, { id: "16", label: "16×" } ]
    readonly property var shadows: [ { id: "0", label: "Wie im Spiel" }, { id: "1", label: "Weich" }, { id: "2", label: "Sehr weich" } ]
    readonly property var osds: [ { id: "0", label: "Aus" }, { id: "1", label: "Bildrate" }, { id: "2", label: "Ausführlich" } ]
    readonly property var budgets: [ { id: "256", label: "256 MB (sparsam)" }, { id: "384", label: "384 MB" }, { id: "512", label: "512 MB" }, { id: "1024", label: "1024 MB (viel)" } ]
    readonly property var deadzones: [ { id: "0", label: "Aus" }, { id: "0.1", label: "Klein" }, { id: "0.2", label: "Mittel" }, { id: "0.3", label: "Groß" } ]
    readonly property var cursorSpeeds: [ { id: "0.5", label: "Langsam" }, { id: "1", label: "Normal" }, { id: "1.5", label: "Schnell" }, { id: "2", label: "Sehr schnell" } ]
    readonly property var saveDialogs: [ { id: "ask", label: "Nachfragen" }, { id: "auto", label: "Automatisch bestätigen" } ]
    readonly property var idleRates: [ { id: "60", label: "Immer flüssig (60 Bilder)" }, { id: "30", label: "30 Bilder" }, { id: "20", label: "Sparsam (20 Bilder)" }, { id: "15", label: "Sehr sparsam (15 Bilder)" } ]

    property int level: 0          // 0 Kategorien, 1 eine Kategorie
    property int cat: 0
    property int sub: 0
    property string zone: "nav"    // Ebene 1: "nav" (Unterpunkte) oder "content"
    property int row: 0
    property bool desktopArmed: false
    readonly property var catNow: categories[cat]
    readonly property var subNow: catNow.subs[Math.min(sub, catNow.subs.length - 1)]
    readonly property var rows: rowsFor(catNow.id, subNow.id)

    // Uhr für "Datum und Uhrzeit"
    property date now: new Date()
    Timer { interval: 1000; running: page.open && page.catNow.id === "system"; repeat: true; onTriggered: page.now = new Date() }

    // ---- Auswahlliste (PS5: ein Wert öffnet die Liste seiner Möglichkeiten, das Häkchen zeigt den aktuellen) ----
    property var choice: null      // { title, options: [{id,label}], current: () => id, pick: (id) => {} }
    property int choiceIdx: 0
    function openChoice(spec) {
        choice = spec
        const cur = spec.current()
        choiceIdx = Math.max(0, spec.options.findIndex(o => o.id === cur))
    }
    function labelOf(list, id) { const o = list.find(x => x.id === id); return o ? o.label : list[0].label }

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
        notifications.send("Entwicklermodus", consoleInfo.devMode ? "Eingeschaltet: System > Entwickleroptionen." : "Ausgeschaltet.", "Einstellungen")
    }

    onOpenChanged: if (open) {
        level = 0; cat = 0; sub = 0; zone = "nav"; row = 0; entry = ""; choice = null; desktopArmed = false
        display.refresh(); audio.refresh(); wifi.refresh(); bluetooth.refresh(); consoleInfo.refresh()
        forceActiveFocus()
    }
    onSubChanged: { row = firstRow(); desktopArmed = false; contentFlick.contentY = 0 }
    onCatChanged: { sub = 0; row = firstRow(); contentFlick.contentY = 0 }

    function gb(b) { return b < 0 ? "–" : (b / (1024 * 1024 * 1024)).toFixed(1).replace(".", ",") + " GB" }
    function pct(v) { return Math.round(v * 100) + " %" }
    function ev(x) { return typeof x === "function" ? x() : x }
    function rotIndex() { for (let i = 0; i < rotations.length; i++) if (rotations[i].id === display.rotation) return i; return 0 }
    function joinNetwork(net) {
        if (!net || net.active) return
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
    // eine Auswahl über eine Spiel-Einstellung (settings.ini)
    function gameChoice(label, sub, key, list, fallback) {
        return { t: "choice", label: label, sub: sub, options: list,
                 current: () => { consoleInfo.settingsRevision; return consoleInfo.gameSetting(key, fallback) },
                 pick: id => consoleInfo.setGameSetting(key, id),
                 value: () => { consoleInfo.settingsRevision; return page.labelOf(list, consoleInfo.gameSetting(key, fallback)) } }
    }

    // ein Schalter über eine Spiel-Einstellung (settings.ini: 0 | 1)
    function gameToggle(label, sub, key, fallback) {
        const on = () => { consoleInfo.settingsRevision; return consoleInfo.gameSetting(key, fallback) !== "0" }
        return { t: "toggle", label: label, sub: sub, get: on, act: () => consoleInfo.setGameSetting(key, on() ? "0" : "1") }
    }
    readonly property string nextStart: "Gilt ab dem nächsten Spielstart."

    // Einträge einer Seite. Typen: header, note, info, toggle, slider, choice, action, item, bar.
    function rowsFor(c, s) {
        const r = []
        if (c === "games" && s === "gfx") {
            r.push({ t: "note", text: "Diese Einstellungen gelten für alle Spiele. " + "Sie wirken ab dem nächsten Spielstart." })
            r.push(page.gameChoice("Bildformat", "Wie das 16:9-Bild der Vita den Bildschirm füllt", "aspect", page.aspects, "fit"))
            r.push(page.gameChoice("Interne Auflösung", "Doppelt ist schärfer, kostet aber viel Leistung", "render_scale", page.scales, "1"))
            r.push(page.gameChoice("Texturfilter", "Schärfere Texturen in der Schräge, kostet Leistung", "anisotropy", page.anisos, "1"))
            r.push(page.gameChoice("Schatten", "Weichere Schattenkanten kosten Leistung", "shadow_filter", page.shadows, "1"))
        } else if (c === "games" && s === "perf") {
            r.push({ t: "note", text: "Diese Einstellungen gelten für alle Spiele. " + "Sie wirken ab dem nächsten Spielstart." })
            r.push(page.gameChoice("Leistungsanzeige im Spiel", "Zeigt die Bildrate im Spiel an", "osd", page.osds, "0"))
            r.push({ t: "header", label: "Für Fortgeschrittene" })
            r.push(page.gameToggle("Schneller Zeichenpfad", "Viel schneller in 3D-Spielen. Nur bei Bildfehlern ausschalten.", "phoenix_index_hint", "1"))
            r.push(page.gameToggle("Flackerschutz", "Verhindert kurz verschwindende Objekte. Nur ausschalten, wenn ein Spiel hakt.", "phoenix_flip_wait", "1"))
            r.push(page.gameChoice("Grafikspeicher für Texturen", "Weniger hilft, wenn ein Spiel mit der Zeit langsamer wird", "phoenix_tex_budget", page.budgets, "1024"))
            r.push(page.gameToggle("Shader vorbereiten", "Baut bekannte Shader beim Start, damit das Spiel nicht stockt", "shader_prep", "1"))
        } else if (c === "games" && s === "controls") {
            r.push({ t: "note", text: "Diese Einstellungen gelten für alle Spiele. " + "Sie wirken ab dem nächsten Spielstart." })
            r.push(page.gameChoice("L- und R-Taste der Vita", "Das andere Paar steuert den Touch-Cursor", "shoulder_buttons", page.shoulders, "triggers"))
            r.push(page.gameChoice("Totzone der Sticks", "Hilft, wenn ein Stick von selbst wandert", "stick_deadzone", page.deadzones, "0"))
            r.push(page.gameChoice("Tempo des Touch-Cursors", "Wie schnell der Cursor den Sticks folgt", "touch_cursor_speed", page.cursorSpeeds, "1"))
            r.push(page.gameToggle("Bewegungssensor des Controllers", "Neigen des Controllers als Bewegungssensor der Vita", "gyro", "1"))
        } else if (c === "games" && s === "misc") {
            r.push({ t: "note", text: "Diese Einstellungen gelten für alle Spiele. " + "Sie wirken ab dem nächsten Spielstart." })
            r.push({ t: "slider", label: "Lautstärke der Spiele", sub: page.nextStart, get: () => audio.gameVolume, text: () => "" + Math.round(audio.gameVolume * 100), set: v => audio.setGameVolume(v), step: 0.05 })
            r.push(page.gameChoice("Sprache in Spielen", "Fehlt die Sprache im Spiel, bleibt es bei Englisch", "game_language", page.languages, "auto"))
            r.push(page.gameChoice("Speichern und Rückfragen", "Ob Spiele vor dem Speichern nachfragen", "save_dialog", page.saveDialogs, "ask"))
        } else if (c === "screen" && s === "dashboard") {
            r.push({ t: "note", text: "Weniger Bilder im Leerlauf sparen Akku und halten das Gerät kühl. Bei jeder Eingabe läuft alles sofort wieder flüssig." })
            r.push(page.gameChoice("Bildrate im Leerlauf", "Ohne Eingabe bewegt sich nur der Hintergrund", "phoenix_idle_fps", page.idleRates, "20"))
            r.push(page.gameToggle("Schwebende Lichtpunkte", "Langsam treibende Lichtpunkte im Hintergrund", "phoenix_particles", "1"))
        } else if (c === "network" && s === "status") {
            r.push({ t: "info", label: "WLAN", value: () => wifi.enabled ? "Ein" : "Aus" })
            r.push({ t: "info", label: "Verbunden mit", value: () => wifi.active || "Nicht verbunden" })
            r.push({ t: "info", label: "IP-Adresse", value: () => systemStatus.ip || "–" })
            r.push({ t: "info", label: "Konsolenname im Netzwerk", value: () => consoleInfo.consoleName })
        } else if (c === "network" && s === "wifi") {
            r.push({ t: "toggle", label: "Mit dem Internet verbinden", sub: "WLAN ein- und ausschalten", get: () => wifi.enabled, act: () => wifi.setEnabled(!wifi.enabled) })
            r.push({ t: "action", label: () => wifi.busy ? "Wird gesucht …" : "Netzwerke suchen", act: () => wifi.scan() })
            if (wifi.active) {
                r.push({ t: "header", label: "Verbundenes Netzwerk" })
                r.push({ t: "item", glyph: "wifi", label: wifi.active, value: "Verbunden", act: () => {} })
                r.push({ t: "action", label: "Verbindung trennen", act: () => wifi.disconnectNetwork() })
                r.push({ t: "action", label: "Netzwerk vergessen", sub: "Das gespeicherte Passwort wird gelöscht.", act: () => wifi.forget(wifi.active) })
            }
            const others = wifi.networks.filter(n => !n.active)
            if (others.length) r.push({ t: "header", label: "Gefundene Netzwerke" })
            for (const n of others)
                r.push({ t: "item", glyph: "wifi", label: n.ssid, signal: n.signal,
                         value: n.saved ? "Gespeichert" : (!n.security || n.security === "--") ? "Offen" : "Gesichert",
                         chevron: true, act: () => page.joinNetwork(n) })
            if (!others.length && !wifi.active) r.push({ t: "note", text: "Keine Netzwerke gefunden. „Netzwerke suchen“ versucht es noch einmal." })
        } else if (c === "system" && s === "software") {
            r.push({ t: "brand" })
            r.push({ t: "info", label: "Systemsoftware", value: () => "Phoenix System " + consoleInfo.systemVersion, act: () => page.versionTap(),
                     sub: () => consoleInfo.devMode ? "Entwicklermodus ist an" + (consoleInfo.systemBuild ? " · Build " + consoleInfo.systemBuild : "") : "Aktuelle Version" })
            r.push({ t: "note", text: "Neue Systemsoftware und Updates für Spiele kommen über den Store." })
        } else if (c === "system" && s === "console") {
            r.push({ t: "choice-text", label: "Konsolenname", sub: "So heißt die Konsole im Netzwerk und auf anderen Geräten.",
                     value: () => consoleInfo.consoleName, act: () => page.startEntry("name", "Konsolenname", consoleInfo.consoleName, false) })
            r.push({ t: "info", label: "Modell", value: "Phoenix System (SM-T510)" })
            r.push({ t: "info", label: "Verbundene Controller", value: () => consoleInfo.pads.length ? "" + consoleInfo.pads.length : "Keine" })
        } else if (c === "system" && s === "language") {
            r.push({ t: "info", label: "Systemsprache", value: "Deutsch" })
            r.push(page.gameChoice("Sprache in Spielen", "Gilt ab dem nächsten Start. Fehlt die Sprache im Spiel, bleibt es bei Englisch.", "game_language", page.languages, "auto"))
        } else if (c === "system" && s === "datetime") {
            r.push({ t: "info", label: "Datum", value: () => page.now.toLocaleDateString(Qt.locale("de_DE"), "dddd, d. MMMM yyyy") })
            r.push({ t: "info", label: "Uhrzeit", value: () => page.now.toLocaleTimeString(Qt.locale("de_DE"), "HH:mm") })
            r.push({ t: "info", label: "Zeitzone", value: () => Qt.formatDateTime(page.now, "t") || "–" })
            r.push({ t: "note", text: "Datum und Uhrzeit stellt die Konsole automatisch über das Internet." })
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
        } else if (c === "storage" && s === "space") {
            r.push({ t: "bar", label: "Spiele und Apps", used: () => consoleInfo.dataTotal > 0 ? 1 - consoleInfo.dataFree / consoleInfo.dataTotal : 0,
                     value: () => page.gb(consoleInfo.dataFree) + " frei von " + page.gb(consoleInfo.dataTotal), warn: () => false })
            r.push({ t: "bar", label: "Systemsoftware", used: () => consoleInfo.rootTotal > 0 ? 1 - consoleInfo.rootFree / consoleInfo.rootTotal : 0,
                     value: () => page.gb(consoleInfo.rootFree) + " frei von " + page.gb(consoleInfo.rootTotal), warn: () => consoleInfo.rootLow })
            if (consoleInfo.rootLow) r.push({ t: "note", warn: true, text: "Für die Systemsoftware ist nur noch wenig Platz frei. Spiele liegen im eigenen Speicher und sind nicht betroffen." })
        } else if (c === "sound" && s === "volume") {
            r.push({ t: "slider", label: "Lautstärke", sub: "Lautsprecher und Kopfhörer", get: () => audio.volume < 0 ? 0 : audio.volume / 100,
                     text: () => audio.volume < 0 ? "–" : "" + audio.volume, set: v => audio.setVolume(Math.round(v * 100)), step: 0.04 })
            r.push({ t: "toggle", label: "Stummschalten", get: () => audio.muted, act: () => audio.setMuted(!audio.muted) })
            r.push({ t: "note", text: "Die Lautstärketasten am Gerät ändern denselben Wert, auch im Spiel." })
        } else if (c === "sound" && s === "levels") {
            r.push({ t: "slider", label: "Musik im Menü", get: () => audio.musicVolume, text: () => "" + Math.round(audio.musicVolume * 100), set: v => audio.setMusicVolume(v), step: 0.05 })
            r.push({ t: "slider", label: "Spiele", sub: "Gilt ab dem nächsten Spielstart", get: () => audio.gameVolume, text: () => "" + Math.round(audio.gameVolume * 100), set: v => audio.setGameVolume(v), step: 0.05 })
        } else if (c === "screen" && s === "display") {
            r.push({ t: "slider", label: "Helligkeit", get: () => display.maxBrightness > 0 ? display.brightness / display.maxBrightness : 0,
                     text: () => display.maxBrightness > 0 ? "" + Math.round(display.brightness * 100 / display.maxBrightness) : "–",
                     set: v => display.setBrightness(Math.max(1, Math.round(v * Math.max(1, display.maxBrightness)))), step: 0.04 })
            r.push({ t: "choice", label: "Bildschirmausrichtung", sub: "Wie die Konsole gehalten wird", options: page.rotations,
                     current: () => display.rotation, pick: id => display.setRotation(id), value: () => page.rotations[page.rotIndex()].label })
            r.push({ t: "action", label: "Bildschirm ausschalten", sub: "Eine beliebige Taste oder die Power-Taste schaltet ihn wieder ein.", act: () => display.screenOff() })
        } else if (c === "accessories" && s === "pads") {
            if (consoleInfo.pads.length) r.push({ t: "header", label: "Verbundene Controller" })
            for (const p of consoleInfo.pads) r.push({ t: "item", glyph: "gamepad", label: p.name, value: "Verbunden", act: () => {} })
            if (!consoleInfo.pads.length) r.push({ t: "note", text: "Kein Controller verbunden. Bluetooth-Controller koppeln: Zubehör > Bluetooth-Zubehör." })
            r.push({ t: "header", label: "Tastenbelegung" })
            r.push(page.gameChoice("L- und R-Taste der Vita", "Das andere Paar steuert den Touch-Cursor. Gilt ab dem nächsten Start.", "shoulder_buttons", page.shoulders, "triggers"))
            r.push({ t: "header", label: "Handy als Controller" })
            r.push({ t: "info", label: "Adresse im Browser", value: () => systemStatus.ip ? "http://" + systemStatus.ip + ":8080" : "Wartet auf WLAN",
                     sub: "Im Handy-Browser öffnen, quer halten und „Vollbild“ antippen" })
        } else if (c === "accessories" && s === "bt") {
            r.push({ t: "toggle", label: "Bluetooth", get: () => bluetooth.powered, act: () => bluetooth.setPowered(!bluetooth.powered) })
            r.push({ t: "toggle", label: "Für andere Geräte sichtbar", get: () => bluetooth.discoverable, act: () => bluetooth.setDiscoverable(!bluetooth.discoverable) })
            r.push({ t: "action", label: () => bluetooth.scanning || bluetooth.busy ? "Wird gesucht …" : "Geräte suchen", act: () => bluetooth.scan() })
            if (bluetooth.devices.length) r.push({ t: "header", label: "Zubehör" })
            for (const d of bluetooth.devices)
                r.push({ t: "item", glyph: "gamepad", label: d.name, value: d.connected ? "Verbunden" : d.paired ? "Gekoppelt" : "Nicht gekoppelt",
                         chevron: true, act: () => page.useDevice(d), alt: () => bluetooth.removeDevice(d.address), altLabel: "Entfernen" })
            if (!bluetooth.devices.length) r.push({ t: "note", text: "Noch kein Zubehör. „Geräte suchen“, dann den Controller in den Kopplungsmodus versetzen und hier auswählen." })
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
        }
        return r
    }
    function isFocusable(t, act) { return t !== "header" && t !== "note" && t !== "brand" && (t !== "info" || !!act) }
    function focusable(i) { return i >= 0 && i < rows.length && isFocusable(rows[i].t, rows[i].act) }
    function firstRow() { const rr = rowsFor(catNow.id, subNow.id); for (let i = 0; i < rr.length; i++) if (isFocusable(rr[i].t, rr[i].act)) return i; return 0 }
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
        if (it.y < contentFlick.contentY) contentFlick.contentY = Math.max(0, it.y - 24)
        else if (it.y + it.height > contentFlick.contentY + contentFlick.height) contentFlick.contentY = it.y + it.height - contentFlick.height + 24
    }
    function activateRow(it) {
        if (!it) return
        if (it.t === "choice") openChoice(it)
        else if (it.act) it.act()
        else if (it.t === "slider") it.set(it.get() > 0 ? 0 : 0.5)
    }
    Connections { target: wifi; function onChanged() { if (!page.focusable(page.row)) page.row = page.firstRow() } }
    Connections { target: bluetooth; function onChanged() { if (!page.focusable(page.row)) page.row = page.firstRow() } }

    // ---- Tasten (Gamepad über gamepad_input: Pfeile, ✕ = Enter, ○ = Escape, □ = Leertaste, △ = Menü) ----
    function key(k) {
        if (display.brightness === 0 && display.maxBrightness > 0) { display.screenWake(); return true }
        if (entry) {
            if (k === Qt.Key_Escape || k === Qt.Key_Back) { entry = ""; return true }
            if (k === Qt.Key_Menu) { shiftOn = !shiftOn; return true }
            return kb.key(k)
        }
        if (choice) {
            if (k === Qt.Key_Up) { choiceIdx = Math.max(0, choiceIdx - 1); return true }
            if (k === Qt.Key_Down) { choiceIdx = Math.min(choice.options.length - 1, choiceIdx + 1); return true }
            if (k === Qt.Key_Return || k === Qt.Key_Enter) { choice.pick(choice.options[choiceIdx].id); choice = null; return true }
            if (k === Qt.Key_Escape || k === Qt.Key_Back || k === Qt.Key_Left) { choice = null; return true }
            return true
        }
        if (k === Qt.Key_Home) { closed(); return true }
        if (level === 0) {
            if (k === Qt.Key_Up) { cat = Math.max(0, cat - 1); return true }
            if (k === Qt.Key_Down) { cat = Math.min(categories.length - 1, cat + 1); return true }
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
            if (d < 0) zone = "nav"
            else if (it.t === "choice") openChoice(it)
            return true
        }
        if (k === Qt.Key_Return || k === Qt.Key_Enter) { activateRow(it); return true }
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
        scale: page.open ? 1 : 1.04
        Behavior on opacity { NumberAnimation { duration: Theme.normal; easing.type: Theme.ease } }
        Behavior on scale { NumberAnimation { duration: Theme.app; easing.type: Theme.easeStrong } }
        MouseArea { anchors.fill: parent; enabled: page.open }   // (nichts darunter anfassen)

        Rectangle { anchors.fill: parent; color: Theme.bgBottom }   // (deckend, auch wo kein Shader läuft)
        // Hintergrund: derselbe Lichtverlauf wie der Startbildschirm, ruhig (einmal gerechnet, dann zwischengespeichert)
        ShaderEffect {
            anchors.fill: parent
            layer.enabled: true
            layer.textureSize: Qt.size(width / 2, height / 2)
            layer.smooth: true
            fragmentShader: "qrc:/shaders/background.frag.qsb"
            property color colTop: Theme.bgTop
            property color colBottom: Theme.bgBottom
            property color glow1: Qt.rgba(Theme.glowDeep.r, Theme.glowDeep.g, Theme.glowDeep.b, 0.55)
            property color glow2: Qt.rgba(Theme.glowBright.r, Theme.glowBright.g, Theme.glowBright.b, 0.18)
            property real time: 3.0
            property real aspect: width / Math.max(1, height)
        }
        Rectangle { anchors.fill: parent; color: Qt.rgba(0, 0, 0, 0.35) }   // (abgedunkelt: die Schrift steht im Vordergrund)

        // ---- Ebene 0: Kategorien ----
        Item {
            id: levelCats
            anchors.fill: parent
            opacity: page.level === 0 ? 1 : 0
            visible: opacity > 0
            transform: Translate { x: page.level === 0 ? 0 : -120; Behavior on x { NumberAnimation { duration: Theme.app; easing.type: Theme.easeStrong } } }
            Behavior on opacity { NumberAnimation { duration: Theme.normal; easing.type: Theme.ease } }

            Text {
                x: Theme.margin; y: 64
                text: "Einstellungen"
                color: Theme.text
                font { family: Theme.font; pixelSize: 56; weight: Font.Light }
            }
            ListView {
                id: catList
                x: 560; y: 200
                width: 900; height: parent.height - y - 40
                model: page.categories
                currentIndex: page.cat
                spacing: 6
                clip: true
                interactive: true
                highlightMoveDuration: Theme.fast
                preferredHighlightBegin: 140; preferredHighlightEnd: height - 240
                highlightRangeMode: ListView.ApplyRange
                delegate: Item {
                    id: catRow
                    required property int index
                    required property var modelData
                    readonly property bool lit: page.level === 0 && page.cat === index
                    width: catList.width; height: 104
                    FocusGlow { anchors.fill: catBox; shown: catRow.lit; radius: catBox.radius }
                    Rectangle {
                        id: catBox
                        anchors.fill: parent
                        radius: 20
                        color: catRow.lit ? "white" : catTap.pressed ? Theme.panelHi : "transparent"
                        scale: catRow.lit ? 1.0 : 0.985
                        Behavior on scale { NumberAnimation { duration: Theme.fast; easing.type: Theme.ease } }
                    }
                    Glyph {
                        x: 40; anchors.verticalCenter: parent.verticalCenter
                        name: modelData.glyph; size: 44; line: 2.4
                        color: catRow.lit ? Theme.textOnLight : Theme.text
                    }
                    Text {
                        x: 118; anchors.verticalCenter: parent.verticalCenter
                        text: modelData.title
                        color: catRow.lit ? Theme.textOnLight : Theme.text
                        font { family: Theme.font; pixelSize: 34; weight: catRow.lit ? Font.Medium : Font.Normal }
                    }
                    TapHandler { id: catTap; onTapped: { page.cat = index; page.level = 1; page.zone = "nav"; page.sub = 0; page.forceActiveFocus() } }
                }
            }
        }

        // ---- Ebene 1: eine Kategorie ----
        Item {
            id: levelCat
            anchors.fill: parent
            opacity: page.level === 1 ? 1 : 0
            visible: opacity > 0
            transform: Translate { x: page.level === 1 ? 0 : 120; Behavior on x { NumberAnimation { duration: Theme.app; easing.type: Theme.easeStrong } } }
            Behavior on opacity { NumberAnimation { duration: Theme.normal; easing.type: Theme.ease } }

            Text {   // Kopf: Name der Kategorie
                x: Theme.margin; y: 64
                text: page.catNow.title
                color: Theme.text
                font { family: Theme.font; pixelSize: 56; weight: Font.Light }
            }
            Text {   // Meldungen der Systemdienste (verbunden, Fehler)
                anchors { right: parent.right; rightMargin: Theme.margin + 96; top: parent.top; topMargin: 82 }
                width: 760; horizontalAlignment: Text.AlignRight
                elide: Text.ElideLeft
                font { family: Theme.font; pixelSize: 24 }
                readonly property string err: page.catNow.id === "network" ? wifi.error : page.catNow.id === "accessories" ? bluetooth.error
                                            : page.catNow.id === "sound" ? audio.error : page.catNow.id === "screen" ? display.error : ""
                readonly property string msg: page.catNow.id === "network" ? wifi.message : page.catNow.id === "accessories" ? bluetooth.message : ""
                text: err || msg
                color: err ? Theme.danger : Theme.accentSoft
            }

            // links: Unterpunkte (ohne Fläche; der gewählte hell, mit Fokus weiß)
            Column {
                x: Theme.margin - 24; y: 200
                width: 560
                spacing: 4
                Repeater {
                    model: page.catNow.subs
                    delegate: Item {
                        id: subRow
                        required property int index
                        required property var modelData
                        readonly property bool sel: page.sub === index
                        readonly property bool lit: sel && page.zone === "nav"
                        width: 560; height: 84
                        FocusGlow { anchors.fill: subBox; shown: subRow.lit; radius: subBox.radius }
                        Rectangle {
                            id: subBox
                            anchors.fill: parent
                            radius: 18
                            color: subRow.lit ? "white" : subRow.sel ? Qt.rgba(1, 1, 1, 0.10) : subTap.pressed ? Theme.panel : "transparent"
                        }
                        Text {
                            x: 24; anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 48; elide: Text.ElideRight
                            text: modelData.title
                            color: subRow.lit ? Theme.textOnLight : subRow.sel ? Theme.text : Theme.textMuted
                            font { family: Theme.font; pixelSize: 30; weight: subRow.sel ? Font.Medium : Font.Normal }
                        }
                        TapHandler { id: subTap; onTapped: { page.sub = index; page.zone = "nav"; page.forceActiveFocus() } }
                    }
                }
            }

            // rechts: Einträge
            Flickable {
                id: contentFlick
                x: Theme.margin + 600; y: 190
                width: parent.width - x - Theme.margin + 24
                height: parent.height - y - 30
                contentHeight: rowCol.implicitHeight + 60
                clip: true
                Behavior on contentY { NumberAnimation { duration: Theme.fast; easing.type: Theme.ease } }
                Column {
                    id: rowCol
                    width: parent.width - 24
                    x: 12
                    spacing: 4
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
                            onActivated: { page.zone = "content"; page.row = index; page.activateRow(modelData); page.forceActiveFocus() }
                            onSlid: (v) => { page.zone = "content"; page.row = index; modelData.set(v) }
                        }
                    }
                }
            }
        }

        // Zurück/Schließen für Touch (oben rechts)
        Rectangle {
            anchors { right: parent.right; top: parent.top; rightMargin: Theme.margin; topMargin: 66 }
            width: 64; height: 64; radius: 32
            color: backTap.pressed ? Theme.panelHi : Theme.panel
            Glyph { anchors.centerIn: parent; name: "close"; size: 28 }
            TapHandler { id: backTap; onTapped: { if (page.choice) page.choice = null; else if (page.level === 1) page.level = 0; else page.closed() } }
        }

        // ---- Auswahlliste (PS5: die Möglichkeiten eines Werts, Häkchen beim aktuellen) ----
        Rectangle {
            anchors.fill: parent
            visible: page.choice !== null
            color: Theme.scrim
            MouseArea { anchors.fill: parent; onClicked: page.choice = null }
            Rectangle {
                anchors.centerIn: parent
                width: 860; height: choiceCol.implicitHeight + 72; radius: 28
                color: Theme.menuSolid; border.width: 1; border.color: Theme.panelLine
                MouseArea { anchors.fill: parent }
                Column {
                    id: choiceCol
                    x: 28; y: 36
                    width: parent.width - 56
                    spacing: 4
                    Text {
                        leftPadding: 22; bottomPadding: 18
                        text: page.choice ? page.ev(page.choice.label) : ""
                        color: Theme.text
                        font { family: Theme.font; pixelSize: 36; weight: Font.Medium }
                    }
                    Repeater {
                        model: page.choice ? page.choice.options : []
                        delegate: Rectangle {
                            required property int index
                            required property var modelData
                            readonly property bool lit: page.choiceIdx === index
                            readonly property bool current: page.choice ? page.choice.current() === modelData.id : false
                            width: choiceCol.width; height: 84; radius: 18
                            color: lit ? "white" : optTap.pressed ? Theme.panelHi : "transparent"
                            Glyph {
                                x: 22; anchors.verticalCenter: parent.verticalCenter
                                visible: parent.current
                                name: "check"; size: 32; line: 2.6
                                color: parent.lit ? Theme.textOnLight : Theme.accent
                            }
                            Text {
                                x: 76; anchors.verticalCenter: parent.verticalCenter
                                text: modelData.label
                                color: parent.lit ? Theme.textOnLight : Theme.text
                                font { family: Theme.font; pixelSize: 30; weight: parent.lit ? Font.Medium : Font.Normal }
                            }
                            TapHandler { id: optTap; onTapped: { page.choice.pick(modelData.id); page.choice = null; page.forceActiveFocus() } }
                        }
                    }
                }
            }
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

    // ================= Bausteine =================
    // weicher Schein um den Fokus (PS5): zwei durchscheinende Ränder außen
    component FocusGlow: Item {
        property bool shown: false
        property real radius: 18
        visible: shown
        Rectangle { anchors.fill: parent; anchors.margins: -5; radius: parent.radius + 5; color: "transparent"; border.width: 5; border.color: Theme.glow }
        Rectangle { anchors.fill: parent; anchors.margins: -10; radius: parent.radius + 10; color: "transparent"; border.width: 5; border.color: Theme.glowOuter }
    }

    // ein Eintrag rechts
    component SettingRow: Item {
        id: sr
        property var spec: ({})
        property bool lit: false
        signal activated()
        signal slid(real v)
        readonly property string type: spec.t || "info"
        readonly property string label: page.ev(spec.label) || ""
        readonly property string subText: page.ev(spec.sub) || ""
        readonly property bool box: type !== "header" && type !== "note" && type !== "brand"
        readonly property color ink: lit ? Theme.textOnLight : Theme.text
        readonly property color inkMuted: lit ? Qt.rgba(0.10, 0.06, 0.04, 0.62) : Theme.textMuted
        height: type === "header" ? 70 : type === "note" ? noteText.implicitHeight + 20 : type === "brand" ? 200 : type === "bar" ? 132 : subText ? 116 : 96

        FocusGlow { anchors.fill: parent; shown: sr.lit; radius: 20 }
        Rectangle {   // Fläche: weiß mit Fokus, sonst nur beim Drücken
            anchors.fill: parent
            visible: sr.box
            radius: 20
            color: sr.lit ? "white" : rowTap.pressed ? Theme.panelHi : "transparent"
        }

        Row {   // Kopf der Systemsoftware: Logo, Name, Version
            visible: sr.type === "brand"
            x: 32; anchors.verticalCenter: parent.verticalCenter
            spacing: 30
            Image {
                source: sr.type === "brand" ? "qrc:/phoenix-logo-512.png" : ""
                height: 150; width: height * 334 / 512
                smooth: true; mipmap: true
            }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6
                Text { text: "Phoenix System"; color: Theme.text; font { family: Theme.font; pixelSize: 44; weight: Font.Light } }
                Text { text: "Version " + consoleInfo.systemVersion; color: Theme.fireBright; font { family: Theme.font; pixelSize: 24; weight: Font.Medium } }
            }
        }
        Text {   // Abschnittstitel
            visible: sr.type === "header"
            x: 32; anchors.bottom: parent.bottom; anchors.bottomMargin: 12
            text: sr.label
            color: Theme.textMuted
            font { family: Theme.font; pixelSize: 24; weight: Font.Medium }
        }
        Text {   // Hinweistext
            id: noteText
            visible: sr.type === "note"
            x: 32; y: 10; width: parent.width - 64
            wrapMode: Text.WordWrap
            text: typeof sr.spec.text === "string" ? sr.spec.text : ""
            color: sr.spec.warn ? Theme.warn : Theme.textDim
            font { family: Theme.font; pixelSize: 23 }
        }

        Glyph {
            id: rowGlyph
            visible: sr.type === "item" && !!sr.spec.glyph
            x: 32; anchors.verticalCenter: parent.verticalCenter
            name: sr.spec.glyph || "info"; size: 36; color: sr.ink
        }
        Column {   // Name und Erklärung
            visible: sr.box
            x: rowGlyph.visible ? 92 : 32
            y: sr.type === "bar" ? 20 : (sr.height - implicitHeight) / 2
            width: sr.type === "slider" ? sr.width * 0.36 : sr.width - x - 420
            spacing: 6
            Text {
                width: parent.width; elide: Text.ElideRight
                text: sr.label
                color: sr.ink
                font { family: Theme.font; pixelSize: 31; weight: sr.lit ? Font.Medium : Font.Normal }
            }
            Text {
                visible: sr.subText.length > 0 && sr.type !== "bar"
                width: sr.width - parent.x - (sr.type === "toggle" ? 160 : sr.type === "slider" ? sr.width * 0.5 : 60); elide: Text.ElideRight
                text: sr.subText
                color: sr.inkMuted
                font { family: Theme.font; pixelSize: 22 }
            }
        }

        Row {   // rechts: Wert, Signal, ›
            visible: sr.type === "info" || sr.type === "choice" || sr.type === "choice-text" || sr.type === "item" || sr.type === "action"
            anchors { right: parent.right; rightMargin: 32; verticalCenter: parent.verticalCenter }
            spacing: 18
            Text {   // Zweitfunktion (□)
                visible: sr.lit && !!sr.spec.alt
                text: "□ " + (sr.spec.altLabel || "")
                color: sr.inkMuted
                font { family: Theme.font; pixelSize: 22 }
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
                color: sr.inkMuted
                font { family: Theme.font; pixelSize: 28 }
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {   // › öffnet etwas (Auswahl, Eingabe, Verbinden)
                visible: sr.type === "choice" || sr.type === "choice-text" || sr.type === "action" || !!sr.spec.chevron
                text: "›"
                color: sr.inkMuted
                font { family: Theme.font; pixelSize: 40; weight: Font.Light }
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: -3
            }
        }

        Rectangle {   // Schalter (PS5-Pille; an: Akzentfarbe, Knopf rechts)
            id: sw
            visible: sr.type === "toggle"
            readonly property bool on: sr.type === "toggle" && !!sr.spec.get && sr.spec.get()
            anchors { right: parent.right; rightMargin: 32; verticalCenter: parent.verticalCenter }
            width: 88; height: 46; radius: 23
            color: on ? Theme.accent : sr.lit ? "#cac4c0" : Qt.rgba(1, 1, 1, 0.24)
            Behavior on color { ColorAnimation { duration: Theme.fast } }
            Rectangle {
                width: 38; height: 38; radius: 19; color: "white"
                anchors.verticalCenter: parent.verticalCenter
                x: sw.on ? parent.width - width - 4 : 4
                Behavior on x { NumberAnimation { duration: Theme.fast; easing.type: Theme.ease } }
            }
        }

        Item {   // Schieber
            id: slider
            visible: sr.type === "slider"
            readonly property real v: sr.type === "slider" && sr.spec.get ? Math.max(0, Math.min(1, sr.spec.get())) : 0
            anchors { right: valText.left; rightMargin: 28; verticalCenter: parent.verticalCenter }
            width: Math.min(600, parent.width * 0.44); height: 56
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width; height: 8; radius: 4
                color: sr.lit ? Qt.rgba(0, 0, 0, 0.14) : Qt.rgba(1, 1, 1, 0.18)
                Rectangle { width: Math.max(height, slider.v * parent.width); height: parent.height; radius: 4; color: sr.lit ? Theme.textOnLight : "white" }
            }
            Rectangle {
                width: 32; height: 32; radius: 16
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
            width: 70; horizontalAlignment: Text.AlignRight
            text: sr.type === "slider" && sr.spec.text ? sr.spec.text() : ""
            color: sr.ink
            font { family: Theme.font; pixelSize: 30 }
        }

        Item {   // Balken (Speicher, Akku)
            visible: sr.type === "bar"
            anchors { left: parent.left; right: parent.right; leftMargin: 32; rightMargin: 32; bottom: parent.bottom; bottomMargin: 24 }
            height: 34
            readonly property real u: sr.type === "bar" && sr.spec.used ? Math.max(0, Math.min(1, sr.spec.used())) : 0
            readonly property bool warn: sr.type === "bar" && sr.spec.warn ? sr.spec.warn() : false
            Rectangle {
                anchors { left: parent.left; right: barValue.left; rightMargin: 28; verticalCenter: parent.verticalCenter }
                height: 14; radius: 7
                color: sr.lit ? Qt.rgba(0, 0, 0, 0.12) : Qt.rgba(1, 1, 1, 0.14)
                Rectangle { width: Math.max(parent.height, parent.parent.u * parent.width); height: parent.height; radius: 7; color: parent.parent.warn ? Theme.danger : Theme.accent }
            }
            Text {
                id: barValue
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                text: sr.type === "bar" ? page.ev(sr.spec.value) : ""
                color: sr.inkMuted
                font { family: Theme.font; pixelSize: 25 }
            }
        }

        TapHandler {
            id: rowTap
            enabled: sr.box && sr.type !== "slider"
            onTapped: sr.activated()
        }
    }
}
