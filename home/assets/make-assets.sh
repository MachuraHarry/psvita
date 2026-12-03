#!/bin/sh
# Phoenix System: Bootbild und Logo aus den Quellgrafiken (home/assets/src) erzeugen. Ergebnis wird mit eingecheckt.
#
#   home/assets/make-assets.sh
#
#   src/bootscreen.jpg          1792x1008, Phoenix und Schriftzug "Phoenix System" auf reinem Schwarz
#   src/phoenix-logo-black.svg  Silhouette (ein Pfad, schwarz)
#
#   phoenix-boot.png            1920x1200 (Raster des Dashboards): auf volle Höhe skaliert, links/rechts nur Schwarz
#                               abgeschnitten; Fast-Schwarz (JPEG-Rauschen) auf #000 geklemmt, damit Bootloader-JPEG,
#                               fbdev-Rohbild und PNG nahtlos ineinander übergehen
#   phoenix-logo.svg            Silhouette mit Feuerverlauf (unten Rot, Körper Orange, Flügelspitzen Gelb)
#   phoenix-logo-512.png        Höhe 512 (Vorhang, Ausschalten)
#   phoenix-logo-128.png        Höhe 128 (Einstellungen, Toasts, Fenster-Icon)
# phoenix-boot.fb (Rohbild für fb0) baut home/build-on-tablet.sh, das Bootloader-Bild scripts/tablet/param-logo.py.
set -eu
cd "$(dirname "$0")"

magick src/bootscreen.jpg -colorspace RGB -filter Lanczos -resize x1200 -colorspace sRGB \
	-gravity center -crop 1920x1200+0+0 +repage -level 1.6%,100% -black-threshold 0.4% -strip \
	-define png:compression-level=9 phoenix-boot.png

# Verlauf über die Höhe des viewBox (y 153.76 .. 3447.34): Spitzen oben gelb, Schwanz unten rot
sed -e 's|<svg \([^>]*\)>|<svg \1>\n  <defs><linearGradient id="fire" gradientUnits="userSpaceOnUse" x1="0" y1="153.76" x2="0" y2="3447.34">\n    <stop offset="0" stop-color="#FFC857"/><stop offset="0.16" stop-color="#FD860C"/><stop offset="0.42" stop-color="#F55704"/>\n    <stop offset="0.72" stop-color="#DE2601"/><stop offset="1" stop-color="#A81C04"/>\n  </linearGradient></defs>|' \
	-e 's|fill="#000000"|fill="url(#fire)"|' src/phoenix-logo-black.svg > phoenix-logo.svg

rsvg-convert -h 512 phoenix-logo.svg -o phoenix-logo-512.png
rsvg-convert -h 128 phoenix-logo.svg -o phoenix-logo-128.png
for f in phoenix-boot.png phoenix-logo-512.png phoenix-logo-128.png; do magick identify -format '%f %wx%h\n' "$f"; done

# Schein für Startanimation und Bootübergang (Main.qml launchGlow/bootGlow): Orange in der Mitte, nach außen Rot,
# Deckkraft (1 - r)^2 -- dieselbe Kurve wie glowColor() in src/curtain_main.cpp (dort mit Deckkraft 0,20)
python3 - <<'PY'
import math, struct, zlib
N = 512
rows = []
for y in range(N):
	row = bytearray(b"\0")
	for x in range(N):
		r = min(1.0, math.hypot(x - 255.5, y - 255.5) / 256)
		a = (1 - r) ** 2
		row += bytes((round(255 * (0.961 - 0.090 * r)), round(255 * (0.341 - 0.192 * r)), round(255 * (0.016 - 0.012 * r)), round(255 * a)))
	rows.append(bytes(row))
def chunk(t, d): return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", N, N, 8, 6, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(b"".join(rows), 9)) + chunk(b"IEND", b"")
open("glow.png", "wb").write(png)
PY
magick identify -format '%f %wx%h\n' glow.png
