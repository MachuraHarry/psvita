#!/bin/bash
# vita-native.sh: ein Vita-Spiel für den direkten Modus vorbereiten und aufs Tablet bringen -- ohne Rekompilieren.
#
#   native32/vita-native.sh <datei.vpk | ordner>   aufnehmen (add/import/analyze), Abbilder + Tabelle, aufs Tablet
#   native32/vita-native.sh <TITEL-ID>             schon aufgenommen: Abbilder + Tabelle neu, aufs Tablet
#   Zusatz --run: danach auf dem Tablet starten
#   Zusatz --refresh: neu einlesen und analysieren (nach einem Update: scripts/vita-update.py apply)
#   Ziel: $TABLET oder TABLET= in local.conf (siehe local.conf.example), sonst user@tablet
#
# Braucht nur Nativs Analyse (Sekunden bis wenige Minuten), kein C, keinen Compiler. Auf dem Tablet:
#   ~/vita/games/<ID>/start-native.sh   (Abbilder + native.tbl + fs/; Runtime und gemeinsame Einstellungen zentral in
#   ~/vita/rt32/ -- native32/deploy-runtime.sh, native32/nativ-env.sh; Vorlage des Startskripts: start-native.osu.sh)
# Ein FSELF, das Nativs add nicht entschlüsselt (komprimiert, ohne gültige Prüfsumme), geht über decrypt/fself2elf.py.
set -euo pipefail
P=$(cd "$(dirname "$0")/.." && pwd)
N=${NATIV:-$P/src/nativ}; PY=$N/.venv/bin/python
export ATIV_DUMP=${ATIV_DUMP:-$P/library}
. "$P/scripts/tablet-target.sh"; TAB=$(tablet_target "$P")
VR() { (cd "$N" && "$PY" pipeline/vitarecomp.py "$@"); }
say() { printf '\n\033[1m== %s\033[0m\n' "$*"; }
run=0; refresh=0; arg=; for a in "$@"; do case $a in --run) run=1;; --refresh) refresh=1;; *) arg=$a;; esac; done
[[ -n $arg ]] || { sed -n 2,9p "$0"; exit 1; }

title_of() { python3 -I - "$1" <<'EOF'
import struct, sys
d = open(sys.argv[1], "rb").read(); _, _, ko, do, n = struct.unpack("<4sIIII", d[:20])
for i in range(n):
    kof, _, ln, _, dof = struct.unpack("<HHIII", d[20 + 16 * i:36 + 16 * i])
    if d[ko + kof:d.index(b"\0", ko + kof)] == b"TITLE_ID": print(d[do + dof:do + dof + ln].rstrip(b"\0").decode())
EOF
}

if [[ -e $arg ]]; then
  src=$(realpath "$arg"); stage=$P/homebrew/.staging; rm -rf "$stage/x"; mkdir -p "$stage/x"
  if [[ -f $src ]]; then python3 -I -m zipfile -e "$src" "$stage/x"; else cp -r "$src/." "$stage/x/"; fi
  T=$(title_of "$stage/x/sce_sys/param.sfo"); rm -rf "$stage/$T"; mv "$stage/x" "$stage/$T"
  say "$T: aufnehmen"
  if ! VR add "$stage/$T" --no-build 2>&1 | tee /dev/stderr | grep -q "the game decrypted"; then
    say "$T: Nativs Entschlüsselung scheiterte -- FSELF direkt umwandeln (fself2elf)"
    W=$ATIV_DUMP/decrypted/$T; rm -rf "$W/app0"; mkdir -p "$W"; cp -r "$stage/$T" "$W/app0"
    tmp=$(mktemp -d); cp "$W/app0/eboot.bin" "$tmp/"; "$PY" "$N/decrypt/fself2elf.py" "$tmp" "$W/app0" >/dev/null; rm -rf "$tmp"
    [[ -f $W/app0/eboot.bin.elf ]] || { echo "kein ELF aus eboot.bin"; exit 1; }
    python3 -I - "$W/app0" "$T" <<'EOF'
import json, os, struct, sys
d = open(os.path.join(sys.argv[1], "sce_sys", "param.sfo"), "rb").read(); _, _, ko, do, n = struct.unpack("<4sIIII", d[:20]); v = {}
for i in range(n):
    kof, _, ln, _, dof = struct.unpack("<HHIII", d[20 + 16 * i:36 + 16 * i]); v[d[ko + kof:d.index(b"\0", ko + kof)].decode()] = d[do + dof:do + dof + ln]
s = lambda k: v.get(k, b"").rstrip(b"\0").decode(errors="replace")
ver = s("APP_VER").strip()
while ver.startswith("0") and len(ver) > 1 and ver[1] != ".": ver = ver[1:]
if ver.startswith("."): ver = "0" + ver
json.dump({"title_id": sys.argv[2], "title": s("TITLE"), "version": ver or "1.00", "content_id": s("CONTENT_ID"),
           "category": s("CATEGORY"), "source": "decrypted", "klicensee_source": "none", "selfs_decrypted": 1, "selfs_failed": 0},
          open(os.path.join(sys.argv[1], "game.json"), "w"), indent=1)
