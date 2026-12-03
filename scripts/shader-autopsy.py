#!/usr/bin/env python3
"""shader-autopsy.py: Top-20 aus einer Aufnahme.

Je Draw die USSE-Befehle (RECOMP_DUMP_GXP, usse_dis -q), die SPIR-V-Größe, die Mali-Takte
(shaderstat gegen PanVK, Device wie die Runtime) und, wenn vorhanden, die GPU-Zeit aus
RECOMP_GPU_FLUSH_EACH. Der Faktor ist Mali-Takte je USSE-Befehl. Die Ursache ist eine
grobe Lesart des SPIR-V (Scratch, Prädikat als if, switch-Schleife, Uniforms aus dem UBO).

  scripts/shader-autopsy.py library/bench/PCSB00183/captures \
      --usse native32/out/usse_dis --shaderstat native32/out/shaderstat-host \
      --shim src/mesa/mesa-26.3.1/build-host/src/panfrost/drm-shim/libpanfrost_noop_drm_shim.so \
      --icd  <panfrost_icd.json> --out library/bench/PCSB00183/autopsy.tsv

--dump ist die Ausgabe von RECOMP_REPLAY_DUMP (Draw-Paare). Fehlt sie, werden Paare aus den
Dateinamen der SPIR-V-Dateien nicht geraten: Vertex allein, Fragment mit dem häufigsten Vertex.
"""
import argparse, os, re, subprocess, sys
from collections import Counter, defaultdict
from pathlib import Path

OP_TYPE_ARRAY, OP_TYPE_POINTER, OP_VARIABLE = 28, 32, 59
OP_ACCESS, OP_LOAD = 65, 61
OP_LOOP, OP_SEL, OP_SWITCH, OP_BRANCH_COND = 246, 247, 251, 250
SC_UNIFORM, SC_FUNCTION = 2, 7

def spirv_words(path):
    data = Path(path).read_bytes()
    if len(data) < 20 or int.from_bytes(data[:4], "little") != 0x07230203:
        return []
    return [int.from_bytes(data[i:i + 4], "little") for i in range(0, len(data) - 3, 4)]

def spirv_cause(words):
    if len(words) < 5:
        return ""
    branches = merges = switches = loops = 0
    arr_len = {}
    ptr_sc, ptr_ty, var_ty = {}, {}, {}
    ubo_loads = 0
    i = 5
    while i < len(words):
        op, ln = words[i] & 0xFFFF, words[i] >> 16
        if not ln or i + ln > len(words):
            break
        w = words[i:i + ln]
        if op == OP_TYPE_ARRAY and ln >= 4:
            arr_len[w[1]] = w[3]
        elif op == OP_TYPE_POINTER and ln >= 4:
            ptr_sc[w[1]] = w[2]
            ptr_ty[w[1]] = w[3]
        elif op == OP_VARIABLE and ln >= 4:
            var_ty[w[2]] = w[1]
        elif op == OP_BRANCH_COND:
            branches += 1
        elif op == OP_SEL:
            merges += 1
        elif op == OP_SWITCH:
            switches += 1
        elif op == OP_LOOP:
            loops += 1
        elif op == OP_LOAD and ln >= 4:
            ptr = w[3]
            ty = var_ty.get(ptr)
            if ptr_sc.get(ty) == SC_UNIFORM:
                ubo_loads += 1
        i += ln
    scratch = 0
    for vid, ty in var_ty.items():
        if ptr_sc.get(ty) != SC_FUNCTION:
            continue
        elem = ptr_ty.get(ty)
        # array length is often a constant id; treat any function array as scratch
        if elem in arr_len:
            scratch += 1
    if scratch:
        return "indizierte Bank (Scratch)"
    if branches > 20 and branches > merges * 2:
        return "Prädikat als if"
    if switches and loops:
        return "Sprung als switch-Schleife"
    if ubo_loads > 8:
        return "Uniforms aus UBO"
    return ""

def parse_usse(text):
    out = {}
    for line in text.splitlines():
        m = re.search(r"([0-9a-fA-F]{8})\.gxp\s+(frag|vert)\s+(\d+) instr", line)
        if not m:
            # path may be longer than the address
            m = re.search(r"([0-9a-fA-F]{8})\.gxp\s+(frag|vert)\s+(\d+) instr", line)
        if m:
            out[int(m.group(1), 16)] = (m.group(2), int(m.group(3)))
    return out

