#!/usr/bin/env python3
# gpuload.py [Sekunden]: auf dem Tablet GPU-Auslastung (Panfrost-fdinfo, braucht als root: echo 1 > /sys/bus/platform/devices/11500000.gpu/profiling)
# und fps des laufenden Spiels (aus ~/vita/home/last-game.log). Aufruf: scp native32/gpuload.py "$TABLET":/data/vita/tmp/ && ssh "$TABLET" python3 /data/vita/tmp/gpuload.py 10
import glob, re, subprocess, sys, time
# GPU-Auslastung (Panfrost-fdinfo, braucht profiling=1) und fps des laufenden Vita-Spiels über N Sekunden
N = float(sys.argv[1]) if len(sys.argv) > 1 else 10
pids = [p for p in subprocess.run(["pgrep", "-f", "vita32 "], capture_output=True, text=True).stdout.split()
        if "ld-musl" in open(f"/proc/{p}/cmdline").read()]
if not pids: sys.exit("kein Spiel")
P = pids[-1]
def snap():
    d = {}; seen = {}
    for f in glob.glob(f"/proc/{P}/fdinfo/*"):
        try: t = open(f).read()
        except OSError: continue
        if "drm-driver" not in t: continue
        cid = re.search(r"drm-client-id:\s*(\d+)", t); cid = cid.group(1) if cid else f
        for e, v in re.findall(r"drm-engine-(\S+):\s*(\d+) ns", t): d[e] = max(d.get(e, 0), int(v)) if cid in seen.get(e, ()) else d.get(e, 0) + int(v); seen.setdefault(e, set()).add(cid)
    return d
L = __import__("os").path.expanduser("~/vita/home/last-game.log")
n0 = sum(1 for l in open(L, errors="replace") if "Framerate" in l)
a = snap(); t0 = time.time(); time.sleep(N); b = snap(); dt = time.time() - t0
fr = [l for l in open(L, errors="replace") if "Framerate" in l][n0:]
fps = [float(re.search(r"= ([0-9.]+)", l).group(1)) for l in fr]
print("  ".join(f"{e} {100 * (b[e] - a.get(e, 0)) / (dt * 1e9):.0f} %" for e in sorted(b)),
      f"| fps median {sorted(fps)[len(fps) // 2]:.1f} ({len(fps)} Werte, {min(fps):.1f}-{max(fps):.1f})" if fps else "| keine fps")
lv = [l.strip() for l in open(L, errors="replace") if "Level name:" in l]
print(" ", lv[-1] if lv else "")
