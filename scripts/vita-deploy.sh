#!/bin/bash
# vita-deploy.sh: ein mit vita-build.sh gebautes Spiel aufs Tablet bringen (und starten).
#
#   scripts/vita-deploy.sh <TITEL-ID>            kopieren nach ~/vita/games/<ID>/ auf dem Tablet
#   scripts/vita-deploy.sh <TITEL-ID> --run      kopieren und auf dem Tablet-Bildschirm starten
#   scripts/vita-deploy.sh <TITEL-ID> --run-only nur starten (schon kopiert)
#   scripts/vita-deploy.sh <TITEL-ID> --log      session.log und missed_functions.txt zurückholen
#   Umgebung: TABLET=user@tablet (oder local.conf), VITA_ENV="RECOMP_GFX=soft ..." (zusätzliche Variablen beim Start)
#
# Kopiert nur, was ein Spiel zum Laufen braucht: Binary + libSDL3.so.0 + entry, die Speicherabbilder (*.img) und fs/
# (fs/app0 ist ein Link auf die Spieldateien: tar -h kopiert den Inhalt). Daten unter fs/ werden nur übertragen,
# wenn sie neuer sind (tar --newer ginge nicht über Links, daher: fs nur beim ersten Mal oder mit --fs).
set -euo pipefail
P=$(cd "$(dirname "$0")/.." && pwd)
export ATIV_DUMP=${ATIV_DUMP:-$P/library}
. "$P/scripts/tablet-target.sh"; TAB=$(tablet_target "$P")
T=${1:?Aufruf: vita-deploy.sh <TITEL-ID> [--run|--run-only|--log|--fs]}; shift || true
O=$ATIV_DUMP/decrypted/$T/recomp
exe=$(echo "$T" | tr 'A-Z' 'a-z')
G=vita/games/$T
copy=1 run=0 fs=0 log=0
for a in "$@"; do case $a in --run) run=1;; --run-only) copy=0; run=1;; --log) copy=0; log=1;; --fs) fs=1;; esac; done
ssh_() { ssh -o BatchMode=yes -o ConnectTimeout=8 "$TAB" "$@"; }

if [[ $log == 1 ]]; then
  mkdir -p "$O/tablet"
  for f in session.log missed_functions.txt; do scp -q "$TAB:$G/$f" "$O/tablet/" 2>/dev/null && echo "geholt: $O/tablet/$f"; done
  exit 0
fi

if [[ $copy == 1 ]]; then
  [[ -x $O/aarch64/$exe ]] || { echo "kein Tablet-Build: $O/aarch64/$exe (scripts/vita-build.sh)"; exit 1; }
  ssh_ "mkdir -p $G"
  echo "== Programm (Binary, libSDL3, entry)"
  tar -C "$O/aarch64" -c "$exe" libSDL3.so.0 entry | ssh_ "tar -C $G -x"
  echo "== Speicherabbilder"
  ( cd "$O" && tar -c *.img ) | ssh_ "tar -C $G -x"
  if [[ $fs == 1 ]] || ! ssh_ "test -d $G/fs"; then
    echo "== Spieldateien fs/ ($(du -shL "$O/fs" | cut -f1))"
    tar -C "$O" -ch --exclude=savedata0 fs | ssh_ "tar -C $G -x"
  fi
  # Startskript auf dem Tablet: Umgebung für PanVK auf der G71, Module, Einsprung
  ssh_ "cat > $G/start.sh" <<EOF
#!/bin/sh
# $T starten (von vita-deploy.sh angelegt). Zusätzliche Variablen: VITA_ENV="RECOMP_GFX=soft" ./start.sh
cd "\$(dirname "\$0")"
export DISPLAY=\${DISPLAY:-:0} XAUTHORITY=\${XAUTHORITY:-\$HOME/.Xauthority}
export PAN_I_WANT_A_BROKEN_VULKAN_DRIVER=1 SDL_GPU_VULKAN_ALLOW_NONCONFORMANT=1
export RECOMP_MODULES=\$(ls *.img | grep -v '^game.img\$' | paste -sd,)
export RECOMP_TITLE=$T RECOMP_HITCH_LOG=50
[ -f session.log ] && mv -f session.log session.prev.log
( env \$VITA_ENV ./$exe game.img \$(cat entry) 100000000000; echo \$? > .rc ) 2>&1 | tee session.log
rc=\$(cat .rc)
echo "Exit: \$rc"; [ -s missed_functions.txt ] && echo "Fundstellen: missed_functions.txt (vita-deploy.sh $T --log)"
EOF
  ssh_ "chmod +x $G/start.sh $G/$exe"
  echo "kopiert nach $TAB:$G"
fi

if [[ $run == 1 ]]; then
  echo "== Start auf dem Tablet (Bildschirm), Log: $G/session.log"
  to=; [[ -n ${VITA_TIMEOUT:-} ]] && to="timeout $VITA_TIMEOUT"   # (VITA_TIMEOUT=60: nach 60 s beenden)
  ssh_ "cd $G && VITA_ENV='${VITA_ENV:-}' $to ./start.sh" || echo "(Exit-Code $?)"
fi
