#!/usr/bin/env python3
"""phoenix-powerkey: die Power-Taste schaltet das Display aus und wieder an, wie bei einer Konsole (Phoenix-Sitzung).

Liest die Taste (gpio-keys, KEY_POWER) selbst -- elogind ignoriert sie (HandlePowerKey=ignore), XFCEs Energieverwaltung
läuft in der Phoenix-Sitzung nicht. Aus: Hintergrundbeleuchtung 0 und der Touchscreen abgeschaltet (sonst tippt man im
Dunkeln ins Spiel); an: die vorige Helligkeit und Touch wieder da. Braucht die Gruppen input und video.
"""
import glob, os, struct, subprocess, sys

KEY_POWER = 116
EVENT = struct.Struct("llHHi")
TOUCH = "pointer:fts1ba90a"
def pref_path():
    cfg = os.path.expanduser("~/.config")
    neu = os.path.join(cfg, "phoenix-brightness")
    alt = os.path.join(cfg, "nativ-brightness")
    if os.path.exists(neu):
        return neu
    if os.path.exists(alt):
        return alt
    return neu


PREF = pref_path()


def read_pref():
    try:
        v = int(open(PREF).read().strip())
    except (OSError, ValueError):
        return None
    return v if 1 <= v <= 255 else None


def write_pref(v):
    os.makedirs(os.path.dirname(PREF), exist_ok=True)
    open(PREF, "w").write("%d\n" % v)


def key_device():
    for d in sorted(glob.glob("/sys/class/input/event*")):
        try:
            if open(d + "/device/name").read().strip() == "gpio-keys":
                return "/dev/input/" + os.path.basename(d)
        except OSError:
            pass
    return None


def touch_id():
    """die feste Geräte-ID des Touchscreens: abgeschaltet heißt er nicht mehr "pointer:..." (ein schwebendes Gerät),
    mit dem Namen ließ er sich danach nicht wieder einschalten"""
    try:
        return subprocess.run(["xinput", "list", "--id-only", TOUCH], capture_output=True, text=True, timeout=5).stdout.strip() or None
    except (OSError, subprocess.SubprocessError):
        return None


def main():
    tid = None
    dev = key_device()
    bl = (glob.glob("/sys/class/backlight/*/brightness") or [None])[0]
    if not dev or not bl:
        sys.exit("phoenix-powerkey: keine Power-Taste oder Hintergrundbeleuchtung")
    with open(dev, "rb") as f:
        while True:
            _, _, typ, code, val = EVENT.unpack(f.read(EVENT.size))
            if typ != 1 or code != KEY_POWER or val != 1:
                continue
            cur = int(open(bl).read())
            tid = tid or touch_id()
            if cur > 0:   # aus: Wunschwert in die Datei, die das Dashboard auch schreibt
                write_pref(cur)
                open(bl, "w").write("0")
                if tid:
                    subprocess.run(["xinput", "disable", tid], stderr=subprocess.DEVNULL)
            else:         # an
                open(bl, "w").write(str(read_pref() or 120))
                if tid:
                    subprocess.run(["xinput", "enable", tid], stderr=subprocess.DEVNULL)


if __name__ == "__main__":
    main()
