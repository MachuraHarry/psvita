# Dashboard-Plan: modernes Startmenü fürs Tablet (Stand 2026-11-29)

Ziel: Ein Dashboard im Stil der PS5, modern, flüssig animiert, per Touch und Controller bedienbar. Es wird
**die** Oberfläche des Tablets, über die alle Vita-Spiele starten. Die eigene Gestaltung lehnt sich an die PS5 an,
übernimmt aber keine Logos, Grafiken oder Sounds von Sony.

## 1. Ausgangslage

| | heute (`dashboard/`) |
|---|---|
| Technik | C++ mit SDL3-GPU + Dear ImGui, 32 Bit über `rt32` (PanVK 26.3.1) |
| Ablauf | `session.sh`: Menü → Anfragedatei `.launch` → Menü beendet sich → Spiel → Menü neu. Gute Basis, bleibt erhalten. |
| Daten | Spiele aus `~/vita/games/<ID>/`, Titel/Icon aus `param.sfo` und `icon0.png`, Modus direkt/rekompiliert |
| Eingabe | Touch, Controller, Tastatur; `vita-guard` beendet ein Spiel per Touch oben rechts |
| Probleme | Icons kaputt (`pixels_per_row = w*4` statt `w`: nur ein Viertel des Bildes kommt an), überlappende Karten, viel leere Fläche, nur 45 fps, ImGui ist für Animationen, Unschärfe und weiche Übergänge schlecht geeignet |

## 2. Technik-Entscheidung

Das Dashboard muss **nicht** 32 Bit sein. Nur die Spiele brauchen den 32-Bit-Stack. Dadurch steht die ganze
64-Bit-Welt des Tablets offen, einschließlich des ausgereiften OpenGL-Treibers von Panfrost.

| Option | Vorteile | Nachteile |
|---|---|---|
| **A: Qt Quick / QML (64 Bit, OpenGL ES über Panfrost)** — *Empfehlung* | Animationen, Übergänge, Wischgesten, Unschärfe und Schatten (MultiEffect) eingebaut; deklarativ, schnell zu gestalten; Qt 6.10 in Alpine; GL auf der G71 stabil und schnell | ~80–120 MB RAM, solange das Menü läuft (es beendet sich beim Spielstart, also unkritisch); neue Codebasis |
| B: SDL3 + eigener Renderer (Shader, SDF-Formen, eigene Animationen) | volle Kontrolle, sehr schlank | alles selbst bauen: Unschärfe, Textsatz, Gesten, Easing; viel Aufwand für dasselbe Ergebnis |
| C: ImGui weiter ausbauen | vorhandener Code | erreicht das PS5-Gefühl kaum; jede Animation ist Handarbeit |

**Vorschlag: Option A.** Die Sitzungslogik (`session.sh`, `.launch`, `vita-guard`) und das Einlesen der Spiele
werden übernommen. Neu wird die Oberfläche.

## 3. Gestaltung (PS5-inspiriert, eigene Umsetzung)

- **Startbildschirm:** oben eine Leiste (Profil/Name, Uhrzeit, Akku, WLAN). Darunter links eine **waagerechte Reihe
  von Spielkacheln**, die gewählte Kachel wächst mit einer Federanimation. Der **Hintergrund ist das Bild des gewählten
  Spiels** (`pic0.png` / LiveArea-Hintergrund, sonst das vergrößerte, unscharfe Icon) und blendet weich über, mit
  leichtem Ken-Burns-Zoom und Abdunklung.
- **Infobereich** unten links: großer Titel, Version, Modus (direkt/rekompiliert), zuletzt gespielt, Spielzeit,
  großer „Spielen“-Knopf und ein „…“-Menü (Details, Einstellungen, Protokoll).
- **Bewegung:** Trägheit beim Wischen, Einrasten auf Kacheln, sanftes Ein- und Ausblenden, Partikel- oder Wellen-
  Hintergrund mit geringer Last, alles mit 60 fps.
- **Spielstart:** Die Kachel zoomt auf Vollbild, ein Ladebildschirm mit Spielbild und Fortschritt erscheint, dann
  das Spiel. **Rückkehr:** Das Menü blendet mit „zuletzt gespielt“ vorne ein.
- **Klänge:** eigene, kurze UI-Sounds (Navigation, Auswahl, Start), abschaltbar.
- **Bedienung:** Touch first (Tippen, Wischen, langes Drücken für Optionen), dazu Controller (D-Pad/Stick, A/B,
  Schultertasten wechseln Bereiche) und Tastatur.

## 4. Phasen

Jede Phase endet mit einem Stand, der auf dem Tablet läuft.

### Phase 1 – Fundament (½–1 Tag)
1. Icon-Fehler im jetzigen Dashboard beheben (sofortiger Gewinn, falls Option A später kommt).
2. Qt-6-Gerüst für aarch64: Cross-Build auf dem Laptop gegen die Alpine-Sysroot (Pakete `qt6-qtbase-dev`,
   `qt6-qtdeclarative-dev`, `qt6-qtshadertools`, `qt6-qtsvg`, `qt6-qtmultimedia`) oder direkt mit den Tablet-Paketen.