EOF
  fi
else
  T=$arg
fi
W=$ATIV_DUMP/decrypted/$T; O=$W/native; mkdir -p "$O"
if [[ $refresh == 1 || ! -f $W/analysis/eboot.data.json ]]; then
  say "$T: import + analyze"
  # (ein Update, das Nativs Spielpaket nicht kennt, wird trotzdem genommen: im direkten Modus zählt nur der Code selbst)
  VR import "$T" || VR import "$T" --experimental
  VR analyze "$T"
fi

mods=$(sed -n 's/^MODULES *= *"\(.*\)"/\1/p' "$ATIV_DUMP/packs/$T/pack.toml" 2>/dev/null || true)
modelf() { ls "$W/elf/$1.suprx.elf" "$ATIV_DUMP"/firmware/*/os0/us/"$1.suprx.elf" "$ATIV_DUMP"/firmware/*/*/sys/external/"$1.suprx.elf" 2>/dev/null | sort -r | head -1 || true; }
# A relocatable main program (its link address 0) stays at 0 in Nativ's analysis -- inside the runtime's own range in a
# 32-bit process. It goes where the console loads it, and where Nativ's module analysis already links it: 0x81000000.
lo=$(python3 -I -c 'import json,sys; print(min(b["start"] for b in json.load(open(sys.argv[1]))["blocks"]))' "$W/analysis/eboot.data.json")
if (( lo < 0x10000000 )); then
  say "$T: verschiebbares Hauptprogramm (bei $(printf '%#x' $lo)) -> 0x81000000"
  links=(); i=0; for m in $mods; do links+=(--link "$(modelf $m)@$(printf '%#x' $((0x88000000 + 0x1000000 * i)))"); i=$((i+1)); done
  "$PY" "$N/recompiler/analyze.py" "$W/elf/eboot.bin.elf" "$W/analysis/eboot.data.json" --base 0x81000000 "${links[@]}" | tail -1
fi

say "$T: Abbilder und Tabelle"
for m in $mods; do
  "$PY" "$N/recompiler/mkimage.py" "$W/analysis/$m.data.json" "$O/$m.img" "$(modelf $m)" --module > /dev/null
done
"$PY" "$N/recompiler/mkimage.py" "$W/analysis/eboot.data.json" "$O/game.img" "$W/elf/eboot.bin.elf" > /dev/null
python3 -I "$P/native32/mktable.py" "$W" "$O/native.tbl"
entry=$(python3 -I -c 'import json,sys; print("%x" % (json.load(open(sys.argv[1]))["functions"]["module_start"] & ~1))' "$W/analysis/eboot.data.json")
modimgs=$(for m in $mods; do printf '%s.img,' "$m"; done); modimgs=${modimgs%,}

# to_tablet <ordner> <ziel> <name> [--no-elf] [--skip-same]: den Inhalt per tar über ssh kopieren, sichtbar: vorher Dateien
# und Größe je Ordner (die ganze Liste in $W/log/<name>.list), dabei Menge, Zeit, Rate und Restzeit (pv, falls installiert),
# danach Dateizahl und Bytes auf dem Tablet gegen den Laptop. --skip-same: liegt dort schon genau so viel (ein früherer
# oder abgebrochener Lauf mit vollständiger Kopie), wird nichts übertragen -- nur für Ziele, die nichts anderes enthalten.
remote_sum() { ssh -o BatchMode=yes "$TAB" "if cd $1 2>/dev/null; then echo \$(find . -type f | wc -l) \$(find . -type f -exec stat -c %s {} + | awk '{s+=\$1} END{print s+0}'); else echo 0 0; fi"; }
to_tablet() {
  local src=$1 dst=$2 name=$3 noelf=0 skip=0; shift 3
  for o in "$@"; do case $o in --no-elf) noelf=1;; --skip-same) skip=1;; esac; done
  local fx=() tx=(); (( noelf )) && { fx=(! -name '*.elf'); tx=(--exclude='*.elf'); }
  mkdir -p "$W/log"; local list=$W/log/$name.list
  (cd "$src" && find -L . -type f "${fx[@]}" -printf '%s %P\n' | sort -k2) > "$list"
  local files bytes; files=$(wc -l < "$list"); bytes=$(awk '{s+=$1} END{print s+0}' "$list")
  echo "   $name: $files Dateien, $(numfmt --to=iec "$bytes") -> $TAB:~/$dst   (Liste: $list)"
  awk '{d=$2; sub(/\/.*/, "", d); if (d == $2) d="(oberste Ebene)"; n[d]++; s[d]+=$1}
       END{for (k in n) printf "     %6d Dateien  %10.1f MB  %s\n", n[k], s[k]/1e6, k}' "$list" | sort -k5
  if (( skip )); then
    local have; have=$(remote_sum "$dst")
    if [[ $have == "$files $bytes" ]]; then echo "   $name: liegt schon vollständig auf dem Tablet -- nichts zu übertragen"; return 0; fi
  fi
  ssh -o BatchMode=yes "$TAB" "mkdir -p $dst"
  local t0=$SECONDS
  if command -v pv >/dev/null; then
    tar -C "$src" -ch "${tx[@]}" . | pv -f -i 2 -s "$bytes" -N "   $name" -F '%N  %b  %t  %r  %a  %e  %p' \
      | ssh -o BatchMode=yes "$TAB" "tar -C $dst -x"
  else
    tar -C "$src" -ch "${tx[@]}" . | ssh -o BatchMode=yes "$TAB" "tar -C $dst -x"
  fi
  echo "   $name: übertragen in $((SECONDS - t0)) s"
  if (( skip )); then
    local have; have=$(remote_sum "$dst")
    if [[ $have == "$files $bytes" ]]; then echo "   $name: Abgleich OK ($files Dateien, $bytes Bytes)"
    else read -r hf hb <<<"$have"; echo "   $name: Abgleich FEHLGESCHLAGEN: Laptop $files Dateien / $bytes Bytes, Tablet $hf / $hb"; exit 1; fi
  fi
}

