#!/usr/bin/env python3
"""mkimports.py <decrypted/<TITEL-ID>> <out-ordner>: legt für loader32 imports.tsv und entry an.
Importe = Funktionen der Nativ-Analyse (analysis/eboot.data.json), deren Name ein Sony-Import aus VitaSDKs
NID-Datenbank ist (decrypt/nidmap.tsv). Einsprung = module_start mit Thumb-Bit."""
import json, os, sys

NATIV = os.environ.get("NATIV", os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "src", "nativ"))
game, out = sys.argv[1], sys.argv[2]
names = set()
for l in open(os.path.join(NATIV, "decrypt", "nidmap.tsv")):
    p = l.rstrip("\n").split("\t")
    if len(p) >= 3: names.add(p[2])
d = json.load(open(os.path.join(game, "analysis", "eboot.data.json")))
imp = sorted((a, n) for n, a in d["functions"].items() if n in names)
os.makedirs(out, exist_ok=True)
with open(os.path.join(out, "imports.tsv"), "w") as f:
    for a, n in imp: f.write(f"{a:08x}\t{n}\n")
ms = d["functions"]["module_start"]
if (ms & ~1) not in d["arm"]: ms |= 1   # (Thumb, außer Nativs Analyse hat sie als ARM-Funktion erkannt)
with open(os.path.join(out, "entry"), "w") as f: f.write(f"{ms:x}\n")
print(f"{len(imp)} Importe, module_start 0x{ms:08x} ({'Thumb' if ms & 1 else 'ARM'})")
