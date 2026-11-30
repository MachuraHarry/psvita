import QtQuick
import Nativ

// Reiter "Store", angelehnt an den PS5 Store: großes Motiv des gewählten Spiels, darunter die Cover,
// darunter die Erweiterungen. Kreuz spielt oder lädt. Löschen ist der zweite Knopf, Abbrechen
// während ein Download läuft. ↑ aus den Covern geht in die obere Leiste.
Item {
    id: page
    property bool active: true
    property real topInset: 0
    property int idx: 0
    property int dlcIdx: 0
    property int actionIdx: 0         // 0 = Spielen/Herunterladen, 1 = Löschen
    property string selectedId: ""
    property string zone: "covers"    // covers -> action -> dlc
    // revision steigt, wenn der Katalog oder ein Cover vom Laptop da ist
    readonly property var current: {
        store.revision
        if (!store.count || idx < 0) return ({})
        return store.get(Math.min(idx, store.count - 1))
    }

    signal confirmRemove(string id, string title, string dlc)
    signal launchGame(string id)

    function dlcs() { return current.dlcs || [] }
    function showProduct(id) { for (let i = 0; i < store.count; i++) if (store.get(i).id === id) { selectGame(i); zone = "action"; return } }

    function selectGame(i) {
        if (!store.count) return
        const next = Math.max(0, Math.min(store.count - 1, i))
        if (next !== idx) { dlcIdx = 0; actionIdx = 0 }
        idx = next
    }
    function downloadingThis() {
        return store.busy && store.activeId === (current.id || "") &&
               (store.operation === "install" || store.operation === "install-dlc")
    }
    function buttonCount() { return (current.installed || downloadingThis()) ? 2 : 1 }
    function clampAction() { if (actionIdx > 0 && actionIdx >= buttonCount()) actionIdx = 0 }
    function hasKeyart() {
        const k = current.keyart
        if (k === undefined || k === null) return false
        const s = "" + k
        return s !== "" && s !== "undefined"
    }
    function remember() {
        if (!store.count || idx < 0) return
        const id = store.get(Math.min(idx, store.count - 1)).id || ""
        if (id) selectedId = id
    }
    function restore() {
        if (!selectedId || !store.count) {
            if (idx >= store.count) idx = Math.max(0, store.count - 1)
            return
        }
        for (let i = 0; i < store.count; i++) {
            if (store.get(i).id === selectedId) {
                if (idx !== i) idx = i
                return
            }
        }
    }
    function key(k) {
        if (!store.count) return !(k === Qt.Key_Up || k === Qt.Key_Escape || k === Qt.Key_Back)
        if (zone === "covers") {
            if (k === Qt.Key_Left) { selectGame(idx - 1); return true }
            if (k === Qt.Key_Right) { selectGame(idx + 1); return true }
            if (k === Qt.Key_Down) { zone = "action"; actionIdx = 0; return true }
            if (k === Qt.Key_Return || k === Qt.Key_Enter) { primary(); return true }
            return false
        }
        if (zone === "action") {
            clampAction()
            if (k === Qt.Key_Up || k === Qt.Key_Escape || k === Qt.Key_Back) { zone = "covers"; return true }
            if (k === Qt.Key_Down) { if (dlcs().length) zone = "dlc"; return true }
            if (k === Qt.Key_Left) { actionIdx = Math.max(0, actionIdx - 1); return true }
            if (k === Qt.Key_Right) { actionIdx = Math.min(buttonCount() - 1, actionIdx + 1); return true }
            if (k === Qt.Key_Return || k === Qt.Key_Enter) {
                if (actionIdx === 1) secondary(); else primary()
                return true
            }
            return false
        }
        if (k === Qt.Key_Left) { dlcIdx = Math.max(0, dlcIdx - 1); revealDlc(); return true }
        if (k === Qt.Key_Right) { dlcIdx = Math.min(dlcs().length - 1, dlcIdx + 1); revealDlc(); return true }
        if (k === Qt.Key_Up || k === Qt.Key_Escape || k === Qt.Key_Back) { zone = "action"; return true }
        if (k === Qt.Key_Return || k === Qt.Key_Enter) { activateDlc(); return true }
        return false
    }
    function primary() {
        if (store.busy || !current.id) return
        if (current.installed) launchGame(current.id)
        else store.install(current.id)
    }
    function removeGame() {
        if (store.busy || !current.installed || !current.id) return
        confirmRemove(current.id, current.title || current.id, "")
    }
    function secondary() {
        if (downloadingThis()) store.cancel()
        else removeGame()
    }
    function activateDlc() {
        if (store.busy || !current.id) return
        if (!current.installed) { primary(); return }
        const d = dlcs()[dlcIdx]
        if (!d) return
        if (d.installed) confirmRemove(current.id, d.title || d.id, d.id)
        else store.installDlc(current.id, d.id)
    }
    function sizeOf(n) {
        if (!n) return ""
        if (n >= 1024 * 1024 * 1024) return (n / (1024 * 1024 * 1024)).toFixed(1) + " GB"
        if (n >= 1024 * 1024) return Math.max(1, Math.round(n / (1024 * 1024))) + " MB"
        if (n >= 1024) return Math.max(1, Math.round(n / 1024)) + " KB"
        return n + " B"
    }
    function metaLine() {
        const c = current
        if (!c.id) return ""
        const parts = []
        let v = c.version || ""
        if (v.charAt(0) === ".") v = "0" + v
        if (v) parts.push("Version " + v)
        const sz = sizeOf(c.bytes)
        if (sz) parts.push(sz)
        if (c.installed) parts.push("Auf dem Tablet")
        const n = (c.dlcs || []).length
        if (n === 1) parts.push("1 Erweiterung")
        else if (n > 1) parts.push(n + " Erweiterungen")
        return parts.join("   ·   ")
    }
    function primaryLabel() {
        if (downloadingThis())
            return store.progress > 0 ? Math.round(store.progress * 100) + " %" : "Bitte warten…"
        return current.installed ? "Spielen" : "Herunterladen"
    }
    function revealDlc() {
        const item = dlcRep.itemAt(dlcIdx)
        if (!item) return
        const x = item.x + dlcRow.x
        const margin = Theme.margin
        if (x < dlcFlick.contentX) dlcFlick.contentX = x
        else if (x + item.width > dlcFlick.contentX + dlcFlick.width - margin)
            dlcFlick.contentX = Math.max(0, x + item.width - dlcFlick.width + margin)
    }

    onActiveChanged: if (active) store.refresh()
    onIdxChanged: { remember(); clampAction() }
    onDlcIdxChanged: revealDlc()
    Connections {
        target: store
        function onRevisionChanged() { page.restore(); page.clampAction() }
        function onStateChanged() { page.clampAction() }
    }

    Column {
        id: body
        visible: store.count > 0
        anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: page.topInset + 8 }
        spacing: 26

        // Motiv des gewählten Spiels, Text und Knopf unten links (PS5 Store: Featured-Banner)
        Item {
            width: parent.width
            height: 420
            Rectangle {
                id: banner
                x: Theme.rowIndent
                width: parent.width - Theme.rowIndent - Theme.margin
                height: parent.height
                radius: 18
                clip: true
                gradient: Gradient {
                    GradientStop { position: 0; color: Theme.tileTop }
                    GradientStop { position: 1; color: Theme.tileBottom }
                }
                Image {
                    id: art
                    anchors.fill: parent
                    anchors.margins: -24
                    source: page.current.background || ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    smooth: true
                    opacity: page.hasKeyart() ? 1 : 0.42
                    visible: status === Image.Ready
                    SequentialAnimation on scale {
                        running: art.status === Image.Ready
                        loops: Animation.Infinite
                        NumberAnimation { from: 1.0; to: 1.05; duration: 18000; easing.type: Easing.InOutSine }
                        NumberAnimation { from: 1.05; to: 1.0; duration: 18000; easing.type: Easing.InOutSine }
                    }
                }
                Image {
                    anchors { right: parent.right; rightMargin: 64; verticalCenter: parent.verticalCenter }
                    width: 260; height: 260
                    source: page.current.icon || ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    smooth: true
                    visible: !page.hasKeyart() && status === Image.Ready
                }
                // Abdunkeln nach links und unten, damit Titel und Knopf auf dem Motiv lesbar bleiben
                Row {
                    anchors.fill: parent
                    visible: art.status === Image.Ready
                    spacing: 0
                    Repeater {
                        model: 28
                        Rectangle {
                            required property int index
                            width: banner.width / 28 + 1
                            height: banner.height
                            color: Qt.rgba(0.004, 0.016, 0.06, Math.max(0, 0.90 - index * 0.048))
                        }
                    }
                }
                Rectangle {
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                    height: parent.height * 0.62
                    gradient: Gradient {
                        GradientStop { position: 0; color: "#0001040f" }
                        GradientStop { position: 1; color: "#e601040f" }
                    }
                }
                Rectangle {
                    anchors.fill: parent
                    radius: parent.radius
                    color: "transparent"
                    border.width: 1
                    border.color: Theme.tileBorder
                }

                Column {
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 36 }
                    spacing: 14
                    Text {
                        id: title
                        text: page.current.title || page.current.id || ""
                        color: Theme.text
                        width: Math.min(980, parent.width)
                        fontSizeMode: Text.HorizontalFit
                        minimumPixelSize: 36
                        elide: Text.ElideRight
                        font { family: Theme.font; pixelSize: 64; weight: Font.Bold }
                        onTextChanged: titleIn.restart()
                        ParallelAnimation {
                            id: titleIn
                            NumberAnimation { target: title; property: "opacity"; from: 0; to: 1; duration: Theme.normal; easing.type: Easing.OutCubic }
                            NumberAnimation { target: title; property: "x"; from: 24; to: 0; duration: Theme.normal; easing.type: Easing.OutCubic }
                        }
                    }
                    Text {
                        text: page.metaLine()
                        color: Theme.textMuted
                        font { family: Theme.font; pixelSize: 24; weight: Font.Light }
                    }
                    Row {
                        spacing: 18
                        Item {
                            id: primaryBtn
                            width: Math.max(300, primaryText.implicitWidth + 72)
                            height: 76
                            opacity: store.busy && !page.downloadingThis() ? 0.45 : 1
                            scale: primaryTap.pressed ? 0.97 : 1.0
                            Behavior on scale { NumberAnimation { duration: Theme.fast } }
                            Rectangle {
                                anchors.fill: parent
                                radius: 14
                                clip: true
                                color: primaryTap.pressed ? "#d8e2f5" : "white"
                                Rectangle {
                                    visible: page.downloadingThis() && store.progress > 0
                                    width: parent.width * store.progress
                                    height: parent.height
                                    color: "#c5d2ea"
                                }
                                Text {
                                    id: primaryText
                                    anchors.centerIn: parent
                                    text: page.primaryLabel()
                                    color: "#0a1430"
                                    font { family: Theme.font; pixelSize: 28; weight: Font.DemiBold }
                                }
                                TapHandler {
                                    id: primaryTap
                                    onTapped: { page.zone = "action"; page.actionIdx = 0; page.primary() }
                                }
                            }
                            FocusFrame { shown: page.active && page.zone === "action" && page.actionIdx === 0; gap: 6 }
                        }
                        Item {
                            visible: page.current.installed || page.downloadingThis()
                            width: visible ? Math.max(220, deleteText.implicitWidth + 64) : 0
                            height: 76
                            scale: deleteTap.pressed ? 0.97 : 1.0
                            Behavior on scale { NumberAnimation { duration: Theme.fast } }
                            Rectangle {
                                anchors.fill: parent
                                radius: 14
                                color: Qt.rgba(1, 1, 1, deleteTap.pressed ? 0.28 : 0.16)
                                border.width: 2
                                border.color: Qt.rgba(1, 1, 1, 0.30)
                                Text {
                                    id: deleteText
                                    anchors.centerIn: parent
                                    text: page.downloadingThis() ? "Abbrechen" : "Löschen"
                                    color: Theme.text
                                    font { family: Theme.font; pixelSize: 28; weight: Font.DemiBold }
                                }
                                TapHandler {
                                    id: deleteTap
                                    onTapped: { page.zone = "action"; page.actionIdx = 1; page.secondary() }
                                }
                            }
                            FocusFrame { shown: page.active && page.zone === "action" && page.actionIdx === 1; gap: 6 }
                        }
                    }
                    Text {
                        visible: page.downloadingThis() && store.label !== ""
                        text: store.label
                        width: 720
                        elide: Text.ElideMiddle
                        color: Theme.textMuted
                        font { family: Theme.font; pixelSize: 18 }
                    }
                }
            }
        }

        Item {
            visible: store.error !== ""
            width: parent.width
            height: errText.implicitHeight
            Text {
                id: errText
                x: Theme.rowIndent
                text: store.error
                color: "#ff8d8d"
                font { family: Theme.font; pixelSize: Theme.fontSmall }
            }
        }

        Item {
            width: parent.width
            height: gamesLabel.implicitHeight
            Text {
                id: gamesLabel
                x: Theme.rowIndent
                text: "Spiele"
                color: Theme.text
                font { family: Theme.font; pixelSize: 26 }
            }
        }
        ListView {
            id: games
            width: parent.width
            height: 220
            leftMargin: Theme.rowIndent
            rightMargin: Theme.margin
            orientation: ListView.Horizontal
            spacing: 22
            model: store
            clip: true
            currentIndex: page.idx
            keyNavigationEnabled: false
            highlightRangeMode: ListView.ApplyRange
            preferredHighlightBegin: Theme.rowIndent
            preferredHighlightEnd: Math.max(Theme.rowIndent + 1, width - Theme.margin - 188)
            highlightMoveDuration: Theme.normal
            boundsBehavior: Flickable.StopAtBounds
            delegate: Item {
                id: cover
                required property int index
                required property var model
                width: 156
                height: games.height
                Column {
                    spacing: 10
                    Item {
                        width: 156; height: 156
                        scale: cover.index === page.idx ? 1.04 : 1.0
                        transformOrigin: Item.Top
                        Behavior on scale { NumberAnimation { duration: Theme.fast; easing.type: Easing.OutCubic } }
                        Rectangle {
                            id: card
                            anchors.fill: parent
                            radius: Theme.radius
                            clip: true
                            opacity: cover.index === page.idx ? 1 : 0.62
                            Behavior on opacity { NumberAnimation { duration: Theme.fast } }
                            gradient: Gradient {
                                GradientStop { position: 0; color: Theme.tileTop }
                                GradientStop { position: 1; color: Theme.tileBottom }
                            }
                            Image {
                                anchors.fill: parent
                                source: cover.model.icon || ""
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                smooth: true; mipmap: true
                                visible: status === Image.Ready
                            }
                            Text {
                                visible: !(cover.model.icon)
                                anchors.centerIn: parent
                                text: (cover.model.title || cover.model.gameId || "?").charAt(0).toUpperCase()
                                color: Qt.rgba(1, 1, 1, 0.55)
                                font { family: Theme.font; pixelSize: 54; weight: Font.Light }
                            }
                            Rectangle {
                                visible: cover.model.installed
                                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                                height: 28
                                color: Qt.rgba(0.01, 0.04, 0.12, 0.78)
                                Text {
                                    anchors.centerIn: parent
                                    text: "Installiert"
                                    color: Theme.text
                                    font { family: Theme.font; pixelSize: 14; weight: Font.Medium }
                                }
                            }
                        }
                        FocusFrame { shown: page.active && page.zone === "covers" && cover.index === page.idx }
                    }
                    Text {
                        width: 156
                        text: cover.model.title || cover.model.gameId
                        wrapMode: Text.WordWrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                        color: cover.index === page.idx ? Theme.text : Theme.textMuted
                        font { family: Theme.font; pixelSize: 18; weight: cover.index === page.idx ? Font.Medium : Font.Normal }
                    }
                }
                TapHandler {
                    onTapped: {
                        if (page.idx === cover.index && page.zone === "covers") page.primary()
                        else { page.selectGame(cover.index); page.zone = "covers" }
                    }
                }
            }
        }

        Item {
            width: parent.width
            height: page.dlcs().length ? dlcBlock.height : 0
            visible: page.dlcs().length > 0
            Column {
                id: dlcBlock
                width: parent.width
                spacing: 16
                Item {
                    width: parent.width
                    height: dlcLabel.implicitHeight
                    Text {
                        id: dlcLabel
                        x: Theme.rowIndent
                        text: "Erweiterungen"
                        color: Theme.text
                        font { family: Theme.font; pixelSize: 26 }
                    }
                }
                Flickable {
                    id: dlcFlick
                    width: parent.width
                    height: 158
                    contentWidth: dlcRow.width + Theme.rowIndent + Theme.margin
                    clip: true
                    flickableDirection: Flickable.HorizontalFlick
                    boundsBehavior: Flickable.StopAtBounds
                    Row {
                        id: dlcRow
                        x: Theme.rowIndent
                        spacing: 18
                        Repeater {
                            id: dlcRep
                            model: page.current.dlcs || []
                            delegate: Item {
                                id: dlc
                                required property int index
                                required property var modelData
                                width: 360
                                height: 150
                                scale: page.zone === "dlc" && index === page.dlcIdx ? 1.03 : 1.0
                                transformOrigin: Item.Center
                                Behavior on scale { NumberAnimation { duration: Theme.fast; easing.type: Easing.OutCubic } }
                                Rectangle {
                                    anchors.fill: parent
                                    radius: Theme.radius
                                    clip: true
                                    opacity: page.zone !== "dlc" || index === page.dlcIdx ? 1 : 0.62
                                    gradient: Gradient {
                                        GradientStop { position: 0; color: Qt.lighter(Theme.tileTop, 1.12) }
                                        GradientStop { position: 1; color: Theme.tileBottom }
                                    }
                                    border.width: 1
                                    border.color: Theme.tileBorder
                                    Text {
                                        anchors { right: parent.right; rightMargin: 18; verticalCenter: parent.verticalCenter }
                                        text: (dlc.modelData.title || dlc.modelData.id || "?").charAt(0).toUpperCase()
                                        color: Qt.rgba(1, 1, 1, 0.16)
                                        font { family: Theme.font; pixelSize: 78; weight: Font.Light }
                                    }
                                    Column {
                                        anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 20; rightMargin: 72; topMargin: 18 }
                                        spacing: 6
                                        Text {
                                            width: parent.width
                                            text: dlc.modelData.title || dlc.modelData.id
                                            color: Theme.text
                                            wrapMode: Text.WordWrap
                                            maximumLineCount: 2
                                            elide: Text.ElideRight
                                            font { family: Theme.font; pixelSize: 24; weight: Font.Medium }
                                        }
                                        Text {
                                            text: {
                                                const sz = page.sizeOf(dlc.modelData.bytes)
                                                const state = dlc.modelData.installed ? "Installiert" : "Nicht geladen"
                                                return sz ? sz + "   ·   " + state : state
                                            }
                                            color: Theme.textMuted
                                            font { family: Theme.font; pixelSize: 18 }
                                        }
                                    }
                                    Rectangle {
                                        visible: page.zone === "dlc" && dlc.index === page.dlcIdx
                                        anchors { right: parent.right; bottom: parent.bottom; margins: 14 }
                                        width: dlcChip.implicitWidth + 28
                                        height: 36
                                        radius: 8
                                        color: page.current.installed ? "white" : Qt.rgba(1, 1, 1, 0.18)
                                        Text {
                                            id: dlcChip
                                            anchors.centerIn: parent
                                            text: dlc.modelData.installed ? "Löschen" : (page.current.installed ? "Laden" : "Spiel zuerst")
                                            color: page.current.installed ? "#0a1430" : Theme.textMuted
                                            font { family: Theme.font; pixelSize: 18; weight: Font.DemiBold }
                                        }
                                    }
                                }
                                FocusFrame { shown: page.active && page.zone === "dlc" && dlc.index === page.dlcIdx; gap: 6 }
                                TapHandler {
                                    onTapped: {
                                        page.zone = "dlc"
                                        if (page.dlcIdx === dlc.index) page.activateDlc()
                                        else page.dlcIdx = dlc.index
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    Column {
        visible: store.count === 0
        anchors { left: parent.left; leftMargin: Theme.rowIndent; verticalCenter: parent.verticalCenter }
        spacing: 16
        Text {
            text: "Store"
            color: Theme.text
            font { family: Theme.font; pixelSize: 84; weight: Font.Bold }
        }
        Text {
            text: store.revision === 0 && !store.error ? "Verbinde…" : (store.error || "Auf dem Laptop ist noch kein Spiel im Store.")
            color: store.error ? "#ff8d8d" : Theme.textMuted
            font { family: Theme.font; pixelSize: Theme.fontBody; weight: Font.Light }
        }
    }
}
