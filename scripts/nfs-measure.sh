#!/bin/bash
# nfs-measure.sh: reproduzierbare Messung eines Spiels im direkten Modus, vom gesicherten Spielstand aus.
#
#   scripts/nfs-measure.sh <name> ['EXPORT-ZEILE']   z. B.  scripts/nfs-measure.sh f16 'export RECOMP_GPU_F16_TYPES=1'
#
# Ablauf:
#  1. start-native.sh = start-native.sh.base + RECOMP_GPU_FENCE_STATS=1 + EXPORT-ZEILE (base ohne Messzeilen,
#     fehlt sie, wird das aktuelle start-native.sh einmalig als base übernommen).
#  2. fs/savedata0.<SAVE> zurückspielen (SAVE leer: Spielstand bleibt), Spiel über die Phoenix-Sitzung starten.
#  3. NFS (KICK=1): bis zur Spielwelt alle 15 s Bildmitte antippen + Kreuz (Titel "Touch to start", Origin-Dialog),
#     sonst läuft der Demo-Modus mit wechselnden Szenen. Gemessen wird dann der stehende Wagen in Fairhaven.
#     Warten, bis die Messszene WIRKLICH läuft: der Fenstertitel der Runtime muss READY (erweiterter Regex) bei
#     zwei Abfragen nacheinander treffen. NFS: Erst nach Ladebildschirm (~150 s) und Film (~2 min, 30 fps,
#     2 Szenen) beginnt das Rennen mit 9 Szenen -> READY='gpu ([5-9]|[1-9][0-9]) scn'. Ein fester Wartewert ab
#     einer Logzeile reicht nicht (misst sonst den Film). Bricht ab, wenn das Spiel endet oder TIMEOUT abläuft.
#  4. SETTLE Sekunden warten, dann SAMPLES Proben im Abstand EVERY: Fenstertitel, GPU-Zeit (Fence-Statistik),
#     GPU-Speicher des Spiels (drm-resident-memory), RSS, Swap. Danach Mali-Zähler (/tmp/mperf, braucht
#     unstable_ioctls=Y) und Screenshot. Zusammenfassung mit Medianen am Ende.
# Ergebnis: $OUT/<name>.txt und $OUT/<name>.png
# Umgebung: KICK (NFS 1, sonst 0), TITLE (PCSB00183), SAVE (nach-prolog; leer = nicht zurücksetzen), READY (s. o.; leer = nur MARK),
#   MARK (Logzeile, ab der überhaupt gesucht wird; 'reads target'), SETTLE (20), SAMPLES (12), EVERY (10),
#   TIMEOUT (900 s ab Start), FENCE (1; 0 = ohne Fence-Statistik: echte Bildrate, ~110 Command Buffer/s weniger, aber
#   keine GPU-Zeit), OUT. Dauer NFS: ~5 min bis zum Rennen + SETTLE + SAMPLES*EVERY (~2,5 min).
set -euo pipefail
P=$(cd "$(dirname "$0")/.." && pwd)
. "$P/scripts/tablet-target.sh"; TAB=$(tablet_target "$P")
name=${1:?Name}; line=${2:-}
T=${TITLE:-PCSB00183}; SAVE=${SAVE-nach-prolog}; MARK=${MARK:-reads target}
case $T in PCSB00183) dready='gpu ([5-9]|[1-9][0-9]) scn'; dkick=1 ;; *) dready=''; dkick=0 ;; esac
KICK=${KICK:-$dkick}
READY=${READY-$dready}; SETTLE=${SETTLE:-20}; SAMPLES=${SAMPLES:-12}; EVERY=${EVERY:-10}; TIMEOUT=${TIMEOUT:-900}
OUT=${OUT:-$P/library/measure/$T}; mkdir -p "$OUT"
G="vita/games/$T"
S() { ssh -o BatchMode=yes -o ConnectTimeout=10 "$TAB" "$@"; }

