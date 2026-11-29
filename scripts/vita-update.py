#!/usr/bin/env python3
"""vita-update: offizielle Spiel-Updates von Sonys Update-Dienst finden, laden und mit Nativ einspielen.

  scripts/vita-update.py check <TITEL-ID>   neueste Update-Version (und Größe) abfragen
  scripts/vita-update.py get   <TITEL-ID>   das Update-PKG nach ~/psvita/updates/<ID>/ laden (SHA-1 geprüft)
  scripts/vita-update.py check-all          alle Spiele auf dem Tablet prüfen; bei einem Update liegt danach
                                            update.json im Spielordner (das Dashboard zeigt "Update verfügbar")
  scripts/vita-update.py apply <TITEL-ID>   geladenes Update mit Nativ einspielen (vitarecomp add, mit der Lizenz des
                                            eigenen Dumps) und das Spiel für das Tablet neu aufbereiten (vita-native.sh)

Sony stellt Updates frei bereit; entschlüsseln lassen sie sich nur mit der Lizenz des Spiels (die beim Aufnehmen des
eigenen Dumps gespeichert wird). Die Abfrage-URL ist die, die eine Vita selbst benutzt:
  https://gs-sec.ww.np.dl.playstation.net/pl/np/<ID>/<HMAC-SHA256(np_<ID>)>/<ID>-ver.xml
"""
import hashlib, hmac, os, ssl, subprocess, sys, urllib.request, xml.etree.ElementTree as ET

P = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
NATIV = os.environ.get("NATIV", os.path.join(P, "src", "nativ"))
DUMP = os.environ.get("ATIV_DUMP", os.path.join(P, "library"))
UPDATES = os.path.join(P, "updates")
# der Schlüssel, mit dem die Vita den Pfad ihrer Update-Abfrage bildet (öffentlich dokumentiert)
KEY = bytes.fromhex("E5E278AA1EE34082A088279C83F9BBC806821C52F2AB5D2B4ABD995450355114")


def ver_url(tid):
    h = hmac.new(KEY, ("np_" + tid).encode(), hashlib.sha256).hexdigest()
    return f"https://gs-sec.ww.np.dl.playstation.net/pl/np/{tid}/{h}/{tid}-ver.xml"


def fetch(url, timeout=30):
    # Sonys Update-Server nutzt ein eigenes Zertifikat (wie bei der Konsole): Inhalt wird über die SHA-1 aus der XML geprüft
    ctx = ssl.create_default_context(); ctx.check_hostname = False; ctx.verify_mode = ssl.CERT_NONE
    req = urllib.request.Request(url, headers={"User-Agent": "libhttp/3.74 (PS Vita)"})
    return urllib.request.urlopen(req, timeout=timeout, context=ctx)


def latest(tid):
    """(version, url, size, sha1, titel) des neuesten Updates, None wenn es keins gibt"""
    try:
        with fetch(ver_url(tid)) as r: data = r.read()
    except Exception as e:
        if getattr(e, "code", None) == 404: return None
        raise
    if not data.strip(): return None
    root = ET.fromstring(data)
    pkgs = root.findall(".//package")
    if not pkgs: return None
    p = max(pkgs, key=lambda x: x.get("version", ""))
    title = (p.findtext(".//paramsfo/title") or "").strip()
    return p.get("version"), p.get("url"), int(p.get("size", "0")), (p.get("sha1sum") or "").lower(), title


def installed_version(tid):
    """die Version im Bibliothekseintrag (Nativs game.json oder param.sfo), '' wenn unbekannt"""
    import json
    for f in (os.path.join(DUMP, "decrypted", tid, "app0", "game.json"),):
        if os.path.isfile(f):
            try: return json.load(open(f)).get("version", "")
            except Exception: pass
    return ""


def cmd_check(tid):
    r = latest(tid)
    if not r: print(f"{tid}: kein Update auf Sonys Server"); return 0
    v, url, size, sha1, title = r
    have = installed_version(tid)
    print(f"{tid} {title}: neueste Version {v} ({size / 1e6:.1f} MB){'  · installiert: ' + have if have else ''}")
    return 0


