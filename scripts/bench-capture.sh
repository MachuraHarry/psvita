#!/bin/bash
# bench-capture.sh [Titel]: Prüfbilder vom festen Spielstand, ohne dass jemand am Tablet sitzt.
#
# Spielt fs/savedata0.<SAVE> zurück, startet über die Phoenix-Sitzung und wartet, bis die
# GPU-Zeit pro Bild über HEAVY ms liegt (NFS-Rennen: Prolog ~5 ms, Rennen ~150 ms). Dann
# kill -USR2, dreimal: die Runtime nimmt das jeweils nächste Bild auf
# (RECOMP_CAPTURE_FRAMES, Standard 1) nach captures/frame_<n>.vfc, dazu GXP und SPIR-V.
# Dateien landen in library/bench/<Titel>/ (git-ignoriert). Das Spiel wird danach beendet.
#
#   scripts/bench-capture.sh                 # NFS PCSB00183, SAVE=nach-prolog, HEAVY=40
#   HEAVY=15 WAIT=90 scripts/bench-capture.sh PCSB00079
#
# Braucht eine Runtime mit SIGUSR2 (gfxcap_request_async) und start-native.sh.base.
set -euo pipefail
P=$(cd "$(dirname "$0")/.." && pwd)
. "$P/scripts/tablet-target.sh"; TAB=$(tablet_target "$P")
# USB-SSH fällt weg, ohne minutenlang an einem toten WLAN zu hängen.
ssh() { command ssh -o BatchMode=yes -o ConnectTimeout=10 -o ServerAliveInterval=5 -o ServerAliveCountMax=2 "$@"; }
restore_start() {
	command ssh -o BatchMode=yes -o ConnectTimeout=10 "$TAB" "cd ~/vita/games/${1:-${TITLE:-PCSB00183}} && cp -f start-native.sh.base start-native.sh && chmod +x start-native.sh" || true
}
T=${1:-${TITLE:-PCSB00183}}
SAVE=${SAVE:-nach-prolog}
MARK=${MARK:-reads target}
HEAVY=${HEAVY:-40}
NFR=${NFRAMES:-3}
WAIT=${WAIT:-480}
G="vita/games/$T"
OUT=${OUT:-$P/library/bench/$T}
mkdir -p "$OUT"
trap 'restore_start "$T"' EXIT

if ssh -o BatchMode=yes "$TAB" 'pgrep -f "vita32 game" >/dev/null'; then
	echo "auf dem Tablet läuft schon vita32 game"
	exit 1
fi

ssh -o BatchMode=yes "$TAB" "T=$T G=$G SAVE=$SAVE sh -s" <<'EOF'
set -e
cd ~/$G
[ -f start-native.sh.base ] || { echo "start-native.sh.base fehlt"; exit 1; }
[ -d "fs/savedata0.$SAVE" ] || { echo "Spielstand fs/savedata0.$SAVE fehlt"; exit 1; }
rm -rf captures && mkdir -p captures/gxp captures/spv
{ sed '/^exec /,$d' start-native.sh.base
  echo 'export RECOMP_GPU_FENCE_STATS=1'
  echo 'export RECOMP_GPU_FENCE_TRACE=1'
  echo 'export RECOMP_CAPTURE_FRAMES=2'
  echo 'export RECOMP_CLOCK=fixed'
  echo 'export RECOMP_DUMP_GXP=$PWD/captures/gxp'
  echo 'export RECOMP_SPIRV_DUMP=$PWD/captures/spv'
  sed -n '/^exec /,$p' start-native.sh.base
} > start-native.sh
chmod +x start-native.sh
P=$(pgrep -f "^/home/user/vita/rt32/lib/ld-musl-armhf.so.1.*vita32 game.img" || true)
[ -n "$P" ] && kill -TERM $P
for i in $(seq 60); do
  if pgrep -x phoenix-home >/dev/null || pgrep -x nativ-home >/dev/null; then break; fi
  usleep 500000
done
rm -rf fs/savedata0 && cp -a "fs/savedata0.$SAVE" fs/savedata0
: > ~/vita/home/last-game.log
usleep 3000000
echo "$T" > ~/vita/home/.launch
pkill -TERM -x phoenix-home || true
pkill -TERM -x nativ-home || true
EOF

