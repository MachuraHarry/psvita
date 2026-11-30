#!/usr/bin/env python3
"""mkplugin.py <modul.suprx.elf | ordner> ...: verschiebbare Vita-Module (ELF-Typ 0xfe04), die ein Spiel erst zur Laufzeit
mit sceKernelLoadStartModule lädt, als .nmod-Datei für den direkten Modus (native_arm32.c, native_module_load).

Die Runtime legt das Modul an eine freie Adresse, trägt die Relokationen ein, lenkt die Import-Stubs in die Runtime und
meldet die Exporte an. Beispiel: Final Fantasy X-2 lädt je Zauber ein eigenes magic_NNNN.suprx (843 Stück, alle bei
0x81000000 gelinkt, also auf derselben Adresse wie das Hauptprogramm).

Ausgabe neben dem ELF: <name>.suprx.nmod (aus x.suprx.elf wird x.suprx.nmod). Ein Ordner: jedes *.suprx.elf darin (rekursiv).

Format (little endian):
  "NMOD", u32 Version 1, u32 Spanne (Bytes ab Segment 0), u32 Codegröße (Segment 0), u32 nseg, u32 nfix, u32 nimp,
  u32 nexp, u32 narm, u32 module_start, u32 module_stop (relativ, Bit 0 = Thumb; 0xffffffff: keins), char name[32]
  nseg x {u32 Offset, u32 Dateigröße, u32 Speichergröße, Dateigröße Bytes}
  nfix x {u32 Offset, u32 Typ (2 ABS32, 0x2b/0x2c ARM MOVW/MOVT, 0x2f/0x30 Thumb MOVW/MOVT), u32 Wert relativ zur Basis}
  nimp x {u32 Offset des Stubs, char name[60]}
  nexp x {u32 Offset (Bit 0 = Thumb), char name[60]}
  narm x {u32 Offset}   (ARM-Funktionen, die die Runtime aufrufen kann: Exporte ohne Thumb-Bit)
"""
import os, struct, sys

N = os.environ.get("NATIV") or os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "src", "nativ")
sys.path.insert(0, os.path.join(N, "recompiler"))
from analyze import Module   # noqa: E402
from imports import known_names   # noqa: E402

SPECIAL = {0x935CD196: "module_start", 0x79F8E492: "module_stop", 0x913482A9: "module_exit"}
ABS = {2, 38, 0x2b, 0x2c, 0x2f, 0x30}
RELATIVE = {3, 10, 28, 29, 30, 42, 0x2d, 0x2e, 0x31, 0x32}   # PC-relativ: bleiben beim Verschieben gleich (Segmente behalten den Abstand)


def convert(path, names):
    m = Module(path)
    if m.etype != 0xfe04:
        raise ValueError(f"{path}: ELF-Typ {m.etype:#x}, kein verschiebbares Modul")
    base = m.loads[0][2]
    rel = lambda a: (a - base) & 0xffffffff
    span = max(s[2] + s[5] for s in m.loads) - base
    segs = [(rel(s[2]), s[4], s[5], m.b[s[1]:s[1] + s[4]]) for s in m.loads]
    fix = []
    for symseg, typ, datseg, addend, off in m.relocations():
        if typ in RELATIVE:
            continue
        if typ not in ABS:
            raise ValueError(f"{path}: Relokationstyp {typ:#x} nicht unterstützt")
        fix.append((rel(m.loads[datseg][2]) + off, 2 if typ == 38 else typ, (rel(m.loads[symseg][2]) + addend) & 0xffffffff))
    imp = []
    for lib, fns, vs in m.imports():
        if vs:
            raise ValueError(f"{path}: importierte Variablen ({lib}) nicht unterstützt")
        imp += [(rel(a), names.get((lib, nid), f"{lib}_{nid:08X}")) for nid, a in fns]
    exp, start, stop, arm = [], 0xffffffff, 0xffffffff, []
    for lib, nid, a, var in m.export_table():
        if var:
            continue
        r = rel(a)
        if not lib and nid == 0x935CD196: start = r
        elif not lib and nid == 0x79F8E492: stop = r
        elif lib: exp.append((r, names.get((lib, nid), f"{lib}_{nid:08X}")))
        else: continue
        if not r & 1: arm.append(r)
    out = path[:-4] + ".nmod" if path.endswith(".elf") else path + ".nmod"
    with open(out, "wb") as f:
        f.write(b"NMOD" + struct.pack("<10I", 1, span, m.loads[0][5], len(segs), len(fix), len(imp), len(exp), len(arm), start, stop))
        f.write(m.name.encode()[:31].ljust(32, b"\0"))
        for o, fs, ms, data in segs: f.write(struct.pack("<3I", o, fs, ms) + data)
        for o, t, v in fix: f.write(struct.pack("<3I", o, t, v))
        for o, n in imp: f.write(struct.pack("<I", o) + n.encode()[:59].ljust(60, b"\0"))
        for o, n in exp: f.write(struct.pack("<I", o) + n.encode()[:59].ljust(60, b"\0"))
        for o in arm: f.write(struct.pack("<I", o))
    return out, m.name, span, len(fix), len(imp), len(exp)


def main():
    if len(sys.argv) < 2:
        print(__doc__); sys.exit(1)
    names, files = known_names(), []
    for a in sys.argv[1:]:
        if os.path.isdir(a):
            for d, _, fs in os.walk(a):
                files += sorted(os.path.join(d, f) for f in fs if f.endswith(".suprx.elf"))
        else:
            files.append(a)
    for i, p in enumerate(files):
        out, name, span, nf, ni, ne = convert(p, names)
        if i < 3 or i == len(files) - 1:
            print(f"{os.path.basename(out)}: {name}, {span:#x} Bytes, {nf} Relokationen, {ni} Importe, {ne} Exporte")
        elif i == 3:
            print("...")
    print(f"{len(files)} Module")


if __name__ == "__main__":
    main()
