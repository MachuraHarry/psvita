#!/usr/bin/env python3
"""migrate-start-scripts.py [games-dir]: auf dem Tablet jedes ~/vita/games/<ID>/start-native.sh auf die zentrale Runtime
umstellen (einmalig, 2026-11-30): die gemeinsamen Einstellungen fallen weg und kommen aus ~/vita/rt32/nativ-env.sh, die
Runtime aus ~/vita/rt32/vita32 ("$VITA32"). Was ein Spiel selbst setzt (Module, Titel, Sonderfälle), bleibt. Sicherung:
start-native.sh.vor-zentral; die Runtime-Kopie des Spiels wird zu vita32.vor-zentral."""
import os, re, sys

COMMON = {"DISPLAY", "XAUTHORITY", "PAN_I_WANT_A_BROKEN_VULKAN_DRIVER", "SDL_GPU_VULKAN_ALLOW_NONCONFORMANT", "SDL_AUDIO_DRIVER",
          "PANVK_DEBUG", "RECOMP_PRESENT_IDLE_MS", "RECOMP_FRAMES_IN_FLIGHT", "RECOMP_AUDIO_QUEUE", "RECOMP_ANISO",
          "RECOMP_POST_AA", "RECOMP_GPU_F16", "RECOMP_GPU_F16_TYPES"}
SOURCE = '. "$HOME/vita/rt32/nativ-env.sh"   # gemeinsame Einstellungen und Runtime aller Spiele (native32/nativ-env.sh, deploy-runtime.sh)\n'
root = sys.argv[1] if len(sys.argv) > 1 else os.path.expanduser("~/vita/games")
for g in sorted(os.listdir(root)):
    f = os.path.join(root, g, "start-native.sh")
    if not os.path.isfile(f):
        continue
    lines = open(f).read().splitlines(True)
    if any("nativ-env.sh" in l for l in lines):
        print(f"{g}: schon umgestellt"); continue
    out, dropped = [], []
    for l in lines:
        m = re.match(r"export\s+(.*)", l)
        if m:
            names = re.findall(r"([A-Z_][A-Z0-9_]*)=", m.group(1).split("#")[0])
            if names and all(n in COMMON for n in names):
                dropped.append(names[0]); continue
            assert not any(n in COMMON for n in names), f"{g}: gemischte Zeile {l!r}"
        if l.startswith("exec ") and "./vita32" in l:
            l = l.replace("./vita32", '"$VITA32"')
        out.append(l)
    i = next(k for k, l in enumerate(out) if l.startswith("cd "))   # nach dem cd
    out.insert(i + 1, SOURCE)
    os.replace(f, f + ".vor-zentral")
    open(f, "w").write("".join(out)); os.chmod(f, 0o755)
    v = os.path.join(root, g, "vita32")
    if os.path.isfile(v):
        os.replace(v, v + ".vor-zentral")
    print(f"{g}: {len(dropped)} gemeinsame Zeilen -> nativ-env.sh; eigene: {sum(1 for l in out if l.startswith('export '))}")
