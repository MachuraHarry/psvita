import QtQuick
import QtQuick.Layouts
import Phoenix

// Obere Leiste wie bei der PS5: links die Reiter "Spiele" und "Medien", rechts Suche, Einstellungen, Profil (mit
// grünem Online-Punkt, öffnet das Kontrollzentrum), Akku und Uhr. Benachrichtigungen und Strom liegen im
// Kontrollzentrum. Controller: focusIndex 0-1 Reiter, 2 Suche, 3 Einstellungen, 4 Profil; -1 = Fokus woanders.
Item {
    id: bar
    property real fps: 0
    property int section: 0          // 0 = Spiele, 1 = Medien
    property int focusIndex: -1
    readonly property var tabs: ["Spiele", "Medien"]
    readonly property int icons: tabs.length   // Suche, Einstellungen, Profil folgen den Reitern
    readonly property int count: icons + 3
    signal sectionPicked(int index)
    signal searchTapped()
    signal settingsTapped()
    signal profileTapped()
    height: 120

    Row {
        id: tabRow
        anchors { left: parent.left; leftMargin: Theme.margin; verticalCenter: parent.verticalCenter }
        spacing: 52
        Repeater {
            id: tabRep
            model: bar.tabs
            delegate: Text {
                required property int index
                required property string modelData
                text: modelData
                color: index === bar.section ? Theme.text : Theme.textMuted
                font { family: Theme.font; pixelSize: 34; weight: index === bar.section ? Font.Medium : Font.Light }
                Behavior on color { ColorAnimation { duration: Theme.fast } }
                Item { anchors.fill: parent; anchors.margins: -12; anchors.leftMargin: -18; anchors.rightMargin: -18; FocusFrame { shown: bar.focusIndex === index; baseRadius: 12; gap: 0 } }
                TapHandler { onTapped: bar.sectionPicked(index) }
            }
        }
    }

    // Unterstrich des aktiven Reiters: gleitet beim Wechsel zum neuen Reiter (Breite passt sich an)
    Rectangle {
        readonly property Item target: tabRep.count > bar.section ? tabRep.itemAt(bar.section) : null
        x: tabRow.x + (target ? target.x : 0)
        y: tabRow.y + (target ? target.y + target.height + 8 : 0)
        width: target ? target.width : 0
        height: 3; radius: 1.5
        color: Theme.text
        Behavior on x { NumberAnimation { duration: Theme.normal; easing.type: Theme.ease } }
        Behavior on width { NumberAnimation { duration: Theme.normal; easing.type: Theme.ease } }
    }

    RowLayout {
        anchors { right: parent.right; rightMargin: Theme.margin; verticalCenter: parent.verticalCenter }
        spacing: 26

        Text {   // Entwicklung: Messwert
            visible: probe.indexOf("fps") >= 0
            text: Math.round(bar.fps) + " fps"
            color: Theme.textMuted
            font { family: Theme.font; pixelSize: Theme.fontSmall }
        }
        IconButton { glyph: "search"; focused: bar.focusIndex === bar.icons; onTapped: bar.searchTapped() }
        IconButton { glyph: "settings"; focused: bar.focusIndex === bar.icons + 1; onTapped: bar.settingsTapped() }
        Item {   // Profil: runder Avatar mit Initiale und Online-Punkt (öffnet das Kontrollzentrum)
            Layout.leftMargin: 8
            width: 56; height: 56
            Rectangle {
                anchors.fill: parent
                radius: width / 2
                gradient: Gradient {
                    GradientStop { position: 0; color: Theme.fireOrange }
                    GradientStop { position: 1; color: Theme.fireRed }
                }
                Text { anchors.centerIn: parent; text: "N"; color: "white"; font { family: Theme.font; pixelSize: 25; weight: Font.Medium } }
            }
            Rectangle {
                anchors { right: parent.right; bottom: parent.bottom; rightMargin: -2; bottomMargin: -2 }
                width: 18; height: 18; radius: 9
                color: Theme.online
                border.width: 3; border.color: Theme.bgBottom
            }
            FocusFrame { shown: bar.focusIndex === bar.icons + 2; baseRadius: 28; gap: 4 }
            TapHandler { onTapped: bar.profileTapped() }
        }
        Row {   // Akku (das Tablet hat einen, die PS5 nicht): klein und ruhig neben der Uhr
            Layout.leftMargin: 14
            visible: systemStatus.battery >= 0
            spacing: 6
            Glyph {
                anchors.verticalCenter: parent.verticalCenter
                name: "battery"; size: 28
                color: systemStatus.battery <= 15 && !systemStatus.charging ? Theme.danger : Theme.textMuted
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: systemStatus.battery + " %" + (systemStatus.charging ? " ⚡" : "")
                color: systemStatus.battery <= 15 && !systemStatus.charging ? Theme.danger : Theme.textMuted
                font { family: Theme.font; pixelSize: 21 }
            }
        }
        Text {
            id: clock
            Layout.leftMargin: 14
            color: Theme.text
            font { family: Theme.font; pixelSize: 32; weight: Font.Light }
            function update() { text = Qt.formatTime(new Date(), "HH:mm") }
            Component.onCompleted: update()
            Timer { interval: 1000; running: true; repeat: true; onTriggered: clock.update() }
        }
    }
}