3. Testfenster auf dem Tablet: Vollbild 1920×1200, Touch, 60 fps über Panfrost-GLES gemessen.
4. Gestaltungsgrundlagen: Raster, Abstände, Farben, Schriften (eine offene Schrift wie Inter oder Noto Sans),
   Animationszeiten.

✅ Abnahme: QML-Fenster mit animierter Testkachel läuft flüssig auf dem Tablet, Touch trifft.

### Phase 2 – Spielebibliothek als Datenmodell (½ Tag)
1. C++-Modell (`QAbstractListModel`): liest `~/vita/games/<ID>/` mit Titel, Version, `icon0.png`, `pic0.png`,
   LiveArea-Hintergrund, Modus, „muss nachgebaut werden“.
2. Eigene Metadaten in `~/vita/library.json`: zuletzt gespielt, Spielzeit, Favorit, Sortierung.
3. Automatisch aktualisieren, wenn `vita-native.sh` ein neues Spiel aufs Tablet schiebt (Ordnerüberwachung).

✅ Abnahme: Alle drei Spiele erscheinen mit richtigem Icon und Hintergrundbild.

### Phase 3 – Startbildschirm im PS5-Stil (1–2 Tage)
1. Kachelreihe mit Federanimation, Trägheit und Einrasten, Touch und Controller.
2. Hintergrund-Überblendung mit Unschärfe und Abdunklung, Ken-Burns-Zoom.
3. Infobereich mit „Spielen“-Knopf, obere Leiste mit Uhr, Akku (`/sys/class/power_supply/s2mu005-fg`) und WLAN.

✅ Abnahme: Durch die Bibliothek wischen fühlt sich flüssig an (60 fps, keine Ruckler beim Bildwechsel).

### Phase 4 – Spielstart und Rückkehr (1 Tag)
1. Übernahme der Sitzungslogik: Menü schreibt `.launch`, beendet sich, `session.sh` startet das Spiel, danach Menü.
2. Startanimation (Kachel → Vollbild → Ladebildschirm) und Rückkehranimation.
3. **Fehler sichtbar machen:** Stürzt ein Spiel ab, zeigt das Menü danach eine verständliche Meldung samt Auszug aus
   dem Protokoll, statt kommentarlos zurückzukehren.
4. Pro Spiel gespeicherte Startprofile (z. B. `PANVK_DEBUG=linear`, `RECOMP_GXM_FINISH_LAZY=1`) statt fester Werte in
   jedem `start-native.sh`.

✅ Abnahme: Spiel per Touch starten, beenden (`vita-guard`), zurück im Menü – ohne Hänger, mit Animation.

### Phase 5 – Detailseiten und Einstellungen (1–2 Tage)
1. Spieldetails: großes Bild, Beschreibung aus `param.sfo`, Spielzeit, Spielstände (Sichern/Wiederherstellen),
   Protokoll des letzten Laufs.
2. Einstellungen: Lautstärke, Helligkeit, WLAN-Status/IP, Controller koppeln (Bluetooth), Touch-Ausrichtung,
   Leistungsmodus (CPU/GPU-Takt), Sprache.
3. „Neues Spiel hinzufügen“-Hinweis mit dem Befehl für den Laptop.

### Phase 6 – Feinschliff und Kiosk-Modus (1 Tag)
1. Leistung: Start in unter 2 s, 60 fps durchgehend, Speicher unter Kontrolle, Bilder vorab laden.
2. Klänge, Haptik, kleine Details (Hover-/Fokus-Glanz, Tastenhinweise passend zum Eingabegerät).
3. **Kiosk:** Das Tablet startet direkt ins Dashboard (Autologin, Vollbild ohne XFCE-Leisten), XFCE bleibt über einen
   Menüpunkt erreichbar.

## 5. Offene Entscheidungen

1. **Technik:** Option A (Qt Quick, empfohlen) oder beim bisherigen C++/ImGui bleiben?
2. **Kiosk-Modus:** Soll das Tablet direkt ins Dashboard starten (Phase 6)?
3. **Klänge:** gewünscht oder lieber ruhig?
4. **Name und Look:** eigener Name statt „PS VITA“ auf dem Startbildschirm (Sonys Markennamen und Logos nicht
   nachbauen)?

## 6. Risiken

| Risiko | Gegenmaßnahme |
|---|---|
| Qt-Speicherbedarf auf 2 GB RAM | Menü beendet sich beim Spielstart (schon so gebaut); Bilder verkleinert laden |
| GL-Effekte (Unschärfe) zu teuer auf der G71 | Unschärfe einmal pro Bildwechsel vorberechnen statt pro Frame |
| Cross-Build von Qt-Projekten | Alternative: auf dem Tablet bauen (kleines Projekt, wenige Minuten) |
