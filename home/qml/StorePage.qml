import QtQuick
import Nativ

// Reiter "Store": fertige Spiele aus dem lokalen Store laden oder löschen. Kein Entschlüsseln auf dem Tablet.
Item {
    id: page
    property bool active: true
    property real topInset: 0
    property int idx: 0
    property int dlcIdx: -1          // -1 = das Spiel selbst, sonst ein DLC der Zeile
    readonly property var current: store.count ? store.get(idx) : ({})

    signal confirmRemove(string id, string title, string dlc)

    function dlcs() { return current.dlcs || [] }
    function key(k) {
        if (!store.count) return k === Qt.Key_Return
        if (k === Qt.Key_Down) { idx = Math.min(store.count - 1, idx + 1); dlcIdx = -1; return true }
        if (k === Qt.Key_Up) {
            if (idx > 0) { idx--; dlcIdx = -1; return true }
            return false
        }
        if (k === Qt.Key_Right) { dlcIdx = Math.min(dlcs().length - 1, dlcIdx + 1); return true }
        if (k === Qt.Key_Left) { dlcIdx = Math.max(-1, dlcIdx - 1); return true }
        if (k === Qt.Key_Return || k === Qt.Key_Enter) { activate(); return true }
        return false
    }
    function activate() {
        if (store.busy || !current.id) return
        if (dlcIdx >= 0) {
            const d = dlcs()[dlcIdx]
            if (!d) return
            if (d.installed) confirmRemove(current.id, d.title || d.id, d.id)
            else store.installDlc(current.id, d.id)
            return
        }
        if (current.installed) confirmRemove(current.id, current.title || current.id, "")
        else store.install(current.id)
    }
    function sizeOf(n) {
        if (!n) return ""
        if (n >= 1024 * 1024 * 1024) return (n / (1024 * 1024 * 1024)).toFixed(1) + " GB"
        return Math.max(1, Math.round(n / (1024 * 1024))) + " MB"
    }

    onActiveChanged: if (active) store.refresh()

    Text {
        anchors { left: parent.left; leftMargin: Theme.rowIndent; top: parent.top; topMargin: page.topInset + 28 }
        text: "Store"
        color: Theme.text
        font { family: Theme.font; pixelSize: 48; weight: Font.DemiBold }
    }
    Text {
        id: hint
        anchors { left: parent.left; leftMargin: Theme.rowIndent; top: parent.top; topMargin: page.topInset + 88 }
        width: parent.width - Theme.rowIndent * 2
        text: {
            const d = page.dlcIdx >= 0 ? page.dlcs()[page.dlcIdx] : null
            const dlc = d ? ("\nDLC " + (d.title || d.id) + (d.installed ? " ist geladen" : " laden")) : ""
            return (store.error ? store.error : (store.busy ? (store.label || "Verbinde…") : "Kreuz installiert oder löscht. Links und rechts wählen ein DLC.")) + dlc
        }
        color: store.error ? "#ff8d8d" : Theme.textMuted
        wrapMode: Text.WordWrap
        font { family: Theme.font; pixelSize: Theme.fontSmall }
    }
    Rectangle {
        visible: store.busy
        anchors { left: hint.left; top: hint.bottom; topMargin: 10 }
        width: Math.max(8, (parent.width - Theme.rowIndent * 2) * store.progress)
        height: 4; radius: 2
        color: Theme.accent
    }

    Flickable {
        id: list
        anchors { left: parent.left; right: parent.right; top: hint.bottom; topMargin: 28; bottom: parent.bottom }
        anchors.leftMargin: Theme.rowIndent
        anchors.rightMargin: Theme.margin
        contentHeight: rows.height
        clip: true
        Column {
            id: rows
            width: list.width
            spacing: 14
        Repeater {
            model: store
            delegate: Item {
            required property int index
            required property string gameId
            required property string title
            required property string version
            required property double bytes
            required property bool installed
            required property var dlcs
            width: rows.width
            height: 92
            Rectangle {
                anchors.fill: parent
                radius: Theme.radius
                color: index === page.idx ? Theme.tileTop : Theme.tileBottom
                border.width: 1
                border.color: index === page.idx ? Theme.accentSoft : Theme.tileBorder
            }
            Column {
                anchors { left: parent.left; leftMargin: 22; verticalCenter: parent.verticalCenter; right: action.left; rightMargin: 16 }
                spacing: 4
                Text {
                    text: title || gameId
                    color: Theme.text
                    font { family: Theme.font; pixelSize: Theme.fontBody; weight: Font.DemiBold }
                    elide: Text.ElideRight
                    width: parent.width
                }
                Text {
                    text: (version || "") + "  " + page.sizeOf(bytes)
                          + (dlcs && dlcs.length ? "  ·  " + dlcs.length + " DLC" : "")
                    color: Theme.textMuted
                    font { family: Theme.font; pixelSize: Theme.fontSmall }
                }
            }
            Text {
                id: action
                anchors { right: parent.right; rightMargin: 22; verticalCenter: parent.verticalCenter }
                text: installed ? "Installiert" : "Laden"
                color: installed ? Theme.accentSoft : Theme.text
                font { family: Theme.font; pixelSize: Theme.fontSmall }
            }
            TapHandler { onTapped: { page.idx = index; page.dlcIdx = -1; page.activate() } }
            }
        }
        }
    }
}
