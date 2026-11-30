#!/usr/bin/env python3
"""boot.img fürs SM-T510 bauen, wie es auf dem Tablet läuft: uniLoader (Mollomm1/uniLoader-t510, gta3xl_defconfig)
mit eingebettetem Kernel-Image, DTB und Initramfs, darüber ein Android-Kopf v0 (Seite 2048, Kernel bei 0x10000000,
keine eigene Ramdisk). Die Kernel-Kommandozeile steht im DTB (/chosen/bootargs), nicht im Kopf -- uniLoader reicht sein
eingebettetes DTB weiter.

  scripts/kernel/make-bootimg.py --verify          ohne Änderungen bauen: muss bytegleich mit dem laufenden boot.img sein
  scripts/kernel/make-bootimg.py                   Konsolen-Fassung: stille Bootargs (konsole-bootargs.txt) und
                                                   patches/uniloader-t510-silent.patch (Bootlogo bleibt, kein Text)
  Optionen: --uniloader <baum> (~/Projects/kernel/uniLoader-t510), --bootargs <text>, --no-patch, --ref <boot.img>
  Ausgabe:  out/bootimg/boot.img (+ boot.dtb, bootargs.txt, sha256)

Image und Initramfs kommen unverändert aus <uniloader>/blob (dorthin hat sie der letzte Bau gelegt: Image aus dem
pmbootstrap-Paket linux-samsung-gta3xlwifi, Initramfs aus chroot_rootfs_samsung-gta3xlwifi/boot/initramfs).
"""
import argparse, hashlib, os, shutil, struct, subprocess, sys
from pathlib import Path

P = Path(__file__).resolve().parents[2]
CROSS = "aarch64-linux-gnu-"
PAGE = 2048
KERNEL_ADDR = TAGS_ADDR = 0x10000000
HDR_CMDLINE = b"exynos7885.dispaud=1 "   # (S-Boot liest ihn, uniLoader nicht; wie im laufenden boot.img)


def run(cmd, **kw):
    print("  $", " ".join(map(str, cmd)))
    subprocess.run(cmd, check=True, **kw)


def bootimg_v0(kernel: bytes) -> bytes:
    """Android-Kopf v0 wie mkbootimg (id = SHA1 über Kernel, Größe, Ramdisk 0, Second 0)"""
    sha = hashlib.sha1()
    sha.update(kernel); sha.update(struct.pack("<I", len(kernel)))
    sha.update(b""); sha.update(struct.pack("<I", 0))
    sha.update(b""); sha.update(struct.pack("<I", 0))
    hdr = bytearray(PAGE)
    struct.pack_into("<8s10I", hdr, 0, b"ANDROID!", len(kernel), KERNEL_ADDR, 0, 0, 0, 0, TAGS_ADDR, PAGE, 0, 0)
    hdr[64:64 + len(HDR_CMDLINE)] = HDR_CMDLINE
    hdr[576:576 + 20] = sha.digest()
    pad = (-len(kernel)) % PAGE
    return bytes(hdr) + kernel + b"\0" * pad


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--uniloader", default=str(Path.home() / "Projects/kernel/uniLoader-t510"))
    ap.add_argument("--bootargs", default=None, help="sonst scripts/kernel/konsole-bootargs.txt")
    ap.add_argument("--no-patch", action="store_true")
    ap.add_argument("--verify", action="store_true", help="unverändert bauen und mit --ref vergleichen")
    ap.add_argument("--ref", default=str(P / "library/backup/2026-11-30-vor-konsole/boot.img"))
    ap.add_argument("--out", default=str(P / "out/bootimg"))
    a = ap.parse_args()

    src = Path(a.uniloader)
    out = Path(a.out); out.mkdir(parents=True, exist_ok=True)
    work = out / "uniLoader"
    if work.exists():
        shutil.rmtree(work)
    shutil.copytree(src, work, symlinks=True, ignore=shutil.ignore_patterns(".git"))
    run(["make", "-C", str(work), "-s", "clean"], stdout=subprocess.DEVNULL)

    dtb = out / "boot.dtb"
    shutil.copyfile(work / "blob/dtb", dtb)
    old = subprocess.run(["fdtget", str(dtb), "/chosen", "bootargs"], capture_output=True, text=True, check=True).stdout.strip()
    if a.verify:
        args = old
    else:
        args = a.bootargs or (P / "scripts/kernel/konsole-bootargs.txt").read_text().split("#")[0].strip()
        args = " ".join(args.split())
        run(["fdtput", "-t", "s", str(dtb), "/chosen", "bootargs", args])
        if not a.no_patch:
            run(["patch", "-d", str(work), "-p1", "-i", str(P / "patches/uniloader-t510-silent.patch")])
    shutil.copyfile(dtb, work / "blob/dtb")
    (out / "bootargs.txt").write_text(args + "\n")
    print("bootargs alt:", old)
    print("bootargs neu:", args)

    # Versionsstempel (VER_TAG: Git-Hash und Baudatum) -- beim Prüfen der des laufenden Baus, sonst Hash+nativ und jetzt
    ref_tag = None
    if Path(a.ref).exists():
        import re
        m = re.search(rb"\(([0-9a-f]{7,12})\) - date (\d{4}-\d\d-\d\d \d\d:\d\d:\d\d)", Path(a.ref).read_bytes())
        ref_tag = (m.group(1).decode(), m.group(2).decode()) if m else None
    if a.verify and ref_tag:
        tag, date = ref_tag
    else:
        tag = subprocess.run(["git", "-C", str(src), "rev-parse", "--short", "HEAD"], capture_output=True, text=True).stdout.strip() + "-nativ"
        date = subprocess.run(["date", "+%Y-%m-%d %H:%M:%S"], capture_output=True, text=True).stdout.strip()
    mk = ["make", "-C", str(work), "-s", "ARCH=aarch64", f"CROSS_COMPILE={CROSS}", f"GIT_VERSION_TAG={tag}", f"BUILD_DATE={date}"]
    # linker.lds zuerst (sonst liest der parallele Link ein halb geschriebenes Skript, siehe APKBUILD)
    run(mk + ["arch/aarch64/linker.lds"])
    run(mk + ["-j8"])
    kernel = (work / "uniLoader").read_bytes()
    img = bootimg_v0(kernel)
    (out / "boot.img").write_bytes(img)
    h = hashlib.sha256(img).hexdigest()
    (out / "boot.img.sha256").write_text(f"{h}  boot.img\n")
    print(f"boot.img: {len(img)} Bytes, sha256 {h}")

    ref = Path(a.ref)
    if ref.exists():
        r = ref.read_bytes()
        rk = r[PAGE:PAGE + struct.unpack_from("<I", r, 8)[0]]
        same_hdr = r[:PAGE] == img[:PAGE]
        print(f"Vergleich mit {ref.name}: uniLoader {'gleich' if rk == kernel else 'anders'}, Kopf {'gleich' if same_hdr else 'anders'}")
        if a.verify:
            ok = rk == kernel and same_hdr and r[:len(img)] == img and not any(r[len(img):])
            print("VERIFY", "OK: bytegleich mit dem laufenden boot.img" if ok else "FEHLER: nicht bytegleich")
            sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
