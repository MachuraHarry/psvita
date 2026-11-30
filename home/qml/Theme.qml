pragma Singleton
import QtQuick

// Gestaltungsgrundlagen im Stil der PS5 (Raster 1920x1200): Farben, Abstände, Schrift, Bewegung.
// Phoenix System: warmes Schwarz, Rot und Orange als Licht, Gelb als weicher Akzent.
// Text und Flächen bleiben neutral weiß/grau. Fokus immer weiß: weißer Rahmen um Kacheln und Karten, weiß gefüllte Knöpfe.
QtObject {
    // Hintergrund (shaders/background.frag)
    readonly property color bgTop: "#1a0a08"        // warmes Schwarzrot oben
    readonly property color bgBottom: "#070201"     // fast Schwarz unten
    readonly property color glowDeep: "#9c2418"     // Lichtfläche links, Rot
    readonly property color glowBright: "#ff7a18"   // Lichtfläche rechts, Orange

    // Text
    readonly property color text: "#ffffff"
    readonly property color textMuted: Qt.rgba(1, 1, 1, 0.64)   // Zweittext (Infozeilen, inaktive Reiter)
    readonly property color textDim: Qt.rgba(1, 1, 1, 0.42)     // Drittes (Hinweise, Einheiten)
    readonly property color textOnLight: "#101216"               // Schrift auf weißem (fokussiertem) Knopf

    // Flächen: durchscheinendes Weiß auf dem Hintergrund, Menüs und Dialoge in dunklem Grau
    readonly property color panel: Qt.rgba(1, 1, 1, 0.08)
    readonly property color panelHi: Qt.rgba(1, 1, 1, 0.14)
    readonly property color panelLine: Qt.rgba(1, 1, 1, 0.10)
    readonly property color menu: "#f21c1e24"                    // Kontrollzentrum, Optionen, Dialoge
    readonly property color menuSolid: "#1c1e24"
    readonly property color scrim: "#a6000000"                   // Abdunkeln hinter Overlays

    // Akzent (Orange, Gelb): Fortschritt, Schalter, Haken, Zähler. Gefahr bleibt davon unterscheidbar.
    readonly property color accent: "#ff7a18"
    readonly property color accentSoft: "#ffc857"
    readonly property color warn: "#ffe566"
    readonly property color online: "#3fd26b"
    readonly property color danger: "#ff4d6a"

    // Kacheln ohne Bild und Karten
    readonly property color tileTop: "#2a2e38"
    readonly property color tileBottom: "#17191f"
    readonly property color tileBorder: Qt.rgba(1, 1, 1, 0.12)
    readonly property color tile: tileBottom

    // Abstände (Pixel bei 1920x1200)
    readonly property int margin: 92       // obere Leiste
    readonly property int rowIndent: 168    // Kachelreihe und Inhalt (eingerückt gegenüber den Reitern)
    readonly property int gap: 12
    readonly property int tileSize: 116
    readonly property int tileSizeFocus: 178
    readonly property int radius: 14
    readonly property int buttonHeight: 76

    // Schrift: Noto Sans in Light, Regular, Medium und Bold (fest im Programm)
    readonly property string font: "Noto Sans"
    readonly property int fontSmall: 22
    readonly property int fontBody: 28
    readonly property int fontTitle: 64

    // Bewegung: zügig und ohne Nachfedern
    readonly property int fast: 150        // Fokus wandert, Rahmen, Farben
    readonly property int tileGrow: 220    // gewählte Kachel wächst
    readonly property int normal: 300      // Inhalte wechseln, Seiten
    readonly property int app: 420         // Apps und Overlays öffnen
    readonly property int slow: 700        // Hintergründe überblenden
    readonly property int ease: Easing.OutCubic
    readonly property int easeStrong: Easing.OutQuint
}
