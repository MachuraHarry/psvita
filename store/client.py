#!/usr/bin/env python3
"""Install and remove store packages on the tablet.

Downloads the tree vita-native.sh would have copied. Does not decrypt.
Saves (fs/savedata0) and trophies (fs/ux0) move to ~/vita/saves/<id> before a
game is deleted and come back on the next install.
"""
import hashlib
import json
import os
import shutil
import sys
import time
import urllib.error
import urllib.request
from urllib.parse import quote

KEEP = ("savedata0", "ux0")


def is_private(host):
    parts = host.split(".")
    if len(parts) != 4:
        return False
    try:
        n = [int(p) for p in parts]
    except ValueError:
        return False
    if n[0] == 192 and n[1] == 168:
        return True
    if n[0] == 10:
        return True
    if n[0] == 172 and 16 <= n[1] <= 31:
        return True
    return False


def load_config(path):
    cfg = json.load(open(path, encoding="utf-8"))
    url = cfg.get("url", "").rstrip("/")
    token = cfg.get("token", "")
    host = url.split("://", 1)[-1].split("/", 1)[0].split(":")[0]
    if not url or not token or not is_private(host):
        sys.exit("store.json must point at a private LAN address")
    return url, token


def say(line):
    print(line, flush=True)


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        raise urllib.error.HTTPError(req.full_url, code, "redirect refused", headers, fp)


def url_rel(rel):
    return "/".join(quote(part, safe="") for part in rel.split("/"))


class Store:
    def __init__(self, url, token):
        self.url = url
        self.token = token
        self._opener = urllib.request.build_opener(_NoRedirect)

    def get(self, path, dest=None, resume=0, on_chunk=None):
        req = urllib.request.Request(self.url + path, headers={"Authorization": "Bearer " + self.token})
        if resume:
            req.add_header("Range", "bytes=%d-" % resume)
        resp = self._opener.open(req, timeout=120)
        if dest is None:
            return resp.read()
        mode = "ab" if resume and resp.status == 206 else "wb"
        os.makedirs(os.path.dirname(dest), exist_ok=True)
        written = resume if mode == "ab" else 0
        with open(dest, mode) as out:
            while True:
                chunk = resp.read(256 * 1024)
                if not chunk:
                    break
                out.write(chunk)
                written += len(chunk)
                if on_chunk:
                    on_chunk(written)
        return resp.status


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def running(game_id, games_root):
    proc = "/proc"
    if not os.path.isdir(proc):
        return False
    want = os.path.realpath(os.path.join(games_root, game_id))
    for pid in os.listdir(proc):
        if not pid.isdigit():
            continue
        cwd = os.path.join(proc, pid, "cwd")
        try:
            if os.path.realpath(cwd) == want:
                cmd = open(os.path.join(proc, pid, "cmdline"), "rb").read()
                if b"vita32" in cmd or b"start-native" in cmd or b"start.sh" in cmd:
                    return True
        except OSError:
            continue
    return False


def preserve(game_dir, save_dir):
    fs = os.path.join(game_dir, "fs")
    if not os.path.isdir(fs):
        return
    os.makedirs(save_dir, exist_ok=True)
    for name in KEEP:
        src = os.path.join(fs, name)
        if not os.path.isdir(src):
            continue
        dst = os.path.join(save_dir, name)
        if os.path.isdir(dst):
            shutil.rmtree(dst)
        shutil.move(src, dst)


def restore(game_dir, save_dir):
    if not os.path.isdir(save_dir):
        return
    fs = os.path.join(game_dir, "fs")
    os.makedirs(fs, exist_ok=True)
    for name in KEEP:
        src = os.path.join(save_dir, name)
        dst = os.path.join(fs, name)
        if os.path.isdir(src) and not os.path.isdir(dst):
            shutil.move(src, dst)


def link_sa0(game_dir, home):
    system = os.path.join(home, "vita", "system", "sa0")
    if not os.path.isdir(system):
        return
    fs = os.path.join(game_dir, "fs")
    os.makedirs(fs, exist_ok=True)
    link = os.path.join(fs, "sa0")
    if os.path.islink(link) or os.path.exists(link):
        return
    os.symlink(system, link)


def disk_free(path):
    usage = shutil.disk_usage(path if os.path.isdir(path) else os.path.dirname(path))
    return usage.free