S "T=$T G=$G FENCE=${FENCE:-1} SAVE='$SAVE' LINE='${line//\'/\'\\\'\'}' sh -s" <<'EOF'
set -e
cd ~/$G
[ -f start-native.sh.base ] || { grep -q RECOMP_GPU_FENCE_STATS start-native.sh && { echo "start-native.sh enthält Messzeilen, base fehlt"; exit 1; }; cp start-native.sh start-native.sh.base; }
{ sed '/^exec /,$d' start-native.sh.base; [ "$FENCE" = 0 ] || echo 'export RECOMP_GPU_FENCE_STATS=1'; [ -n "$LINE" ] && echo "$LINE"; sed -n '/^exec /,$p' start-native.sh.base; } > start-native.sh
chmod +x start-native.sh
P=$(pgrep -f "ld-musl-armhf.so.1.*vita3[2] game.img" || true)
[ -n "$P" ] && kill -TERM $P
for i in $(seq 60); do
  if pgrep -x phoenix-home >/dev/null || pgrep -x nativ-home >/dev/null; then break; fi
  usleep 500000
done
if [ -n "$SAVE" ]; then
  [ -d "fs/savedata0.$SAVE" ] || { echo "fs/savedata0.$SAVE fehlt"; exit 1; }
  rm -rf fs/savedata0 && cp -a "fs/savedata0.$SAVE" fs/savedata0
fi
: > ~/vita/home/last-game.log   # (the marker must come from this run's log, not the last one's)
usleep 3000000
echo "$T" > ~/vita/home/.launch; pkill -TERM -x phoenix-home || true; pkill -TERM -x nativ-home || true
EOF
t0=$(date +%s)
echo "gestartet ($name, $(date +%T)), warte auf die Messszene${READY:+ (Titel ~ /$READY/)} ..."

