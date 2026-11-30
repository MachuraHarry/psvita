#!/bin/bash
# NATIV Home auf dem Tablet bauen (Qt 6 aus Alpine) und optional starten.
#
#   home/build-on-tablet.sh          Quellen nach /data/vita/src/nativ-home, dort bauen
#   home/build-on-tablet.sh --run    danach im Vollbild starten (ESC beendet)
#   Ziel: $TABLET oder TABLET= in local.conf, sonst user@tablet
set -euo pipefail
H=$(cd "$(dirname "$0")" && pwd)
P=$(cd "$H/.." && pwd)
. "$P/scripts/tablet-target.sh"; TAB=$(tablet_target "$P")
run=0; [[ ${1:-} == --run ]] && run=1
ssh_() { ssh -o BatchMode=yes -o ConnectTimeout=8 "$TAB" "$@"; }

echo "== Quellen aufs Tablet"
ssh_ 'mkdir -p /data/vita/src/nativ-home'
tar -C "$H" -c CMakeLists.txt src qml shaders sounds session.sh assets/nativ-boot.png assets/fonts | ssh_ 'tar -C /data/vita/src/nativ-home -x'
tar -C "$H/../store" -c client.py | ssh_ 'tar -C /data/vita/src/nativ-home -x && mv /data/vita/src/nativ-home/client.py /data/vita/src/nativ-home/store-client.py'
echo "== Bauen auf dem Tablet"
ssh_ 'mkdir -p /data/vita/tmp; export TMPDIR=/data/vita/tmp; cd /data/vita/src/nativ-home && cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release > build-config.log 2>&1 || { tail -20 build-config.log; exit 1; }
      cmake --build build -j4 2>&1 | grep -E "error|warning: unused|FAILED|Linking" || true
      ls -la build/nativ-home build/nativ-curtain; mkdir -p ~/vita/home; cp session.sh ~/vita/home/session.sh; chmod +x ~/vita/home/session.sh
      cp assets/nativ-boot.png ~/vita/home/nativ-boot.png
      cp /data/vita/src/nativ-home/store-client.py ~/vita/store-client.py 2>/dev/null || true'
if [[ $run == 1 ]]; then
  echo "== Start (Vollbild)"
  ssh_ 'cd /data/vita/src/nativ-home && DISPLAY=:0 XAUTHORITY=$HOME/.Xauthority ./build/nativ-home'
fi
