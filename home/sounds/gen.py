#!/usr/bin/env python3
# Erzeugt die UI-Klänge von NATIV Home (eigene Synthese, keine fremden Aufnahmen): weiche, kurze Töne im Stil einer
# Konsolen-Oberfläche. Aufruf: python3 home/sounds/gen.py  -> home/sounds/*.wav (44,1 kHz, 16 Bit, mono)
import math, os, random, struct, wave

RATE = 44100
OUT = os.path.dirname(os.path.abspath(__file__))

def write(name, samples):
    peak = max(1e-9, max(abs(s) for s in samples))
    with wave.open(os.path.join(OUT, name + ".wav"), "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(RATE)
        w.writeframes(b"".join(struct.pack("<h", int(32767 * 0.9 * s / peak)) for s in samples))

def tone(freqs, dur, attack=0.004, decay=12.0, harmonics=(1.0, 0.25, 0.08), gliss=0.0):
    n = int(RATE * dur); out = []
    for i in range(n):
        t = i / RATE
        env = min(1.0, t / attack) * math.exp(-decay * t)
        s = 0.0
        for f0 in freqs:
            f = f0 * (1.0 + gliss * t / dur)
            for k, a in enumerate(harmonics, start=1):
                s += a * math.sin(2 * math.pi * f * k * t)
        out.append(s * env)
    return out

def mix(*parts):
    n = max(len(p) for _, p in parts); out = [0.0] * n
    for off, p in parts:
        o = int(off * RATE)
        for i, s in enumerate(p):
            if o + i < n: out[o + i] += s
    return out

def pad(p, secs): return p + [0.0] * int(secs * RATE)

# Bewegen: kurzer, heller, weicher Klick
write("move", tone([1760], 0.07, attack=0.002, decay=70, harmonics=(1.0, 0.15)))
# Auswählen: zwei Töne aufwärts (Quinte)
write("select", mix((0.0, tone([880], 0.20, decay=22)), (0.06, tone([1320], 0.26, decay=18))))
# Zurück: zwei Töne abwärts, gedämpft
write("back", mix((0.0, tone([1100], 0.16, decay=30, harmonics=(1.0, 0.1))), (0.05, tone([740], 0.2, decay=26, harmonics=(1.0, 0.1)))))
# Öffnen (Menüs, Overlays): weicher Gleitton aufwärts
write("open", tone([520, 780], 0.28, attack=0.02, decay=10, harmonics=(1.0, 0.2), gliss=0.35))
# Spielstart: aufsteigender Akkord mit Nachklang
random.seed(1)
start = mix((0.0, tone([440], 1.2, decay=3.5)), (0.08, tone([554.4], 1.1, decay=3.5)), (0.16, tone([659.3], 1.0, decay=3.2)),
            (0.24, tone([880], 1.0, decay=3.0, harmonics=(1.0, 0.3, 0.1))))
write("start", pad(start, 0.1))
# Benachrichtigung: zwei weiche, glockige Töne (Terz aufwärts) mit langem Ausklang
write("notify", pad(mix((0.0, tone([1046.5], 0.9, attack=0.006, decay=5.5, harmonics=(1.0, 0.35, 0.12))),
                        (0.11, tone([1318.5], 1.0, attack=0.006, decay=5.0, harmonics=(1.0, 0.3, 0.1)))), 0.05))
print("Klänge geschrieben nach", OUT)
