pragma Singleton
import QtQuick

// Gestaltungsgrundlagen: Farben, Abstände, Schriftgrößen, Animationszeiten (Raster 1920x1200).
QtObject {
    // Farben: tiefes Blau-Schwarz, kühler Akzent
    readonly property color bgTop: "#0b1630"
    readonly property color bgBottom: "#02050d"
    readonly property color accent: "#3d8bff"
    readonly property color accentSoft: "#7fb2ff"
    readonly property color text: "#f2f5fb"
    readonly property color textMuted: "#93a0b8"
    readonly property color tile: "#141c2e"

    // Abstände (Pixel bei 1920x1200)
    readonly property int margin: 72
    readonly property int gap: 28
    readonly property int tileSize: 240
    readonly property int tileSizeFocus: 300
    readonly property int radius: 22

    // Schrift
    readonly property string font: "Noto Sans"
    readonly property int fontSmall: 22
    readonly property int fontBody: 28
    readonly property int fontTitle: 64

    // Bewegung
    readonly property int fast: 160
    readonly property int normal: 320
    readonly property int slow: 700
}