say "$T: aufs Tablet ($TAB:vita/games/$T)"
G=vita/games/$T
ssh -o BatchMode=yes "$TAB" "mkdir -p $G/fs/ux0/data $G/fs/app0"
to_tablet "$O" "$G" abbilder
"$P/native32/deploy-runtime.sh" >/dev/null   # (die Runtime für alle Spiele, zentral)
APP=$W/app0; [[ -d $W/app0_patched ]] && APP=$W/app0_patched   # (mit Update: die zusammengeführten Spieldaten)
to_tablet "$APP" "$G/fs/app0" spieldaten --no-elf --skip-same
# DLC (Zusatzinhalte) aus dem eigenen Dump: library/decrypted/<ID>/addcont/<DLC-ID>/ -> fs/addcont0/<DLC-ID>/ (auf der Vita
# ux0:addcont/<ID>/<DLC-ID>/). Ein DLC gilt im Spiel nur als gekauft, wenn sein Ordner dort liegt (apputil.c h_drm_open).
if [[ -d $W/addcont ]] && ls "$W/addcont" | grep -q .; then
  say "$T: DLC $(ls "$W/addcont" | tr '\n' ' ')"
  to_tablet "$W/addcont" "$G/fs/addcont0" dlc --no-elf --skip-same
fi
# sa0: (Schriften) aus Sonys systemdata-PUP, einmal gemeinsam, je Spiel ein Link. libpgf liest sa0:data/font/.
sa0=$(ls -d "$ATIV_DUMP"/firmware/*-systemdata/sa0 "$P"/firmware/*-systemdata/sa0 2>/dev/null | sort | tail -1 || true)
if [[ -n ${sa0:-} && -d $sa0 ]]; then
  if ! ssh -o BatchMode=yes "$TAB" "test -f vita/system/sa0/data/font/pvf/ltn0.pvf"; then
    say "Systemdaten sa0 ($(du -sh "$sa0" | cut -f1))"
    ssh -o BatchMode=yes "$TAB" "mkdir -p vita/system"
    tar -C "$(dirname "$sa0")" -c sa0 | ssh -o BatchMode=yes "$TAB" "tar -C vita/system -x"
  fi
  ssh -o BatchMode=yes "$TAB" "ln -sfn \$HOME/vita/system/sa0 $G/fs/sa0"
fi
# PKGj (Demo_Menu) prüft beim Start api.github.com über sceNetResolver. Ohne "online" in
# RECOMP_GAME_OPTIONS bleibt die Laufzeit offline und antwortet mit ENODNS (curl-Fehler 6).
# Sony-Hosts bleiben in net.c gesperrt, und die Einstellung "online" des Spielers gilt weiter.
# vita-native.sh schreibt das Startskript jedes Mal neu, deshalb steht die Zeile hier.
netopt=0; [[ $T == DEMO00001 ]] && netopt=1
sed -e "s|RECOMP_MODULES=[^ ]*|RECOMP_MODULES=$modimgs|" -e "s|RECOMP_TITLE=[A-Z0-9]*|RECOMP_TITLE=$T|" \
    -e "s|game.img [0-9a-f]* |game.img $entry |" -e "s|^# osu!octave.*|# $T im direkten Modus (vita-native.sh)|" "$P/native32/start-native.osu.sh" \
  | awk -v netopt="$netopt" '/^exec / && netopt { print "export RECOMP_GAME_OPTIONS=online" } { print }' \
  | ssh "$TAB" "cat > $G/start-native.sh && chmod +x $G/start-native.sh"
# Die Startseite (home/src/game_library.cpp) beobachtet nur ~/vita/games selbst, nicht die Spielordner darin: der Ordner
# entstand oben ohne Startskript, das Startskript allein meldet sie nicht. Eine kurz angelegte Datei daneben liest neu ein.
ssh -o BatchMode=yes "$TAB" ": > vita/games/.rescan-$T && rm -f vita/games/.rescan-$T"
echo "fertig: $TAB:$G/start-native.sh (Einsprung 0x$entry, Module: ${mods:-keine})"
[[ $run == 1 ]] && ssh "$TAB" "cd $G && ./start-native.sh"
exit 0
