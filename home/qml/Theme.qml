pragma Singleton
import QtQuick

// Gestaltungsgrundlagen: Farben, Abstände, Schriftgrößen, Animationszeiten (Raster 1920x1200).
QtObject {
    // Farben: eine Blau-Palette (kühl, wie bei der PlayStation), keine Spielfarben
    readonly property color bgTop: "#06163d"        // Marineblau oben
    readonly property color bgBottom: "#01040f"     // fast Schwarz unten
    readonly property color glowDeep: "#0b3a8c"     // Lichtfläche links: gedecktes Blau
    readonly property color glowBright: "#1f6fff"   // Lichtfläche rechts: helles Blau
    readonly property color accent: "#1f6fff"       // Knopf, Hervorhebung
    readonly property color accentSoft: "#6fa8ff"   // Rand der gewählten Kachel
    readonly property color text: "#f2f6ff"
    readonly property color textMuted: "#8ea3c7"
    readonly property color tileTop: "#16305f"      // Kachel: Glas-Verlauf in Blau
    readonly property color tileBottom: "#0a1a3a"
    readonly property color tileBorder: "#2a4a85"
    readonly property color tile: tileBottom

    // Abstände (Pixel bei 1920x1200)
    readonly property int margin: 92       // obere Leiste
    readonly property int rowIndent: 168    // Kachelreihe und Inhalt (PS5: eingerückt gegenüber den Reitern)
    readonly property int gap: 10
    readonly property int tileSize: 116
    readonly property int tileSizeFocus: 178
    readonly property int radius: 14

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
