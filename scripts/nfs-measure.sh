#!/bin/bash
# nfs-measure.sh: reproduzierbare GPU-Messung eines Spiels im direkten Modus, vom gesicherten Spielstand aus.
#
#   scripts/nfs-measure.sh <name> ['EXPORT-ZEILE']   z. B.  scripts/nfs-measure.sh f16 'export RECOMP_GPU_F16_TYPES=1'
#
# Spielt fs/savedata0.<SAVE> zurück (Standard: nach-prolog), setzt start-native.sh = start-native.sh.base + Zeile,
# startet über die Phoenix-Sitzung (Dashboard beendet sich, Spiel startet), wartet auf die Szene und WAIT Sekunden,
# und sammelt GPU-Zeit (Fence-Statistik), Mali-Zähler (/tmp/mperf), Fenstertitel und einen Screenshot nach
# $OUT/<name>.{txt,png}. start-native.sh.base ist das Startskript ohne Messzeilen (einmal anlegen).
# Umgebung: TITLE (PCSB00183), SAVE (nach-prolog), WAIT (180), MARK (frühe Logzeile der geladenen Szene), OUT.
# NFS: WAIT ab MARK mindestens 180 s -- nach 25 s läuft noch die leichte Prolog-/Menüszene (~30 fps, ~5 ms GPU);
# erst das eigentliche Rennen (~5-7 fps, ~180 ms GPU, 9 Szenen, 300-900 Draws) ist vergleichbar. Rayman: 60-120 s.
set -euo pipefail
P=$(cd "$(dirname "$0")/.." && pwd)
. "$P/scripts/tablet-target.sh"; TAB=$(tablet_target "$P")
name=${1:?Name}; line=${2:-}
T=${TITLE:-PCSB00183}; SAVE=${SAVE:-nach-prolog}; WAIT=${WAIT:-180}; MARK=${MARK:-reads target}
OUT=${OUT:-$P/library/measure/$T}; mkdir -p "$OUT"
G="vita/games/$T"
ssh -o BatchMode=yes "$TAB" "T=$T G=$G SAVE=$SAVE LINE='${line//\'/\'\\\'\'}' sh -s" <<'EOF'
set -e
cd ~/$G
[ -f start-native.sh.base ] || { echo "start-native.sh.base fehlt"; exit 1; }
{ sed '/^exec /,$d' start-native.sh.base; echo 'export RECOMP_GPU_FENCE_STATS=1'; [ -n "$LINE" ] && echo "$LINE"; sed -n '/^exec /,$p' start-native.sh.base; } > start-native.sh
chmod +x start-native.sh
P=$(pgrep -f "^/home/user/vita/rt32/lib/ld-musl-armhf.so.1.*vita32 game.img" || true)
[ -n "$P" ] && kill -TERM $P
for i in $(seq 60); do
  if pgrep -x phoenix-home >/dev/null || pgrep -x nativ-home >/dev/null; then break; fi
  usleep 500000
done
rm -rf fs/savedata0 && cp -a "fs/savedata0.$SAVE" fs/savedata0
: > ~/vita/home/last-game.log   # (the marker must come from this run's log, not the last one's)
usleep 3000000
echo "$T" > ~/vita/home/.launch; pkill -TERM -x phoenix-home || true; pkill -TERM -x nativ-home || true
EOF
echo "gestartet ($name), warte auf die Szene ..."
for i in $(seq 120); do ssh -o BatchMode=yes "$TAB" "grep -q '$MARK' ~/vita/home/last-game.log" && break; sleep 3; done
sleep "$WAIT"
ssh -o BatchMode=yes "$TAB" 'export DISPLAY=:0 XAUTHORITY=$HOME/.Xauthority; L=~/vita/home/last-game.log
  echo "== Fenster"; for i in 1 2 3; do xdotool getwindowfocus getwindowname; sleep 2; done
  echo "== GPU"; grep "gpu fence (1 s)" $L | tail -4 | sed "s/present submit.*//"
  echo "== Zähler (2 s)"; [ -x /tmp/mperf ] && /tmp/mperf 2 1 2 | grep -E "GPU_ACTIVE|JS0_ACTIVE|JS1_ACTIVE|COMPUTE_ACTIVE|EXEC_CORE_ACTIVE|EXEC_INSTR_COUNT" | head -6' | tee "$OUT/$name.txt"
ssh -o BatchMode=yes "$TAB" "DISPLAY=:0 XAUTHORITY=\$HOME/.Xauthority xwd -root -silent" > "$OUT/$name.xwd"
magick "$OUT/$name.xwd" -rotate -90 -resize 40% "$OUT/$name.png" && rm -f "$OUT/$name.xwd"
echo "-> $OUT/$name.txt, $OUT/$name.png"