def parse_shaderdb(text):
    """stage-ish prefix -> list of (cycles, spills, ldst, arith, instrs). One pipeline prints one or two lines."""
    rows = []
    for line in text.splitlines():
        if " shader:" not in line or "cycles" not in line:
            continue
        cyc = re.search(r"([0-9.]+) cycles", line)
        ins = re.search(r"(\d+) instrs", line)
        sp = re.search(r"(\d+):(\d+) spills:fills", line)
        ld = re.search(r"([0-9.]+) ldst", line)
        ar = re.search(r"([0-9.]+) arith", line)
        if not cyc:
            continue
        prefix = line.split(" shader:", 1)[0].strip()
        rows.append({
            "prefix": prefix,
            "cycles": float(cyc.group(1)),
            "instrs": int(ins.group(1)) if ins else 0,
            "spills": int(sp.group(1)) if sp else 0,
            "ldst": float(ld.group(1)) if ld else 0,
            "arith": float(ar.group(1)) if ar else 0,
        })
    return rows

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("captures", help="Ordner mit gxp/ und spv/ (oder captures/)")
    ap.add_argument("--usse", default="native32/out/usse_dis")
    ap.add_argument("--shaderstat", default="native32/out/shaderstat-host")
    ap.add_argument("--shim", default="")
    ap.add_argument("--icd", default="")
    ap.add_argument("--dump", default="", help="RECOMP_REPLAY_DUMP")
    ap.add_argument("--flush", default="", help="RECOMP_GPU_FLUSH_EACH-Log")
    ap.add_argument("--out", default="")
    ap.add_argument("--limit", type=int, default=20)
    args = ap.parse_args()
    root = Path(args.captures)
    gxp = root / "gxp" if (root / "gxp").is_dir() else root / "captures" / "gxp"
    spv = root / "spv" if (root / "spv").is_dir() else root / "captures" / "spv"
    if not gxp.is_dir() or not spv.is_dir():
        sys.exit(f"gxp/ oder spv/ fehlt unter {root}")
    usse = {}
    if Path(args.usse).is_file():
        files = sorted(gxp.glob("*.gxp"))
        if files:
            r = subprocess.run([args.usse, "-q", *map(str, files)], capture_output=True, text=True)
            usse = parse_usse(r.stdout + "\n" + r.stderr)
            # usse_dis prints the path; the regex wants the address in the name. Reparse loosely.
            if not usse:
                for line in (r.stdout + "\n" + r.stderr).splitlines():
                    m = re.search(r"([0-9a-fA-F]{8})\.gxp\s+(frag|vert)\s+(\d+) instr", line)
                    if m:
                        usse[int(m.group(1), 16)] = (m.group(2), int(m.group(3)))
    else:
        print(f"usse_dis fehlt ({args.usse}), USSE-Befehle bleiben leer", file=sys.stderr)

    spv_of = {}
    for p in spv.glob("*.spv"):
        m = re.search(r"_([0-9a-fA-F]{8})_(vs|fs)\.spv$", p.name)
        if m:
            spv_of.setdefault(int(m.group(1), 16), []).append(p)

    pairs = []
    if args.dump and Path(args.dump).is_file():
        for line in Path(args.dump).read_text(errors="replace").splitlines():
            m = re.search(r"v (0x[0-9a-fA-F]+) f (0x[0-9a-fA-F]+)", line)
            if m:
                pairs.append((int(m.group(1), 16), int(m.group(2), 16)))
    if not pairs:
        vss = [a for a, ps in spv_of.items() if any(p.name.endswith("_vs.spv") for p in ps)]
        fss = [a for a, ps in spv_of.items() if any(p.name.endswith("_fs.spv") for p in ps)]
        # unpaired: each shader alone (fragment still needs a vertex partner below)
        pairs = [(a, 0) for a in vss] + [(0, a) for a in fss]

    gpu_ms = defaultdict(float)
    if args.flush and Path(args.flush).is_file():
        for line in Path(args.flush).read_text(errors="replace").splitlines():
            bm = re.search(r"busy ([0-9.]+) ms", line)
            vm = re.search(r"vs (0x[0-9a-fA-F]+) fs (0x[0-9a-fA-F]+)", line)
            if bm and vm:
                gpu_ms[(int(vm.group(1), 16), int(vm.group(2), 16))] += float(bm.group(1))

    env = os.environ.copy()
    env["PAN_GPU_ID"] = env.get("PAN_GPU_ID", "6000")
    env["BIFROST_MESA_DEBUG"] = "shaderdb"
    env["MESA_SHADER_CACHE_DISABLE"] = "true"
    env["PAN_I_WANT_A_BROKEN_VULKAN_DRIVER"] = "1"
    if args.shim:
        env["LD_PRELOAD"] = args.shim + ((":" + env["LD_PRELOAD"]) if env.get("LD_PRELOAD") else "")
    if args.icd:
        env["VK_DRIVER_FILES"] = args.icd
        env["VK_ICD_FILENAMES"] = args.icd
    lib = str(Path(args.shim).resolve().parent) if args.shim else ""
    # panvk next to the icd, or the shim's build tree lib dir is not where the .so lives
    if args.icd:
        icd_dir = str(Path(args.icd).resolve().parent)
        env["LD_LIBRARY_PATH"] = icd_dir + ((":" + env["LD_LIBRARY_PATH"]) if env.get("LD_LIBRARY_PATH") else "")

    # one shaderstat process per pair would be slow to start Vulkan. Batch arguments.
    stat = Path(args.shaderstat)
    mali = {}
    if stat.is_file() and args.shim and args.icd:
        dummy_vs = None
        for addr, paths in spv_of.items():
            for p in paths:
                if p.name.endswith("_vs.spv"):
                    dummy_vs = p
                    break
            if dummy_vs:
                break
        args_spv = []
        keys = []
        seen_pair = set()
        for v, f in pairs:
            if (v, f) in seen_pair:
                continue
            seen_pair.add((v, f))
            vp = next((p for p in spv_of.get(v, []) if p.name.endswith("_vs.spv")), None)
            fp = next((p for p in spv_of.get(f, []) if p.name.endswith("_fs.spv")), None)
            if vp and fp:
                args_spv.append(f"{vp},{fp}")
                keys.append((v, f))
            elif vp:
                args_spv.append(str(vp))
                keys.append((v, f))
            elif fp and dummy_vs:
                args_spv.append(f"{dummy_vs},{fp}")
                keys.append((v, f))
        # chunk so the command line stays small
        for i in range(0, len(args_spv), 40):
            chunk, ck = args_spv[i:i + 40], keys[i:i + 40]
            r = subprocess.run([str(stat), *chunk], capture_output=True, text=True, env=env)
            blocks = re.split(r"(?m)^== ", r.stderr)
            # blocks[0] is the feature line; then one block per argument
            bodies = [b for b in blocks[1:]]
            for key, body in zip(ck, bodies):
                rows = parse_shaderdb(body)
                if not rows:
                    continue
                mali[key] = rows
            if r.returncode and not mali:
                sys.stderr.write(r.stderr[-2000:])
    else:
        print("shaderstat, Shim oder ICD fehlt: Mali-Takte bleiben leer", file=sys.stderr)

    rows_out = []
    seen = set()
    for v, f in pairs:
        for addr, stage in ((v, "vert"), (f, "frag")):
            if not addr or addr in seen:
                continue
            seen.add(addr)
            kind, ins = usse.get(addr, ("", 0))
            paths = spv_of.get(addr, [])
            spv_bytes = paths[0].stat().st_size if paths else 0
            cause = spirv_cause(spirv_words(paths[0])) if paths else ""
            # mali rows: for a vertex, sum IDVS position+varying; for a fragment, the fragment line
            cycles = spills = 0
            hit = mali.get((v, f), [])
            if stage == "vert":
                take = [x for x in hit if "FRAG" not in x["prefix"].upper() and "fragment" not in x["prefix"].lower()]
                if not take:
                    take = hit[:2] if f == 0 else []
            else:
                take = [x for x in hit if "FRAG" in x["prefix"].upper() or "fragment" in x["prefix"].lower()]
            cycles = sum(x["cycles"] for x in take)
            spills = sum(x["spills"] for x in take)
            if spills and not cause:
                cause = "Spills"
            if not cause and take and sum(x["ldst"] for x in take) > sum(x["arith"] for x in take):
                cause = "lade-gebunden"
            factor = cycles / ins if ins else 0
            gms = 0
            for (vv, ff), ms in gpu_ms.items():
                if addr in (vv, ff):
                    gms += ms
            rows_out.append((factor, cycles, ins, addr, kind or stage, spv_bytes, spills, gms, cause))
    rows_out.sort(key=lambda r: r[0], reverse=True)
    top = rows_out[: args.limit]
    header = "factor\tmali_cycles\tusse_insns\taddr\tstage\tspv_bytes\tspills\tgpu_ms\tcause"
    lines = [header]
    for factor, cycles, ins, addr, stage, spv_bytes, spills, gms, cause in top:
        lines.append(f"{factor:.2f}\t{cycles:.1f}\t{ins}\t{addr:08x}\t{stage}\t{spv_bytes}\t{spills}\t{gms:.2f}\t{cause}")
    text = "\n".join(lines) + "\n"
    sys.stdout.write(text)
    if args.out:
        Path(args.out).write_text(text)

if __name__ == "__main__":
    main()
