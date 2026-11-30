import QtQuick
import QtQuick.Layouts
import Nativ

// Obere Leiste im Stil der PS5: links die Reiter (Spiele / Medien / Bibliothek / Store), rechts Suche, Einstellungen, Profil
// (öffnet das Schnellmenü) und Uhr. Mit dem Controller ist die Leiste eine eigene Zone: focusIndex 0-2 Reiter,
// 3 Suche, 4 Benachrichtigungen, 5 Einstellungen, 6 Strom, 7 Profil; -1 = Fokus woanders.
Item {
    id: bar
    property real fps: 0
    property int section: 0          // 0 = Spiele, 1 = Medien, 2 = Bibliothek, 3 = Store
    property int focusIndex: -1
    readonly property var tabs: ["Spiele", "Medien", "Bibliothek", "Store"]
    readonly property int icons: tabs.length   // Suche, Glocke, Einstellungen, Strom, Profil folgen den Reitern
    signal sectionPicked(int index)
    signal searchTapped()
    signal settingsTapped()
    signal powerTapped()
    signal profileTapped()
    signal bellTapped()
    height: 120

    Row {
        id: tabRow
        anchors { left: parent.left; leftMargin: Theme.margin; verticalCenter: parent.verticalCenter }
        spacing: 48
        Repeater {
            id: tabRep
            model: bar.tabs
            delegate: Text {
                required property int index
                required property string modelData
                text: modelData
                color: index === bar.section ? Theme.text : Theme.textMuted
                opacity: index === bar.section ? 1.0 : 0.75
                font { family: Theme.font; pixelSize: 34; weight: index === bar.section ? Font.DemiBold : Font.Light }
                Behavior on color { ColorAnimation { duration: Theme.fast } }
                Item { anchors.fill: parent; anchors.margins: -10; FocusFrame { shown: bar.focusIndex === index; baseRadius: 10 } }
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
        opacity: 0.9
        Behavior on x { NumberAnimation { duration: Theme.normal; easing.type: Easing.OutCubic } }
        Behavior on width { NumberAnimation { duration: Theme.normal; easing.type: Easing.OutCubic } }
    }

    RowLayout {
        anchors { right: parent.right; rightMargin: Theme.margin; verticalCenter: parent.verticalCenter }
        spacing: 40

        Text {   // Entwicklung: Messwert, kommt später weg
            visible: probe.indexOf("fps") >= 0
            text: Math.round(bar.fps) + " fps"
            color: Theme.textMuted
            font { family: Theme.font; pixelSize: Theme.fontSmall }
        }
        IconButton { glyph: "search"; onTapped: bar.searchTapped(); FocusFrame { shown: bar.focusIndex === bar.icons; baseRadius: 26 } }
        IconButton {   // Benachrichtigungen, mit Zähler der ungelesenen
            glyph: "bell"
            onTapped: bar.bellTapped()
            FocusFrame { shown: bar.focusIndex === bar.icons + 1; baseRadius: 26 }
            Rectangle {
                visible: notifications.unread > 0
                anchors { right: parent.right; top: parent.top; rightMargin: -4; topMargin: -2 }
                width: Math.max(24, badge.implicitWidth + 12); height: 24; radius: 12
                color: Theme.accent
                border.width: 2; border.color: Theme.bgBottom
                Text { id: badge; anchors.centerIn: parent; text: notifications.unread > 9 ? "9+" : notifications.unread; color: "white"; font { family: Theme.font; pixelSize: 14; weight: Font.DemiBold } }
                SequentialAnimation on scale {   // kurzes Aufploppen bei neuen Meldungen
                    id: pop
                    running: false
                    NumberAnimation { to: 1.35; duration: 140; easing.type: Easing.OutQuad }
                    NumberAnimation { to: 1.0; duration: 260; easing.type: Easing.OutBack }
                }
                Connections { target: notifications; function onUnreadChanged() { pop.restart() } }
            }
        }
        IconButton { glyph: "settings"; onTapped: bar.settingsTapped(); FocusFrame { shown: bar.focusIndex === bar.icons + 2; baseRadius: 26 } }
        IconButton { glyph: "power"; onTapped: bar.powerTapped(); FocusFrame { shown: bar.focusIndex === bar.icons + 3; baseRadius: 26 } }
        Rectangle {   // Profil: runder Avatar mit Initiale (öffnet das Schnellmenü)
            width: 52; height: 52; radius: 26
            FocusFrame { shown: bar.focusIndex === bar.icons + 4; baseRadius: 26 }
            TapHandler { onTapped: bar.profileTapped() }
            gradient: Gradient {
                GradientStop { position: 0; color: Theme.accentSoft }
                GradientStop { position: 1; color: Theme.accent }
            }
            Text { anchors.centerIn: parent; text: "N"; color: "white"; font { family: Theme.font; pixelSize: 24; weight: Font.DemiBold } }
        }
        Text {
            visible: systemStatus.battery >= 0
            text: (systemStatus.charging ? "⚡" : "") + systemStatus.battery + "%"
            color: systemStatus.battery <= 15 && !systemStatus.charging ? "#ff6b6b" : Theme.textMuted
            font { family: Theme.font; pixelSize: Theme.fontSmall }
        }
        Text {
            id: clock
            color: Theme.text
            font { family: Theme.font; pixelSize: 32; weight: Font.Light }
            function update() { text = Qt.formatTime(new Date(), "HH:mm") }
            Component.onCompleted: update()
            Timer { interval: 1000; running: true; repeat: true; onTriggered: clock.update() }
        }
    }
}
