import QtQuick
import Phoenix

// Fokusrahmen "weiß mit Glut": ruhiger weißer Rand mit etwas Abstand um das Elternelement, außen ein warmer Schein in
// Orange und ein weicherer Ring in Rot (die Farben des Phoenix). Der Schein glimmt langsam, solange das Dashboard aktiv
// ist; im Leerlauf (frame_pacer, gedrosselte Bildrate) bleibt er stehen und erzwingt keine Bilder. Blendet zügig ein und
// aus und zieht sich dabei von außen an das Element heran.
Rectangle {
    id: f
    property bool shown: false
    property real gap: 5                 // Abstand zum Element
    property real baseRadius: Theme.radius
    property real grow: shown ? 0 : 4
    property real ember: 1               // Glimmen: 0,7 .. 1
    anchors.fill: parent
    anchors.margins: -gap - grow
    radius: baseRadius + gap + grow
    color: "transparent"
    border.width: 3
    border.color: "white"
    opacity: shown ? 1 : 0
    visible: opacity > 0
    Behavior on opacity { NumberAnimation { duration: Theme.fast; easing.type: Theme.ease } }
    Behavior on grow { NumberAnimation { duration: Theme.fast; easing.type: Theme.ease } }
    SequentialAnimation on ember {
        running: f.visible && !!pacer && !pacer.idle && probe.indexOf("noember") < 0   // (pacer ist beim Beenden schon weg)
        loops: Animation.Infinite
        NumberAnimation { to: 0.7; duration: 1200; easing.type: Easing.InOutSine }
        NumberAnimation { to: 1.0; duration: 1200; easing.type: Easing.InOutSine }
    }
    Rectangle {   // Glut: Orange direkt am Rand
        anchors.fill: parent
        anchors.margins: -4
        radius: parent.radius + 4
        color: "transparent"
        border.width: 4
        border.color: Theme.glow
        opacity: f.ember
    }
    Rectangle {   // weicher äußerer Ring in Rot
        anchors.fill: parent
        anchors.margins: -9
        radius: parent.radius + 9
        color: "transparent"
        border.width: 5
        border.color: Theme.glowOuter
        opacity: f.ember
    }
}
