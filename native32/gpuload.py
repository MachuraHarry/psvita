#!/usr/bin/env python3
# gpuload.py [Sekunden]: auf dem Tablet GPU-Auslastung des laufenden Spiels und von Xorg
# (Panfrost-fdinfo; profiling=1 als root) plus fps aus ~/vita/home/last-game.log.
# Xorg-Zeit ist die glamor-Kopie, falls das Bild nicht gekippt wird. Liegt
# RECOMP_GPU_FENCE_TRACE im Log, kommt dazu die GPU-Zeit des Present-Passes.
# Aufruf: scp native32/gpuload.py "$TABLET":/data/vita/tmp/ && ssh "$TABLET" python3 /data/vita/tmp/gpuload.py 10
import glob, os, re, subprocess, time, sys

N = float(sys.argv[1]) if len(sys.argv) > 1 else 10

def comm_pids(names):
    out = []
    for p in os.listdir("/proc"):
        if not p.isdigit(): continue
        try: c = open(f"/proc/{p}/comm").read().strip()
        except OSError: continue
        if c in names: out.append(p)
    return out

pids = [p for p in subprocess.run(["pgrep", "-f", "vita32 "], capture_output=True, text=True).stdout.split()
        if "ld-musl" in open(f"/proc/{p}/cmdline", errors="replace").read()]
if not pids: sys.exit("kein Spiel")
P = pids[-1]

def snap(pid):
    """engine -> ns. Several fds of one drm client keep the max; clients add up."""
    per = {}
    for f in glob.glob(f"/proc/{pid}/fdinfo/*"):
        try: t = open(f).read()
        except OSError: continue
        if "drm-driver" not in t: continue
        cid = re.search(r"drm-client-id:\s*(\d+)", t)
        cid = cid.group(1) if cid else f
        slot = per.setdefault(cid, {})
        for e, v in re.findall(r"drm-engine-(\S+):\s*(\d+) ns", t):
            v = int(v)
            if v > slot.get(e, 0): slot[e] = v
    merged = {}
    for slot in per.values():
        for e, v in slot.items(): merged[e] = merged.get(e, 0) + v
    return merged

def snap_pids(plist):
    merged = {}
    for pid in plist:
        for e, v in snap(pid).items(): merged[e] = merged.get(e, 0) + v
    return merged

def pct(a, b, dt):
    keys = sorted(set(a) | set(b))
    return [(e, 100 * (b.get(e, 0) - a.get(e, 0)) / (dt * 1e9)) for e in keys]

L = os.path.expanduser("~/vita/home/last-game.log")
n0 = sum(1 for _ in open(L, errors="replace")) if os.path.exists(L) else 0
xorg = comm_pids({"Xorg", "X"})
a = snap(P); ax = snap_pids(xorg); t0 = time.time(); time.sleep(N); b = snap(P); bx = snap_pids(xorg); dt = time.time() - t0
lines = open(L, errors="replace").readlines() if os.path.exists(L) else []
new = lines[n0:]
fr = [l for l in new if "Framerate" in l]
fps = [float(re.search(r"= ([0-9.]+)", l).group(1)) for l in fr if re.search(r"= ([0-9.]+)", l)]
gp = "  ".join(f"{e} {v:.0f} %" for e, v in pct(a, b, dt))
xp = pct(ax, bx, dt)
xs = "  ".join(f"{e} {v:.0f} %" for e, v in xp) if xp else "keine GPU"
pres = []
for l in new:
    if "(present)" not in l: continue
    m = re.search(r"busy ([0-9.]+) ms", l)
    if m: pres.append(float(m.group(1)))
ps = ""
if pres:
    s = sorted(pres)
    ps = f" | present {s[len(s)//2]:.2f} ms ({len(pres)})"
print(f"game {gp} | xorg {xs}{ps}",
      f"| fps median {sorted(fps)[len(fps)//2]:.1f} ({len(fps)} Werte, {min(fps):.1f}-{max(fps):.1f})" if fps else "| keine fps")
lv = [l.strip() for l in lines if "Level name:" in l]
print(" ", lv[-1] if lv else "")
