import QtQuick
import QtQuick.Effects
import Phoenix

// Knopf im Stil der PS5: mit Fokus weiß gefüllt mit dunkler Schrift (leicht vergrößert, Glut: weicher Schein in Orange),
// ohne Fokus durchscheinend grau mit weißer Schrift. Mit progress >= 0 läuft unten im Knopf ein Fortschrittsbalken
// (Downloads). Tippen löst tapped() aus.
Item {
    id: b
    property string text: ""
    property bool focused: false
    property bool dimmed: false          // gerade nicht verfügbar (blasser, tippen geht trotzdem)
    property real progress: -1           // 0..1, -1 = kein Balken
    property real minWidth: 300
    property real fontSize: 28
    signal tapped()

    implicitWidth: Math.max(minWidth, label.implicitWidth + 88)
    implicitHeight: Theme.buttonHeight
    width: implicitWidth
    height: implicitHeight
    opacity: dimmed ? 0.45 : 1
    scale: tap.pressed ? 0.96 : focused ? 1.04 : 1.0
    Behavior on scale { NumberAnimation { duration: Theme.fast; easing.type: Theme.ease } }

    RectangularShadow {
        anchors.fill: face
        visible: b.focused && probe.indexOf("noshadow") < 0
        radius: face.radius
        blur: 30
        spread: 2
        color: Theme.glow
    }
    Rectangle {
        id: face
        anchors.fill: parent
        radius: 14
        clip: true
        color: b.focused ? (tap.pressed ? "#efe4dc" : "white") : Qt.rgba(1, 1, 1, tap.pressed ? 0.26 : 0.16)
        Behavior on color { ColorAnimation { duration: Theme.fast } }
        Rectangle {   // Fortschritt: schmaler Balken unten im Knopf
            visible: b.progress >= 0
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 12 }
            height: 6; radius: 3
            color: b.focused ? Qt.rgba(0, 0, 0, 0.12) : Qt.rgba(1, 1, 1, 0.18)
            Rectangle {
                width: parent.width * Math.max(0, Math.min(1, b.progress))
                height: parent.height; radius: 3
                color: Theme.accent
                Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutQuad } }
            }
        }
        Text {
            id: label
            anchors.centerIn: parent
            anchors.verticalCenterOffset: b.progress >= 0 ? -5 : 0
            text: b.text
            color: b.focused ? Theme.textOnLight : Theme.text
            font { family: Theme.font; pixelSize: b.fontSize; weight: Font.Medium }
            Behavior on color { ColorAnimation { duration: Theme.fast } }
        }
    }
    TapHandler { id: tap; onTapped: b.tapped() }
}
