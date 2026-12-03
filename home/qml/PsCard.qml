import QtQuick
import QtQuick.Effects
import Phoenix

// Karte im Stil der PS5 (Aktivitäten, Store-Reihen, Erweiterungen): Bild mit runden Ecken, Titel und Zeile entweder
// unten im Bild über einem Verlauf (captionBelow: false) oder darunter (Store). Mit Fokus hebt sich die Karte etwas,
// bekommt den weißen Rahmen und einen Schatten. Ohne Bild: dunkle Fläche mit Symbol oder Anfangsbuchstabe.
Item {
    id: c
    property url image: ""
    property url icon: ""                // ohne Bild: Icon mittig auf dunkler Fläche (nicht beschnitten)
    property string glyph: ""            // Symbol (IconButton-Glyphe) statt Bild
    property string title: ""
    property string subtitle: ""
    property string badge: ""            // kleines Schild oben links ("Installiert", "Neu")
    property bool focused: false
    property bool captionBelow: false
    property real progress: -1           // Balken unten im Bild (Download)
    property real artWidth: 300
    property real artHeight: 170
    property int imageFill: Image.PreserveAspectCrop
    signal tapped()
    signal held()

    width: artWidth
    height: artHeight + (captionBelow ? caption.implicitHeight + 14 : 0)

    Item {
        id: art
        width: c.artWidth; height: c.artHeight
        y: c.focused ? -8 : 0
        scale: tap.pressed ? 0.97 : 1.0
        Behavior on y { NumberAnimation { duration: Theme.normal; easing.type: Theme.ease } }
        Behavior on scale { NumberAnimation { duration: Theme.fast } }

        RectangularShadow {
            anchors.fill: face
            visible: c.focused && probe.indexOf("noshadow") < 0
            radius: face.radius
            offset.y: 10
            blur: 30
            color: Qt.rgba(0, 0, 0, 0.55)
        }
        Rectangle {
            id: face
            anchors.fill: parent
            radius: Theme.radius
            clip: true
            gradient: Gradient {
                GradientStop { position: 0; color: Theme.tileTop }
                GradientStop { position: 1; color: Theme.tileBottom }
            }
            Image {
                id: pic
                anchors.fill: parent
                source: c.image
                fillMode: c.imageFill
                asynchronous: true
                smooth: true
                cache: true
                sourceSize.width: c.artWidth * 1.25
                visible: status === Image.Ready
                opacity: visible ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Theme.normal } }
            }
            Image {
                visible: c.image == "" && c.icon != ""
                anchors.centerIn: parent
                anchors.verticalCenterOffset: c.captionBelow ? 0 : -16
                width: Math.min(c.artWidth, c.artHeight) * 0.62; height: width
                source: c.image == "" ? c.icon : ""
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                smooth: true; mipmap: true
            }
            IconButton {
                visible: c.glyph !== "" && pic.status !== Image.Ready
                anchors.centerIn: parent
                anchors.verticalCenterOffset: c.captionBelow ? 0 : -18
                glyph: c.glyph
                interactive: false
                glyphSize: 46
            }
            Text {
                visible: c.glyph === "" && pic.status !== Image.Ready && c.image == "" && c.icon == ""
                anchors.centerIn: parent
                text: c.title.length ? c.title.charAt(0).toUpperCase() : ""
                color: Qt.rgba(1, 1, 1, 0.4)
                font { family: Theme.font; pixelSize: Math.min(c.artWidth, c.artHeight) * 0.4; weight: Font.Light }
            }
            Rectangle {   // Lesbarkeit der Schrift im Bild
                visible: !c.captionBelow && (c.title !== "" || c.subtitle !== "") && c.image != ""
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: parent.height * 0.7
                gradient: Gradient {
                    GradientStop { position: 0; color: "#00000000" }
                    GradientStop { position: 0.55; color: "#99000000" }
                    GradientStop { position: 1; color: "#e6000000" }
                }
            }
            Column {
                visible: !c.captionBelow
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 20; bottomMargin: c.progress >= 0 ? 30 : 18 }
                spacing: 2
                Text {
                    width: parent.width
                    text: c.title
                    elide: Text.ElideRight
                    color: Theme.text
                    font { family: Theme.font; pixelSize: 25; weight: Font.Medium }
                }
                Text {
                    width: parent.width
                    visible: text !== ""
                    text: c.subtitle
                    elide: Text.ElideRight
                    color: Theme.textMuted
                    font { family: Theme.font; pixelSize: 19 }
                }
            }
            Rectangle {   // Download-Fortschritt
                visible: c.progress >= 0
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 14 }
                height: 6; radius: 3
                color: Qt.rgba(1, 1, 1, 0.2)
                Rectangle {
                    width: parent.width * Math.max(0, Math.min(1, c.progress)); height: parent.height; radius: 3
                    color: Theme.accent
                    Behavior on width { NumberAnimation { duration: 400 } }
                }
            }
            Rectangle {
                visible: c.badge !== ""
                anchors { left: parent.left; top: parent.top; margins: 12 }
                width: badgeText.implicitWidth + 20; height: 30; radius: 8
                color: Qt.rgba(0, 0, 0, 0.62)
                Text {
                    id: badgeText
                    anchors.centerIn: parent
                    text: c.badge
                    color: Theme.text
                    font { family: Theme.font; pixelSize: 16; weight: Font.Medium }
                }
            }
        }
        FocusFrame { shown: c.focused }
    }
    Column {
        id: caption
        visible: c.captionBelow
        anchors { left: parent.left; right: parent.right; top: art.bottom; topMargin: 14 }
        spacing: 3
        Text {
            width: parent.width
            text: c.title
            wrapMode: Text.WordWrap
            maximumLineCount: 2
            elide: Text.ElideRight
            color: c.focused ? Theme.text : Qt.rgba(1, 1, 1, 0.85)
            font { family: Theme.font; pixelSize: 21; weight: c.focused ? Font.Medium : Font.Normal }
        }
        Text {
            width: parent.width
            visible: text !== ""
            text: c.subtitle
            elide: Text.ElideRight
            color: Theme.textMuted
            font { family: Theme.font; pixelSize: 18 }
        }
    }
    TapHandler { id: tap; onTapped: c.tapped(); onLongPressed: c.held() }
}
