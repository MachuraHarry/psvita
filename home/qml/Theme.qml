pragma Singleton
import QtQuick

// Gestaltungsgrundlagen im Stil der PS5 (Raster 1920x1200): Farben, Abstände, Schrift, Bewegung.
// Phoenix System: warmes Schwarz, Rot und Orange als Licht, Gelb als weicher Akzent -- die Farben des Phoenix im Logo
// (assets/phoenix-logo.svg, Bootbild). Text bleibt weiß, Flächen warm dunkel. Fokus weiß mit Glut: weißer Rahmen um Kacheln
// und Karten, weiß gefüllte Knöpfe, außen ein warmer Schein in Orange und Rot.
QtObject {
    // Hintergrund (shaders/background.frag)
    readonly property color bgTop: "#1a0a08"        // warmes Schwarzrot oben
    readonly property color bgBottom: "#070201"     // fast Schwarz unten
    readonly property color glowDeep: "#a8240a"     // Lichtfläche links, Rot
    readonly property color glowBright: "#f55704"   // Lichtfläche rechts, Orange

    // Feuer: die Farben des Phoenix (unten Rot, Körper Orange, Spitzen Gelb)
    readonly property color fireRed: "#de2601"
    readonly property color fireOrange: "#f55704"
    readonly property color fireBright: "#fd860c"
    readonly property color fireYellow: "#ffc857"
    readonly property color glow: Qt.rgba(0.961, 0.341, 0.016, 0.38)   // Schein um den Fokus (Orange)
    readonly property color glowOuter: Qt.rgba(0.871, 0.149, 0.004, 0.16) // äußerer Ring (Rot)
    readonly property color curtain: "#070201"                         // Grund von Schleier und Übergängen (phoenix-curtain)

    // Text
    readonly property color text: "#ffffff"
    readonly property color textMuted: Qt.rgba(1, 1, 1, 0.64)   // Zweittext (Infozeilen, inaktive Reiter)
    readonly property color textDim: Qt.rgba(1, 1, 1, 0.42)     // Drittes (Hinweise, Einheiten)
    readonly property color textOnLight: "#1a0f0a"               // Schrift auf weißem (fokussiertem) Knopf

    // Flächen: durchscheinendes Weiß auf dem Hintergrund, Menüs und Dialoge in dunklem Grau
    readonly property color panel: Qt.rgba(1, 1, 1, 0.08)
    readonly property color panelHi: Qt.rgba(1, 1, 1, 0.14)
    readonly property color panelLine: Qt.rgba(1, 1, 1, 0.10)
    readonly property color menu: "#f21f1917"                    // Kontrollzentrum, Optionen, Dialoge
    readonly property color menuSolid: "#1f1917"
    readonly property color scrim: "#a6000000"                   // Abdunkeln hinter Overlays

    // Akzent (Orange, Gelb): Fortschritt, Schalter, Haken, Zähler. Gefahr bleibt davon unterscheidbar.
    readonly property color accent: fireOrange
    readonly property color accentSoft: fireYellow
    readonly property color warn: "#ffe566"
    readonly property color online: "#3fd26b"
    readonly property color danger: "#ff3b4f"

    // Kacheln ohne Bild und Karten
    readonly property color tileTop: "#2e2622"
    readonly property color tileBottom: "#191412"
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
    readonly property int tileGrow: 440    // gewählte Kachel wächst
    readonly property int tileMove: 480    // Kachelreihe rückt zum nächsten Spiel
    readonly property int heroText: 460    // Titel, Infozeile und Knöpfe gleiten nach dem Wechsel herein
    readonly property int heroFade: 900    // Hintergrundmotiv blendet über
    readonly property int normal: 300      // Inhalte wechseln, Seiten
    readonly property int app: 420         // Apps und Overlays öffnen
    readonly property int slow: 700        // Hintergründe überblenden
    readonly property int ease: Easing.OutCubic
    readonly property int easeStrong: Easing.OutQuint
}
