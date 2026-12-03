#!/bin/bash
# Phoenix auf dem Tablet bauen (Qt 6 aus Alpine) und optional starten.
#
#   home/build-on-tablet.sh          Quellen nach /data/vita/src/phoenix-home, dort bauen
#   home/build-on-tablet.sh --run    danach im Vollbild starten (ESC beendet)
#   Ziel: $TABLET oder TABLET= in local.conf, sonst user@tablet
set -euo pipefail
H=$(cd "$(dirname "$0")" && pwd)
P=$(cd "$H/.." && pwd)
. "$P/scripts/tablet-target.sh"; TAB=$(tablet_target "$P")
run=0; [[ ${1:-} == --run ]] && run=1
ssh_() { ssh -o BatchMode=yes -o ConnectTimeout=8 "$TAB" "$@"; }

echo "== Bootbild"
magick "$H/assets/phoenix-boot.png" -rotate 90 -depth 8 bgra:"$H/assets/phoenix-boot.fb"
echo "== Quellen aufs Tablet"
ssh_ 'mkdir -p /data/vita/src/phoenix-home'
tar -C "$H" -c CMakeLists.txt VERSION src qml shaders sounds session.sh assets/phoenix-boot.png assets/phoenix-boot.fb assets/fonts assets/phoenix-logo-512.png assets/phoenix-logo-128.png assets/glow.png | ssh_ 'tar -C /data/vita/src/phoenix-home -x'
tar -C "$H/../store" -c client.py | ssh_ 'tar -C /data/vita/src/phoenix-home -x && mv /data/vita/src/phoenix-home/client.py /data/vita/src/phoenix-home/store-client.py'
echo "== Bauen auf dem Tablet"
# Systemsoftware für Einstellungen > System: erste Zeile die Version (home/VERSION, z. B. "0.5 Beta"), zweite der Bau --
# Datum und Stand des Repos (+ wenn ungespeicherte Änderungen dabei sind)
VER="$(head -n1 "$H/VERSION")"
BUILD="$(git -C "$P" log -1 --format=%cd --date=format:%y.%m.%d 2>/dev/null || date +%y.%m.%d) ($(git -C "$P" rev-parse --short HEAD 2>/dev/null)$(git -C "$P" diff --quiet HEAD 2>/dev/null || echo +))"
ssh_ "mkdir -p ~/vita/home && printf '%s\n%s\n' '$VER' '$BUILD' > ~/vita/home/system-version"
ssh_ 'mkdir -p /data/vita/tmp; export TMPDIR=/data/vita/tmp; cd /data/vita/src/phoenix-home && cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release > build-config.log 2>&1 || { tail -20 build-config.log; exit 1; }
      cmake --build build -j4 2>&1 | grep -E "error|warning: unused|FAILED|Linking" || true
      ls -la build/phoenix-home build/phoenix-curtain build/phoenix-notify build/phoenix-watchdog build/phoenix-wm
      mkdir -p ~/vita/home
      cp session.sh ~/vita/home/session.sh.neu && chmod +x ~/vita/home/session.sh.neu && mv ~/vita/home/session.sh.neu ~/vita/home/session.sh
      cp assets/phoenix-boot.png ~/vita/home/phoenix-boot.png
      cp assets/phoenix-boot.png ~/vita/home/nativ-boot.png
      cp assets/phoenix-boot.fb ~/vita/home/phoenix-boot.fb
      cp assets/phoenix-boot.fb ~/vita/home/nativ-boot.fb
      for b in home curtain notify watchdog wm; do ln -sfn phoenix-$b build/nativ-$b; done
      if [ -d /data/vita/src/nativ-home/build ]; then
        for b in home curtain notify watchdog wm; do ln -sfn /data/vita/src/phoenix-home/build/phoenix-$b /data/vita/src/nativ-home/build/nativ-$b; done
      fi
      cp /data/vita/src/phoenix-home/store-client.py ~/vita/store-client.py 2>/dev/null || true'
if [[ $run == 1 ]]; then
  echo "== Start (Vollbild)"
  ssh_ 'cd /data/vita/src/phoenix-home && DISPLAY=:0 XAUTHORITY=$HOME/.Xauthority ./build/phoenix-home'
fi
