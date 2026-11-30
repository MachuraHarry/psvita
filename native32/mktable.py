#!/usr/bin/env python3
"""mktable.py <decrypted/<TITEL-ID>> <out.tbl> [--main <name>]: die Tabelle, mit der die Nativ-Runtime im direkten Modus (RECOMP_NATIVE)
echten ARM-Code statt rekompiliertem C anspricht. Quelle: Nativs Analyse (analysis/*.data.json) des Spiels und seiner
Module (pack.toml MODULES), also dieselben Adressen wie in game.img / <modul>.img.

Zeilen:
  I <adresse> <name>    Import-Stub (16 Byte, Platzhalter "mvn r0,#0; bx lr"), wird zur Falle in die Runtime gepatcht
  A <adresse>           Funktion im ARM-Modus (alle anderen gelten als Thumb, wie bei Nativ)
  C <von> <bis>         Codebereich (.text) eines Images: Adressen dort sind aufrufbarer Gastcode
"""
import json, os, re, sys

args = sys.argv[1:]
main = "eboot"   # --main <name>: ein anderes Hauptprogramm des Spiels (analysis/<name>.data.json), etwa ein per sceAppMgrLoadExec gestartetes
if "--main" in args:
    i = args.index("--main"); main = args[i + 1]; del args[i:i + 2]
game, out = args[0], args[1]
STUB = bytes.fromhex("0000e0e31eff2fe1")   # mvn r0, #0 ; bx lr  (der Platzhalter des Vita-Laders)


def modules(game):
    """die Module des Spiels aus seinem pack.toml (MODULES = "a b"), Reihenfolge wie RECOMP_MODULES"""
    title = os.path.basename(os.path.normpath(game))
    toml = os.path.join(os.path.dirname(os.path.dirname(os.path.normpath(game))), "packs", title, "pack.toml")
    m = re.search(r'^MODULES\s*=\s*"([^"]*)"', open(toml).read(), re.M) if os.path.isfile(toml) else None
    return m.group(1).split() if m else []


rows, nimp, narm = [], 0, 0
images = [(main, os.path.join(game, "analysis", main + ".data.json"))] + \
         [(m, os.path.join(game, "analysis", m + ".data.json")) for m in modules(game)]
for name, path in images:
    d = json.load(open(path))
    mem = {}
    for b in d["blocks"]:
        if b.get("init") and b.get("bytes"): mem[b["start"]] = bytes.fromhex(b["bytes"])
    def at(a, n):
        for s, data in mem.items():
            if s <= a and a + n <= s + len(data): return data[a - s:a - s + n]
        return b""
    text = [b for b in d["blocks"] if b.get("name") == ".text"] or d["blocks"][:1]
    for b in text: rows.append(f"C {b['start']:08x} {b['start'] + b['size']:08x}")
    exports = {e[2] & ~1 for e in d.get("exports", [])}
    k = 0
    for fname, a in d["functions"].items():
        if a & ~1 in exports or at(a, 8) != STUB: continue
        rows.append(f"I {a:08x} {fname}"); k += 1
    for a in d.get("arm", []): rows.append(f"A {a:08x}")
    nimp += k; narm += len(d.get("arm", []))
    print(f"{name}: {k} Import-Stubs, {len(d.get('arm', []))} ARM-Funktionen, Code {', '.join(f'{b['start']:#x}+{b['size']:#x}' for b in text)}")
with open(out, "w") as f: f.write("\n".join(rows) + "\n")
print(f"-> {out}: {nimp} Stubs, {narm} ARM-Funktionen")
