import QtQuick
import Phoenix

// Zeile in Menüs und Panels (Optionen, Kontrollzentrum, Spielstände): Text, optional eine zweite Zeile, Fokus-Hervorhebung
// ("lit", vom Controller) und Tippen. "enabled: false" graut aus und ignoriert Tippen.
Rectangle {
    id: btn
    property string label: ""
    property string detail: ""
    property bool lit: false
    property bool danger: false
    signal clicked()
    width: parent ? parent.width : 400
    height: detail ? 92 : 76
    radius: Theme.radius
    color: lit ? Qt.rgba(1, 1, 1, 0.14) : tap.pressed ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(1, 1, 1, 0.04)
    opacity: enabled ? 1 : 0.45
    Behavior on color { ColorAnimation { duration: Theme.fast } }
    FocusFrame { shown: btn.lit; gap: 3 }
    Column {
        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 24; rightMargin: 24 }
        spacing: 4
        Text {
            width: parent.width
            text: btn.label
            elide: Text.ElideRight
            color: btn.danger ? "#ff9a9a" : Theme.text
            font { family: Theme.font; pixelSize: 28; weight: btn.lit ? Font.Medium : Font.Normal }
        }
        Text {
            visible: btn.detail !== ""
            width: parent.width
            text: btn.detail
            elide: Text.ElideRight
            color: Theme.textMuted
            font { family: Theme.font; pixelSize: 21 }
        }
    }
    TapHandler { id: tap; enabled: btn.enabled; onTapped: btn.clicked() }
}
