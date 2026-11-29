#!/bin/sh
# gpumess.sh "<VAR=wert ...>": startet osu!octave (direkter Modus) auf dem Tablet und misst 5 s lang die GPU-Engine-Zeit
# (Panfrost-fdinfo; vorher als root: echo 1 > /sys/bus/platform/devices/11500000.gpu/profiling) und die fps (RECOMP_METRICS)
cd ~/vita/games/OSU000001
(env RECOMP_METRICS=1 $1 timeout 25 ./start-native.sh > m.log 2>&1 &)
i=0; P=; while [ -z "$P" ] && [ $i -lt 50 ]; do P=$(pgrep -f "[.]/vita32 game.img" | head -1); i=$((i+1)); read -t 0.2 < /dev/zero 2>/dev/null; done
read -t 12 < /dev/zero 2>/dev/null
snap() { f=$(grep -l drm-driver /proc/$P/fdinfo/* 2>/dev/null | head -1); grep -hE "drm-engine-" "$f" | awk '{print $1, $2}'; }
snap > /tmp/s0; read -t 5 < /dev/zero 2>/dev/null; snap > /tmp/s1
paste /tmp/s0 /tmp/s1 | awk '{printf "  %-24s %5.1f %% ausgelastet\n", $1, ($4-$2)/5e7}'
read -t 9 < /dev/zero 2>/dev/null
grep "metrics:" m.log | tail -1 | sed -E 's/ +metrics: //; s/  speed.*window/ window/; s/  (gpu|soft):.*//'
