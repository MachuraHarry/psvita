#!/bin/bash
# gpu-bench.sh [Titel]: Prüfbilder aus library/bench/<Titel>/*.vfc auf dem Tablet abspielen.
#
# Prüft zuerst, dass kein "vita32 game" läuft. Jedes Bild N-mal (RECOMP_REPLAY_TIMES) mit
# RECOMP_GPU_FENCE_STATS=1, dazu GPU- und CPU-Takt (devfreq trans_stat / time_in_state) und
# Temperatur. Das letzte Bild wird mit der Referenz library/bench/<Titel>/<name>.ppm verglichen
# (src/nativ/dev/framediff.py). Die erste Aufnahme ohne Referenz wird selbst zur Referenz.
# Eine Zeile je Bild nach library/bench/results.tsv.
#
#   scripts/gpu-bench.sh                 # PCSB00183, N=3
#   N=5 scripts/gpu-bench.sh PCSB00079
#
# replay32 kommt aus native32/out (native32/build-replay32.sh) und wird bei Bedarf kopiert.
set -euo pipefail
P=$(cd "$(dirname "$0")/.." && pwd)
. "$P/scripts/tablet-target.sh"; TAB=$(tablet_target "$P")
T=${1:-${TITLE:-PCSB00183}}
N=${N:-3}
BENCH=$P/library/bench
SRC=$BENCH/$T
OUT=$BENCH/results.tsv
REPLAY=$P/native32/out/replay32
[[ -d $SRC ]] || { echo "keine Prüfbilder in $SRC"; exit 1; }
shopt -s nullglob
vfcs=("$SRC"/*.vfc)
[[ ${#vfcs[@]} -gt 0 ]] || { echo "keine .vfc in $SRC"; exit 1; }
[[ -x $REPLAY ]] || { echo "replay32 fehlt: native32/build-replay32.sh"; exit 1; }

if ssh -o BatchMode=yes "$TAB" 'pgrep -f "vita32 game" >/dev/null'; then
	echo "auf dem Tablet läuft vita32 game. Prüfstand bricht ab."
	exit 1
fi
ssh -o BatchMode=yes "$TAB" 'mkdir -p /data/vita/tmp/bench ~/vita/tmp/bench-mesa-cache'
remote_sz=$(ssh -o BatchMode=yes "$TAB" 'wc -c < vita/rt32/replay32 2>/dev/null || echo 0')
local_sz=$(wc -c < "$REPLAY")
if [[ $remote_sz != "$local_sz" ]]; then
	scp -q "$REPLAY" "$TAB:vita/rt32/replay32.neu"
	ssh -o BatchMode=yes "$TAB" 'mv vita/rt32/replay32.neu vita/rt32/replay32 && chmod +x vita/rt32/replay32'
fi

[[ -f $OUT ]] || printf 'time\ttitle\tframe\treplays\tgpu_ms\tscene_ms\tgpu_mhz\tcpu_a73_mhz\tcpu_a53_mhz\ttemp_c\tdiff_pct\tnote\n' > "$OUT"

for vfc in "${vfcs[@]}"; do
	base=$(basename "$vfc" .vfc)
	echo "== $T $base  (${N}x)"
	scp -q "$vfc" "$TAB:/data/vita/tmp/bench/$base.vfc"
	ssh -o BatchMode=yes "$TAB" "T=$T BASE=$base N=$N sh -s" <<'EOF' > "/tmp/gpu-bench-$base.log"
set -e
. "$HOME/vita/rt32/nativ-env.sh"
export RECOMP_GFX=gpu RECOMP_GPU_FENCE_STATS=1 RECOMP_GPU_FENCE_TRACE=1 RECOMP_REPLAY_TIMES=$N
export MESA_SHADER_CACHE_DISABLE=false MESA_SHADER_CACHE_DIR=$HOME/vita/tmp/bench-mesa-cache
export SDL_VIDEODRIVER=x11
cd /data/vita/tmp/bench
python3 - <<'PY'
import os, time
def devfreq():
    root = "/sys/class/devfreq"
    if not os.path.isdir(root): return ""
    for n in os.listdir(root):
        if "gpu" in n or n.startswith("11500000"): return os.path.join(root, n)
    return ""
def read(p):
    try: return open(p).read()
    except OSError: return ""
gpu = devfreq()
policies = []
cp = "/sys/devices/system/cpu"
if os.path.isdir(cp):
    for n in sorted(os.listdir(cp)):
        if n.startswith("policy") and os.path.isdir(f"{cp}/cpufreq/{n}"):
            policies.append(f"{cp}/cpufreq/{n}")
        elif n.startswith("cpu") and n[3:].isdigit() and os.path.isdir(f"{cp}/{n}/cpufreq"):
            policies.append(f"{cp}/{n}/cpufreq")
# one dir per policy: related_cpus dedupes
seen = set(); pols = []
for d in policies:
    rel = read(f"{d}/related_cpus").split()
    key = tuple(rel) if rel else (d,)
    if key in seen: continue
    seen.add(key); pols.append(d)
zones = []
tz = "/sys/class/thermal"
if os.path.isdir(tz):
    for n in sorted(os.listdir(tz)):
        if n.startswith("thermal_zone"): zones.append(os.path.join(tz, n))
def snap():
    return {
        "trans": read(f"{gpu}/trans_stat") if gpu else "",
        "pols": [(d, read(f"{d}/stats/time_in_state")) for d in pols],
        "temp": [(read(f"{z}/type").strip(), read(f"{z}/temp").strip()) for z in zones],
        "t": time.time(),
    }
open("/tmp/bench-snap0", "w").write(repr(snap()))
PY
set +e
~/vita/rt32/run32 ~/vita/rt32/replay32 "$BASE.vfc" "$BASE.ppm" > "/tmp/bench-replay-$BASE.txt" 2>&1
echo "replay_exit=$?"
python3 - <<'PY'
import os, time
def devfreq():
    root = "/sys/class/devfreq"
    if not os.path.isdir(root): return ""
    for n in os.listdir(root):
        if "gpu" in n or n.startswith("11500000"): return os.path.join(root, n)
    return ""
def read(p):
    try: return open(p).read()
    except OSError: return ""
gpu = devfreq()
cp = "/sys/devices/system/cpu"
policies = []
if os.path.isdir(cp):
    for n in sorted(os.listdir(cp)):
        if n.startswith("cpu") and n[3:].isdigit() and os.path.isdir(f"{cp}/{n}/cpufreq"):
            policies.append(f"{cp}/{n}/cpufreq")
seen = set(); pols = []
for d in policies:
    rel = read(f"{d}/related_cpus").split()
    key = tuple(rel) if rel else (d,)
    if key in seen: continue
    seen.add(key); pols.append(d)
zones = []
tz = "/sys/class/thermal"
if os.path.isdir(tz):
    for n in sorted(os.listdir(tz)):
        if n.startswith("thermal_zone"): zones.append(os.path.join(tz, n))
snap = {
    "trans": read(f"{gpu}/trans_stat") if gpu else "",
    "pols": [(d, read(f"{d}/stats/time_in_state"), read(f"{d}/cpuinfo_max_freq").strip(), read(f"{d}/related_cpus").strip()) for d in pols],
    "temp": [(read(f"{z}/type").strip(), read(f"{z}/temp").strip()) for z in zones],
}
open("/tmp/bench-snap1", "w").write(repr(snap))
PY
cat "/tmp/bench-replay-$BASE.txt"
echo '---SNAP0---'; cat /tmp/bench-snap0; echo; echo '---SNAP1---'; cat /tmp/bench-snap1; echo
EOF
	ssh -o BatchMode=yes "$TAB" "cat /data/vita/tmp/bench/$base.ppm" > "/tmp/gpu-bench-$base.ppm" || true
	python3 - "$P" "$T" "$base" "$N" "/tmp/gpu-bench-$base.log" "/tmp/gpu-bench-$base.ppm" "$SRC/$base.ppm" "$OUT" <<'PY'
import ast, re, sys, time
from pathlib import Path
root, title, base, n, logp, ppmp, refp, outp = sys.argv[1:]
n = int(n)
text = Path(logp).read_text(errors="replace")
note = ""
m = re.search(r"replay_exit=(\d+)", text)
if not m or m.group(1) != "0":
    note = "replay_exit=" + (m.group(1) if m else "?")
# per-scene busy from fence marks that are not the final present of a frame summary
scenes = []
for line in text.splitlines():
    if "gpu fence mark" not in line: continue
    bm = re.search(r"busy ([0-9.]+) ms", line)
    tm = re.search(r"tgt (0x[0-9a-fA-F]+)", line)
    if not bm: continue
    if "(present)" in line:
        scenes.append(("present", float(bm.group(1))))
    elif tm:
        scenes.append((tm.group(1), float(bm.group(1))))
fm = re.search(r"gpu fence \(finish\):.*?gpu busy ([0-9.]+) ms/frame", text)
gpu_ms = float(fm.group(1)) if fm else (sum(v for _, v in scenes) / max(n, 1) if scenes else -1)
# clocks
def load_snap(tag):
    i = text.find(tag)
    if i < 0: return {}
    rest = text[i + len(tag):]
    # repr is one line
    line = rest.strip().splitlines()[0] if rest.strip() else ""
    try: return ast.literal_eval(line)
    except (SyntaxError, ValueError): return {}
# snaps are printed after the replay log, find the markers
s0 = load_snap("---SNAP0---")
s1 = load_snap("---SNAP1---")
def trans_times(blob):
    """freq_hz -> time_ms from devfreq trans_stat."""
    out = {}
    rows = [ln for ln in blob.splitlines() if ln.strip()]
    if len(rows) < 3: return out
    for ln in rows[2:]:
        if ln.lower().startswith("total"): break
        parts = ln.replace("*", " ").split()
        if len(parts) < 2: continue
        try:
            freq = int(parts[0]); ms = int(parts[-1])
        except ValueError: continue
        out[freq] = ms
    return out
def mhz(before, after):
    if not before or not after: return ""
    num = den = 0
    for f, t1 in after.items():
        dt = t1 - before.get(f, 0)
        if dt < 0: dt = 0
        num += f * dt; den += dt
    if not den: return ""
    return f"{num / den / 1e6:.0f}"
gpu_mhz = mhz(trans_times(s0.get("trans", "")), trans_times(s1.get("trans", "")))
def tis(blob):
    out = {}
    for ln in blob.splitlines():
        p = ln.split()
        if len(p) == 2 and p[0].isdigit():
            out[int(p[0])] = int(p[1])
    return out
a73 = a53 = ""
# snap1 pols are (dir, time_in_state, max_freq, related)
pols1 = s1.get("pols") or []
# snap0 pols were (dir, time_in_state) only -- match by order
pols0 = s0.get("pols") or []
rated = []
for i, item in enumerate(pols1):
    if not isinstance(item, (list, tuple)) or len(item) < 2: continue
    after = tis(item[1])
    before = tis(pols0[i][1]) if i < len(pols0) and isinstance(pols0[i], (list, tuple)) and len(pols0[i]) > 1 else {}
    mx = 0
    try: mx = int(item[2]) if len(item) > 2 and str(item[2]).isdigit() else (max(after) if after else 0)
    except ValueError: mx = 0
    num = den = 0
    for f, t1 in after.items():
        dt = t1 - before.get(f, 0)
        if dt > 0: num += f * dt; den += dt
    avg = num / den if den else 0
    rated.append((mx, avg))
if rated:
    rated.sort()
    # lower max freq is the A53 cluster, higher is the A73
    a53 = f"{rated[0][1] / 1000:.0f}" if rated[0][1] else ""
    a73 = f"{rated[-1][1] / 1000:.0f}" if rated[-1][1] else ""
    if len(rated) == 1: a73, a53 = a53, ""
temps = []
for typ, raw in s1.get("temp") or []:
    if str(raw).lstrip("-").isdigit(): temps.append((str(typ).lower(), int(raw)))
temp = ""
for typ, v in temps:
    if any(k in typ for k in ("gpu", "mali", "g3d")): temp = f"{v / 1000:.1f}"; break
if not temp and temps: temp = f"{max(v for _, v in temps) / 1000:.1f}"
diff = ""
ppm = Path(ppmp); ref = Path(refp)
if ppm.exists() and ppm.stat().st_size > 32:
    if not ref.exists():
        ref.write_bytes(ppm.read_bytes()); diff = "ref"
    else:
        import math
        def ppm_bytes(p):
            data = Path(p).read_bytes()
            if not data.startswith(b"P6"): return None
            # header lines
            lines = data.split(b"\n", 3)
            if len(lines) < 4: return None
            wh = lines[1].split()
            return tuple(map(int, wh)), lines[3]
        try:
            a = ppm_bytes(ppm); b = ppm_bytes(ref)
            if not a or not b or a[0] != b[0]:
                diff = "size"; note = (note + " " if note else "") + "bildgroesse"
            else:
                (w, h), pa = a; _, pb = b
                npx = w * h; cnt = 0
                mlen = min(len(pa), len(pb)) // 3 * 3
                for i in range(0, mlen, 3):
                    if math.sqrt((pa[i]-pb[i])**2 + (pa[i+1]-pb[i+1])**2 + (pa[i+2]-pb[i+2])**2) > 36:
                        cnt += 1
                diff = f"{100.0 * cnt / npx:.2f}"
        except Exception as e:
            diff = "err"; note = (note + " " if note else "") + str(e)
else:
    note = (note + " " if note else "") + "kein ppm"
scene_s = ";".join(f"{k}:{v:.2f}" for k, v in scenes)
row = "\t".join([
    time.strftime("%Y-%m-%dT%H:%M:%S"), title, base, str(n),
    f"{gpu_ms:.1f}" if gpu_ms >= 0 else "", scene_s, gpu_mhz, a73, a53, temp, diff, note.strip(),
])
print(row)
with open(outp, "a") as f: f.write(row + "\n")
PY
done
echo "-> $OUT"
