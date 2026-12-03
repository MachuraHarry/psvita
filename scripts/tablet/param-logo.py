#!/usr/bin/env python3
"""Bilder des Samsung-Bootloaders (S-Boot) durch das Phoenix-Bootbild ersetzen.

Die param-Partition des SM-T510 (mmcblk0p12, 8 MiB) ist ein Tar mit den JPEGs, die S-Boot zeigt: logo.jpg beim
Einschalten, svb_orange.jpg als Hinweis "bootloader is unlocked", lpm.jpg beim Laden im ausgeschalteten Zustand,
dazu Download-Modus, Fehlerbilder und adv-env.img. Dieses Skript baut aus einer Sicherung ein neues Abbild, in dem nur
die drei Bilder ersetzt sind -- Reihenfolge, Namen, Rechte, Besitzer und Zeitstempel aller Einträge bleiben, alles
andere wird Byte für Byte übernommen.

  scripts/tablet/param-logo.py                  baut out/param/param-phoenix.img (+ Vorschau-JPEGs)
  scripts/tablet/param-logo.py --check <img>    prüft ein Abbild (Liste der Einträge, Bildgrößen)
  Optionen: --backup <param.img> (library/backup/2026-11-30-vor-konsole/param.img), --image <png> (home/assets/phoenix-boot.png),
            --quality <n> (97)

Schreiben (root auf dem Tablet, nach Sicherung):  dd if=param-phoenix.img of=/dev/disk/by-partlabel/param bs=1M conv=fsync
Rückweg: die Sicherung genauso zurückschreiben. Der Download-Modus funktioniert auch mit kaputter param (nur ohne Bild).
"""
import argparse, io, subprocess, sys, tarfile
from pathlib import Path

P = Path(__file__).resolve().parents[2]
SIZE = 8 * 1024 * 1024
REPLACE = ("logo.jpg", "svb_orange.jpg", "lpm.jpg")   # booting_warning.jpg ist schon schwarz und bleibt


def jpeg_from(png: Path, quality: int = 97) -> bytes:
    """1200x1920 hochkant wie das Panel: das Querformat-Bild um 90° im Uhrzeigersinn gedreht (wie phoenix-boot.fb, das
    X mit "xrandr right" zeigt). Baseline, 4:4:4, hohe Qualität: das Bild soll pixelgleich in das Rohbild übergehen"""
    out = subprocess.run(["magick", str(png), "-rotate", "90", "-strip", "-interlace", "none",
                          "-sampling-factor", "1x1", "-quality", str(quality), "-colorspace", "sRGB", "jpg:-"],
                         check=True, capture_output=True).stdout
    info = subprocess.run(["magick", "identify", "-format", "%w %h %[jpeg:sampling-factor] %[interlace]", "jpg:-"],
                          input=out, check=True, capture_output=True).stdout.decode()
    w, h = info.split()[:2]
    if (w, h) != ("1200", "1920"):
        sys.exit(f"falsche Größe {w}x{h} (erwartet 1200x1920)")
    return out


def check(img: bytes):
    t = tarfile.open(fileobj=io.BytesIO(img), mode="r:")
    for m in t.getmembers():
        print(f"  {m.mode:o} {m.uid}/{m.gid} {m.size:8d} {m.name}")
    end = t.offset
    nz = next((i for i in range(end, len(img)) if img[i]), None)
    print(f"Tar-Ende bei {end} Bytes, Abbild {len(img)} Bytes, danach Daten ab: {hex(nz) if nz is not None else 'keine'}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--backup", default=str(P / "library/backup/2026-11-30-vor-konsole/param.img"))
    ap.add_argument("--image", default=str(P / "home/assets/phoenix-boot.png"))
    ap.add_argument("--out", default=str(P / "out/param"))
    ap.add_argument("--quality", type=int, default=97, help="JPEG-Qualität (Platz vor dem Parameterblock)")
    ap.add_argument("--check", metavar="IMG")
    a = ap.parse_args()
    if a.check:
        check(Path(a.check).read_bytes()); return

    orig = Path(a.backup).read_bytes()
    if len(orig) != SIZE:
        sys.exit(f"Sicherung hat {len(orig)} Bytes, erwartet {SIZE}")
    src = tarfile.open(fileobj=io.BytesIO(orig), mode="r:")
    members = src.getmembers()
    names = [m.name for m in members]
    for n in REPLACE:
        if n not in names:
            sys.exit(f"{n} fehlt in der Sicherung")
    jpg = jpeg_from(Path(a.image), a.quality)
    out = Path(a.out); out.mkdir(parents=True, exist_ok=True)
    (out / "phoenix-logo.jpg").write_bytes(jpg)

    buf = io.BytesIO()
    dst = tarfile.open(fileobj=buf, mode="w:", format=tarfile.GNU_FORMAT)
    for m in members:
        data = jpg if m.name in REPLACE else src.extractfile(m).read()
        ti = tarfile.TarInfo(m.name)
        for k in ("mode", "uid", "gid", "uname", "gname", "mtime", "type"):
            setattr(ti, k, getattr(m, k))
        ti.size = len(data)
        dst.addfile(ti, io.BytesIO(data))
        print(f"  {'ERSETZT ' if m.name in REPLACE else '        '}{m.name} ({m.size} -> {len(data)})")
    dst.close()
    tar = buf.getvalue()
    # Hinter dem Tar liegt der Parameterblock von S-Boot (bei 7 MiB: Magic 0xCAFE, Seriennummer, Einstellungen): ab dem
    # ersten Nicht-Null-Byte nach dem Original-Tar alles unverändert übernehmen
    old_end = src.offset
    protect = next((i for i in range(old_end, SIZE) if orig[i]), SIZE)
    protect -= protect % 512
    if len(tar) > protect:
        sys.exit(f"neues Tar ({len(tar)} Bytes) würde in den Parameterblock bei {protect:#x} reichen")
    img = tar + b"\0" * (protect - len(tar)) + orig[protect:]
    assert len(img) == SIZE and img[protect:] == orig[protect:]
    print(f"Parameterblock ab {protect:#x} unverändert übernommen ({sum(1 for b in orig[protect:] if b)} Nicht-Null-Bytes)")
    # Gegenprobe: dieselben Einträge in derselben Reihenfolge, unveränderte Inhalte gleich
    back = tarfile.open(fileobj=io.BytesIO(img), mode="r:")
    bm = back.getmembers()
    assert [m.name for m in bm] == names
    for m0, m1 in zip(members, bm):
        assert (m0.mode, m0.uid, m0.gid, m0.mtime) == (m1.mode, m1.uid, m1.gid, m1.mtime), m0.name
        if m0.name not in REPLACE:
            assert src.extractfile(m0).read() == back.extractfile(m1).read(), m0.name
    (out / "param-phoenix.img").write_bytes(img)
    print(f"out/param/param-phoenix.img: {len(img)} Bytes, Phoenix-JPEG {len(jpg)} Bytes")


if __name__ == "__main__":
    main()
