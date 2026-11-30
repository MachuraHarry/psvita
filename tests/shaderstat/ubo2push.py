#!/usr/bin/env python3
"""ubo2push.py <in.spv> <out.spv>: Messexperiment für tests/shaderstat -- jeder Uniform-Block (Storage Class Uniform) eines
übersetzten Shaders wird zum Push-Konstanten-Block (PushConstant), seine Set/Binding-Dekorationen fallen weg. Das Ergebnis
läuft so nicht im Spiel (die Runtime füllt keine Push-Konstanten); es zeigt nur, wie viele Takte Mesa bräuchte, wenn die
Uniforms in den FAU-Registern der Mali lägen statt bei jedem Zugriff aus dem Speicher geladen zu werden."""
import struct, sys

UNIFORM, PUSH = 2, 9
w = list(struct.unpack(f"<{len(open(sys.argv[1], 'rb').read()) // 4}I", open(sys.argv[1], "rb").read()))
uvars, out, i = set(), w[:5], 5
# erster Durchlauf: die OpVariables mit Storage Class Uniform
while i < len(w):
    op, n = w[i] & 0xFFFF, w[i] >> 16
    if op == 59 and w[i + 3] == UNIFORM: uvars.add(w[i + 2])
    i += n
i = 5
while i < len(w):
    op, n = w[i] & 0xFFFF, w[i] >> 16
    ins = w[i:i + n]
    if op == 71 and ins[1] in uvars and ins[2] in (33, 34):   # OpDecorate Binding/DescriptorSet des Blocks: weg
        i += n; continue
    if op == 32 and ins[2] == UNIFORM: ins[2] = PUSH          # OpTypePointer Uniform -> PushConstant
    if op == 59 and ins[3] == UNIFORM: ins[3] = PUSH          # OpVariable
    out += ins; i += n
open(sys.argv[2], "wb").write(struct.pack(f"<{len(out)}I", *out))
print(f"{sys.argv[2]}: {len(uvars)} Uniform-Block(e) -> PushConstant")
