#!/bin/bash
# Dashboard aufs Tablet bringen (und optional starten).
#
#   scripts/menu-deploy.sh            bauen und kopieren
#   scripts/menu-deploy.sh --run      kopieren und Sitzung auf dem Tablet-Bildschirm starten
#   scripts/menu-deploy.sh --no-build nur kopieren (nach dem letzten Build)
#   Ziel: $TABLET oder TABLET= in local.conf, sonst user@tablet
set -euo pipefail
P=$(cd "$(dirname "$0")/.." && pwd)
. "$P/scripts/tablet-target.sh"; TAB=$(tablet_target "$P")
run=0 build=1
for a in "$@"; do case $a in --run) run=1;; --no-build) build=0;; *) echo "unbekannt: $a"; exit 1;; esac; done
[[ $build == 1 ]] && bash "$P/dashboard/build.sh"

ssh_() { ssh -o BatchMode=yes -o ConnectTimeout=8 "$TAB" "$@"; }
ssh_ 'mkdir -p ~/vita/menu/assets ~/.local/share/applications'
echo "== Dashboard nach $TAB:~/vita/menu"
tar -C "$P/dashboard" -cf - out/vita-dashboard out/vita-guard session.sh settings.ini assets | ssh_ 'tar -C ~/vita/menu -x'
ssh_ 'chmod +x ~/vita/menu/session.sh ~/vita/menu/out/vita-dashboard ~/vita/menu/out/vita-guard'
ssh_ 'cp ~/vita/menu/out/vita-dashboard ~/vita/menu/vita-dashboard && cp ~/vita/menu/out/vita-guard ~/vita/menu/vita-guard && chmod +x ~/vita/menu/vita-dashboard ~/vita/menu/vita-guard'
scp -q "$P/dashboard/vita-dashboard.desktop" "$TAB:.local/share/applications/vita-dashboard.desktop"
echo "fertig: $TAB:~/vita/menu/vita-dashboard (plus vita-guard)"
if [[ $run == 1 ]]; then
  echo "== Dashboard auf dem Tablet starten"
  ssh_ 'cd ~ && ./vita/menu/session.sh' || echo "(Exit-Code $?)"
fi
