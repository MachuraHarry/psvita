#!/bin/bash
# vita-build.sh: eine Vita-Anwendung (VPK oder entpackter Ordner) mit Project Nativ übersetzen und fürs Tablet bauen.
#
#   scripts/vita-build.sh <datei.vpk | ordner>     komplett: entpacken, add, import, analyze, recompile, build (aarch64)
#   scripts/vita-build.sh --rebuild <TITEL-ID>     nur neu übersetzen + bauen (nach Nativ-Update / gefundenem Code)
#   scripts/vita-build.sh --build <TITEL-ID>       nur das C neu kompilieren (aarch64)
#   Zusatz --laptop: zusätzlich die x86-Referenz für den Laptop bauen (vitarecomp build)
#
# Ergebnis: $ATIV_DUMP/decrypted/<TITEL-ID>/recomp/aarch64/<titel-id>  (+ libSDL3.so.0 daneben)
# Voraussetzungen: siehe README.md (Nativ-Klon mit Patch + .venv, Firmware importiert, aarch64-Toolchain).
set -euo pipefail
P=$(cd "$(dirname "$0")/.." && pwd)
NATIV=${NATIV:-$P/src/nativ}
export ATIV_DUMP=${ATIV_DUMP:-$P/library}
TC=${ATIV_AARCH64_TOOLCHAIN:-$P/toolchain/ativ-linux-aarch64}
PY=$NATIV/.venv/bin/python
VR() { (cd "$NATIV" && "$PY" pipeline/vitarecomp.py "$@"); }
say() { printf '\n\033[1m== %s\033[0m\n' "$*"; }

[[ -x $PY ]] || { echo "Nativ-venv fehlt: $PY (README.md, Abschnitt Einrichtung)"; exit 1; }
[[ -x $TC/bin/cc ]] || { echo "aarch64-Toolchain fehlt: $TC (scripts/setup-aarch64-toolchain.sh)"; exit 1; }
ls "$ATIV_DUMP"/firmware/*/ >/dev/null 2>&1 || { echo "Keine Firmware importiert (vitarecomp firmware <PSP2UPDAT.PUP>)"; exit 1; }

mode=full laptop=0 arg=
for a in "$@"; do case $a in --rebuild) mode=rebuild;; --build) mode=build;; --laptop) laptop=1;; *) arg=$a;; esac; done
[[ -n $arg ]] || { sed -n 2,9p "$0"; exit 1; }

title_of() {   # TITLE_ID aus sce_sys/param.sfo
  python3 -I - "$1" <<'EOF'
import struct, sys
d = open(sys.argv[1], "rb").read(); _, _, ko, do, n = struct.unpack("<4sIIII", d[:20])
for i in range(n):
    kof, _, ln, _, dof = struct.unpack("<HHIII", d[20 + 16 * i:36 + 16 * i])
    if d[ko + kof:d.index(b"\0", ko + kof)] == b"TITLE_ID": print(d[do + dof:do + dof + ln].rstrip(b"\0").decode())
EOF
}

if [[ $mode == full ]]; then
  src=$(realpath "$arg"); stage=$P/homebrew/.staging
  if [[ -f $src ]]; then   # VPK = ZIP
    rm -rf "$stage/x"; mkdir -p "$stage/x"; python3 -I -m zipfile -e "$src" "$stage/x"; dir=$stage/x
  else dir=$src; fi
  [[ -f $dir/sce_sys/param.sfo && -f $dir/eboot.bin ]] || { echo "$arg: kein Vita-Anwendungsordner (sce_sys/param.sfo + eboot.bin fehlen)"; exit 1; }
  T=$(title_of "$dir/sce_sys/param.sfo"); [[ -n $T ]] || { echo "keine TITLE_ID in param.sfo"; exit 1; }
  if [[ $dir == "$stage/x" ]]; then rm -rf "$stage/$T"; mv "$stage/x" "$stage/$T"; dir=$stage/$T; fi
  say "$T: aufnehmen (add)";            VR add "$dir" --no-build
else
  T=$arg
fi
if [[ $mode != build ]]; then
  say "$T: import";                     VR import "$T"
  say "$T: analyze";                    VR analyze "$T"
  say "$T: recompile (ARM -> C)";       VR recompile "$T"
fi

O=$ATIV_DUMP/decrypted/$T/recomp
mods=(); for m in "$O"/mod_*.h; do [[ -e $m ]] && mods+=("${m%.h}"); done
exe=$(echo "$T" | tr 'A-Z' 'a-z')
say "$T: Tablet-Build (aarch64-musl) -> $O/aarch64/$exe"
mkdir -p "$O/aarch64"
( cd "$NATIV" && ATIV_LINUX_TOOLCHAIN=$TC RECOMP_CPU=generic python3 runtime/build.py "$O/game" "$O/aarch64/$exe" "${mods[@]}" )
# Einsprungpunkt für den Start (vitarecomp run übergibt ihn als 2. Argument)
"$PY" -I -c 'import json,sys; print("%x" % (json.load(open(sys.argv[1]))["functions"]["module_start"] & ~1))' \
  "$ATIV_DUMP/decrypted/$T/analysis/eboot.data.json" > "$O/aarch64/entry"
[[ $laptop == 1 ]] && { say "$T: Laptop-Referenz (x86-64)"; VR build "$T"; }
say "fertig: $O/aarch64/$exe (Einsprung 0x$(cat "$O/aarch64/entry"))"
