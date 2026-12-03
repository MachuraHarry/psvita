import QtQuick
import QtQuick.Effects
import QtQuick.Window
import QtMultimedia
import QtQuick.Particles
import Phoenix

// Phoenix: Startbildschirm im Stil der PS5 mit zwei Reitern (Spiele, Medien), oberer Leiste, zwei Vollbild-Apps
// (Store: erste Kachel der Spielreihe, Spielbibliothek: letzte Kachel) und Overlays (Spiel-Optionen, Spielstände,
// Kontrollzentrum, Suche, Rückfragen). Bedienung mit Controller und Touch: Alle Tasten (auch vom Gamepad,
// gamepad_input.cpp) laufen durch route(): zuerst das oberste offene Overlay, dann die offene App, dann die obere
// Leiste (wenn sie den Fokus hat), dann die aktuelle Seite. Eine Seite, die eine Taste nicht braucht (↑ an ihrem
// oberen Rand, ○ auf oberster Ebene), gibt sie zurück: ↑ geht in die Leiste, ○ schließt die App bzw. führt zur
// Startseite oder zur Rückfrage "Dashboard beenden?".
//   ✕/Enter auswählen   ○/Esc zurück   △/Menu Optionen   □/Space Zweitfunktion   L/R Reiter   Home/Select Kontrollzentrum
Window {
    id: win
    visible: true
    visibility: Window.FullScreen
    width: 1920; height: 1200
    color: Theme.bgBottom
    title: "Phoenix System"

    // X bleibt hochkant (1200x1920): kein Modeset beim Wechsel zum Spiel, kein Drehpass des X-Servers auf der GPU. Das
    // Dashboard rechnet weiter in 1920x1200 und dreht sein Bild selbst -- das contentItem des Fensters wird aufs Querformat
    // gesetzt und um 90° gedreht, Touch läuft über dieselbe Transformation. Links/rechts (auto-rotate.sh --self schreibt
    // /tmp/phoenix-orientation) dreht es in 400 ms um 180°. Steht X quer (XFCE, ältere Sitzung), bleibt alles wie es war.
    readonly property bool portraitX: width < height
    readonly property real stageAngle: !portraitX ? 0 : display.orientation === "left" ? -90 : 90
    property real stageRot: stageAngle
    Behavior on stageRot {
        enabled: win.firstFrame
        RotationAnimation { duration: 400; direction: RotationAnimation.Shortest; easing.type: Easing.InOutCubic }
    }
    onStageRotChanged: contentItem.rotation = stageRot
    function applyStage() {
        const ci = contentItem
        if (portraitX) { ci.width = 1920; ci.height = 1200; ci.x = (width - 1920) / 2; ci.y = (height - 1200) / 2 }
        else { ci.x = 0; ci.y = 0; ci.width = width; ci.height = height }
        ci.rotation = stageRot
    }
    onWidthChanged: Qt.callLater(applyStage)
    onHeightChanged: Qt.callLater(applyStage)

    // fps über die tatsächlich ausgegebenen Bilder
    property int frames: 0
    property real fps: 0
    property int bootWaitFrames: 0
    onFrameSwapped: {
        frames++
        if (perfPanel.visible) noteSwap()
        if (fpsLog) { const t = Date.now(); if (logSwap > 0 && t - logSwap > 24) longFrames.push(t - logSwap); logSwap = t }
        if (firstFrame) return
        bootWaitFrames++
        // Boot-Bild muss im ersten ausgegebenen Frame schon drin sein, sonst blitzt das Dashboard auf
        if (bootHandoff && bootFade.status !== Image.Ready && bootFade.status !== Image.Error && bootWaitFrames < 45) return
        firstFrame = true
        if (bootHandoff) { games.dismissBootCurtain(); bootReveal.restart() }
        else games.dismissCurtain()   // (Vorhang der Sitzung weg: Spielrückkehr)
    }
    Timer { interval: 1000; running: true; repeat: true; onTriggered: { win.fps = win.frames; win.frames = 0; win.frameMaxShown = win.frameMax; win.frameMax = 0; if (fpsLog) { console.log("fps", win.fps, pacer.idle ? "leerlauf" : "aktiv", "lang:", longFrames.join(" ")); longFrames = [] } } }
    // längstes Bild der letzten Sekunde (Leistungsanzeige im Entwicklermodus)
    property real lastSwap: 0
    property int frameMax: 0
    property int frameMaxShown: 0
    readonly property bool fpsLog: probe.indexOf("fpslog") >= 0   // PHOENIX_PROBE=fpslog: Bildrate und lange Bilder je Sekunde nach stderr
    property real logSwap: 0
    property var longFrames: []
    function noteSwap() { const t = Date.now(); if (lastSwap > 0) frameMax = Math.max(frameMax, t - lastSwap); lastSwap = t }

    property int tab: 0                  // 0 Spiele, 1 Medien
    property string app: ""              // offene Vollbild-App: "", "store", "library"
    property bool barFocus: false        // Controller-Fokus in der oberen Leiste
    property int barIdx: 0
    property bool settingsOpen: false
    readonly property var pages: [homePage, mediaPage]
    readonly property var appItem: app === "store" ? storePage : app === "library" ? libraryPage : null
    // Motiv im Hintergrund: Kachel der Startseite (Spiel oder Store-Motiv), in der Bibliothek das gewählte Spiel
    readonly property var heroGame: app === "library" ? libraryPage.current : app === "" && tab === 0 ? homePage.hero : ({})

    function setTab(t) {
        t = Math.max(0, Math.min(pages.length - 1, t))
        if (t === tab) return
        tab = t
    }
    function barActivate(i) {
        if (i < topBar.icons) { setTab(i); barFocus = false }
        else if (i === topBar.icons) openSearch()
        else if (i === topBar.icons + 1) settingsOpen = true
        else { barFocus = false; quickMenu.show() }
    }
    // Apps öffnen und schließen (PS5: die Startseite zoomt nach vorn weg, die App wächst herein)
    function openApp(name) { barFocus = false; app = name; sfx.play("open") }
    function closeApp() { app = ""; keys.forceActiveFocus() }
    function openStore(id) { openApp("store"); if (id) storePage.showProduct(id) }
    function openSearch() { openApp("library"); search.showFor(libraryView) }
    function askQuit() {
        confirm.ask("Dashboard beenden?", "Die Phoenix-Sitzung startet es danach neu. Zum Desktop geht es über das Kontrollzentrum (Strom).",
                    "Beenden", "Abbrechen", function() { Qt.quit() })
    }
    function addInfo() {
        confirm.ask("Spiel hinzufügen",
                    "Spiele werden auf dem Laptop vorbereitet und kommen von dort aufs Tablet:\n\n"
                    + "    native32/vita-native.sh <spiel.vpk>\n\n"
                    + "Ziel ist dieses Tablet" + (systemStatus.ip ? " (" + systemStatus.ip + ")" : "") + ". Neue Spiele erscheinen hier von selbst.",
                    "OK", "")
    }

    // UI-Klänge zur Controller-Bedienung (sounds/gen.py: eigene Synthese)
    function keySound(k) {
        if (k === Qt.Key_Left || k === Qt.Key_Right || k === Qt.Key_Up || k === Qt.Key_Down || k === Qt.Key_PageUp || k === Qt.Key_PageDown) sfx.play("move")
        else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) sfx.play("select")
        else if (k === Qt.Key_Escape || k === Qt.Key_Back) sfx.play("back")
        else if (k === Qt.Key_Home || k === Qt.Key_Menu) sfx.play("open")
    }
    QtObject {
        id: sfx
        readonly property real vol: audio.muted ? 0 : 0.45
        property list<QtObject> fx: [
            SoundEffect { objectName: "move"; source: "qrc:/sounds/move.wav"; volume: sfx.vol * 0.55 },
            SoundEffect { objectName: "select"; source: "qrc:/sounds/select.wav"; volume: sfx.vol },
            SoundEffect { objectName: "back"; source: "qrc:/sounds/back.wav"; volume: sfx.vol },
            SoundEffect { objectName: "open"; source: "qrc:/sounds/open.wav"; volume: sfx.vol },
            SoundEffect { objectName: "start"; source: "qrc:/sounds/start.wav"; volume: sfx.vol * 1.2 }
        ]
        function play(name) { if (probe.indexOf("nosfx") >= 0) return; for (let i = 0; i < fx.length; i++) if (fx[i].objectName === name) { fx[i].play(); return } }
    }

    function route(k) {
        if (launching || powering) return true
        if (display.brightness === 0 && display.maxBrightness > 0) { display.screenWake(); return true }   // Bildschirm aus: jede Taste weckt
        if (confirm.open) return confirm.key(k)
        if (crashCard.visible) { if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Escape || k === Qt.Key_Back) games.dismissLastRun(); return true }
        if (search.open) return search.key(k)
        if (quickMenu.open) return quickMenu.key(k)
        if (savesPage.open) return savesPage.key(k)
        if (notificationCenter.open) return notificationCenter.key(k)
        if (options.open) return options.key(k)
        if (k === Qt.Key_Home) { quickMenu.show(); return true }
        if (appItem) {
            if (appItem.key(k)) return true
            if (k === Qt.Key_Escape || k === Qt.Key_Back) closeApp()
            return true
        }
        if (k === Qt.Key_PageUp) { setTab(tab - 1); return true }
        if (k === Qt.Key_PageDown) { setTab(tab + 1); return true }
        if (barFocus) {
            if (k === Qt.Key_Left) { barIdx = Math.max(0, barIdx - 1); return true }
            if (k === Qt.Key_Right) { barIdx = Math.min(topBar.count - 1, barIdx + 1); return true }
            if (k === Qt.Key_Down || k === Qt.Key_Escape || k === Qt.Key_Back) { barFocus = false; return true }
            if (k === Qt.Key_Return || k === Qt.Key_Enter) { barActivate(barIdx); return true }
            return true
        }
        if (pages[tab].key(k)) return true
        if (k === Qt.Key_Up) { barFocus = true; barIdx = tab; return true }
        if (k === Qt.Key_Escape || k === Qt.Key_Back) { if (tab !== 0) setTab(0); else if (consoleInfo.devMode) askQuit(); return true }   // (Konsole: ○ beendet nichts)
        return false
    }

    // Hintergrund: Verlauf + Lichtflecken in einem Shader-Durchgang (shaders/background.frag)
    ShaderEffect {
        id: bg
        visible: probe.indexOf("nobg") < 0 && (!hero.covered || hero.opacity < 1)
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
        Timer { interval: 66; running: bg.visible; repeat: true; onTriggered: bg.time += 0.066 }
    }
    // Bildrate: volle 60, solange etwas Sichtbares flüssig laufen muss; sonst drosselt der Pacer nach ein paar Sekunden
    // ohne Eingabe (frame_pacer.h). Die Partikel driften so langsam, dass der Unterschied nicht zu sehen ist.
    Binding { target: pacer; property: "hold"; value: win.launching || !win.firstFrame || introAnim.running || bootReveal.running || bootFadeOut.running || returnFade.running || powerFade.running || mediaPage.viewer === "video" }
    Connections { target: consoleInfo; function onSettingsChanged() { pacer.idleFps = parseInt(consoleInfo.gameSetting("phoenix_idle_fps", "20")) } }
    // PHOENIX_PROBE=spin: ein unsichtbares Element erzwingt jedes Bild (Kosten eines Bildes ohne Partikel messen)
    Rectangle { width: 1; height: 1; color: "#01000000"; visible: probe.indexOf("spin") >= 0; RotationAnimation on rotation { running: probe.indexOf("spin") >= 0; from: 0; to: 360; duration: 1000; loops: Animation.Infinite } }
    readonly property bool particlesOn: { consoleInfo.settingsRevision; return consoleInfo.gameSetting("phoenix_particles", "1") !== "0" }

    HeroBackground {
        id: hero
        anchors.fill: parent
        source: probe.indexOf("nohero") >= 0 ? "" : win.heroGame.background || ""
        visible: probe.indexOf("noheroall") < 0
        fallbackIcon: win.heroGame.icon || ""
        opacity: win.app === "store" ? 0 : win.app === "library" ? 0.3 : win.tab === 1 ? 0 : 1   // Bibliothek nur angedeutet, Medien ohne Motiv
        Behavior on opacity { NumberAnimation { duration: Theme.normal } }
    }
    // Spiel-Hub (Startseite nach unten gescrollt): das Motiv wird unscharf und dunkler. Die Unschärfe wird in kleiner
    // Auflösung gerechnet und nur, solange sie zu sehen ist.
    Item {
        id: heroBlur
        anchors.fill: parent
        opacity: win.app === "" && win.tab === 0 ? homePage.scrollPos : 0
        visible: opacity > 0.01 && probe.indexOf("noblur") < 0
        ShaderEffectSource { id: heroSrc; anchors.fill: parent; sourceItem: hero; textureSize: Qt.size(480, 300); visible: false }
        MultiEffect { anchors.fill: parent; source: heroSrc; blurEnabled: true; blur: 1.0; blurMax: 32; brightness: -0.3 }
    }

    // Weiße Lichtkegel, dieselbe Helligkeit wie die Partikel, kein Blau
    Item {
        anchors.fill: parent
        visible: motes.running && probe.indexOf("nocones") < 0
        Repeater {
            model: 2
            Rectangle {
                required property int index
                x: -180 + index * 160
                y: -260
                width: index === 0 ? 460 : 260
                height: parent.height * 1.5
                rotation: 16 + index * 11
                transformOrigin: Item.Top
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: "#00000000" }
                    GradientStop { position: 0.5; color: Qt.rgba(1, 1, 1, index === 0 ? 0.018 : 0.01) }
                    GradientStop { position: 1.0; color: "#00000000" }
                }
            }
        }
    }

    // Weiße Unschärfekreise: ein paar große und eine lockere Schicht mittlerer, weicher Punkte.
    // Keine scharfen Staubkörner, kein Blau.
    ParticleSystem {
        id: motes
        anchors.fill: parent
        opacity: 0.18
        running: !win.launching && win.particlesOn && probe.indexOf("noparticles") < 0
        ImageParticle {
            groups: ["large"]
            source: "qrc:///particleresources/fuzzydot.png"
            color: "#ffffff"
            colorVariation: 0
            alpha: 0.04
            alphaVariation: 0.015
            entryEffect: ImageParticle.Fade
        }
        ImageParticle {
            groups: ["mid"]
            source: "qrc:///particleresources/fuzzydot.png"
            color: "#ffffff"
            colorVariation: 0
            alpha: 0.08
            alphaVariation: 0.03
            entryEffect: ImageParticle.Fade
        }
        Emitter {
            id: largeEmit
            group: "large"
            anchors.fill: parent
            emitRate: 0.22
            maximumEmitted: 6
            lifeSpan: 28000; lifeSpanVariation: 6000
            size: 420; sizeVariation: 90; endSize: 380
            velocity: AngleDirection { angle: 270; angleVariation: 22; magnitude: 6; magnitudeVariation: 3 }
            Component.onCompleted: burst(5)
        }
        Emitter {
            id: midEmit
            group: "mid"
            anchors.fill: parent
            emitRate: 1.1
            maximumEmitted: 18
            lifeSpan: 18000; lifeSpanVariation: 4000
            size: 72; sizeVariation: 28; endSize: 64
            velocity: AngleDirection { angle: 275; angleVariation: 30; magnitude: 10; magnitudeVariation: 5 }
            Component.onCompleted: burst(14)
        }
        Wander { xVariance: 22; pace: 16 }
    }

    // Tasten: ein Element hält den Fokus und verteilt (Einstellungen haben ihren eigenen)
    Item {
        id: keys
        focus: !win.settingsOpen
        Keys.onPressed: (e) => {
            const wasLaunching = win.launching, dark = display.brightness === 0 && display.maxBrightness > 0
            const t0 = Date.now()
            e.accepted = win.route(e.key)
            const t1 = Date.now()
            if (e.accepted && !wasLaunching && !win.launching && !dark) win.keySound(e.key)
            if (win.fpsLog) console.log("taste: route", t1 - t0, "ms, ton", Date.now() - t1, "ms")
        }
    }

    // Seiten: füllen das Fenster (Inhalt unter der Leiste), Wechsel mit Überblendung und leichtem Versatz.
    // Öffnet eine App, zoomt die Seite nach vorn weg und blendet aus.
    Item {
        id: pageArea
        anchors.fill: parent
        opacity: win.app === "" ? 1 : 0
        visible: opacity > 0
        scale: win.app === "" ? 1 : 1.06
        Behavior on opacity { NumberAnimation { duration: Theme.app; easing.type: Theme.easeStrong } }
        Behavior on scale { NumberAnimation { duration: Theme.app; easing.type: Theme.easeStrong } }
        component PageSlot: Item {
            property int index: 0
            anchors.fill: parent
            opacity: win.tab === index ? 1 : 0
            visible: opacity > 0 && probe.indexOf("nopages") < 0
            x: (index - win.tab) * 80 * (win.tab === index ? 0 : 1)
            Behavior on opacity { NumberAnimation { duration: Theme.normal; easing.type: Easing.OutCubic } }
            Behavior on x { NumberAnimation { duration: Theme.normal; easing.type: Easing.OutCubic } }
            TapHandler { onTapped: win.barFocus = false }   // Tippen in die Seite holt den Fokus aus der Leiste
        }
        PageSlot {
            index: 0
            HomePage {
                id: homePage
                anchors.fill: parent
                topInset: topBar.height
                active: win.tab === 0 && !win.barFocus && win.app === ""
                onLaunchGame: (id) => win.launch(id)
                onOptions: (id) => options.show(id)
                onSaves: (id) => savesPage.show(id)
                onOpenStore: (id) => win.openStore(id)
                onOpenLibrary: win.openApp("library")
            }
        }
        PageSlot {
            index: 1
            MediaPage {
                id: mediaPage
                anchors.fill: parent
                topInset: topBar.height
                active: win.tab === 1 && !win.barFocus && win.app === ""
            }
        }
    }

    TopBar {
        id: topBar
        anchors { left: parent.left; right: parent.right; top: parent.top }
        transform: Translate { id: topBarShift }
        visible: mediaPage.viewer === "" && opacity > 0 && probe.indexOf("notopbar") < 0
        opacity: (win.app === "" ? 1 : 0) * (win.tab === 0 ? 1 - homePage.scrollPos : 1)
        Behavior on opacity { enabled: introAnim.running === false; NumberAnimation { duration: Theme.normal } }
        fps: win.fps
        section: win.tab
        focusIndex: win.barFocus ? win.barIdx : -1
        onSectionPicked: (i) => { win.barFocus = false; win.setTab(i) }
        onSearchTapped: win.openSearch()
        onSettingsTapped: win.settingsOpen = true
        onProfileTapped: quickMenu.show()
    }

    // Vollbild-Apps über den Seiten: wachsen beim Öffnen leicht heran, ○ schließt sie wieder
    Item {
        id: appArea
        anchors.fill: parent
        component AppSlot: Item {
            property string name: ""
            readonly property bool shown: win.app === name
            anchors.fill: parent
            opacity: shown ? 1 : 0
            visible: opacity > 0
            scale: shown ? 1 : 0.94
            Behavior on opacity { NumberAnimation { duration: Theme.app; easing.type: Theme.easeStrong } }
            Behavior on scale { NumberAnimation { duration: Theme.app; easing.type: Theme.easeStrong } }
        }
        AppSlot {
            name: "library"
            LibraryPage {
                id: libraryPage
                anchors.fill: parent
                topInset: 40
                active: win.app === "library"
                onLaunchGame: (id) => win.launch(id)
                onOptions: (id) => options.show(id)
                onSearch: search.showFor(libraryView)
                onAddInfo: win.addInfo()
            }
        }
        AppSlot {
            name: "store"
            StoreApp {
                id: storePage
                anchors.fill: parent
                topInset: 40
                active: win.app === "store"
                onSearch: search.showFor(storePage, "Spiel im Store suchen")
                onLaunchGame: (id) => win.launch(id)
                onConfirmRemove: (id, title, dlc) => confirm.ask(
                    dlc ? "DLC löschen?" : "Spiel löschen?",
                    dlc ? (title + " wird vom Tablet genommen. Das Spiel bleibt.")
                        : (title + " wird vom Tablet genommen. Spielstände bleiben unter vita/saves."),
                    "Löschen", "Abbrechen",
                    function() { if (dlc) store.removeDlc(id, dlc); else store.remove(id) },
                    true)
            }
        }
    }

    // vom unteren Rand nach oben wischen: Kontrollzentrum
    Item {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: 40
        visible: !win.settingsOpen && mediaPage.viewer === ""
        DragHandler {
            target: null; xAxis.enabled: false
            onActiveChanged: if (!active && centroid.pressPosition.y - centroid.position.y > 60) quickMenu.show()
        }
    }

    // Hintergrundmusik: Endlosschleife, sanft eingeblendet; schweigt beim Spielstart und während Medien laufen
    MediaPlayer {
        id: music
        source: menuMusic
        loops: MediaPlayer.Infinite
        audioOutput: AudioOutput { id: musicOut; volume: 0.0 }
        Component.onCompleted: if (source != "") play()
        onErrorOccurred: (error, text) => console.log("Musik:", text)
    }
    readonly property real musicTarget: launching || powering || mediaPage.playing ? 0.0 : audio.musicVolume
    NumberAnimation {
        id: musicIn
        target: musicOut; property: "volume"; from: 0.0; to: audio.musicVolume
        duration: 2500; easing.type: Easing.InOutQuad
        running: music.playbackState === MediaPlayer.PlayingState && !win.launching
    }
    NumberAnimation { id: musicFade; target: musicOut; property: "volume"; duration: 700; easing.type: Easing.InOutQuad }
    onMusicTargetChanged: {
        if (launching) return   // (die Startanimation blendet selbst aus)
        musicIn.stop()
        musicFade.to = musicTarget
        musicFade.restart()
    }

    // ---- Spielstart (PS5): das Icon fliegt aus seiner Kachel in die Mitte und wächst, der Hintergrund dunkelt ab,
    // der Titel erscheint, Musik aus; dann Anfrage schreiben und beenden (das Spiel startet hinter Schwarz) ----
    property bool launching: false
    property string launchId: ""
    property real launchT0: 0
    property real launchClock: 0         // ms seit launchT0 (Ladebalken, Glühen des Logos)
    NumberAnimation on launchClock { running: win.launching; from: 0; to: 600000; duration: 600000 }
    // Lauflicht des Ladebalkens (0..1): hin und zurück in 2 x 1400 ms, sanft an- und auslaufend (curtain_main.cpp barPos)
    function barPos(t) {
        const u = (Math.max(0, t) % 2800) / 2800, x = u < 0.5 ? u * 2 : 2 - u * 2
        return x < 0.5 ? 4 * x * x * x : 1 - Math.pow(-2 * x + 2, 3) / 2
    }
    function launch(id) {
        if (launching || !id) return
        const g = games.byId(id)
        if (!g.gameId) return
        launchIcon.source = g.icon || ""
        launchTitle.text = g.title || id
        launchId = id
        launchT0 = Date.now()   // (Null des Ladebalkens; der Schleier übernimmt ihn mit --phase-ms)
        // Start: die gewählte Kachel (Startseite), sonst klein in der Mitte
        const r = tab === 0 && app === "" ? homePage.tileRect() : null
        const size = 300
        flyFromX.value = r ? r.x : (contentItem.width - size * 0.6) / 2
        flyFromY.value = r ? r.y : (contentItem.height - size * 0.6) / 2
        flyFromW.value = r ? r.w : size * 0.6
        launching = true
        sfx.play("start")
        launchAnim.start()
    }
    Rectangle {
        id: curtain
        anchors.fill: parent
        z: 200
        color: "#070201"
        opacity: 0
        visible: opacity > 0
    }
    Image {
        id: launchIcon
        z: 210
        visible: win.launching
        width: 300; height: width
        fillMode: Image.PreserveAspectCrop
        smooth: true; mipmap: true
    }
    // Schleier-Bild (phoenix-curtain): warmer Schein hinter dem Icon, oranger Ladebalken, Phoenix-Logo unten rechts.
    // Lage, Farben und Zeitverlauf wie in src/curtain_main.cpp -- am Ende der Startanimation sind beide Bilder gleich.
    Image {
        id: launchGlow
        z: 205
        visible: win.launching
        source: "qrc:/glow.png"
        width: 1120; height: 1120
        x: (win.contentItem.width - width) / 2
        y: win.contentItem.height / 2 - 60 - height / 2
        smooth: true
        opacity: 0.20 * launchTitle.opacity
    }
    Item {
        id: launchBar
        z: 210
        visible: win.launching
        width: 360; height: 6
        x: (win.contentItem.width - width) / 2
        y: win.contentItem.height / 2 + 260
        opacity: launchTitle.opacity
        Rectangle { anchors.fill: parent; radius: 3; color: Qt.rgba(1, 1, 1, 26 / 255) }
        Rectangle {
            width: parent.width * 0.4; height: parent.height; radius: 3
            x: win.barPos(win.launchClock) * (parent.width - width)
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Theme.fireRed }
                GradientStop { position: 0.55; color: Theme.fireOrange }
                GradientStop { position: 1; color: Theme.fireYellow }
            }
        }
    }
    Image {
        id: launchLogo
        z: 210
        visible: win.launching
        source: "qrc:/phoenix-logo-512.png"
        height: 64; width: height * 334 / 512
        x: win.contentItem.width - 92 - width
        y: win.contentItem.height - 70 - height
        smooth: true; mipmap: true
        opacity: launchTitle.opacity * (0.725 + 0.175 * Math.sin(2 * Math.PI * win.launchClock / 2400))
    }
    Text {
        id: launchTitle
        z: 210
        anchors { horizontalCenter: parent.horizontalCenter; top: parent.verticalCenter; topMargin: 150 + 40 * (1 - opacity) }
        opacity: 0
        color: Theme.text
        font { family: Theme.font; pixelSize: 44; weight: Font.Light }
    }
    SequentialAnimation {
        id: launchAnim
        PropertyAction { id: flyFromX; target: launchIcon; property: "x" }
        PropertyAction { id: flyFromY; target: launchIcon; property: "y" }
        PropertyAction { id: flyFromW; target: launchIcon; property: "width" }
        ParallelAnimation {
            NumberAnimation { target: curtain; property: "opacity"; to: 0.92; duration: 520; easing.type: Easing.OutCubic }
            NumberAnimation { target: hero; property: "scale"; to: 1.08; duration: 900; easing.type: Easing.OutCubic }
            NumberAnimation { target: launchIcon; property: "x"; to: (win.contentItem.width - 300) / 2; duration: 620; easing.type: Easing.OutCubic }
            NumberAnimation { target: launchIcon; property: "y"; to: (win.contentItem.height - 300) / 2 - 60; duration: 620; easing.type: Easing.OutCubic }
            NumberAnimation { target: launchIcon; property: "width"; to: 300; duration: 620; easing.type: Easing.OutBack; easing.overshoot: 1.2 }
            NumberAnimation { target: musicOut; property: "volume"; to: 0; duration: 700 }
            SequentialAnimation {
                PauseAnimation { duration: 260 }
                NumberAnimation { target: launchTitle; property: "opacity"; to: 1; duration: 420; easing.type: Easing.OutCubic }
            }
        }
        PauseAnimation { duration: 450 }
        // ganz schwarz, Icon und Titel bleiben: genau das Bild, das der Vorhang (phoenix-curtain) zeigt
        NumberAnimation { target: curtain; property: "opacity"; to: 1; duration: 300 }
        ScriptAction { script: { games.startCurtain(launchIcon.source, launchTitle.text, win.launchT0); curtainWait.waited = 0; curtainWait.start() } }
    }
    // erst wenn der Vorhang steht, beenden: Fensterwechsel und Bildschirmdrehung passieren unsichtbar dahinter
    Timer {
        id: curtainWait
        property int waited: 0
        interval: 40; repeat: true
        onTriggered: {
            waited += interval
            if (!games.curtainReady() && waited < 1500) return
            stop()
            if (games.requestLaunch(win.launchId)) Qt.quit()
            else { games.dismissCurtain(); win.launching = false; curtain.opacity = 0; hero.scale = 1; launchTitle.opacity = 0 }
        }
    }
    // zurück vom Spiel: der Vorhang der Sitzung geht weg, sobald das erste eigene Bild gezeichnet ist; danach blendet sich
    // das Dashboard aus dem Hintergrund des Vorhangs (#070201) ein, statt hart zu erscheinen
    property bool firstFrame: false
    readonly property bool returnFromGame: !bootHandoff && games.curtainReady()
    Rectangle {
        id: returnCover
        z: 7990
        anchors.fill: parent
        color: Theme.curtain
        opacity: win.returnFromGame ? 1 : 0
        visible: opacity > 0
        MouseArea { anchors.fill: parent; enabled: returnCover.opacity > 0.5 }
    }
    Timer {   // (nach dem ersten Bild: warten, bis der Vorhang weg ist -- er löscht dann seine Bereit-Datei)
        id: returnReveal
        interval: 40; repeat: true
        property int waited: 0
        running: win.firstFrame && returnCover.opacity >= 1
        onTriggered: {
            waited += interval
            if (games.curtainReady() && waited < 1500) return
            stop()
            returnFade.start()
        }
    }
    NumberAnimation {
        id: returnFade; target: returnCover; property: "opacity"; to: 0; duration: Theme.normal + 100; easing.type: Easing.OutCubic
        onStarted: if (introAnim.paused) introAnim.resume()   // (die Startsequenz wartet bis hierher: sie soll zu sehen sein)
    }
    // Kaltstart: dasselbe Standbild wie der Vorhang, ausgeblendet erst nach dessen Weggang
    property bool bootHandoff: games.bootFadePending()

    Image {
        id: bootFade
        z: 8000
        anchors.fill: parent
        visible: win.bootHandoff
        opacity: win.bootHandoff ? 1 : 0
        source: win.bootHandoff ? games.bootImage() : ""
        fillMode: Image.PreserveAspectCrop
        asynchronous: false
        cache: false
        MouseArea { anchors.fill: parent; enabled: bootFade.opacity > 0.02 }
    }
    Timer {
        id: bootReveal
        interval: 40; repeat: true
        property int waited: 0
        onTriggered: {
            waited += interval
            if (waited < 80) return
            if (games.bootCurtainReady() && waited < 500) return
            stop()
            bootFadeOut.start()
        }
    }
    // Bootbild -> Dashboard "wie ein Phoenix": das Bild wächst leicht und blendet aus, in der Mitte glüht es kurz orange
    // auf; dahinter läuft die Startsequenz (Leiste und Kacheln gleiten herein) -- sie wartet bis hierher
    Image {
        id: bootGlow
        z: 8001
        visible: opacity > 0
        opacity: 0
        source: win.bootHandoff ? "qrc:/glow.png" : ""
        width: 1500; height: 1500
        anchors.centerIn: parent
        anchors.verticalCenterOffset: -110
        smooth: true
    }
    ParallelAnimation {
        id: bootFadeOut
        onStarted: if (introAnim.paused) introAnim.resume()
        NumberAnimation { target: bootFade; property: "opacity"; to: 0; duration: 900; easing.type: Easing.InOutQuad }
        NumberAnimation { target: bootFade; property: "scale"; from: 1; to: 1.06; duration: 900; easing.type: Easing.OutCubic }
        SequentialAnimation {
            NumberAnimation { target: bootGlow; property: "opacity"; from: 0; to: 0.28; duration: 220; easing.type: Easing.OutQuad }
            NumberAnimation { target: bootGlow; property: "opacity"; to: 0; duration: 520; easing.type: Easing.InOutQuad }
        }
        onFinished: { win.bootHandoff = false; games.finishBootFade() }
    }


    // ---- der letzte Lauf endete mit einem Fehler: verständlich anzeigen statt kommentarlos zurückzukehren ----
    Rectangle {
        id: crashCard
        z: 90
        visible: games.lastRun.gameId !== undefined
        anchors.centerIn: parent
        width: 1100; height: crashCol.implicitHeight + 80; radius: 24
        color: Theme.menuSolid; border.width: 1; border.color: Theme.panelLine
        Column {
            id: crashCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 40 }
            spacing: 18
            // wie bei einer Konsole: ein Satz, ein Fehlercode (PX-S<signal> abgestürzt, PX-E<exit> mit Fehler beendet);
            // das Protokoll des Laufs nur im Entwicklermodus
            readonly property int rc: games.lastRun.code !== undefined ? games.lastRun.code : 0
            readonly property string errCode: "PX-" + (rc > 128 ? "S" + (rc - 128) : "E" + rc)
            Text { text: "Das Spiel wurde unerwartet beendet"; color: Theme.text; font { family: Theme.font; pixelSize: 40; weight: Font.Medium } }
            Text {
                text: ((games.byId(games.lastRun.gameId || "").title) || games.lastRun.gameId || "") + "  ·  Fehlercode " + crashCol.errCode
                color: Theme.textMuted; font { family: Theme.font; pixelSize: 26 }
            }
            Text {
                width: parent.width; wrapMode: Text.WordWrap
                text: crashCol.rc === 127 ? "Das Spiel ist nicht vollständig installiert. Lade es im Store noch einmal herunter."
                                          : "Starte es einfach noch einmal. Tritt der Fehler wieder auf, hilft ein Neustart der Konsole."
                color: Theme.text; font { family: Theme.font; pixelSize: 26 }
            }
            Text {
                visible: consoleInfo.devMode
                width: parent.width; wrapMode: Text.WrapAnywhere
                text: games.lastRun.log || ""
                color: Theme.textMuted; font { family: "monospace"; pixelSize: 18 }
            }
            Rectangle {
                width: 260; height: 72; radius: 14; color: "white"
                FocusFrame { shown: true; gap: 5 }
                Text { anchors.centerIn: parent; text: "OK"; color: Theme.textOnLight; font { family: Theme.font; pixelSize: 28; weight: Font.Medium } }
                TapHandler { onTapped: games.dismissLastRun() }
            }
        }
    }

    // ---- Overlays (von unten nach oben) ----
    GameOptions {
        id: options
        onLaunchGame: (id) => win.launch(id)
        onSaves: (id) => savesPage.show(id)
    }
    SavesPage { id: savesPage; confirm: confirm }
    NotificationCenter { id: notificationCenter; confirm: confirm }
    // Spielstände: Ergebnis als Benachrichtigung (Toast über allem, bleibt im Verlauf)
    Connections {
        target: saves
        function onBusyChanged() { if (!saves.busy && saves.message) notifications.send("Spielstände", saves.message, "Spielstände") }
    }
    SearchOverlay { id: search }
    // Store: fertige Downloads als Benachrichtigung (Toast über allem, bleibt im Verlauf), wie bei der PS5
    Connections {
        target: store
        function onFinished(id, dlc, op, ok, title, message) {
            if (op.indexOf("install") !== 0) return
            const icon = ("" + (store.byId(id).icon || "")).replace(/^file:\/\//, "")
            if (ok) notifications.send(title, dlc ? "Erweiterung installiert" : "Bereit zum Spielen", "Store", icon)
            else notifications.send(title, "Download fehlgeschlagen: " + message, "Store", icon)
        }
    }
    ControlCenter {
        id: quickMenu
        onSettings: win.settingsOpen = true
        onQuitRequested: win.askQuit()
        onDesktopRequested: confirm.ask("Zum Desktop wechseln?", "Der Anmeldebildschirm erscheint, dort lässt sich XFCE wählen. Zurück zur Konsole: abmelden oder neu starten.",
                                        "Zum Desktop", "Abbrechen", function() { consoleInfo.toDesktop() })
        onHomeRequested: { win.closeApp(); win.barFocus = false; win.setTab(0); homePage.zone = "tiles" }
        onDownloadsRequested: { win.openApp("store"); storePage.closeProduct(); storePage.section = 2; storePage.zone = "content" }
        onNotificationsRequested: { win.barFocus = false; notificationCenter.show() }
        onLaunchGame: (id) => win.launch(id)
        onScreenOff: display.screenOff()
        onRestart: confirm.ask("Neustarten?", "Laufende Spiele werden beendet. Die Konsole startet danach neu.",
                               "Neustarten", "Abbrechen", function() { win.powerAction("reboot") }, true)
        onShutdown: confirm.ask("Ausschalten?", "Laufende Spiele werden beendet. Die Konsole fährt herunter.",
                                "Ausschalten", "Abbrechen", function() { win.powerAction("off") }, true)
    }
    Connections {
        target: consoleInfo
        function onPowerFailed(message) {
            win.powering = ""; powerFade.stop(); powerCover.opacity = 0
            confirm.ask("Nicht geschaltet", message, "OK", "")
        }
    }

    // ---- Leistungsanzeige (Entwicklermodus, Einstellungen > System): Bildrate des Dashboards, CPU, GPU, Takte,
    // Speicher, Akku -- dieselben Werte zeigt die Runtime im Spiel (RECOMP_OSD, home/session.sh) ----
    Rectangle {
        id: perfPanel
        z: 9800
        visible: consoleInfo.devMode && consoleInfo.perfOverlay
        x: parent.width - width - 16; y: parent.height - height - 16   // (unten rechts: oben liegen Reiter, Titel und Uhr)
        width: perfCol.implicitWidth + 32; height: perfCol.implicitHeight + 24
        radius: 12
        color: "#b3000000"
        Column {
            id: perfCol
            x: 16; y: 12
            spacing: 4
            Text {
                text: "Dashboard   " + win.fps + " fps   längstes Bild " + win.frameMaxShown + " ms"
                color: "white"; font { family: Theme.font; pixelSize: 20; weight: Font.Medium }
            }
            Text {
                text: consoleInfo.perfText
                color: Qt.rgba(1, 1, 1, 0.85); lineHeight: 1.15
                font { family: Theme.font; pixelSize: 20 }
            }
        }
    }

    // ---- Ausschalten/Neustart wie bei einer Konsole: erst das Abschlussbild, dann schalten. Neustart: das Bootbild
    // (dasselbe wie danach das Logo des Bootloaders), Ausschalten: "Wird ausgeschaltet …" auf Schwarz. Was nach dem
    // Ende von X zu sehen ist, legt phoenix-power in den fbdev-Puffer (scripts/tablet/phoenix-power) ----
    property string powering: ""
    function powerAction(action) {
        if (powering) return
        powering = action
        powerFade.restart()
    }
    Rectangle {
        id: powerCover
        z: 9500
        anchors.fill: parent
        color: "black"
        opacity: 0
        visible: opacity > 0
        Image {
            anchors.fill: parent
            visible: win.powering === "reboot"
            source: win.powering === "reboot" ? games.bootImage() : ""
            fillMode: Image.PreserveAspectCrop
        }
        Image {   // das Logo über dem Satz, glimmt langsam aus
            id: offLogo
            anchors { horizontalCenter: parent.horizontalCenter; bottom: offText.top; bottomMargin: 48 }
            visible: win.powering === "off"
            source: visible ? "qrc:/phoenix-logo-512.png" : ""
            height: 150; width: height * 334 / 512
            smooth: true; mipmap: true
            opacity: 0.9
            NumberAnimation on opacity { running: win.powering === "off"; from: 0.9; to: 0.45; duration: 2400; easing.type: Easing.InOutSine }
        }
        Text {
            id: offText
            anchors.centerIn: parent
            anchors.verticalCenterOffset: 60
            visible: win.powering === "off"
            text: "Wird ausgeschaltet …"
            color: Theme.textMuted
            font { family: Theme.font; pixelSize: 34; weight: Font.Light }
        }
        MouseArea { anchors.fill: parent }   // (keine Eingaben mehr)
    }
    NumberAnimation {
        id: powerFade
        target: powerCover; property: "opacity"; to: 1
        duration: Theme.slow; easing.type: Easing.InOutQuad
        onFinished: consoleInfo.power(win.powering)
    }
    SettingsPage {
        id: settingsPage
        open: win.settingsOpen
        onClosed: win.settingsOpen = false
        onKeySound: (k) => win.keySound(k)
    }
    ConfirmDialog { id: confirm; z: 150 }

    // Übergang vom Spiel zurück: das Dashboard erscheint schwarz (wie das Ende des Spiels) und blendet dann ein
    Rectangle {
        id: startCover
        anchors.fill: parent
        z: 300
        color: Theme.curtain
        opacity: 0
        visible: opacity > 0
        // nur beim schlichten Neustart des Dashboards: beim Boot liegt das Bootbild darüber, nach einem Spiel returnCover
        SequentialAnimation on opacity {
            id: startCoverFade
            running: false
            PropertyAction { value: 1 }
            PauseAnimation { duration: 250 }   // (die ersten Bilder samt Motiv sind dann schon gezeichnet)
            NumberAnimation { to: 0; duration: 700; easing.type: Easing.InOutQuad }
        }
    }

    onSettingsOpenChanged: if (!settingsOpen) keys.forceActiveFocus()
    // Startsequenz (PS5): Leiste gleitet von oben herein, dann Kacheln, Titelblock und Karten nacheinander
    SequentialAnimation {
        id: introAnim
        PropertyAction { target: homePage; property: "intro"; value: 0 }
        PropertyAction { target: topBar; property: "opacity"; value: 0 }
        PauseAnimation { duration: 280 }
        ParallelAnimation {
            NumberAnimation { target: topBar; property: "opacity"; to: 1; duration: 600; easing.type: Easing.OutCubic }
            NumberAnimation { target: topBarShift; property: "y"; from: -40; to: 0; duration: 700; easing.type: Easing.OutCubic }
            NumberAnimation { target: homePage; property: "intro"; to: 1; duration: 1500; easing.type: Easing.Linear }
        }
    }
    // Beim Boot und nach einem Spiel wartet die Startsequenz, bis das Bootbild bzw. returnCover ausblendet (bootFadeOut,
    // returnFade rufen resume()): sonst liefe sie unsichtbar dahinter ab. Notbremse nach 6 s.
    Timer { id: introGuard; interval: 6000; onTriggered: if (introAnim.paused) introAnim.resume() }
    Component.onCompleted: {
        keys.forceActiveFocus()
        introAnim.start()
        if (bootHandoff || returnFromGame) {
            introAnim.pause()
            homePage.intro = 0; topBar.opacity = 0   // (Anfangszustand der Sequenz, falls ihr erster Schritt noch aussteht)
            introGuard.start()
        } else startCoverFade.start()
        Qt.callLater(applyStage)
    }
}
