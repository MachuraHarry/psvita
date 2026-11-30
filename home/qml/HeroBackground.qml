import QtQuick
import QtQuick.Effects
import Phoenix

// Vollbild-Motiv des gewählten Spiels (PS5: Key-Art). Zwei Ebenen, die beim Wechsel weich überblenden. Ohne eigenes Hintergrundbild: das Icon, groß und unscharf. Darüber warme Verläufe (links, unten),
// damit Titel und Knöpfe lesbar bleiben.
Item {
    id: hero
    property url source: ""
    property url fallbackIcon: ""

    property int front: 0   // welche der beiden Ebenen gerade vorne ist
    onSourceChanged: swap()
    onFallbackIconChanged: if (source == "") swap()
    function swap() {
        const next = front === 0 ? layerA : layerB   // die gerade unsichtbare Ebene bekommt das neue Bild, dann wird sie eingeblendet
        next.picture = source
        next.icon = source == "" ? fallbackIcon : ""
        front = 1 - front
        next.kenBurns()
    }

    component Layer: Item {
        id: l
        property url picture: ""
        property url icon: ""
        property real zoom: 1.0          // langsames Hineinzoomen (PS5): 1.0 -> 1.08 über 24 s nach jedem Wechsel
        property real drift: 0.0         // dabei leicht seitlich wandern (Anteil der Breite)
        property bool shown: false
        function kenBurns() { zoomAnim.restart() }
        ParallelAnimation {
            id: zoomAnim
            NumberAnimation { target: l; property: "zoom"; from: 1.0; to: 1.08; duration: 24000; easing.type: Easing.OutSine }
            NumberAnimation { target: l; property: "drift"; from: 0.0; to: -0.015; duration: 24000; easing.type: Easing.InOutSine }
        }
        anchors.fill: parent
        opacity: shown ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 650; easing.type: Easing.InOutQuad } }

        Image {   // Spielmotiv, nur als Textur für den Shader darunter
            id: pic
            source: l.picture
            asynchronous: true
            visible: false
        }
        ShaderEffect {   // Bild + Verlauf in einem Durchgang (shaders/hero.frag)
            anchors.fill: parent
            visible: l.picture != "" && pic.status === Image.Ready
            fragmentShader: "qrc:/shaders/hero.frag.qsb"
            property variant source: pic
            property color tint: Qt.rgba(0.07, 0.02, 0.01, 1)
            // PreserveAspectCrop: das Bild füllt die Fläche, der Überstand wird mittig abgeschnitten
            readonly property real ia: pic.implicitWidth / Math.max(1, pic.implicitHeight)
            readonly property real sa: width / Math.max(1, height)
            // dazu Zoom und Wandern: kleinerer Ausschnitt um die Mitte, leicht verschoben
            readonly property real cx: (ia > sa ? sa / ia : 1) / l.zoom
            readonly property real cy: (ia > sa ? 1 : ia / sa) / l.zoom
            property vector4d crop: Qt.vector4d(cx, cy, (1 - cx) / 2 + l.drift * cx, (1 - cy) / 2)
        }
        Image {   // ohne Motiv: das Icon, groß und weich (einmal unscharf gerechnet, danach nur angezeigt)
            anchors.fill: parent
            scale: l.zoom
            source: l.icon
            fillMode: Image.PreserveAspectCrop
            sourceSize: Qt.size(128, 128)
            visible: l.icon != ""
            opacity: 0.6
            layer.enabled: visible
            layer.textureSize: Qt.size(240, 150)
            layer.effect: MultiEffect { blurEnabled: true; blur: 1.0; blurMax: 32 }
        }
    }
    Layer { id: layerA; shown: hero.front === 1 }
    Layer { id: layerB; shown: hero.front === 0 }

    // Lesbarkeit: ein Shader-Durchgang für die Verläufe links, oben und unten (shaders/overlay.frag)
    ShaderEffect {
        anchors.fill: parent
        visible: !hero.covered
        fragmentShader: "qrc:/shaders/overlay.frag.qsb"
        property color tint: Qt.rgba(0.07, 0.02, 0.01, 1)
        blending: true
    }
    // verdeckt das Motiv den ganzen Bildschirm? Dann braucht es den Grund-Hintergrund darunter nicht
    readonly property bool covered: (front === 1 ? layerA : layerB).picture != ""
}
