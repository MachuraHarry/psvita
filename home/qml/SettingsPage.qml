import QtQuick
import Phoenix

// Vollbild-Einstellungen: Bildschirm, Ton, WLAN, Bluetooth, Controller, Energie, System.
// Pfeile und Enter kommen vom Gamepad (gamepad_input), Tippen geht direkt.
Item {
    id: page
    anchors.fill: parent
    visible: open
    focus: open
    z: 20

    property bool open: false
    signal closed()

    property var sections: [
        { id: "screen", title: "Bildschirm" },
        { id: "sound", title: "Ton" },
        { id: "wifi", title: "WLAN" },
        { id: "bt", title: "Bluetooth" },
        { id: "pads", title: "Controller" },
        { id: "power", title: "Energie" },
        { id: "system", title: "System" }
    ]
    property var rotations: [
        { id: "landscape", label: "Automatisch quer" },
        { id: "auto", label: "Alle Lagen" },
        { id: "left", label: "Fest links" },
        { id: "right", label: "Fest rechts" },
        { id: "normal", label: "Hochformat" },
        { id: "inverted", label: "Hochformat gedreht" }
    ]
    property int section: 0
    property string scope: "rail"
    property int row: 0
    property bool asking: false
    property string pendingSsid: ""
    property string secret: ""
    property bool showSecret: false
    property bool shiftOn: false
    property bool desktopArmed: false
    // Entwicklermodus wie bei Android: 7x auf die Systemsoftware tippen (oder ✕ darauf) schaltet ihn um
    property int versionTaps: 0
    Timer { id: tapReset; interval: 2000; onTriggered: page.versionTaps = 0 }
    function versionTap() {
        versionTaps++
        tapReset.restart()
        if (versionTaps < 7) return
        versionTaps = 0
        consoleInfo.setDevMode(!consoleInfo.devMode)
        notifications.send("Entwicklermodus", consoleInfo.devMode ? "Eingeschaltet: Systemdetails und der Weg zum Desktop sind jetzt sichtbar."
                                                                  : "Ausgeschaltet.", "Einstellungen")
    }

    onOpenChanged: if (open) {
        section = 0; scope = "rail"; row = 0; asking = false; desktopArmed = false
        display.refresh(); audio.refresh(); wifi.refresh(); bluetooth.refresh(); consoleInfo.refresh()
        forceActiveFocus()
    }
    onSectionChanged: { row = 0; desktopArmed = false }

    function sid() { return sections[section].id }
    function rowCount() {
        const id = sid()
        if (id === "screen" || id === "bt") return id === "screen" ? 3 : 3 + bluetooth.devices.length
        if (id === "sound") return 4
        if (id === "wifi") return 2 + wifi.networks.length
        if (id === "system") return consoleInfo.devMode ? 3 : 1
        return 1
    }
    function clampRow() { if (row >= rowCount()) row = Math.max(0, rowCount() - 1) }
    function lit(i) { return scope === "panel" && row === i }
    function gb(b) { return b < 0 ? "…" : (b / (1024 * 1024 * 1024)).toFixed(1) + " GB" }
    function rotLabel() {
        for (let i = 0; i < rotations.length; i++) if (rotations[i].id === display.rotation) return rotations[i].label
        return "Automatisch quer"
    }
    function cycleRotation(dir) {
        let i = 0
        for (; i < rotations.length; i++) if (rotations[i].id === display.rotation) break
        if (i >= rotations.length) i = 0
        i = (i + (dir < 0 ? -1 : 1) + rotations.length) % rotations.length
        display.setRotation(rotations[i].id)
    }
    function adjust(dir) {
        const id = sid()
        if (id === "screen" && row === 0) { display.setBrightness(display.brightness + dir * 8); return true }
        if (id === "screen" && row === 2) { cycleRotation(dir); return true }
        if (id === "sound" && row === 0) { audio.setVolume(audio.volume + dir * 4); return true }
        if (id === "sound" && row === 2) { audio.setMusicVolume(Math.max(0, Math.min(1, audio.musicVolume + dir * 0.05))); return true }
        if (id === "sound" && row === 3) { audio.setGameVolume(Math.max(0, Math.min(1, audio.gameVolume + dir * 0.05))); return true }
        return false
    }
    function activate() {
        if (scope === "rail") { scope = "panel"; row = 0; return }
        const id = sid()
        if (id === "screen" && row === 1) { display.brightness > 0 ? display.screenOff() : display.screenWake(); return }
        if (id === "screen" && row === 2) { cycleRotation(1); return }
        if (id === "sound" && row === 1) { audio.setMuted(!audio.muted); return }
        if (id === "wifi" && row === 0) { wifi.setEnabled(!wifi.enabled); return }
        if (id === "wifi" && row === 1) { wifi.scan(); return }
        if (id === "wifi" && row >= 2) { join(wifi.networks[row - 2]); return }
        if (id === "bt" && row === 0) { bluetooth.setPowered(!bluetooth.powered); return }
        if (id === "bt" && row === 1) { bluetooth.setDiscoverable(!bluetooth.discoverable); return }
        if (id === "bt" && row === 2) { bluetooth.scan(); return }
        if (id === "bt" && row >= 3) { useDevice(bluetooth.devices[row - 3]); return }
        if (id === "system" && row === 0) { versionTap(); return }
        if (id === "system" && row === 1 && consoleInfo.devMode) { consoleInfo.setPerfOverlay(!consoleInfo.perfOverlay); return }
        if (id === "system" && consoleInfo.devMode) {
            if (!desktopArmed) { desktopArmed = true; return }
            consoleInfo.toDesktop()
        }
    }
    function join(net) {
        if (!net) return
        if (net.active) { wifi.disconnectNetwork(); return }
        const openNet = !net.security || net.security === "--"
        if (net.saved || openNet) wifi.connectNetwork(net.ssid, "")
        else { pendingSsid = net.ssid; secret = ""; showSecret = false; asking = true }
    }
    function useDevice(dev) {
        if (!dev) return
        if (dev.connected) bluetooth.disconnectDevice(dev.address)
        else if (dev.paired) bluetooth.connectDevice(dev.address)
        else bluetooth.pair(dev.address)
    }
    function typeKey(ch) {
        secret += shiftOn ? ch.toUpperCase() : ch
    }

    Keys.onUpPressed: (e) => {
        e.accepted = true
        if (asking) return
        if (scope === "rail") section = Math.max(0, section - 1)
        else { row = Math.max(0, row - 1); flick.keep(row) }
    }
    Keys.onDownPressed: (e) => {
        e.accepted = true
        if (asking) return
        if (scope === "rail") section = Math.min(sections.length - 1, section + 1)
        else { row = Math.min(rowCount() - 1, row + 1); flick.keep(row) }
    }
    Keys.onLeftPressed: (e) => {
        e.accepted = true
        if (asking) return
        if (scope === "panel" && !adjust(-1)) scope = "rail"
    }
    Keys.onRightPressed: (e) => {
        e.accepted = true
        if (asking) return
        if (scope === "rail") { scope = "panel"; row = 0; return }
        adjust(1)
    }
    Keys.onReturnPressed: (e) => {
        e.accepted = true
        if (asking) { wifi.connectNetwork(pendingSsid, secret); asking = false }
        else activate()
    }
    Keys.onEnterPressed: (e) => {
        e.accepted = true
        if (asking) { wifi.connectNetwork(pendingSsid, secret); asking = false }
        else activate()
    }
    Keys.onEscapePressed: (e) => {
        e.accepted = true
        if (asking) { asking = false; return }
        if (scope === "panel") { scope = "rail"; return }
        closed()
    }
    Keys.onBackPressed: (e) => { e.accepted = true; if (asking) asking = false; else if (scope === "panel") scope = "rail"; else closed() }
    Keys.onPressed: (e) => {
        if (!asking) return
        if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Escape || e.key === Qt.Key_Back) return
        if (e.key === Qt.Key_Backspace) { secret = secret.slice(0, -1); e.accepted = true }
        else if (e.text.length === 1) { secret += e.text; e.accepted = true }
    }

    Connections { target: wifi; function onChanged() { clampRow() } }
    Connections { target: bluetooth; function onChanged() { clampRow() } }

    Rectangle { anchors.fill: parent; color: Theme.bgBottom }

    Row {
        anchors.fill: parent
        anchors.margins: 36
        spacing: 28

        Column {
            width: 420
            spacing: 8
            Text {
                text: "Einstellungen"
                color: Theme.text
                font { family: Theme.font; pixelSize: 42; weight: Font.Medium }
                bottomPadding: 18
            }
            Repeater {
                model: page.sections
                delegate: Rectangle {
                    required property int index
                    required property var modelData
                    width: 420; height: 76; radius: 14
                    color: index === page.section ? Theme.tileTop : "transparent"
                    border.width: 1
                    border.color: index === page.section ? Theme.accent : "transparent"
                    Row {
                        anchors { left: parent.left; leftMargin: 22; verticalCenter: parent.verticalCenter }
                        spacing: 14
                        Rectangle {
                            width: 6; height: 28; radius: 3
                            color: Theme.accent
                            visible: index === page.section && page.scope === "rail"
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        Text {
                            text: modelData.title
                            color: index === page.section ? Theme.text : Theme.textMuted
                            font { family: Theme.font; pixelSize: 30; weight: index === page.section ? Font.Medium : Font.Light }
                        }
                    }
                    TapHandler { onTapped: { page.section = index; page.scope = "panel"; page.forceActiveFocus() } }
                }
            }
        }

        Flickable {
            id: flick
            width: parent.width - 448
            height: parent.height
            contentHeight: panel.implicitHeight + 40
            clip: true
            function keep(i) {
                const y = i * 96
                if (y < contentY) contentY = y
                else if (y > contentY + height - 120) contentY = Math.max(0, y - height + 120)
            }

            Column {
                id: panel
                width: flick.width
                spacing: 18

                Text {
                    width: parent.width
                    color: Theme.textMuted
                    wrapMode: Text.WordWrap
                    font { family: Theme.font; pixelSize: 22 }
                    text: {
                        const id = page.sid()
                        if (id === "screen") return "Helligkeit, Aus und Drehung. Die Power-Taste schaltet denselben Wert."
                        if (id === "sound") return "Lautsprecher jetzt. Die Spielelautstärke gilt beim nächsten Start."
                        if (id === "wifi") return wifi.active ? ("Verbunden mit " + wifi.active) : "Nicht verbunden"
                        if (id === "bt") return bluetooth.alias ? bluetooth.alias : "Bluetooth"
                        if (id === "pads") return "Handy-Pad und jedes Gamepad, das der Kernel meldet."
                        if (id === "power") return "Akku, Temperatur, Speicher."
                        return consoleInfo.consoleName + "  ·  Systemsoftware " + consoleInfo.systemVersion
                    }
                }
                Text {
                    visible: (page.sid() === "wifi" && (wifi.error || wifi.message)) || (page.sid() === "bt" && (bluetooth.error || bluetooth.message)) || (page.sid() === "screen" && display.error) || (page.sid() === "sound" && audio.error)
                    width: parent.width
                    wrapMode: Text.WordWrap
                    color: {
                        const id = page.sid()
                        const err = id === "wifi" ? wifi.error : id === "bt" ? bluetooth.error : id === "sound" ? audio.error : display.error
                        return err ? "#ff8d8d" : Theme.accentSoft
                    }
                    text: {
                        const id = page.sid()
                        if (id === "wifi") return wifi.error || wifi.message
                        if (id === "bt") return bluetooth.error || bluetooth.message
                        if (id === "sound") return audio.error
                        return display.error
                    }
                    font { family: Theme.font; pixelSize: 22 }
                }

                // ---- Bildschirm ----
                Column {
                    visible: page.sid() === "screen"
                    width: parent.width
                    spacing: 16
                    Text { text: "Helligkeit  " + (display.maxBrightness > 0 ? Math.round(display.brightness * 100 / display.maxBrightness) : 0) + "%"; color: Theme.text; font { family: Theme.font; pixelSize: 28 } }
                    ValueSlider {
                        lit: page.lit(0)
                        value: display.maxBrightness > 0 ? display.brightness / display.maxBrightness : 0
                        onMoved: (v) => display.setBrightness(Math.round(v * Math.max(1, display.maxBrightness)))
                    }
                    ActionButton {
                        lit: page.lit(1)
                        label: display.brightness > 0 ? "Bildschirm aus" : "Bildschirm an"
                        onClicked: display.brightness > 0 ? display.screenOff() : display.screenWake()
                    }
                    ActionButton {
                        lit: page.lit(2)
                        label: "Drehung:  " + page.rotLabel()
                        onClicked: page.cycleRotation(1)
                    }
                }

                // ---- Ton ----
                Column {
                    visible: page.sid() === "sound"
                    width: parent.width
                    spacing: 16
                    Text { text: "Lautsprecher  " + (audio.volume < 0 ? "…" : audio.volume + "%"); color: Theme.text; font { family: Theme.font; pixelSize: 28 } }
                    ValueSlider { lit: page.lit(0); value: audio.volume < 0 ? 0 : audio.volume / 100; onMoved: (v) => audio.setVolume(Math.round(v * 100)) }
                    ActionButton { lit: page.lit(1); label: audio.muted ? "Ton an" : "Stumm"; onClicked: audio.setMuted(!audio.muted) }
                    Text { text: "Menümusik  " + Math.round(audio.musicVolume * 100) + "%"; color: Theme.text; topPadding: 8; font { family: Theme.font; pixelSize: 28 } }
                    ValueSlider { lit: page.lit(2); value: audio.musicVolume; onMoved: (v) => audio.setMusicVolume(v) }
                    Text { text: "Spiele  " + Math.round(audio.gameVolume * 100) + "%"; color: Theme.text; topPadding: 8; font { family: Theme.font; pixelSize: 28 } }
                    ValueSlider { lit: page.lit(3); value: audio.gameVolume; onMoved: (v) => audio.setGameVolume(v) }
                }

                // ---- WLAN ----
                Column {
                    visible: page.sid() === "wifi"
                    width: parent.width
                    spacing: 12
                    ActionButton { lit: page.lit(0); label: wifi.enabled ? "WLAN aus" : "WLAN ein"; onClicked: wifi.setEnabled(!wifi.enabled) }
                    ActionButton { lit: page.lit(1); label: wifi.busy ? "Bitte warten …" : "Netze suchen"; onClicked: wifi.scan() }
                    Repeater {
                        model: wifi.networks
                        delegate: ActionButton {
                            required property int index
                            required property var modelData
                            lit: page.lit(index + 2)
                            label: modelData.ssid + "   " + modelData.signal + "%"
                                    + (modelData.security && modelData.security !== "--" ? "   ·   " + modelData.security : "   ·   offen")
                                    + (modelData.active ? "   ·   verbunden" : modelData.saved ? "   ·   gespeichert" : "")
                            onClicked: page.join(modelData)
                        }
                    }
                    Text {
                        visible: wifi.active
                        text: "Tippen auf das verbundene Netz trennt es. Vergessen löscht das gespeicherte Passwort."
                        color: Theme.textMuted
                        width: parent.width
                        wrapMode: Text.WordWrap
                        font { family: Theme.font; pixelSize: 20 }
                    }
                    Row {
                        spacing: 12
                        visible: wifi.active
                        ActionButton { width: 280; label: "Trennen"; onClicked: wifi.disconnectNetwork() }
                        ActionButton { width: 280; label: "Vergessen"; onClicked: wifi.forget(wifi.active) }
                    }
                }

                // ---- Bluetooth ----
                Column {
                    visible: page.sid() === "bt"
                    width: parent.width
                    spacing: 12
                    ActionButton { lit: page.lit(0); label: bluetooth.powered ? "Bluetooth aus" : "Bluetooth ein"; onClicked: bluetooth.setPowered(!bluetooth.powered) }
                    ActionButton { lit: page.lit(1); label: bluetooth.discoverable ? "Unsichtbar" : "Für andere sichtbar"; onClicked: bluetooth.setDiscoverable(!bluetooth.discoverable) }
                    ActionButton { lit: page.lit(2); label: bluetooth.scanning || bluetooth.busy ? "Bitte warten …" : "Geräte suchen"; onClicked: bluetooth.scan() }
                    Repeater {
                        model: bluetooth.devices
                        delegate: Row {
                            required property int index
                            required property var modelData
                            width: parent.width
                            spacing: 12
                            ActionButton {
                                width: parent.width - 200
                                lit: page.lit(index + 3)
                                label: modelData.name + (modelData.connected ? "   ·   verbunden" : modelData.paired ? "   ·   gekoppelt" : "   ·   neu")
                                onClicked: page.useDevice(modelData)
                            }
                            ActionButton { width: 180; label: "Entfernen"; onClicked: bluetooth.removeDevice(modelData.address) }
                        }
                    }
                    Text {
                        visible: bluetooth.devices.length === 0
                        text: "Noch kein Gerät. Suchen, dann das Gamepad in den Koppelmodus und tippen."
                        color: Theme.textMuted
                        font { family: Theme.font; pixelSize: 22 }
                    }
                }

                // ---- Controller ----
                Column {
                    visible: page.sid() === "pads"
                    width: parent.width
                    spacing: 12
                    Text {
                        color: Theme.text
                        font { family: Theme.font; pixelSize: 28 }
                        text: systemStatus.ip ? ("Handy-Pad   http://" + systemStatus.ip + ":8080") : "Handy-Pad wartet auf WLAN"
                    }
                    Repeater {
                        model: consoleInfo.pads
                        delegate: Text {
                            required property var modelData
                            text: modelData.name
                            color: Theme.text
                            font { family: Theme.font; pixelSize: 26 }
                        }
                    }
                    Text {
                        visible: consoleInfo.pads.length === 0
                        text: "Kein Controller erkannt."
                        color: Theme.textMuted
                        font { family: Theme.font; pixelSize: 24 }
                    }
                }

                // ---- Energie ----
                Column {
                    visible: page.sid() === "power"
                    width: parent.width
                    spacing: 14
                    InfoLine { label: "Akku"; value: (systemStatus.battery < 0 ? "…" : systemStatus.battery + "%") + (systemStatus.charging ? "   ·   lädt" : "") }
                    InfoLine { label: "Akku-Temperatur"; value: consoleInfo.batteryTemp < 0 ? "…" : consoleInfo.batteryTemp + " °C" }
                    InfoLine { label: "Prozessor"; value: consoleInfo.cpuTemp < 0 ? "…" : consoleInfo.cpuTemp + " °C" }
                    InfoLine { label: "Grafik"; value: consoleInfo.gpuTemp < 0 ? "…" : consoleInfo.gpuTemp + " °C" }
                    InfoLine { label: "System"; value: page.gb(consoleInfo.rootFree) + " frei von " + page.gb(consoleInfo.rootTotal); warn: consoleInfo.rootLow }
                    InfoLine { label: "Spiele"; value: page.gb(consoleInfo.dataFree) + " frei von " + page.gb(consoleInfo.dataTotal) }
                    Text {
                        visible: consoleInfo.rootLow
                        text: "Auf der Systempartition ist wenig frei. Spiele liegen auf der Datenpartition."
                        color: Theme.warn
                        width: parent.width
                        wrapMode: Text.WordWrap
                        font { family: Theme.font; pixelSize: 22 }
                    }
                }

                // ---- System ----
                Column {
                    visible: page.sid() === "system"
                    width: parent.width
                    spacing: 14
                    InfoLine { label: "Konsole"; value: consoleInfo.consoleName }
                    Rectangle {   // (7x tippen: Entwicklermodus)
                        width: parent.width; height: 64; radius: 12
                        color: page.lit(0) ? Theme.panelHi : "transparent"
                        InfoLine {
                            x: 0; anchors.verticalCenter: parent.verticalCenter
                            label: "Systemsoftware"; value: consoleInfo.systemVersion + (consoleInfo.devMode ? "   ·   Entwicklermodus" : "")
                        }
                        TapHandler { onTapped: { page.scope = "panel"; page.row = 0; page.versionTap() } }
                    }
                    Column {   // nur im Entwicklermodus: was darunter läuft, und der Weg zum Desktop
                        visible: consoleInfo.devMode
                        width: parent.width
                        spacing: 14
                        InfoLine { label: "Gerät"; value: consoleInfo.hostname }
                        InfoLine { label: "System"; value: consoleInfo.os }
                        InfoLine { label: "Kernel"; value: consoleInfo.kernel }
                        ActionButton {   // (Bildrate, CPU, GPU, Takte, Speicher, Shader: im Dashboard und im Spiel)
                            lit: page.lit(1)
                            label: consoleInfo.perfOverlay ? "Leistungsanzeige: an" : "Leistungsanzeige: aus"
                            onClicked: { page.scope = "panel"; page.row = 1; page.activate() }
                        }
                        ActionButton {
                            lit: page.lit(2)
                            label: page.desktopArmed ? "Nochmal tippen: zum Desktop" : "Zum Desktop"
                            onClicked: { page.scope = "panel"; page.row = 2; page.activate() }
                        }
                        Text {
                            text: "Der Anmeldebildschirm kommt, dort lässt sich XFCE wählen. Zurück hier: die Phoenix-Sitzung."
                            color: Theme.textMuted
                            width: parent.width
                            wrapMode: Text.WordWrap
                            font { family: Theme.font; pixelSize: 22 }
                        }
                    }
                }
            }
        }
    }

    Rectangle {
        anchors { right: parent.right; top: parent.top; margins: 28 }
        width: 160; height: 64; radius: 14
        color: Qt.rgba(1, 1, 1, closeTap.pressed ? 0.2 : 0.08)
        Text { anchors.centerIn: parent; text: "Schließen"; color: Theme.text; font { family: Theme.font; pixelSize: 24 } }
        TapHandler { id: closeTap; onTapped: page.closed() }
    }

    // Passwort für ein neues WLAN, mit eigener Tastatur (die Konsole hat keine).
    Rectangle {
        visible: page.asking
        anchors.fill: parent
        color: "#cc070201"
        Column {
            anchors.centerIn: parent
            spacing: 16
            width: 1100
            Text { text: "Passwort für " + page.pendingSsid; color: Theme.text; font { family: Theme.font; pixelSize: 32 } }
            Rectangle {
                width: parent.width; height: 72; radius: 12; color: Theme.tileBottom; border.color: Theme.tileBorder; border.width: 1
                Text {
                    anchors { left: parent.left; leftMargin: 20; verticalCenter: parent.verticalCenter }
                    text: page.secret ? (page.showSecret ? page.secret : "•".repeat(page.secret.length)) : "Passwort"
                    color: page.secret ? Theme.text : Theme.textMuted
                    font { family: Theme.font; pixelSize: 28 }
                }
            }
            OnScreenKeyboard {   // (gemeinsame Tastatur, qml/OnScreenKeyboard.qml)
                actions: false
                lit: false
                shift: page.shiftOn
                onTyped: (ch) => page.typeKey(ch)
            }
            Row {
                spacing: 12
                ActionButton { width: 200; label: page.shiftOn ? "Groß an" : "Groß"; onClicked: page.shiftOn = !page.shiftOn }
                ActionButton { width: 200; label: "Löschen"; onClicked: page.secret = page.secret.slice(0, -1) }
                ActionButton { width: 200; label: page.showSecret ? "Verbergen" : "Zeigen"; onClicked: page.showSecret = !page.showSecret }
                ActionButton { width: 200; label: "Abbrechen"; onClicked: page.asking = false }
                ActionButton {
                    width: 240
                    label: "Verbinden"
                    onClicked: { wifi.connectNetwork(page.pendingSsid, page.secret); page.asking = false }
                }
            }
        }
    }

    component ValueSlider: Item {
        id: slider
        property real value: 0
        property bool lit: false
        signal moved(real v)
        width: parent.width
        height: 64
        Rectangle {
            anchors.fill: parent
            radius: 12
            color: "transparent"
            border.width: slider.lit ? 2 : 0
            border.color: Theme.accent
        }
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            x: 8
            width: parent.width - 16
            height: 8
            radius: 4
            color: Qt.rgba(1, 1, 1, 0.16)
            Rectangle { width: Math.max(8, slider.value * parent.width); height: parent.height; radius: 4; color: Theme.accent }
        }
        Rectangle {
            width: 28; height: 28; radius: 14; color: "white"
            anchors.verticalCenter: parent.verticalCenter
            x: 8 + slider.value * (parent.width - 16 - width)
        }
        MouseArea {
            anchors.fill: parent
            onPressed: slider.moved(Math.max(0, Math.min(1, (mouseX - 8) / Math.max(1, width - 16))))
            onPositionChanged: if (pressed) slider.moved(Math.max(0, Math.min(1, (mouseX - 8) / Math.max(1, width - 16))))
        }
    }

    component ActionButton: Rectangle {
        id: btn
        property string label: ""
        property bool lit: false
        signal clicked()
        width: parent.width
        height: 72
        radius: 14
        color: tap.pressed ? Theme.tileTop : Theme.tileBottom
        border.width: 1
        border.color: btn.lit ? Theme.accent : Theme.tileBorder
        Text {
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 20; rightMargin: 20 }
            text: btn.label
            color: Theme.text
            elide: Text.ElideRight
            font { family: Theme.font; pixelSize: 26 }
        }
        TapHandler { id: tap; onTapped: btn.clicked() }
    }

    component InfoLine: Row {
        property string label: ""
        property string value: ""
        property bool warn: false
        width: parent.width
        spacing: 24
        Text { text: label; color: Theme.textMuted; width: 280; font { family: Theme.font; pixelSize: 26 } }
        Text { text: value; color: warn ? Theme.warn : Theme.text; font { family: Theme.font; pixelSize: 26 } }
    }
}
