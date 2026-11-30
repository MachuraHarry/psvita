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

def noise(dur, cutoff=0.08, decay=40.0, attack=0.002, seed=7):
    # weiches Rauschen (einpoliger Tiefpass), für Luft und Anschlag
    rnd = random.Random(seed); n = int(RATE * dur); out = []; y = 0.0
    for i in range(n):
        t = i / RATE
        y += cutoff * ((rnd.random() * 2 - 1) - y)
        out.append(y * min(1.0, t / attack) * math.exp(-decay * t))
    return out

def gain(p, g): return [x * g for x in p]

# Lautstärken der Klänge untereinander (write() normalisiert jeden einzeln; die Abstufung macht Main.qml)
# Bewegen: sehr kurzer, weicher, heller Tick mit etwas Luft
write("move", mix((0.0, tone([2350], 0.045, attack=0.0015, decay=110, harmonics=(1.0, 0.12))),
                  (0.0, gain(noise(0.03, cutoff=0.25, decay=160), 0.35))))
# Auswählen: runder "Pop", zwei Töne knapp nacheinander aufwärts, glockig
write("select", mix((0.0, tone([987.8], 0.16, attack=0.003, decay=30, harmonics=(1.0, 0.3, 0.06))),
                    (0.045, tone([1479.9], 0.22, attack=0.003, decay=24, harmonics=(1.0, 0.25, 0.05))),
                    (0.0, gain(noise(0.02, cutoff=0.3, decay=200), 0.25))))
# Zurück: dieselbe Form abwärts, gedämpfter
write("back", mix((0.0, tone([1174.7], 0.12, attack=0.003, decay=36, harmonics=(1.0, 0.12))),
                  (0.04, tone([784.0], 0.18, attack=0.003, decay=30, harmonics=(1.0, 0.1)))))
# Öffnen (Apps, Kontrollzentrum, Overlays): luftiger Hauch mit aufsteigendem Ton darunter
write("open", mix((0.0, gain(noise(0.32, cutoff=0.05, decay=9, attack=0.06, seed=3), 1.6)),
                  (0.02, tone([587.3, 880.0], 0.30, attack=0.03, decay=11, harmonics=(1.0, 0.18), gliss=0.22))))
# Spielstart: aufsteigender Akkord mit langem, weichem Nachklang und einem Hauch Luft
start = mix((0.0, tone([440], 1.4, attack=0.01, decay=3.0)), (0.07, tone([554.4], 1.3, attack=0.01, decay=3.0)),
            (0.14, tone([659.3], 1.2, attack=0.01, decay=2.8)), (0.21, tone([880], 1.2, attack=0.01, decay=2.6, harmonics=(1.0, 0.3, 0.1))),
            (0.0, gain(noise(0.9, cutoff=0.04, decay=3.5, attack=0.15, seed=11), 1.2)))
write("start", pad(start, 0.1))
# Benachrichtigung: zwei weiche, glockige Töne (Terz aufwärts) mit langem Ausklang
write("notify", pad(mix((0.0, tone([1046.5], 0.9, attack=0.006, decay=5.5, harmonics=(1.0, 0.35, 0.12))),
                        (0.11, tone([1318.5], 1.0, attack=0.006, decay=5.0, harmonics=(1.0, 0.3, 0.1)))), 0.05))
print("Klänge geschrieben nach", OUT)
