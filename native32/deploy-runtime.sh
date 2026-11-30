#!/bin/bash
# deploy-runtime.sh: die Runtime des direkten Modus (native32/out/vita32) und die gemeinsamen Einstellungen
# (native32/nativ-env.sh) zentral aufs Tablet, nach ~/vita/rt32/ -- sie gelten für alle Spiele.
#   native32/deploy-runtime.sh            (vorher native32/build-vita32.sh)
# Die bisherige Runtime bleibt als vita32.prev daneben (zurück: mv vita32.prev vita32). Getauscht wird per Umbenennen:
# ein laufendes Spiel behält seine Fassung und stürzt nicht ab.
set -euo pipefail
P=$(cd "$(dirname "$0")/.." && pwd)
. "$P/scripts/tablet-target.sh"; TAB=$(tablet_target "$P")
[[ -x $P/native32/out/vita32 ]] || { echo "keine Runtime: erst native32/build-vita32.sh"; exit 1; }
R=vita/rt32
scp -q "$P/native32/out/vita32" "$TAB:$R/vita32.neu"
scp -q "$P/native32/nativ-env.sh" "$TAB:$R/nativ-env.sh.neu"
ssh -o BatchMode=yes "$TAB" "cd $R && { [ -f vita32 ] && ln -f vita32 vita32.prev || true; } && mv vita32.neu vita32 && mv nativ-env.sh.neu nativ-env.sh && ls -la vita32 nativ-env.sh"
echo "Runtime $(md5sum "$P/native32/out/vita32" | cut -c1-8) für alle Spiele eingespielt"
