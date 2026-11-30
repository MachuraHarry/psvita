#!/bin/bash
# vita-native-exec.sh <TITEL-ID> <datei.self> [--patch <offset>:<alt>:<neu> ...]
#   Ein zweites Programm eines Spiels, das per sceAppMgrLoadExec gestartet wird (FFX-2: ffx2_phyreApp.self), für den
#   direkten Modus: Abbild + Tabelle nach ~/vita/games/<ID>/exec/<datei.self>/ (game.img, native.tbl, entry).
#   Voraussetzung: native32/vita-native.sh <ID> lief (Analyse der Module aus pack.toml MODULES, Abbilder, Tabelle).
#   Die Analyse des Programms (analysis/<name>.data.json) entsteht hier, mit denselben Modulen verknüpft.
#   --patch: einzelne Bytes im fertigen game.img (Dateioffset hex, alter und neuer Wert hex), z. B. FFX-2s
#            Effektzeiger-Fix 2cb772:1e:9e (bfc r5,#28,#3 -> bfc r5,#30,#1, siehe README).
set -euo pipefail
P=$(cd "$(dirname "$0")/.." && pwd)
N=${NATIV:-$P/src/nativ}; PY=$N/.venv/bin/python
export ATIV_DUMP=${ATIV_DUMP:-$P/library}
. "$P/scripts/tablet-target.sh"; TAB=$(tablet_target "$P")
T=$1; SELF=$2; shift 2
W=$ATIV_DUMP/decrypted/$T; NAME=${SELF%.self}; O=$W/native/exec/$SELF; mkdir -p "$O"
ELF=$W/app0/$SELF.elf; [[ -f $ELF ]] || { echo "kein ELF: $ELF"; exit 1; }
mods=$(sed -n 's/^MODULES *= *"\([^"]*\)".*/\1/p' "$ATIV_DUMP/packs/$T/pack.toml" 2>/dev/null || true)
modelf() { ls "$W/elf/$1.suprx.elf" "$ATIV_DUMP"/firmware/*/os0/us/"$1.suprx.elf" "$ATIV_DUMP"/firmware/*/*/sys/external/"$1.suprx.elf" 2>/dev/null | sort -r | head -1 || true; }
links=(); i=0; for m in $mods; do links+=(--link "$(modelf $m)@$(printf '%#x' $((0x88000000 + 0x1000000 * i)))"); i=$((i+1)); done
if [[ ! -f $W/analysis/$NAME.data.json || $ELF -nt $W/analysis/$NAME.data.json || $ATIV_DUMP/packs/$T/pack.toml -nt $W/analysis/$NAME.data.json ]]; then
  echo "== $SELF: Analyse"
  "$PY" "$N/recompiler/analyze.py" "$ELF" "$W/analysis/$NAME.data.json" "${links[@]}" | tail -1
fi
echo "== $SELF: Abbild und Tabelle"
"$PY" "$N/recompiler/mkimage.py" "$W/analysis/$NAME.data.json" "$O/game.img" "$ELF" > /dev/null
python3 -I "$P/native32/mktable.py" "$W" "$O/native.tbl" --main "$NAME" | tail -1
python3 -I -c 'import json,sys; print("%x" % (json.load(open(sys.argv[1]))["functions"]["module_start"] & ~1))' "$W/analysis/$NAME.data.json" > "$O/entry"
while [[ $# -gt 0 ]]; do
  [[ $1 == --patch ]] || { echo "unbekannt: $1"; exit 1; }
  python3 -I - "$O/game.img" "$2" <<'EOF'
import sys
p, spec = sys.argv[1], sys.argv[2]; off, old, new = (int(x, 16) for x in spec.split(":"))
b = bytearray(open(p, "rb").read())
if b[off] != old: sys.exit(f"Patch {spec}: dort steht {b[off]:#x}, nicht {old:#x}")
b[off] = new; open(p, "wb").write(b); print(f"Patch {off:#x}: {old:#x} -> {new:#x}")
EOF
  shift 2
done
G=vita/games/$T
echo "== aufs Tablet ($TAB:$G/exec/$SELF)"
ssh -o BatchMode=yes "$TAB" "mkdir -p $G/exec/$SELF"
tar -C "$O" -c game.img native.tbl entry | ssh "$TAB" "tar -C $G/exec/$SELF -x"
echo "fertig: Einsprung 0x$(cat "$O/entry")"
