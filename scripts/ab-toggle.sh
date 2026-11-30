#!/bin/bash
# ab-toggle.sh: A/B-Messung in DERSELBEN Szene -- schaltet zur Laufzeit zwischen zwei Treiber-/Runtime-Modi um,
# die über die Existenz einer Datei auf dem Tablet gesteuert werden (z. B. PANVK_OVERLAP_FILE im gepatchten PanVK).
#
#   scripts/ab-toggle.sh <name> ['EXPORT-ZEILE'] [runden]
#   z. B.  TITLE=PCSB00079 SAVE=messung MARK='gpu: vulkan device' WAIT=60 \
#            scripts/ab-toggle.sh overlap 'export PANVK_OVERLAP_FILE=/tmp/panvk-overlap' 4
#
# Startet das Spiel wie nfs-measure.sh (gleiche Umgebung TITLE/SAVE/MARK/WAIT), dann pro Runde: Datei weg (A),
# HOLD Sekunden warten, GPU-Zeit + Fenstertitel lesen; Datei da (B), dasselbe. Ergebnis nach $OUT/<name>-ab.txt.
# FLAG: Pfad der Steuerdatei auf dem Tablet (Standard /tmp/panvk-overlap), HOLD: Sekunden je Phase (8).
set -euo pipefail
P=$(cd "$(dirname "$0")/.." && pwd)
. "$P/scripts/tablet-target.sh"; TAB=$(tablet_target "$P")
name=${1:?Name}; line=${2:-}; rounds=${3:-4}
T=${TITLE:-PCSB00183}; FLAG=${FLAG:-/tmp/panvk-overlap}; HOLD=${HOLD:-8}
OUT=${OUT:-$P/library/measure/$T}; mkdir -p "$OUT"
ssh -o BatchMode=yes "$TAB" "rm -f $FLAG"
# (Start und Warten auf die Szene übernimmt nfs-measure.sh; seine Einzelmessung ist Phase A vor dem Umschalten.)
WAIT=${WAIT:-60} "$P/scripts/nfs-measure.sh" "$name-start" "$line" >/dev/null
res=$OUT/$name-ab.txt; : > "$res"
phase() {  # $1 = A|B
  sleep "$HOLD"
  ssh -o BatchMode=yes "$TAB" "export DISPLAY=:0 XAUTHORITY=\$HOME/.Xauthority
    t=\$(xdotool getwindowfocus getwindowname | sed 's/vitarecomp - //; s/ speed.*//')
    g=\$(grep 'gpu fence (1 s)' ~/vita/home/last-game.log | tail -2 | sed 's/.*frames done, gpu busy //; s/ (max.*//' | paste -sd' ')
    echo \"$1  \$t  |  gpu \$g\"
    # Mali-Zähler (unstable_ioctls=Y): überlappen JS0 (Fragment) und JS1 (Vertex/Tiler/Compute), ist JS0+JS1 > GPU
    [ -x /tmp/mperf ] && /tmp/mperf 2 1 2 2>/dev/null | awk '/^ *(GPU_ACTIVE|JS0_ACTIVE|JS1_ACTIVE) /{v[\$1]=\$NF}
      END{if (v[\"GPU_ACTIVE\"]) printf \"   Zähler: GPU %.0fM  JS0 %.0fM  JS1 %.0fM  (JS0+JS1)/GPU %.2f\\n\",
        v[\"GPU_ACTIVE\"]/1e6, v[\"JS0_ACTIVE\"]/1e6, v[\"JS1_ACTIVE\"]/1e6, (v[\"JS0_ACTIVE\"]+v[\"JS1_ACTIVE\"])/v[\"GPU_ACTIVE\"]}'
    true" | tee -a "$res"
}
for r in $(seq "$rounds"); do
  ssh -o BatchMode=yes "$TAB" "rm -f $FLAG"; phase A
  ssh -o BatchMode=yes "$TAB" "touch $FLAG"; phase B
done
ssh -o BatchMode=yes "$TAB" "grep -c 'panvk: overlap' ~/vita/home/last-game.log | sed 's/^/Umschaltungen im Log: /'" | tee -a "$res"
echo "-> $res"