def download_package(store, prefix, incoming):
    raw = store.get(prefix + "/manifest.json")
    manifest = json.loads(raw)
    need = int(manifest.get("bytes") or 0)
    files = manifest["files"]
    anchor = incoming
    while anchor and not os.path.isdir(anchor):
        anchor = os.path.dirname(anchor)
    # Schon geladene Bytes zählen nicht noch einmal. Sonst scheitert Fortsetzen,
    # obwohl nur der Rest auf die Platte muss.
    already = 0
    for item in files:
        rel = item["path"]
        if not rel or rel.startswith("/") or ".." in rel.split("/"):
            sys.exit("ungültiger Pfad: %s" % rel)
        dest = os.path.join(incoming, rel)
        size = int(item["size"])
        have = os.path.getsize(dest) if os.path.isfile(dest) else 0
        if 0 < have <= size:
            already += have
    remain = max(0, need - already)
    if disk_free(anchor or ".") < remain + 64 * 1024 * 1024:
        sys.exit("Zu wenig freier Speicher (noch %d MB nötig)" % ((remain + 64 * 1024 * 1024) // (1024 * 1024)))
    done = 0
    total = max(need, 1)
    last = [0.0]

    def report(now_bytes, force=False):
        # Fortschritt auch innerhalb großer Dateien, höchstens fünfmal pro Sekunde
        t = time.monotonic()
        if not force and t - last[0] < 0.2:
            return
        last[0] = t
        say("progress %.4f" % (min(now_bytes, total) / total))
        say("bytes %d %d" % (min(now_bytes, total), total))

    os.makedirs(incoming, exist_ok=True)
    expected = set()
    for item in files:
        rel = item["path"]
        if not rel or rel.startswith("/") or ".." in rel.split("/"):
            sys.exit("ungültiger Pfad: %s" % rel)
        expected.add(rel)
        dest = os.path.join(incoming, rel)
        have = os.path.getsize(dest) if os.path.isfile(dest) else -1
        if have == item["size"] and sha256_file(dest) == item["sha256"]:
            os.chmod(dest, item.get("mode", 0o644))
            done += item["size"]
            report(done)
            continue
        resume_at = have if 0 <= have < item["size"] else 0
        for attempt in (1, 2):
            say("status %s" % rel)
            store.get(prefix + "/files/" + url_rel(rel), dest, resume_at, lambda n, base=done: report(base + n))
            if sha256_file(dest) == item["sha256"] and os.path.getsize(dest) == item["size"]:
                break
            if attempt == 2:
                sys.exit("Prüfsumme stimmt nicht: %s" % rel)
            if os.path.isfile(dest):
                os.remove(dest)
            resume_at = 0
        os.chmod(dest, item.get("mode", 0o644))
        done += item["size"]
        report(done, True)
    for dirpath, dirnames, filenames in os.walk(incoming, topdown=False):
        for name in filenames:
            full = os.path.join(dirpath, name)
            rel = os.path.relpath(full, incoming).replace(os.sep, "/")
            if rel not in expected:
                os.remove(full)
        if dirpath != incoming and not os.listdir(dirpath):
            os.rmdir(dirpath)
    return manifest


def install_base(store, game_id, games_root, home):
    live = os.path.join(games_root, game_id)
    if running(game_id, games_root):
        sys.exit("%s läuft gerade" % game_id)
    incoming_root = os.path.join(os.path.dirname(games_root), "incoming")
    incoming = os.path.join(incoming_root, game_id)
    download_package(store, "/packages/%s/base" % quote(game_id, safe=""), incoming)
    save_dir = os.path.join(home, "vita", "saves", game_id)
    if os.path.isdir(live):
        preserve(live, save_dir)
        shutil.rmtree(live)
    os.makedirs(games_root, exist_ok=True)
    os.rename(incoming, live)
    restore(live, save_dir)
    link_sa0(live, home)
    say("done %s" % game_id)


def remove_base(game_id, games_root, home):
    live = os.path.join(games_root, game_id)
    if running(game_id, games_root):
        sys.exit("%s läuft gerade" % game_id)
    if not os.path.isdir(live):
        say("done %s" % game_id)
        return
    preserve(live, os.path.join(home, "vita", "saves", game_id))
    shutil.rmtree(live)
    say("done %s" % game_id)


def install_dlc(store, game_id, dlc, games_root, home):
    live = os.path.join(games_root, game_id)
    if not os.path.isfile(os.path.join(live, "start-native.sh")) and not os.path.isfile(os.path.join(live, "start.sh")):
        sys.exit("%s ist nicht installiert" % game_id)
    if running(game_id, games_root):
        sys.exit("%s läuft gerade" % game_id)
    incoming = os.path.join(os.path.dirname(games_root), "incoming", game_id + "-" + dlc)
    download_package(store, "/packages/%s/dlc/%s" % (quote(game_id, safe=""), quote(dlc, safe="")), incoming)
    for dirpath, _, filenames in os.walk(incoming):
        for name in filenames:
            src = os.path.join(dirpath, name)
            rel = os.path.relpath(src, incoming)
            dst = os.path.join(live, rel)
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            os.replace(src, dst)
    shutil.rmtree(incoming)
    say("done %s %s" % (game_id, dlc))


def remove_dlc(game_id, dlc, games_root):
    live = os.path.join(games_root, game_id, "fs", "addcont0", dlc)
    if running(game_id, games_root):
        sys.exit("%s läuft gerade" % game_id)
    if os.path.isdir(live):
        shutil.rmtree(live)
    say("done %s %s" % (game_id, dlc))


# Cover und Key-Art, klein genug für den Store-Reiter. pic0 deckt das LiveArea-Bild ab.
ART_FILES = (
    "fs/app0/sce_sys/icon0.png",
    "fs/app0/sce_sys/pic0.png",
    "fs/app0/sce_sys/livearea/contents/bg0.png",
    "fs/app0/sce_sys/livearea/contents/bg.png",
)


def _nonempty(path):
    return os.path.isfile(path) and os.path.getsize(path) > 0


def ensure_art(store, game_id, games_root, home):
    """Keep icon and key art in a cache so a deleted game still has a cover.

    Copies from the installed tree when it is there. Only missing pictures are
    fetched, and only those files, not the whole manifest.
    """
    if not game_id or "/" in game_id or "\\" in game_id or game_id in (".", ".."):
        return
    cache_root = os.path.join(home, "vita", "store-art", game_id)
    missing = []
    for rel in ART_FILES:
        installed = os.path.join(games_root, game_id, rel)
        dest = os.path.join(cache_root, rel)
        if _nonempty(installed):
            if not _nonempty(dest) or os.path.getsize(dest) != os.path.getsize(installed):
                os.makedirs(os.path.dirname(dest), exist_ok=True)
                shutil.copy2(installed, dest)
            continue
        if _nonempty(dest):
            continue
        missing.append(rel)
    pic = "fs/app0/sce_sys/pic0.png"
    if _nonempty(os.path.join(cache_root, pic)) or _nonempty(os.path.join(games_root, game_id, pic)):
        missing = [rel for rel in missing if "livearea" not in rel]
    if not missing:
        return
    prefix = "/packages/%s/base/files/" % quote(game_id, safe="")
    for rel in missing:
        dest = os.path.join(cache_root, rel)
        try:
            store.get(prefix + url_rel(rel), dest)
        except urllib.error.HTTPError as e:
            if os.path.isfile(dest):
                try:
                    os.remove(dest)
                except OSError:
                    pass
            if e.code != 404:
                return
        except (urllib.error.URLError, OSError):
            if os.path.isfile(dest):
                try:
                    os.remove(dest)
                except OSError:
                    pass
            return


def catalog(store, games_root, home):
    raw = store.get("/catalog")
    say(raw.decode())
    try:
        games = json.loads(raw).get("games") or []
    except ValueError:
        return
    for game in games:
        gid = game.get("id") or ""
        ensure_art(store, gid, games_root, home)
        if gid:
            say("art " + gid)


def main(argv):
    home = os.environ.get("PHOENIX_HOME") or os.environ.get("NATIV_HOME") or os.path.expanduser("~")
    games = os.environ.get("PHOENIX_GAMES") or os.environ.get("NATIV_GAMES") or os.path.join(home, "vita", "games")
    cfg_path = os.environ.get("PHOENIX_STORE_JSON") or os.environ.get("NATIV_STORE_JSON") or os.path.join(home, "vita", "store.json")
    if len(argv) < 2:
        sys.exit("usage: client.py catalog|install|remove|install-dlc|remove-dlc ...")
    url, token = load_config(cfg_path)
    store = Store(url, token)
    cmd = argv[1]
    if cmd == "catalog":
        catalog(store, games, home)
    elif cmd == "install" and len(argv) == 3:
        install_base(store, argv[2], games, home)
    elif cmd == "remove" and len(argv) == 3:
        remove_base(argv[2], games, home)
    elif cmd == "install-dlc" and len(argv) == 4:
        install_dlc(store, argv[2], argv[3], games, home)
    elif cmd == "remove-dlc" and len(argv) == 4:
        remove_dlc(argv[2], argv[3], games)
    else:
        sys.exit("usage: client.py catalog|install ID|remove ID|install-dlc ID DLC|remove-dlc ID DLC")


if __name__ == "__main__":
    try:
        main(sys.argv)
    except urllib.error.HTTPError as e:
        sys.exit("Store-HTTP %s" % e.code)
    except urllib.error.URLError as e:
        sys.exit("Store nicht erreichbar: %s" % e.reason)
