import QtQuick
import Phoenix

// App "Store" (erste Kachel der Startseite) im Aufbau des PS5-Stores: eigene Leiste mit Entdecken | Durchsuchen |
// Downloads und Suche, darunter
//   Entdecken:    großes Motiv über den ganzen Bildschirm, wechselt alle 8 s (←/→ blättert), darunter Reihen
//   Durchsuchen:  alle Spiele als Raster, sortier- und filterbar, Suche über die Bildschirmtastatur
//   Downloads:    laufender Download mit Tempo und Restzeit, Warteschlange, in dieser Sitzung fertige
// ✕ auf einer Karte öffnet die Produktseite (Motiv, Knöpfe, Erweiterungen, Spieldetails, Medien).
// Controller: ○ geht schrittweise zurück (Produktseite -> Inhalt -> Leiste); in der Leiste gibt key() false zurück,
// dann schließt Main die App.
Item {
    id: app
    property bool active: true
    property real topInset: 0
    signal confirmRemove(string id, string title, string dlc)
    signal launchGame(string id)
    signal search()                       // Main öffnet die Bildschirmtastatur für filter

    // Suche (SearchOverlay schreibt filter, liest count)
    property string filter: ""
    readonly property int count: browseItems.length
    onFilterChanged: if (filter !== "") { section = 1; zone = "content"; bIdx = 0 }

    property int section: 0               // 0 Entdecken, 1 Durchsuchen, 2 Downloads
    property string zone: "content"       // nav, content
    property int navIdx: 0                // 0-2 Reiter, 3 Suche
    // Entdecken: hero oder eine Reihe
    property int dRow: -1                 // -1 = Motiv oben
    property var dCol: ({})               // gewählte Karte je Reihe
    property int featIdx: 0
    // Durchsuchen
    property int bHead: -1                // -1 Raster, 0 Sortierung, 1 Filter, 2 Suche aufheben
    property int bIdx: 0
    property string sortKey: "new"        // new, name, size
    property string filterKey: "all"      // all, installed, missing
    // Downloads
    property int qIdx: 0
    property var history: []              // in dieser Sitzung fertig: {id, dlc, title, ok, message}
    // Produktseite
    property string productId: ""
    property string pZone: "actions"      // actions, dlc, media
    property int pIdx: 0
    property bool menuOpen: false
    property int menuIdx: 0

    // ---- Daten ----
    readonly property var all: {
        store.revision; store.count
        const list = []
        for (let i = 0; i < store.count; i++) list.push(store.get(i))
        return list
    }
    function entry(id) { for (const e of all) if (e.id === id) return e; return ({}) }
    function hasArt(e) { return !!e.background && ("" + e.background) !== "" }
    readonly property var byAdded: all.slice().sort((a, b) => (b.added || 0) - (a.added || 0))
    readonly property var byName: all.slice().sort((a, b) => (a.title || a.id).localeCompare(b.title || b.id, "de"))
    readonly property var featured: {
        const withArt = byAdded.filter(hasArt)
        return (withArt.length ? withArt : byAdded).slice(0, 5)
    }
    readonly property var rows: {
        const r = [{ title: "Neu im Store", items: byAdded.slice(0, 12) }]
        const missing = byName.filter(e => !e.installed)
        const have = byName.filter(e => e.installed)
        const dlc = byName.filter(e => (e.dlcs || []).length > 0)
        if (missing.length) r.push({ title: "Bereit zum Herunterladen", items: missing })
        if (have.length) r.push({ title: "Auf diesem Tablet", items: have })
        if (dlc.length) r.push({ title: "Mit Erweiterungen", items: dlc })
        r.push({ title: "Alle Spiele", items: byName })
        return r
    }
    readonly property var browseItems: {
        let list = sortKey === "name" ? byName.slice() : sortKey === "size" ? all.slice().sort((a, b) => (b.bytes || 0) - (a.bytes || 0)) : byAdded.slice()
        if (filterKey === "installed") list = list.filter(e => e.installed)
        else if (filterKey === "missing") list = list.filter(e => !e.installed)
        const f = filter.toLowerCase()
        if (f) list = list.filter(e => (e.title || "").toLowerCase().indexOf(f) >= 0 || (e.id || "").toLowerCase().indexOf(f) >= 0)
        return list
    }
    readonly property var product: { store.revision; return productId ? entry(productId) : ({}) }
    readonly property int queueCount: (store.busy ? 1 : 0) + store.queue.length

    // ---- Zustand eines Spiels oder einer Erweiterung ----
    function stateOf(id, dlc) {
        dlc = dlc || ""
        if (store.busy && store.activeId === id && store.activeDlc === dlc)
            return store.operation.indexOf("remove") === 0 ? "removing" : "downloading"
        if (store.queued(id, dlc)) return "queued"
        if (dlc) { const d = (entry(id).dlcs || []).find(x => x.id === dlc); return d && d.installed ? "installed" : "none" }
        return entry(id).installed ? "installed" : "none"
    }
    function cardLine(e) {
        const s = stateOf(e.id)
        if (s === "downloading") return "Wird geladen · " + Math.round(store.progress * 100) + " %"
        if (s === "queued") return "In der Warteschlange"
        if (s === "removing") return "Wird gelöscht"
        if (s === "installed") return "Installiert"
        return sizeOf(e.bytes) || "Herunterladen"
    }
    function sizeOf(n) {
        if (!n) return ""
        if (n >= 1073741824) return (n / 1073741824).toFixed(1).replace(".", ",") + " GB"
        if (n >= 1048576) return Math.max(1, Math.round(n / 1048576)) + " MB"
        return Math.max(1, Math.round(n / 1024)) + " KB"
    }
    function speedText() {
        const s = store.speed
        if (s <= 0) return ""
        return s >= 1048576 ? (s / 1048576).toFixed(1).replace(".", ",") + " MB/s" : Math.round(s / 1024) + " KB/s"
    }
    function etaText() {
        const t = store.eta
        if (t < 0) return ""
        if (t < 60) return "noch " + Math.max(1, Math.round(t)) + " Sek."
        if (t < 3600) return "noch " + Math.round(t / 60) + " Min."
        return "noch " + Math.floor(t / 3600) + " Std. " + Math.round((t % 3600) / 60) + " Min."
    }
    function progressLine() {
        return [Math.round(store.progress * 100) + " %", speedText(), etaText()].filter(x => x).join("   ·   ")
    }
    function dlcTitle(e, dlc) { const d = (e.dlcs || []).find(x => x.id === dlc); return d && d.title ? d.title : dlc }
    function version(v) { v = v || ""; return v.charAt(0) === "." ? "0" + v : v }
    // Primärknopf (Karte, Hero, Produktseite)
    function primaryLabel(e) {
        const s = stateOf(e.id)
        if (s === "downloading") return "Wird geladen " + Math.round(store.progress * 100) + " %"
        if (s === "queued") return "In der Warteschlange"
        if (s === "removing") return "Wird gelöscht…"
        if (s === "installed") return "Spielen"
        return "Herunterladen"
    }
    function primary(e) {
        if (!e || !e.id) return
        const s = stateOf(e.id)
        if (s === "installed") launchGame(e.id)
        else if (s === "none") store.install(e.id)
    }

    // ---- Navigation ----
    function showProduct(id) { productId = id; pZone = "actions"; pIdx = 0; menuOpen = false; pScroll = 0 }
    function closeProduct() { productId = ""; menuOpen = false }
    function col(r) { return dCol[r] || 0 }
    function setCol(r, c) { const m = Object.assign({}, dCol); m[r] = c; dCol = m }
    readonly property var spot: {   // das Spiel, dessen Motiv den Hintergrund füllt
        if (productId) return product
        if (section === 0) return dRow < 0 ? (featured[featIdx % Math.max(1, featured.length)] || ({})) : ((rows[dRow] || { items: [] }).items[col(dRow)] || ({}))
        if (section === 1) return browseItems[bIdx] || ({})
        return store.busy ? entry(store.activeId) : ({})
    }
    Timer {   // Motiv oben wechselt von selbst, solange man nicht blättert
        id: featTimer
        interval: 8000; repeat: true
        running: app.active && app.section === 0 && !app.productId && app.featured.length > 1
        onTriggered: app.featIdx = (app.featIdx + 1) % app.featured.length
    }
    onActiveChanged: if (active) { store.refresh(); zone = "content"; if (!productId) { section = section } }

    function key(k) {
        if (viewer >= 0) {
            if (k === Qt.Key_Left) viewer = Math.max(0, viewer - 1)
            else if (k === Qt.Key_Right) viewer = Math.min(pMedia.length - 1, viewer + 1)
            else viewer = -1
            return true
        }
        if (menuOpen) return menuKey(k)
        if (productId) return productKey(k)
        if (zone === "nav") {
            if (k === Qt.Key_Left) { navIdx = Math.max(0, navIdx - 1); return true }
            if (k === Qt.Key_Right) { navIdx = Math.min(3, navIdx + 1); return true }
            if (k === Qt.Key_Down) { zone = "content"; return true }
            if (k === Qt.Key_Return || k === Qt.Key_Enter) {
                if (navIdx === 3) search()
                else { section = navIdx; zone = "content" }
                return true
            }
            if (k === Qt.Key_Up) return true
            return false   // ○: App schließen
        }
        if (k === Qt.Key_Escape || k === Qt.Key_Back) { zone = "nav"; navIdx = section; return true }
        if (k === Qt.Key_PageUp) { section = Math.max(0, section - 1); return true }
        if (k === Qt.Key_PageDown) { section = Math.min(2, section + 1); return true }
        if (section === 0) return discoverKey(k)
        if (section === 1) return browseKey(k)
        return downloadsKey(k)
    }
    function discoverKey(k) {
        featTimer.restart()
        if (dRow < 0) {
            if (k === Qt.Key_Left) { featIdx = (featIdx - 1 + featured.length) % Math.max(1, featured.length); return true }
            if (k === Qt.Key_Right) { featIdx = (featIdx + 1) % Math.max(1, featured.length); return true }
            if (k === Qt.Key_Down) { if (rows.length) dRow = 0; return true }
            if (k === Qt.Key_Up) { zone = "nav"; navIdx = 0; return true }
            if (k === Qt.Key_Return || k === Qt.Key_Enter) { const e = featured[featIdx]; if (e) showProduct(e.id); return true }
            if (k === Qt.Key_Menu) { primary(featured[featIdx]); return true }
            return true
        }
        const items = rows[dRow].items
        if (k === Qt.Key_Left) { setCol(dRow, Math.max(0, col(dRow) - 1)); return true }
        if (k === Qt.Key_Right) { setCol(dRow, Math.min(items.length - 1, col(dRow) + 1)); return true }
        if (k === Qt.Key_Up) { dRow--; return true }
        if (k === Qt.Key_Down) { dRow = Math.min(rows.length - 1, dRow + 1); return true }
        if (k === Qt.Key_Return || k === Qt.Key_Enter) { const e = items[col(dRow)]; if (e) showProduct(e.id); return true }
        if (k === Qt.Key_Menu) { primary(items[col(dRow)]); return true }
        return true
    }
    readonly property int bCols: 4
    function bHeadCount() { return filter ? 3 : 2 }
    function browseKey(k) {
        if (bHead >= 0) {
            if (k === Qt.Key_Left) { bHead = Math.max(0, bHead - 1); return true }
            if (k === Qt.Key_Right) { bHead = Math.min(bHeadCount() - 1, bHead + 1); return true }
            if (k === Qt.Key_Down) { if (browseItems.length) bHead = -1; return true }
            if (k === Qt.Key_Up) { zone = "nav"; navIdx = 1; return true }
            if (k === Qt.Key_Return || k === Qt.Key_Enter) {
                if (bHead === 0) sortKey = sortKey === "new" ? "name" : sortKey === "name" ? "size" : "new"
                else if (bHead === 1) filterKey = filterKey === "all" ? "missing" : filterKey === "missing" ? "installed" : "all"
                else filter = ""
                bIdx = 0
                return true
            }
            return true
        }
        const n = browseItems.length
        if (k === Qt.Key_Left) { if (bIdx % bCols > 0) bIdx--; return true }
        if (k === Qt.Key_Right) { if (bIdx % bCols < bCols - 1 && bIdx + 1 < n) bIdx++; return true }
        if (k === Qt.Key_Down) { if (bIdx + bCols < n) bIdx += bCols; else if (Math.floor(bIdx / bCols) < Math.floor((n - 1) / bCols)) bIdx = n - 1; return true }
        if (k === Qt.Key_Up) { if (bIdx >= bCols) bIdx -= bCols; else bHead = 0; return true }
        if (k === Qt.Key_Return || k === Qt.Key_Enter) { const e = browseItems[bIdx]; if (e) showProduct(e.id); return true }
        if (k === Qt.Key_Menu) { primary(browseItems[bIdx]); return true }
        if (k === Qt.Key_Space) { sortKey = sortKey === "new" ? "name" : sortKey === "name" ? "size" : "new"; bIdx = 0; return true }
        return true
    }
    readonly property var dlRows: {
        const r = []
        if (store.busy) r.push({ id: store.activeId, dlc: store.activeDlc, op: store.operation, active: true })
        for (const q of store.queue) r.push({ id: q.id, dlc: q.dlc, op: q.op, active: false })
        return r
    }
    function downloadsKey(k) {
        if (k === Qt.Key_Up) { if (qIdx > 0) qIdx--; else { zone = "nav"; navIdx = 2 } return true }
        if (k === Qt.Key_Down) { qIdx = Math.min(Math.max(0, dlRows.length - 1), qIdx + 1); return true }
        if (k === Qt.Key_Return || k === Qt.Key_Enter) {
            const r = dlRows[qIdx]
            if (!r) return true
            if (r.active) store.cancel(); else store.dequeue(r.id, r.dlc)
            return true
        }
        if (k === Qt.Key_Menu) { const r = dlRows[qIdx]; if (r) showProduct(r.id); return true }
        return true
    }
    onSectionChanged: { navIdx = section; if (section === 1) bHead = browseItems.length ? -1 : 0; if (section === 2) qIdx = 0 }

    // Produktseite
    property real pScroll: 0
    Behavior on pScroll { NumberAnimation { duration: Theme.app; easing.type: Theme.easeStrong } }
    readonly property var pDlcs: product.dlcs || []
    readonly property var pMedia: { store.revision; return productId && product.installed ? games.media(productId) : [product.background].filter(x => x && ("" + x) !== "") }
    function pZones() { const z = ["actions"]; if (pDlcs.length) z.push("dlc"); if (pMedia.length) z.push("media"); return z }
    function productKey(k) {
        if (k === Qt.Key_Escape || k === Qt.Key_Back) { closeProduct(); return true }
        const zs = pZones(), zi = zs.indexOf(pZone)
        if (k === Qt.Key_Up) { if (zi > 0) { pZone = zs[zi - 1]; pIdx = 0 } pScroll = pZone === "actions" ? 0 : 1; return true }
        if (k === Qt.Key_Down) { if (zi < zs.length - 1) { pZone = zs[zi + 1]; pIdx = 0 } pScroll = pZone === "actions" ? 0 : 1; return true }
        const max = pZone === "actions" ? 1 : pZone === "dlc" ? pDlcs.length - 1 : pMedia.length - 1
        if (k === Qt.Key_Left) { pIdx = Math.max(0, pIdx - 1); return true }
        if (k === Qt.Key_Right) { pIdx = Math.min(max, pIdx + 1); return true }
        if (k === Qt.Key_Menu) { openMenu(); return true }
        if (k === Qt.Key_Return || k === Qt.Key_Enter) {
            if (pZone === "actions") { if (pIdx === 0) primary(product); else openMenu() }
            else if (pZone === "dlc") activateDlc(pDlcs[pIdx])
            else viewer = pIdx
            return true
        }
        return true
    }
    function activateDlc(d) {
        if (!d) return
        const s = stateOf(productId, d.id)
        if (!product.installed) { if (stateOf(productId) === "none") store.install(productId); return }
        if (s === "installed") confirmRemove(productId, d.title || d.id, d.id)
        else if (s === "none") store.installDlc(productId, d.id)
        else if (s === "queued") store.dequeue(productId, d.id)
        else if (s === "downloading") store.cancel()
    }
    // Optionen-Menü der Produktseite ("…")
    readonly property var menuItems: {
        const s = stateOf(productId), m = []
        if (s === "none") m.push({ label: "Herunterladen", act: "install" })
        if (s === "installed") m.push({ label: "Spielen", act: "play" })
        if (s === "downloading") m.push({ label: "Download abbrechen", act: "cancel" })
        if (s === "queued") m.push({ label: "Aus der Warteschlange nehmen", act: "dequeue" })
        if (s === "installed") m.push({ label: "Löschen", act: "remove" })
        m.push({ label: "Zu den Downloads", act: "downloads" })
        return m
    }
    function openMenu() { menuIdx = 0; menuOpen = true }
    function menuKey(k) {
        if (k === Qt.Key_Escape || k === Qt.Key_Back || k === Qt.Key_Menu) { menuOpen = false; return true }
        if (k === Qt.Key_Up) { menuIdx = Math.max(0, menuIdx - 1); return true }
        if (k === Qt.Key_Down) { menuIdx = Math.min(menuItems.length - 1, menuIdx + 1); return true }
        if (k === Qt.Key_Return || k === Qt.Key_Enter) { menuAct(menuItems[menuIdx]); return true }
        return true
    }
    function menuAct(it) {
        menuOpen = false
        if (!it) return
        if (it.act === "install") store.install(productId)
        else if (it.act === "play") launchGame(productId)
        else if (it.act === "cancel") store.cancel()
        else if (it.act === "dequeue") store.dequeue(productId, "")
        else if (it.act === "remove") confirmRemove(productId, product.title || productId, "")
        else if (it.act === "downloads") { closeProduct(); section = 2; zone = "content" }
    }
    property int viewer: -1

    Connections {
        target: store
        function onFinished(id, dlc, op, ok, title, message) {
            if (op.indexOf("install") !== 0) return
            app.history = [{ id: id, dlc: dlc, title: title, ok: ok, message: message }].concat(app.history).slice(0, 8)
        }
    }

    // ================= Darstellung =================

    // Motiv über den ganzen Bildschirm (das Spiel im Blick), darüber die Verläufe für die Lesbarkeit
    HeroBackground {
        id: heroBg
        anchors.fill: parent
        source: app.spot.background || ""
        fallbackIcon: app.spot.icon || ""
        opacity: app.section === 2 && !app.productId ? 0.35 : 1
        Behavior on opacity { NumberAnimation { duration: Theme.normal } }
    }
    Rectangle {   // Durchsuchen, Downloads und gescrollte Bereiche: Motiv zurücknehmen
        anchors.fill: parent
        color: "#000000"
        opacity: app.productId ? 0.15 + 0.5 * app.pScroll : app.section === 0 ? Math.min(0.55, discover.shift / 900) : 0.62
        Behavior on opacity { NumberAnimation { duration: Theme.normal } }
    }

    // ---- Leiste des Stores ----
    Item {
        id: nav
        z: 5
        anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: app.topInset - 40 }
        height: 120
        opacity: app.productId ? 0 : 1
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Theme.normal } }
        Row {
            id: navRow
            anchors { left: parent.left; leftMargin: Theme.margin; verticalCenter: parent.verticalCenter }
            spacing: 44
            Row {
                spacing: 14
                anchors.verticalCenter: parent.verticalCenter
                Rectangle {
                    width: 46; height: 46; radius: 12
                    anchors.verticalCenter: parent.verticalCenter
                    gradient: Gradient { GradientStop { position: 0; color: Theme.fireRed } GradientStop { position: 1; color: Theme.fireOrange } }
                    Glyph { anchors.centerIn: parent; name: "bag"; size: 26; line: 2.4 }
                }
                Text { text: "Store"; color: Theme.text; anchors.verticalCenter: parent.verticalCenter; font { family: Theme.font; pixelSize: 34; weight: Font.Bold } }
                rightPadding: 24
            }
            Repeater {
                id: navRep
                model: ["Entdecken", "Durchsuchen", "Downloads"]
                delegate: Item {
                    required property int index
                    required property string modelData
                    anchors.verticalCenter: parent.verticalCenter
                    width: navText.implicitWidth + (index === 2 && app.queueCount ? 44 : 0)
                    height: navText.implicitHeight
                    Text {
                        id: navText
                        text: modelData
                        color: index === app.section ? Theme.text : Theme.textMuted
                        font { family: Theme.font; pixelSize: 30; weight: index === app.section ? Font.Medium : Font.Light }
                        Behavior on color { ColorAnimation { duration: Theme.fast } }
                    }
                    Rectangle {   // Zähler der Downloads
                        visible: index === 2 && app.queueCount > 0
                        anchors { left: navText.right; leftMargin: 10; verticalCenter: navText.verticalCenter }
                        width: 32; height: 32; radius: 16
                        color: Theme.accent
                        Text { anchors.centerIn: parent; text: app.queueCount; color: "white"; font { family: Theme.font; pixelSize: 17; weight: Font.Medium } }
                    }
                    Rectangle {
                        anchors { left: parent.left; right: navText.right; top: navText.bottom; topMargin: 6 }
                        height: 3; radius: 1.5; color: Theme.text
                        opacity: index === app.section ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: Theme.fast } }
                    }
                    Item { anchors.fill: parent; anchors.margins: -12; anchors.leftMargin: -18; anchors.rightMargin: -18; FocusFrame { shown: app.active && app.zone === "nav" && app.navIdx === index; baseRadius: 12; gap: 0 } }
                    TapHandler { onTapped: { app.section = index; app.zone = "content" } }
                }
            }
        }
        Row {
            anchors { right: parent.right; rightMargin: Theme.margin; verticalCenter: parent.verticalCenter }
            spacing: 26
            Text {
                visible: app.filter !== ""
                anchors.verticalCenter: parent.verticalCenter
                text: "„" + app.filter + "“"
                color: Theme.textMuted
                font { family: Theme.font; pixelSize: 24 }
            }
            IconButton { glyph: "search"; focused: app.active && app.zone === "nav" && app.navIdx === 3; onTapped: app.search() }
            Text {
                id: storeClock
                anchors.verticalCenter: parent.verticalCenter
                color: Theme.text
                font { family: Theme.font; pixelSize: 32; weight: Font.Light }
                function update() { text = Qt.formatTime(new Date(), "HH:mm") }
                Component.onCompleted: update()
                Timer { interval: 1000; running: app.active; repeat: true; onTriggered: storeClock.update() }
            }
        }
    }

    // ---- Leerer Store / nicht erreichbar ----
    Column {
        visible: store.count === 0
        anchors { left: parent.left; leftMargin: Theme.rowIndent; verticalCenter: parent.verticalCenter }
        spacing: 16
        Text { text: store.revision === 0 && !store.error ? "Verbinde mit dem Store…" : "Store"; color: Theme.text; font { family: Theme.font; pixelSize: 72; weight: Font.Bold } }
        Text {
            text: store.error || (store.revision === 0 ? "Der Laptop wird im Heimnetz gesucht." : "Auf dem Laptop ist noch kein Spiel im Store.")
            color: store.error ? Theme.danger : Theme.textMuted
            width: 1200; wrapMode: Text.WordWrap
            font { family: Theme.font; pixelSize: Theme.fontBody; weight: Font.Light }
        }
    }

    // ======== Entdecken ========
    Item {
        id: discover
        anchors.fill: parent
        visible: opacity > 0 && store.count > 0
        opacity: app.section === 0 && !app.productId ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.normal } }
        readonly property real rowH: 330
        readonly property real rowsTop: 800
        property real shift: app.dRow < 0 ? 0 : rowsTop + app.dRow * rowH - 250
        Behavior on shift { NumberAnimation { duration: Theme.app; easing.type: Theme.easeStrong } }

        Item {
            id: discContent
            width: parent.width; height: parent.height
            y: -discover.shift

            // Motiv oben: Text und Knöpfe unten links, Punkte für die Seiten
            Column {
                id: heroText
                x: Theme.rowIndent
                y: 330
                spacing: 18
                readonly property var e: app.featured[app.featIdx % Math.max(1, app.featured.length)] || ({})
                opacity: 1 - Math.min(1, discover.shift / 500)
                Text {
                    text: heroText.e.installed ? "Auf diesem Tablet" : (app.byAdded.length && heroText.e.id === app.byAdded[0].id ? "Neu im Store" : "Empfohlen")
                    color: Theme.textMuted
                    font { family: Theme.font; pixelSize: 24; weight: Font.Medium; capitalization: Font.AllUppercase; letterSpacing: 2 }
                }
                Text {
                    id: heroTitle
                    text: heroText.e.title || heroText.e.id || ""
                    color: Theme.text
                    width: Math.min(1300, app.width - Theme.rowIndent - Theme.margin)
                    wrapMode: Text.WordWrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    font { family: Theme.font; pixelSize: 84; weight: Font.Bold }
                    onTextChanged: heroIn.restart()
                    ParallelAnimation {
                        id: heroIn
                        NumberAnimation { target: heroTitle; property: "opacity"; from: 0; to: 1; duration: Theme.normal; easing.type: Theme.ease }
                        NumberAnimation { target: heroTitle; property: "x"; from: 30; to: 0; duration: Theme.normal; easing.type: Theme.ease }
                    }
                }
                Text {
                    text: [heroText.e.genre || "", app.sizeOf(heroText.e.bytes), heroText.e.region || "",
                           (heroText.e.dlcs || []).length ? (heroText.e.dlcs.length === 1 ? "1 Erweiterung" : heroText.e.dlcs.length + " Erweiterungen") : ""].filter(x => x).join("   ·   ")
                    color: Theme.textMuted
                    font { family: Theme.font; pixelSize: 26; weight: Font.Light }
                }
                Row {
                    spacing: 20
                    topPadding: 16
                    PsButton {
                        text: "Zum Spiel"
                        focused: app.active && app.zone === "content" && app.section === 0 && app.dRow < 0
                        onTapped: { app.zone = "content"; app.dRow = -1; if (heroText.e.id) app.showProduct(heroText.e.id) }
                    }
                    PsButton {
                        text: app.primaryLabel(heroText.e)
                        minWidth: 280
                        progress: app.stateOf(heroText.e.id) === "downloading" ? store.progress : -1
                        onTapped: app.primary(heroText.e)
                    }
                }
                Row {   // Seitenpunkte
                    spacing: 12
                    topPadding: 30
                    visible: app.featured.length > 1
                    Repeater {
                        model: app.featured.length
                        delegate: Rectangle {
                            required property int index
                            width: index === app.featIdx ? 36 : 12; height: 12; radius: 6
                            color: index === app.featIdx ? "white" : Qt.rgba(1, 1, 1, 0.35)
                            Behavior on width { NumberAnimation { duration: Theme.normal; easing.type: Theme.ease } }
                            TapHandler { onTapped: { app.featIdx = index; featTimer.restart() } }
                        }
                    }
                }
            }

            // Reihen
            Column {
                x: 0
                y: discover.rowsTop
                width: parent.width
                spacing: 0
                Repeater {
                    model: app.rows
                    delegate: Item {
                        id: rowItem
                        required property int index
                        required property var modelData
                        width: discContent.width
                        height: discover.rowH
                        opacity: app.dRow < 0 || Math.abs(index - app.dRow) <= 1 || index > app.dRow ? 1 : 0.0
                        Behavior on opacity { NumberAnimation { duration: Theme.normal } }
                        Text {
                            x: Theme.rowIndent
                            text: rowItem.modelData.title
                            color: Theme.text
                            font { family: Theme.font; pixelSize: 28; weight: Font.Medium }
                        }
                        ListView {
                            id: rowList
                            y: 52
                            width: parent.width
                            height: 270
                            orientation: ListView.Horizontal
                            spacing: 24
                            leftMargin: Theme.rowIndent
                            rightMargin: Theme.margin
                            clip: false
                            interactive: true
                            boundsBehavior: Flickable.StopAtBounds
                            model: rowItem.modelData.items
                            currentIndex: app.col(rowItem.index)
                            highlightRangeMode: ListView.ApplyRange
                            preferredHighlightBegin: Theme.rowIndent
                            preferredHighlightEnd: width - Theme.margin - 360
                            highlightMoveDuration: Theme.normal
                            keyNavigationEnabled: false
                            delegate: PsCard {
                                required property int index
                                required property var modelData
                                artWidth: 340; artHeight: 192
                                captionBelow: true
                                image: modelData.background || ""
                                icon: modelData.icon || ""
                                title: modelData.title || modelData.id
                                subtitle: app.cardLine(modelData)
                                badge: rowItem.modelData.title === "Neu im Store" && index === 0 ? "Neu" : ""
                                progress: app.stateOf(modelData.id) === "downloading" ? store.progress : -1
                                focused: app.active && app.zone === "content" && app.section === 0 && app.dRow === rowItem.index && app.col(rowItem.index) === index
                                onTapped: {
                                    app.zone = "content"
                                    if (app.dRow === rowItem.index && app.col(rowItem.index) === index) app.showProduct(modelData.id)
                                    else { app.dRow = rowItem.index; app.setCol(rowItem.index, index) }
                                }
                            }
                        }
                    }
                }
            }
        }
        DragHandler {   // Touch: senkrecht wischen blättert zwischen Motiv und Reihen
            target: null; xAxis.enabled: false
            onActiveChanged: if (!active) {
                const d = centroid.pressPosition.y - centroid.position.y
                if (d > 80) app.dRow = Math.min(app.rows.length - 1, app.dRow + 1)
                else if (d < -80) app.dRow = Math.max(-1, app.dRow - 1)
            }
        }
    }

    // ======== Durchsuchen ========
    Item {
        id: browse
        anchors.fill: parent
        visible: opacity > 0 && store.count > 0
        opacity: app.section === 1 && !app.productId ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.normal } }
        Row {
            id: bHeadRow
            x: Theme.rowIndent
            y: app.topInset + 120
            spacing: 18
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: app.filter ? "Suche" : "Alle Spiele"
                color: Theme.text
                font { family: Theme.font; pixelSize: 48; weight: Font.Medium }
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: app.browseItems.length + (app.browseItems.length === 1 ? " Spiel" : " Spiele")
                color: Theme.textMuted
                rightPadding: 22
                font { family: Theme.font; pixelSize: 24 }
            }
            Repeater {
                model: app.bHeadCount()
                delegate: Rectangle {
                    required property int index
                    readonly property bool lit: app.active && app.zone === "content" && app.section === 1 && app.bHead === index
                    anchors.verticalCenter: parent.verticalCenter
                    width: chipText.implicitWidth + 48; height: 58; radius: 29
                    color: lit ? "white" : Qt.rgba(1, 1, 1, 0.12)
                    scale: lit ? 1.04 : 1.0
                    Behavior on color { ColorAnimation { duration: Theme.fast } }
                    Behavior on scale { NumberAnimation { duration: Theme.fast } }
                    Text {
                        id: chipText
                        anchors.centerIn: parent
                        text: index === 0 ? "Sortierung: " + (app.sortKey === "new" ? "Neu" : app.sortKey === "name" ? "Name" : "Größe")
                            : index === 1 ? "Zeigen: " + (app.filterKey === "all" ? "Alle" : app.filterKey === "missing" ? "Nicht geladen" : "Installiert")
                            : "„" + app.filter + "“  ✕"
                        color: parent.lit ? Theme.textOnLight : Theme.text
                        font { family: Theme.font; pixelSize: 22; weight: Font.Medium }
                    }
                    TapHandler {
                        onTapped: {
                            app.zone = "content"; app.bHead = index
                            if (index === 0) app.sortKey = app.sortKey === "new" ? "name" : app.sortKey === "name" ? "size" : "new"
                            else if (index === 1) app.filterKey = app.filterKey === "all" ? "missing" : app.filterKey === "missing" ? "installed" : "all"
                            else app.filter = ""
                        }
                    }
                }
            }
        }
        GridView {
            id: bGrid
            anchors { left: parent.left; right: parent.right; top: bHeadRow.bottom; bottom: parent.bottom; topMargin: 30; leftMargin: Theme.rowIndent - 12 }
            cellWidth: 404; cellHeight: 300
            clip: true
            model: app.browseItems
            currentIndex: app.bIdx
            keyNavigationEnabled: false
            highlightFollowsCurrentItem: false
            highlightRangeMode: GridView.ApplyRange
            preferredHighlightBegin: 20; preferredHighlightEnd: height - 60
            boundsBehavior: Flickable.StopAtBounds
            delegate: Item {
                required property int index
                required property var modelData
                width: bGrid.cellWidth; height: bGrid.cellHeight
                PsCard {
                    x: 12; y: 16
                    artWidth: 380; artHeight: 214
                    captionBelow: true
                    image: modelData.background || ""
                    icon: modelData.icon || ""
                    title: modelData.title || modelData.id
                    subtitle: app.cardLine(modelData)
                    progress: app.stateOf(modelData.id) === "downloading" ? store.progress : -1
                    focused: app.active && app.zone === "content" && app.section === 1 && app.bHead < 0 && app.bIdx === index
                    onTapped: {
                        app.zone = "content"; app.bHead = -1
                        if (app.bIdx === index) app.showProduct(modelData.id); else app.bIdx = index
                    }
                }
            }
        }
        Text {
            visible: app.browseItems.length === 0
            x: Theme.rowIndent; y: bHeadRow.y + 140
            text: app.filter ? "Kein Spiel passt zu „" + app.filter + "“." : "Hier ist gerade nichts."
            color: Theme.textMuted
            font { family: Theme.font; pixelSize: 28 }
        }
    }

    // ======== Downloads ========
    Item {
        id: downloads
        anchors.fill: parent
        visible: opacity > 0
        opacity: app.section === 2 && !app.productId ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.normal } }
        Column {
            x: Theme.rowIndent
            y: app.topInset + 120
            width: Math.min(1300, parent.width - Theme.rowIndent - Theme.margin)
            spacing: 18
            Text { text: "Downloads"; color: Theme.text; font { family: Theme.font; pixelSize: 48; weight: Font.Medium } }
            Text {
                visible: app.dlRows.length === 0
                text: "Keine laufenden Downloads. Spiele aus dem Store landen hier und starten nacheinander."
                color: Theme.textMuted
                font { family: Theme.font; pixelSize: 26; weight: Font.Light }
                bottomPadding: 20
            }
            Repeater {
                model: app.dlRows
                delegate: Rectangle {
                    id: dlRow
                    required property int index
                    required property var modelData
                    readonly property var e: app.entry(modelData.id)
                    readonly property bool lit: app.active && app.zone === "content" && app.section === 2 && app.qIdx === index
                    width: parent.width; height: 136; radius: Theme.radius
                    color: lit ? Theme.panelHi : Theme.panel
                    Behavior on color { ColorAnimation { duration: Theme.fast } }
                    FocusFrame { shown: dlRow.lit }
                    Rectangle {
                        id: dlIcon
                        x: 20; anchors.verticalCenter: parent.verticalCenter
                        width: 96; height: 96; radius: 10; clip: true
                        color: Theme.tileBottom
                        Image { anchors.fill: parent; source: dlRow.e.icon || ""; fillMode: Image.PreserveAspectCrop; asynchronous: true; smooth: true; mipmap: true }
                        Glyph { visible: dlRow.modelData.dlc !== ""; anchors { right: parent.right; bottom: parent.bottom; margins: 4 } name: "puzzle"; size: 24 }
                    }
                    Column {
                        anchors { left: dlIcon.right; leftMargin: 24; right: dlBtn.left; rightMargin: 24; verticalCenter: parent.verticalCenter }
                        spacing: 8
                        Text {
                            width: parent.width; elide: Text.ElideRight
                            text: dlRow.modelData.dlc ? app.dlcTitle(dlRow.e, dlRow.modelData.dlc) : (dlRow.e.title || dlRow.modelData.id)
                            color: Theme.text
                            font { family: Theme.font; pixelSize: 27; weight: Font.Medium }
                        }
                        Text {
                            text: !dlRow.modelData.active ? "Wartet" + (dlRow.modelData.op.indexOf("remove") === 0 ? " (Löschen)" : "")
                                : dlRow.modelData.op.indexOf("remove") === 0 ? "Wird gelöscht…"
                                : app.progressLine()
                            color: Theme.textMuted
                            font { family: Theme.font; pixelSize: 21 }
                        }
                        Rectangle {
                            visible: dlRow.modelData.active && dlRow.modelData.op.indexOf("install") === 0
                            width: parent.width; height: 8; radius: 4
                            color: Qt.rgba(1, 1, 1, 0.15)
                            Rectangle {
                                width: parent.width * store.progress; height: parent.height; radius: 4; color: Theme.accent
                                Behavior on width { NumberAnimation { duration: 400 } }
                            }
                        }
                    }
                    PsButton {
                        id: dlBtn
                        anchors { right: parent.right; rightMargin: 24; verticalCenter: parent.verticalCenter }
                        minWidth: 220
                        height: 64
                        fontSize: 23
                        text: dlRow.modelData.active ? "Abbrechen" : "Entfernen"
                        dimmed: dlRow.modelData.active && dlRow.modelData.op.indexOf("remove") === 0
                        focused: dlRow.lit
                        onTapped: { app.qIdx = dlRow.index; if (dlRow.modelData.active) store.cancel(); else store.dequeue(dlRow.modelData.id, dlRow.modelData.dlc) }
                    }
                }
            }
            Text {
                visible: app.history.length > 0
                topPadding: 30
                text: "Abgeschlossen"
                color: Theme.text
                font { family: Theme.font; pixelSize: 28; weight: Font.Medium }
            }
            Repeater {
                model: app.history
                delegate: Row {
                    required property var modelData
                    spacing: 18
                    Glyph { anchors.verticalCenter: parent.verticalCenter; name: modelData.ok ? "check" : "close"; size: 26; color: modelData.ok ? Theme.online : Theme.danger }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: modelData.title + (modelData.ok ? "  ·  bereit" : "  ·  " + modelData.message)
                        color: Theme.textMuted
                        font { family: Theme.font; pixelSize: 23 }
                    }
                }
            }
        }
    }

    // ======== Produktseite ========
    Item {
        id: productView
        anchors.fill: parent
        visible: opacity > 0
        opacity: app.productId ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.normal; easing.type: Theme.ease } }
        readonly property var p: app.product
        Item {
            id: pContent
            width: parent.width; height: parent.height
            y: -app.pScroll * Math.max(0, pBody.y - 170)
            scale: app.productId ? 1 : 0.98
            Behavior on scale { NumberAnimation { duration: Theme.app; easing.type: Theme.easeStrong } }

            Column {
                id: pHead
                x: Theme.rowIndent
                y: 200
                width: Math.min(1250, app.width - Theme.rowIndent - Theme.margin)
                spacing: 18
                opacity: 1 - app.pScroll * 0.6
                Row {
                    spacing: 16
                    Rectangle {
                        width: 108; height: 108; radius: 16; clip: true
                        color: Theme.tileBottom
                        Image { anchors.fill: parent; source: productView.p.icon || ""; fillMode: Image.PreserveAspectCrop; asynchronous: true; smooth: true; mipmap: true }
                    }
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 4
                        Text { text: productView.p.publisher || "Spiel"; color: Theme.textMuted; font { family: Theme.font; pixelSize: 24 } }
                        Text { text: productView.p.genre || (productView.p.category === "gd" ? "PS Vita" : ""); color: Theme.textDim; font { family: Theme.font; pixelSize: 22 } }
                    }
                }
                Text {
                    width: parent.width
                    text: productView.p.title || productView.p.id || ""
                    wrapMode: Text.WordWrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    color: Theme.text
                    font { family: Theme.font; pixelSize: 80; weight: Font.Bold }
                }
                Row {   // Chips: Version, Größe, Region, Erweiterungen
                    spacing: 12
                    Repeater {
                        model: [productView.p.version ? "Version " + app.version(productView.p.version) : "", app.sizeOf(productView.p.bytes),
                                productView.p.region || "", productView.p.year || "",
                                app.pDlcs.length ? (app.pDlcs.length === 1 ? "1 Erweiterung" : app.pDlcs.length + " Erweiterungen") : ""].filter(x => x)
                        delegate: Rectangle {
                            required property string modelData
                            width: chip.implicitWidth + 32; height: 44; radius: 22
                            color: Qt.rgba(1, 1, 1, 0.12)
                            Text { id: chip; anchors.centerIn: parent; text: modelData; color: Theme.text; font { family: Theme.font; pixelSize: 21 } }
                        }
                    }
                }
                Row {
                    spacing: 20
                    topPadding: 26
                    PsButton {
                        text: app.primaryLabel(productView.p)
                        minWidth: 360
                        dimmed: app.stateOf(app.productId) === "removing"
                        progress: app.stateOf(app.productId) === "downloading" ? store.progress : -1
                        focused: app.active && app.pZone === "actions" && app.pIdx === 0 && !app.menuOpen
                        onTapped: { app.pZone = "actions"; app.pIdx = 0; app.primary(productView.p) }
                    }
                    MoreButton {
                        id: pMore
                        focused: app.active && app.pZone === "actions" && app.pIdx === 1
                        onTapped: { app.pZone = "actions"; app.pIdx = 1; app.openMenu() }
                    }
                }
                Text {
                    text: app.stateOf(app.productId) === "downloading" ? app.progressLine()
                        : app.stateOf(app.productId) === "queued" ? "Startet, sobald die Downloads davor fertig sind."
                        : app.stateOf(app.productId) === "installed" ? "Auf diesem Tablet installiert." : "Liegt im Heimnetz bereit · kostenlos"
                    color: Theme.textMuted
                    font { family: Theme.font; pixelSize: 23 }
                }
                Text {
                    visible: text !== ""
                    width: Math.min(1100, parent.width)
                    topPadding: 14
                    text: productView.p.description || ""
                    wrapMode: Text.WordWrap
                    maximumLineCount: 4
                    elide: Text.ElideRight
                    lineHeight: 1.15
                    color: Qt.rgba(1, 1, 1, 0.85)
                    font { family: Theme.font; pixelSize: 25; weight: Font.Light }
                }
            }

            Column {
                id: pBody
                x: Theme.rowIndent
                y: Math.max(pHead.y + pHead.height + 90, app.height - 250)   // lugt unten hervor (PS5)
                width: app.width - Theme.rowIndent - Theme.margin
                spacing: 50
                Column {
                    visible: app.pDlcs.length > 0
                    spacing: 18
                    Text { text: "Erweiterungen"; color: Theme.text; font { family: Theme.font; pixelSize: 30; weight: Font.Medium } }
                    Row {
                        spacing: 22
                        Repeater {
                            model: app.pDlcs
                            delegate: PsCard {
                                required property int index
                                required property var modelData
                                readonly property string st: app.stateOf(app.productId, modelData.id)
                                artWidth: 340; artHeight: 192
                                glyph: "puzzle"
                                title: modelData.title || modelData.id
                                subtitle: [app.sizeOf(modelData.bytes), st === "installed" ? "Installiert" : st === "downloading" ? Math.round(store.progress * 100) + " %"
                                           : st === "queued" ? "Wartet" : productView.p.installed ? "Herunterladen" : "Erst das Spiel laden"].filter(x => x).join(" · ")
                                badge: st === "installed" ? "Installiert" : ""
                                progress: st === "downloading" ? store.progress : -1
                                focused: app.active && app.pZone === "dlc" && app.pIdx === index
                                onTapped: { app.pZone = "dlc"; app.pScroll = 1; if (app.pIdx === index) app.activateDlc(modelData); else app.pIdx = index }
                            }
                        }
                    }
                }
                Column {
                    visible: app.pMedia.length > 0
                    spacing: 18
                    Text { text: "Medien"; color: Theme.text; font { family: Theme.font; pixelSize: 30; weight: Font.Medium } }
                    Row {
                        spacing: 22
                        Repeater {
                            model: app.pMedia
                            delegate: PsCard {
                                required property int index
                                required property var modelData
                                artWidth: 340; artHeight: 192
                                image: modelData
                                focused: app.active && app.pZone === "media" && app.pIdx === index
                                onTapped: { app.pZone = "media"; app.pScroll = 1; app.pIdx = index; app.viewer = index }
                            }
                        }
                    }
                }
                Column {
                    spacing: 18
                    Text { text: "Spieldetails"; color: Theme.text; font { family: Theme.font; pixelSize: 30; weight: Font.Medium } }
                    Grid {
                        columns: 2
                        columnSpacing: 80
                        rowSpacing: 12
                        Repeater {
                            model: [["Titel-ID", productView.p.id], ["Version", app.version(productView.p.version)], ["Größe", app.sizeOf(productView.p.bytes)],
                                    ["Region", productView.p.region], ["Herausgeber", productView.p.publisher], ["Genre", productView.p.genre],
                                    ["Erschienen", productView.p.year], ["Jugendschutzstufe", productView.p.parental >= 0 ? "" + productView.p.parental : ""],
                                    ["Content-ID", productView.p.contentId]].filter(x => x[1])
                            delegate: Row {
                                required property var modelData
                                spacing: 24
                                Text { width: 260; text: modelData[0]; color: Theme.textMuted; font { family: Theme.font; pixelSize: 23 } }
                                Text { width: 520; text: modelData[1]; elide: Text.ElideRight; color: Theme.text; font { family: Theme.font; pixelSize: 23 } }
                            }
                        }
                    }
                }
            }
        }
        // Optionen ("…"): Menü neben dem Knopf
        Rectangle {
            id: menu
            visible: opacity > 0
            opacity: app.menuOpen ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.fast } }
            readonly property point at: pMore.mapToItem(productView, pMore.width + 24, -20)
            x: at.x; y: Math.min(at.y, app.height - height - 40)
            width: 480
            height: menuCol.implicitHeight + 24
            radius: 18
            color: Theme.menu
            border.width: 1; border.color: Theme.panelLine
            scale: app.menuOpen ? 1 : 0.96
            transformOrigin: Item.TopLeft
            Behavior on scale { NumberAnimation { duration: Theme.fast; easing.type: Theme.ease } }
            Column {
                id: menuCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                Repeater {
                    model: app.menuItems
                    delegate: Rectangle {
                        required property int index
                        required property var modelData
                        width: parent.width; height: 66; radius: 12
                        color: app.menuIdx === index ? "white" : "transparent"
                        Behavior on color { ColorAnimation { duration: Theme.fast } }
                        Text {
                            anchors { left: parent.left; leftMargin: 22; verticalCenter: parent.verticalCenter }
                            text: modelData.label
                            color: app.menuIdx === index ? Theme.textOnLight : Theme.text
                            font { family: Theme.font; pixelSize: 25 }
                        }
                        TapHandler { onTapped: { app.menuIdx = index; app.menuAct(modelData) } }
                    }
                }
            }
        }
        Item {   // ○ zurück (Touch): oben links
            x: Theme.margin - 20; y: app.topInset - 10
            width: 72; height: 72
            IconButton { anchors.centerIn: parent; glyph: "close"; onTapped: app.closeProduct() }
        }
    }

    // Bild im Vollbild
    Rectangle {
        anchors.fill: parent
        z: 20
        color: "black"
        opacity: app.viewer >= 0 ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Theme.normal } }
        Image { anchors.fill: parent; anchors.margins: 40; fillMode: Image.PreserveAspectFit; source: app.viewer >= 0 ? app.pMedia[app.viewer] : ""; asynchronous: true; smooth: true }
        TapHandler { onTapped: app.viewer = -1 }
    }
}