echo "gestartet ($T), warte auf die Szene und GPU > ${HEAVY} ms ..."
pid=""
deadline=$((SECONDS + WAIT))
seen_mark=0
last_report=-999
menu_noted=0
while [[ $SECONDS -lt $deadline ]]; do
	if [[ $seen_mark == 0 ]]; then
		ssh -o BatchMode=yes "$TAB" "grep -q '$MARK' ~/vita/home/last-game.log" && seen_mark=1 && echo "Szene da"
	fi
	busy=$(ssh -o BatchMode=yes "$TAB" "grep 'gpu fence (1 s)' ~/vita/home/last-game.log | tail -1" || true)
	ms=$(printf '%s\n' "$busy" | sed -n 's/.*gpu busy \([0-9.]*\) ms\/frame.*/\1/p')
	if [[ -n $ms ]]; then
		if (( SECONDS - last_report >= 20 )); then
			echo "  GPU ${ms} ms/frame mark=$seen_mark"
			last_report=$SECONDS
		fi
		# Schwere Szene reicht. Der Marker kommt im Rennen, die leichte Szene bleibt unter der Schwelle.
		awk -v m="$ms" -v h="$HEAVY" 'BEGIN { exit !(m+0 > h+0) }' && { echo "Szene da"; seen_mark=1; break; }
		if (( menu_noted == 0 && SECONDS > 150 )); then
			echo "noch leichte Szene nach ${SECONDS}s (${ms} ms)"
			menu_noted=1
		fi
	fi
	sleep 3
done
[[ $seen_mark == 1 ]] || { echo "Szene nicht erreicht"; exit 1; }
awk -v m="${ms:-0}" -v h="$HEAVY" 'BEGIN { exit !(m+0 > h+0) }' || { echo "GPU blieb bei ${ms:-?} ms, Schwelle $HEAVY"; exit 1; }

for i in $(seq "$NFR"); do
	pid=$(ssh -o BatchMode=yes "$TAB" 'pgrep -f "^/home/user/vita/rt32/lib/ld-musl-armhf.so.1.*vita32 game.img" | head -1')
	[[ -n $pid ]] || { echo "Spiel weg vor Bild $i"; exit 1; }
	before=$(ssh -o BatchMode=yes "$TAB" "grep -c 'capture: done' ~/vita/home/last-game.log || true")
	before=${before:-0}
	echo "SIGUSR2 an $pid (Bild $i)"
	ssh -o BatchMode=yes "$TAB" "kill -USR2 $pid"
	got=0
	# The first race frame copies the guest heap (~360 MB) before it logs "capture: done".
	for k in $(seq 100); do
		now=$(ssh -o BatchMode=yes "$TAB" "grep -c 'capture: done' ~/vita/home/last-game.log || true")
		now=${now:-0}
		if [[ ${now:-0} -gt ${before:-0} ]]; then got=1; break; fi
		if (( k % 10 == 0 )); then echo "  Bild $i noch offen ($((k * 3)) s)"; fi
		sleep 3
	done
	[[ $got == 1 ]] || { echo "Aufnahme $i kam nicht an"; break; }
	sleep 2
done

echo "hole captures ..."
rm -rf "$OUT/captures" "$OUT"/race-*.vfc
ssh -o BatchMode=yes "$TAB" "tar -C ~/$G -cf - captures" | tar -C "$OUT" -xf -
ssh -o BatchMode=yes "$TAB" "cd ~/$G && cp start-native.sh.base start-native.sh && chmod +x start-native.sh; P=\$(pgrep -f '^/home/user/vita/rt32/lib/ld-musl-armhf.so.1.*vita32 game.img' || true); [ -n \"\$P\" ] && kill -TERM \$P; echo beendet"
# ein Bild je Datei, Name aus der Frame-Nummer
shopt -s nullglob
n=0
for f in "$OUT"/captures/frame_*.vfc; do
	n=$((n + 1))
	cp -f "$f" "$OUT/race-$n.vfc"
	echo "  $OUT/race-$n.vfc ($(wc -c < "$f") Bytes)"
done
echo "GXP $(find "$OUT/captures/gxp" -name '*.gxp' 2>/dev/null | wc -l), SPIR-V $(find "$OUT/captures/spv" -name '*.spv' 2>/dev/null | wc -l)"
