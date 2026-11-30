#!/bin/sh
# Ein Abbild auf eine Partition schreiben und zurücklesen (root, auf dem Tablet).
#
#   doas sh flash-partition.sh <partlabel> <abbild> <sha256-des-abbilds>
#   z. B.  doas sh flash-partition.sh boot  /data/vita/tmp/konsole/boot.img  140930a5…
#          doas sh flash-partition.sh param /data/vita/tmp/konsole/param-nativ.img  …
#
# Nur boot und param sind erlaubt. Prüft vorher die Prüfsumme der Datei (Übertragung) und die Größe, schreibt mit
# fsync und vergleicht danach die geschriebenen Bytes. Sicherungen: library/backup/… (Laptop), /data/vita/tmp/backup.
set -eu
label=$1 img=$2 want=$3
case $label in boot|param) ;; *) echo "nur boot oder param"; exit 2 ;; esac
dev=$(readlink -f "/dev/disk/by-partlabel/$label")
[ -b "$dev" ] || { echo "keine Partition $label"; exit 2; }
have=$(sha256sum "$img" | cut -d' ' -f1)
[ "$have" = "$want" ] || { echo "Prüfsumme der Datei falsch: $have"; exit 3; }
size=$(stat -c %s "$img"); psize=$(blockdev --getsize64 "$dev")
[ "$size" -le "$psize" ] || { echo "Abbild ($size) größer als $label ($psize)"; exit 3; }
echo "schreibe $img ($size Bytes) -> $dev ($label, $psize Bytes)"
dd if="$img" of="$dev" bs=1M conv=fsync 2>/dev/null
sync
back=$(head -c "$size" "$dev" | sha256sum | cut -d' ' -f1)
if [ "$back" = "$want" ]; then echo "OK: $label geschrieben und zurückgelesen ($back)"
else echo "FEHLER: zurückgelesen $back"; exit 4; fi