# Warten: erst MARK im Log, dann READY im Fenstertitel (zweimal hintereinander).
hits=0; seen=0; title=
while :; do
  el=$(( $(date +%s) - t0 ))
  [ "$el" -gt "$TIMEOUT" ] && { echo "TIMEOUT nach ${el} s, letzter Titel: $title"; exit 1; }
  st=$(S "pgrep -f 'ld-musl-armhf.so.1.*vita3[2] game.img' >/dev/null && echo laeuft || echo weg
          grep -q '$MARK' ~/vita/home/last-game.log && echo mark || echo nomark
          DISPLAY=:0 XAUTHORITY=\$HOME/.Xauthority xdotool getwindowfocus getwindowname 2>/dev/null || true") || st=
  run=$(sed -n 1p <<<"$st"); mk=$(sed -n 2p <<<"$st"); title=$(sed -n 3p <<<"$st")
  if [ "$run" = weg ] && [ "$el" -gt 30 ]; then echo "Spiel läuft nicht mehr (nach ${el} s):"; S 'tail -5 ~/vita/home/last-game.log'; exit 1; fi
  if [ "$mk" != mark ] && [ "$KICK" = 1 ] && [ "$el" -gt 20 ] && [ $((el % 15)) -lt 5 ]; then
    # bis zur Spielwelt: Bildmitte antippen ("Touch to start") und Kreuz = Leertaste (Origin-Dialog); verhindert den
    # Demo-Modus (Film und Demo-Rennen mit wechselnden Szenen) -> immer dieselbe Szene: der stehende Wagen in Fairhaven
    S "export DISPLAY=:0 XAUTHORITY=\$HOME/.Xauthority; read W H <<E
\$(xdotool getdisplaygeometry)
E
       xdotool mousemove \$((W / 2)) \$((H / 2)) click 1; sleep 0.3; xdotool keydown space; sleep 0.2; xdotool keyup space" >/dev/null 2>&1 || true
  fi
  if [ "$mk" = mark ]; then
    [ "$seen" = 0 ] && { echo "  ${el} s: Logzeile '$MARK' da"; seen=1; }
    if [ -z "$READY" ] || grep -Eq "$READY" <<<"$title"; then hits=$((hits + 1)); else hits=0; fi
    [ "$hits" -ge 2 ] && break
  fi
  [ $((el % 60)) -lt 5 ] && echo "  ${el} s: ${title#vitarecomp - }"
  sleep 5
done
echo "  $(( $(date +%s) - t0 )) s: Messszene läuft: ${title#vitarecomp - }"
sleep "$SETTLE"

S "N=$SAMPLES E=$EVERY sh -s" <<'EOF' | tee "$OUT/$name.txt"
export DISPLAY=:0 XAUTHORITY=$HOME/.Xauthority
L=~/vita/home/last-game.log
PID=$(pgrep -f "ld-musl-armhf.so.1.*vita3[2] game.img" | tail -1)
mem() {  # GPU-Speicher des Spiels in MiB: je drm-client-id das Maximum, Clients addiert
  for f in /proc/$PID/fdinfo/*; do
    awk '/^drm-client-id:/{c=$2} /^drm-resident-memory:/{v=$2; u=$3} END{if (c != "") print c, v, u}' "$f" 2>/dev/null
  done | awk '{m=$2; if ($3=="KiB") m/=1024; else if ($3=="GiB") m*=1024; else if ($3!="MiB") m/=1048576
               if (m > x[$1]) x[$1]=m} END{for (k in x) s+=x[k]; printf "%.0f", s}'
}
echo "== Proben (alle ${E} s)"
i=0
while [ $i -lt $N ]; do
  [ -d /proc/$PID ] || { echo "Spiel beendet"; break; }
  t=$(xdotool getwindowfocus getwindowname | sed 's/vitarecomp - //; s/ speed.*//')
  g=$(grep 'gpu fence (1 s)' $L | tail -1 | sed 's/.*frames done, gpu busy //; s/ ms\/frame.*//')
  r=$(awk '/VmRSS/{printf "%.0f", $2/1024}' /proc/$PID/status)
  w=$(free -m | awk '/Swap/{print $3}')
  echo "$(date +%T)  $t  | gpu ${g} ms | gpu-mem $(mem) MiB | rss ${r} MiB | swap ${w} MiB"
  i=$((i + 1)); [ $i -lt $N ] && sleep $E
done
echo "== GPU (Fence-Statistik, letzte 4 s)"; grep "gpu fence (1 s)" $L | tail -4 | sed "s/present submit.*//"
echo "== Zähler (2 s)"
if [ -x /tmp/mperf ]; then /tmp/mperf 2 1 2 2>&1 | grep -E "GPU_ACTIVE|JS0_ACTIVE|JS1_ACTIVE|COMPUTE_ACTIVE|EXEC_CORE_ACTIVE|EXEC_INSTR_COUNT|PERFCNT" | awk '!s[$1]++'; else echo "/tmp/mperf fehlt"; fi
EOF

S "DISPLAY=:0 XAUTHORITY=\$HOME/.Xauthority xwd -root -silent" > "$OUT/$name.xwd"
magick "$OUT/$name.xwd" -rotate -90 -resize 40% "$OUT/$name.png" && rm -f "$OUT/$name.xwd"

# Zusammenfassung: Mediane aus den Proben (fps = erste Zahl im Titel, win = Fenster-fps)
awk '/^[0-9][0-9]:[0-9][0-9]:[0-9][0-9]  /{
       f[++n]=$2; for (i=1;i<=NF;i++) { if ($i=="win") w[n]=$(i+1); if ($i=="gpu" && $(i+2)=="ms") g[n]=$(i+1);
                                         if ($i=="gpu-mem") m[n]=$(i+1); if ($i=="swap") s[n]=$(i+1) } }
     function med(a, k,  i,j,t,b) { for (i=1;i<=k;i++) b[i]=a[i]+0
       for (i=1;i<=k;i++) for (j=i+1;j<=k;j++) if (b[j]<b[i]) { t=b[i]; b[i]=b[j]; b[j]=t }
       return k ? (k % 2 ? b[(k+1)/2] : (b[k/2] + b[k/2+1]) / 2) : 0 }
     function mn(a,k, i,x){x=a[1]+0; for(i=2;i<=k;i++) if(a[i]+0<x) x=a[i]+0; return x}
     function mx(a,k, i,x){x=a[1]+0; for(i=2;i<=k;i++) if(a[i]+0>x) x=a[i]+0; return x}
     END { if (!n) { print "== Zusammenfassung: keine Proben"; exit }
       printf "== Zusammenfassung (%d Proben): fps Median %.1f (%.1f-%.1f), Fenster %.1f, GPU %.1f ms/Bild (%.1f-%.1f), GPU-Speicher %d-%d MiB, Swap %d-%d MiB\n",
         n, med(f,n), mn(f,n), mx(f,n), med(w,n), med(g,n), mn(g,n), mx(g,n), mn(m,n), mx(m,n), mn(s,n), mx(s,n) }' \
  "$OUT/$name.txt" | tee -a "$OUT/$name.txt"
echo "-> $OUT/$name.txt, $OUT/$name.png"