def cmd_get(tid):
    r = latest(tid)
    if not r: print(f"{tid}: kein Update auf Sonys Server"); return 1
    v, url, size, sha1, title = r
    d = os.path.join(UPDATES, tid); os.makedirs(d, exist_ok=True)
    out = os.path.join(d, os.path.basename(url.split("?")[0]))
    if os.path.isfile(out) and os.path.getsize(out) == size:
        print(f"schon geladen: {out}")
    else:
        print(f"lade {tid} v{v} ({size / 1e6:.1f} MB) ...")
        h = hashlib.sha1(); n = 0
        with fetch(url, timeout=120) as r, open(out + ".part", "wb") as f:
            while True:
                b = r.read(1 << 20)
                if not b: break
                f.write(b); h.update(b); n += len(b)
                print(f"\r  {n / 1e6:7.1f} / {size / 1e6:.1f} MB", end="", flush=True)
        print()
        # die SHA-1 der XML deckt bei Vita-PKGs die Datei ohne ihre letzten 32 Bytes ab (dort steht die Prüfsumme selbst)
        full = h.hexdigest()
        if sha1 and full != sha1:
            with open(out + ".part", "rb") as f:
                h2 = hashlib.sha1(); data_len = n - 32; left = data_len
                while left > 0:
                    b = f.read(min(1 << 20, left)); h2.update(b); left -= len(b)
            if h2.hexdigest() != sha1:
                os.remove(out + ".part"); print(f"Prüfsumme falsch ({full} / {h2.hexdigest()} != {sha1})"); return 1
        os.replace(out + ".part", out)
        print(f"geladen und geprüft: {out}")
    return 0


def cmd_apply(tid):
    d = os.path.join(UPDATES, tid)
    pkgs = sorted(f for f in os.listdir(d) if f.endswith(".pkg")) if os.path.isdir(d) else []
    if not pkgs: print(f"kein geladenes Update für {tid} (erst: get {tid})"); return 1
    pkg = os.path.join(d, pkgs[-1])
    env = dict(os.environ, ATIV_DUMP=DUMP)
    py = os.path.join(NATIV, ".venv", "bin", "python")
    print(f"== Nativ: Update einspielen ({os.path.basename(pkg)}, mit der Lizenz des eigenen Dumps)")
    if subprocess.run([py, os.path.join(NATIV, "pipeline", "vitarecomp.py"), "add", pkg, "--no-build"], env=env).returncode: return 1
    print("== fürs Tablet neu aufbereiten")
    return subprocess.run([os.path.join(P, "native32", "vita-native.sh"), tid, "--refresh"], env=env).returncode


def tablet_host():
    """$TABLET, sonst TABLET= in local.conf, sonst user@tablet"""
    if os.environ.get("TABLET"):
        return os.environ["TABLET"]
    conf = os.path.join(P, "local.conf")
    if os.path.isfile(conf):
        for line in open(conf):
            line = line.strip()
            if line.startswith("TABLET="):
                return line.split("=", 1)[1].strip().strip('"').strip("'")
    return "user@tablet"


def cmd_check_all(_):
    import json, re
    tab = tablet_host()
    ssh = ["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=8", tab]
    ids = subprocess.run(ssh + ["ls ~/vita/games"], capture_output=True, text=True).stdout.split()
    for tid in ids:
        if not re.fullmatch(r"[A-Z0-9]{9}", tid): continue
        try: r = latest(tid)
        except Exception as e: print(f"{tid}: Abfrage fehlgeschlagen ({e})"); continue
        sfo_ver = subprocess.run(ssh + [f"cat ~/vita/games/{tid}/fs/app0/sce_sys/param.sfo 2>/dev/null | strings | grep -E '^[0-9]{{2}}\\.[0-9]{{2}}$' | head -1"], capture_output=True, text=True).stdout.strip()
        if r and (not sfo_ver or r[0] > sfo_ver):
            info = json.dumps({"version": r[0], "size": r[2], "title": r[4]})
            subprocess.run(ssh + [f"cat > ~/vita/games/{tid}/update.json"], input=info, text=True)
            print(f"{tid}: Update {r[0]} verfügbar (installiert {sfo_ver or '?'})")
        else:
            subprocess.run(ssh + [f"rm -f ~/vita/games/{tid}/update.json"])
            print(f"{tid}: aktuell" if r else f"{tid}: kein Update auf Sonys Server")
    return 0


def main(argv):
    if len(argv) == 2 and argv[1] == "check-all": return cmd_check_all(None)
    if len(argv) != 3 or argv[1] not in ("check", "get", "apply"): print(__doc__); return 1
    tid = argv[2].upper()
    return {"check": cmd_check, "get": cmd_get, "apply": cmd_apply}[argv[1]](tid)


if __name__ == "__main__":
    sys.exit(main(sys.argv))
